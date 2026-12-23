import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Network

@MainActor final class Check: ObservableObject {
    let input = InputSample()
    @Published var status = "未开始"
    @Published var running = false
    @Published var evidence: RunEvidence?
    @Published var failedSave = false
    @Published var unplugged = false
    @Published var endpoint = "未探测"
    @Published var testingPort = false
    private let wifiMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    @Published private(set) var wifiPath = "unknown"
    private var started: ContinuousClock.Instant?
    private var pending: Trial.Request?
    private var timer: Task<Void, Never>?
    private var preparation: Task<Void, Never>?
    private var sample: Task<Void, Never>?
    private var portCheck: Task<Void, Never>?
    private var background = UIBackgroundTaskIdentifier.invalid
    private var powerChanged = false
    private var reader: ReadSample?
    private var observed: Int?
    private var cleaning = false

    private static func file(_ mode: String) -> URL {
        let name = mode == "manual-screen" ? "screen" : (mode == "manual" ? "manual" : "control")
        return URL.documentsDirectory.appending(path: "\(name)-v2.json")
    }

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshPower()
        wifiMonitor.pathUpdateHandler = { [weak self] path in
            let state = path.status == .satisfied ? "reachable" : (path.status == .unsatisfied ? "unavailable" : "unknown")
            Task { @MainActor in self?.wifiPath = state }
        }
        wifiMonitor.start(queue: .main)
        let reports = ["manual", "manual-screen"].compactMap { mode -> RunEvidence? in
            guard let data = try? Data(contentsOf: Self.file(mode)) else { return nil }
            return try? JSONDecoder().decode(RunEvidence.self, from: data)
        }
        if let saved = reports.max(by: { $0.started < $1.started }) {
            evidence = saved
            status = saved.independent ? "上次拔线协作通过" : "上次未通过，请重新验证"
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPower),
            name: UIDevice.batteryStateDidChangeNotification, object: nil)
    }

    @objc func refreshPower() {
        unplugged = UIDevice.current.batteryState == .unplugged
        if !unplugged && input.running { input.stop("power-changed") }
        if running && !unplugged {
            powerChanged = true
            if reader != nil && !cleaning { end("power-changed", "检测到外接电源，已停止读屏") }
        }
    }

    func probePort() {
        guard !running, !testingPort, !input.running, !input.locked else { return }
        testingPort = true
        endpoint = "正在连接"
        portCheck = Task { @MainActor [weak self] in
            let vpn = LocalRoute.interfaces().developerVPN
            let ready = await LocalRoute.reachable(vpn: vpn)
            let route = vpn ? "本机 VPN" : "本机回环"
            self?.endpoint = ready ? "\(route)可达，未认证" : "\(route)未接通"
            self?.testingPort = false
        }
    }

    private func save() {
        guard let evidence else { return }
        do {
            try JSONEncoder().encode(evidence).write(to: Self.file(evidence.initiated), options: [.atomic, .completeFileProtection])
            failedSave = false
        } catch { failedSave = true }
    }

    func start(manual: Bool, selected: PairSource? = nil) {
        guard !running, !testingPort, !input.running, !input.locked, UIApplication.shared.applicationState == .active,
              UIApplication.shared.isProtectedDataAvailable else { return }
        refreshPower()
        guard !manual || unplugged else { status = "请先拔掉数据线并移开无线充电器"; return }
        guard selected == nil || manual else { return }
        running = true
        failedSave = false
        powerChanged = false
        observed = nil
        let route = LocalRoute.interfaces()
        let request = Trial.Request(readScreen: selected != nil)
        let mode = selected != nil ? "manual-screen" : (manual ? "manual" : "mac-control")
        evidence = RunEvidence(id: request.id, initiated: mode, started: .now, initialPowerOff: unplugged,
            devRoute: route.developerVPN, bridgePresent: CoreDeviceProbe.identity?.hasPrefix("dsh-phone-core:1;") == true,
            rows: request.rows, wifiPathAtStart: wifiPath, wifiAtStart: route.wifi)
        save()
        if let selected {
            let reader = ReadSample(usesDeveloperRoute: route.developerVPN)
            self.reader = reader
            status = "正在验证开发者服务"
            evidence?.screen = "connecting"
            evidence?.cleanup = "pending"
            save()
            preparation = Task { @MainActor [weak self] in
                do {
                    try await reader.connect(selected: selected)
                    guard !Task.isCancelled, let self, self.reader === reader else { return }
                    self.evidence?.screen = "ready"
                    self.open(request)
                } catch {
                    guard !Task.isCancelled, let self, self.reader === reader else { return }
                    self.evidence?.screen = "not-ready"
                    let issue = reader.diagnose(error)
                    self.evidence?.problem = issue
                    self.end("not-ready", issue.hint)
                }
            }
        } else { open(request) }
    }

    private func open(_ request: Trial.Request) {
        guard running, !cleaning, UIApplication.shared.applicationState == .active else {
            end("interrupted", "前台状态已改变，请重试")
            return
        }
        background = UIApplication.shared.beginBackgroundTask(withName: "Finish QA round trip") { [weak self] in
            guard let self else { return }
            self.releaseBackground()
            self.end("expired", "系统已结束本次后台任务")
        }
        evidence?.backgroundGranted = background != .invalid
        if request.readScreen && background == .invalid {
            end("no-background", "系统没有允许后台读屏")
            return
        }
        status = "正在打开单机清单"
        pending = request
        started = .now
        save()
        timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: Trial.ttl) } catch { return }
            if self?.pending == request { self?.end("timeout", "等待返回超时") }
        }
        UIApplication.shared.open(request.url) { [weak self] ok in
            guard !ok, self?.pending == request else { return }
            self?.end("open-failed", "未能打开单机清单")
        }
    }

    func leaving() {
        input.leaving()
        portCheck?.cancel()
        guard running, !cleaning else { return }
        guard let pending, evidence?.leftForeground == false else {
            end("interrupted", "任务中断，请重新验证")
            return
        }
        evidence?.leftForeground = true
        save()
        let leftAt = ContinuousClock.now
        sample = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(pending.readScreen ? 1400 : 650)) } catch { return }
            guard let self, self.pending == pending, UIApplication.shared.applicationState == .background else { return }
            self.refreshPower()
            guard self.pending == pending, UIApplication.shared.isProtectedDataAvailable else { return }
            self.evidence?.backgroundSample = leftAt.duration(to: .now).secondsValue
            self.save()
            guard let reader = self.reader else { return }
            do {
                let value = try await reader.readBoard()
                guard self.pending == pending, !Task.isCancelled else { return }
                self.observed = value
                self.evidence?.screen = "sampled"
            } catch {
                guard self.pending == pending, !Task.isCancelled else { return }
                self.evidence?.screen = "unreadable"
                self.evidence?.problem = reader.diagnose(error)
            }
            self.save()
        }
    }

    func accept(_ url: URL, source: String?) -> Bool {
        guard running, let request = pending, let started else { return false }
        let age = started.duration(to: .now)
        guard evidence?.leftForeground == true,
              let answer = Trial.receipt(url, from: source, matching: request, age: age) else {
            end("invalid-reply", "来源、时限或计算结果未通过核对")
            return false
        }
        refreshPower()
        guard pending == request else { return false }
        evidence?.boardSupply = answer.supply
        evidence?.boardPowerOff = answer.supply.onBattery
        evidence?.wifiPathAtReturn = wifiPath
        evidence?.endPowerOff = unplugged && !powerChanged
        evidence?.wifiAtReturn = LocalRoute.interfaces().wifi
        evidence?.returned = true
        evidence?.output = answer.sum
        evidence?.elapsed = age.secondsValue
        if request.readScreen {
            evidence?.screen = observed == answer.marker ? "matched" : "unconfirmed"
        }
        let control = evidence?.initiated == "mac-control"
        let independent = unplugged && !powerChanged && answer.supply.onBattery
        end("verified", control ? "连线对照通过" : (independent ? "拔线协作通过" : "已回传，供电未确认"))
        return true
    }

    private func releaseBackground() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    func end(_ outcome: String, _ title: String) {
        guard running, !cleaning else { return }
        timer?.cancel()
        timer = nil
        sample?.cancel()
        sample = nil
        preparation?.cancel()
        preparation = nil
        pending = nil
        started = nil
        observed = nil
        evidence?.status = outcome
        evidence?.finished = Date()
        save()
        guard let reader else {
            releaseBackground()
            running = false
            status = title
            return
        }
        cleaning = true
        status = "正在关闭开发者连接"
        Task { @MainActor in
            do {
                try await reader.stop()
                evidence?.cleanup = "confirmed"
                status = title
            } catch {
                evidence?.cleanup = "unconfirmed"
                evidence?.problem = .cleanup
                status = "连接清理未确认，请退出并重开测试应用"
            }
            self.reader = nil
            evidence?.finished = .now
            evidence?.endPowerOff = unplugged && !powerChanged
            save()
            releaseBackground()
            cleaning = false
            running = false
        }
    }
}

private extension Duration {
    var secondsValue: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
private struct ControllerPage: View {
    @ObservedObject var check: Check
    @ObservedObject var input: InputSample
    @ObservedObject private var pairing = PairSession.shared
    @State private var confirmForget = false
    @State private var confirmSave = false
    @State private var showPicker = false
    @State private var chooseInput = false
    @State private var confirmRead = false
    @State private var expanded = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(pairing.message, systemImage: pairing.verified ? "checkmark.shield.fill" : "iphone.and.arrow.forward")
                    if pairing.busy {
                        Button("停止配对验证", role: .cancel) { pairing.cancel() }
                    } else if pairing.present {
                        Button("仅验证本机配对") { pairing.check { check.wifiPath } }
                            .disabled(pairing.needsReview)
                        if !pairing.remembered {
                            Button("记住到这台 iPhone") { confirmSave = true }.disabled(pairing.needsReview)
                        }
                        Button("清除本应用的记录", role: .destructive) { confirmForget = true }
                    }
                } header: { Text("Remote Pairing") } footer: {
                    if pairing.present && !pairing.remembered {
                        Text("临时记录限 30 分钟。锁屏保护生效或应用退出时清除。")
                    }
                }.disabled(check.running || input.running || check.testingPort)
                Section {
                    Label(check.status, systemImage: check.evidence?.independent == true && !check.running ? "checkmark.circle.fill" : "iphone")
                        .font(.headline)
                    LabeledContent("当前供电", value: check.unplugged ? "电池" : "外接或未知")
                    LabeledContent("Wi-Fi 路径", value: check.wifiPath == "reachable" ? "可用" : (check.wifiPath == "unavailable" ? "不可用" : "未知"))
                    if let result = check.evidence {
                        LabeledContent("启动方式", value: result.initiated == "mac-control" ? "Mac 连线对照" : "手机手动发起")
                        LabeledContent("任务编号", value: result.code)
                        if let value = result.output {
                            LabeledContent("清单返回", value: "1 到 \(result.rows) 的和为 \(value)")
                        }
                        if let sample = result.backgroundSample {
                            LabeledContent("后台执行", value: String(format: "第 %.2f 秒有响应", sample))
                        }
                    }
                    if check.failedSave { Text("报告未能保存").foregroundStyle(.red) }
                } header: { Text("应用间协作") } footer: {
                    Text("拔掉 USB 线，移开无线充电器。点下方按钮后，清单会计算并自动返回。无需联网或登录。")
                }
                Section {
                    if check.running {
                        Button("停止验证", role: .cancel) { check.end("stopped", "已停止") }
                    } else {
                        Button { check.start(manual: true) } label: {
                            Label("开始拔线验证", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 42)
                        }.buttonStyle(.borderedProminent).disabled(!check.unplugged || check.testingPort || input.running || input.locked || pairing.busy || pairing.needsReview)
                    }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Section {
                    if let result = check.evidence {
                        if let issue = result.problem { Text(issue.hint).foregroundStyle(.secondary) }
                        LabeledContent("原生组件", value: result.bridgePresent ? "已加载" : "未加载")
                        LabeledContent("本机开发者路由", value: result.devRoute ? "检测到" : "未检测到")
                        LabeledContent("跨 App 读屏", value: result.readConfirmed ? "已核对随机标记" : (result.screen == "not-requested" ? "未执行" : "未通过"))
                    }
                    LabeledContent("点击、滚动与输入", value: input.description)
                    DisclosureGroup("开发者诊断", isExpanded: $expanded) {
                        LabeledContent("默认端口", value: check.endpoint)
                        Button("检查本机端口") { check.probePort() }.disabled(check.running || check.testingPort)
                        Button("用本机配对记录验证读屏") { chooseInput = false; confirmRead = true }
                            .disabled(check.running || !check.unplugged || check.testingPort)
                        Button("验证清单点击、滚动和输入") { chooseInput = true; confirmRead = true }
                            .disabled(check.running || !check.unplugged || check.testingPort)
                        Text("每次只执行已确认的一项。需要本机 Remote Pairing 授权。不会自动切换执行方式。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.disabled(input.running || input.locked || pairing.busy || pairing.needsReview)
                } header: { Text("系统级操控") } footer: {
                    Text("清单通过专用链接返回结果。应用间协作通过，仅说明支持这个链接的两个应用可以配合。")
                }
            }
            .safeAreaInset(edge: .top) {
                if let label = input.label {
                    VStack(spacing: 6) {
                        Text(verbatim: label).font(.headline.monospaced())
                        Text(input.description)
                        Button("停止本次操作", role: .cancel) { input.stop("stopped") }
                    }.padding().frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .navigationTitle("豌豆单机")
            .alert(chooseInput ? "仅操作测试清单" : "仅在专用测试设备上读屏", isPresented: $confirmRead) {
                if pairing.present {
                    Button("使用已接收的本机记录") {
                        guard !pairing.busy, !pairing.needsReview, !check.running, !check.testingPort else { return }
                        if chooseInput { input.start(selected: .local) }
                        else { check.start(manual: true, selected: .local) }
                    }
                }
                Button("选择本地配对文件") { showPicker = true }
                Button("取消", role: .cancel) {}
            } message: {
                if chooseInput {
                    Text("使用所选本机配对记录启动测试执行器，只在单机清单点击一次按钮、滚动、输入并核对“你好”，随后退出清单。请保持解锁且不要切换应用。")
                } else {
                    Text("本次将读取所选配对文件，核实两款测试应用已安装，并在清单打开时截取一次屏幕。请留在清单页，不要切换到私人应用。截图和凭据不写入报告。")
                }
            }
            .alert("记住本机配对记录？", isPresented: $confirmSave) {
                Button("仅存入这台 iPhone 的钥匙串") { pairing.remember() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("仅设备解锁时可访问，不同步。以后仍须手动发起测试。删除测试 App 前请先在这里清除记录。")
            }
            .alert("清除本应用的配对记录？", isPresented: $confirmForget) {
                Button("清除", role: .destructive) { pairing.forget() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("清除本应用内存和钥匙串中的记录。系统已有的信任和其他电脑的配对均不变。")
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.propertyList, .data]) { result in
                guard let file = try? result.get(), !check.running, !check.testingPort else { return }
                if chooseInput { input.start(selected: .file(file)) }
                else { check.start(manual: true, selected: .file(file)) }
            }
        }
    }
}

@MainActor @main final class ControllerApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private let check = Check()
    private var offered = false
    private var baseline = ProcessInfo.processInfo.arguments.contains("--connected-control")

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--xc-control"), arguments.indices.contains(index + 1),
           let id = UUID(uuidString: arguments[index + 1]) {
            // Mac test control has a distinct screen with no actions or access to manual evidence files.
            window.rootViewController = UIHostingController(rootView: VStack {
                Text("Mac 连线输入对照")
                Text(verbatim: StandaloneReceipt.label(id))
            })
        } else {
            window.rootViewController = UIHostingController(rootView: ControllerPage(check: check, input: check.input))
        }
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
    func applicationDidBecomeActive(_ application: UIApplication) {
        check.refreshPower()
        check.input.foreground()
        let args = ProcessInfo.processInfo.arguments
        if !offered, let index = args.firstIndex(of: "--mika-rp"), args.indices.contains(index + 2),
           ["pair", "transfer", "recheck"].contains(args[index + 1]), let id = UUID(uuidString: args[index + 2]) {
            offered = true
            let wifi: @MainActor () -> String = { [weak self] in self?.check.wifiPath ?? "unknown" }
            if args[index + 1] == "recheck" {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(550))
                    PairSession.shared.check(id: id, wifi: wifi)
                }
            } else {
                PairSession.shared.prepare(checkOnly: args[index + 1] == "transfer", id: id, wifi: wifi)
            }
        } else if baseline {
            baseline = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                check.start(manual: false)
            }
        }
    }
    func applicationDidEnterBackground(_ application: UIApplication) { check.leaving() }
    func applicationProtectedDataWillBecomeUnavailable(_ application: UIApplication) {
        PairSession.shared.clearSession()
        check.input.stop("locked")
        check.end("locked", "锁屏后已停止")
    }
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        check.accept(url, source: options[.sourceApplication] as? String)
    }
}
