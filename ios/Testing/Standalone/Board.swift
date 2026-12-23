import SwiftUI
import UIKit

@MainActor @main final class BoardApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var pending: Trial.Request?
    private var last: UUID?
    private var sampling = false
    private var interrupted = false

    private var power: Trial.Power {
        switch UIDevice.current.batteryState {
        case .unplugged: .battery
        case .charging: .charging
        case .full: .full
        default: .unknown
        }
    }

    @objc private func powerChanged() {
        if sampling && power != .battery { interrupted = true }
    }

    private func record(_ step: String) {
        let result = ["stage": step, "time": String(Int(Date().timeIntervalSince1970))]
        try? JSONEncoder().encode(result).write(to: URL.documentsDirectory.appending(path: "board.json"), options: [.atomic, .completeFileProtection])
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        record("launched")
        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged),
            name: UIDevice.batteryStateDidChangeNotification, object: nil)
        let window = UIWindow(frame: UIScreen.main.bounds)
        if ProcessInfo.processInfo.environment["MIKA_QA_NONCE"] != nil {
            window.rootViewController = ProbePage()
        } else if ProcessInfo.processInfo.arguments.contains("--marker-control") {
            // Display only. No URL, callback or manual trial evidence for the Xcode OCR control.
            let sample = Trial.Request(readScreen: true)
            let code = Int.random(in: 100000...999999)
            window.rootViewController = UIHostingController(rootView: BoardPage(request: sample, sum: sample.expected, marker: code))
        } else {
            window.rootViewController = UIHostingController(rootView: BoardPage(request: nil, sum: nil, marker: 0))
        }
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        let source = options[.sourceApplication] as? String
        guard source == Trial.hostID else { record(source == nil ? "no-source" : "unexpected-source"); return false }
        guard let request = Trial.request(url, from: source),
              last != request.id, pending == nil else { record("invalid-request"); return false }
        record("accepted")
        last = request.id
        pending = request
        let onOpen = power
        UIDevice.current.isBatteryMonitoringEnabled = true
        Task { @MainActor [weak self] in
            let deadline = ContinuousClock.now.advanced(by: .seconds(35))
            guard let self else { return }
            while UIApplication.shared.applicationState != .active && ContinuousClock.now < deadline {
                guard self.pending == request else { return }
                try? await Task.sleep(for: .milliseconds(50))
            }
            // URL delivery can precede foreground activation. Let the battery monitor refresh
            // before the calculation. Do not retry until a desired power state appears.
            try? await Task.sleep(for: .milliseconds(250))
            guard self.pending == request else { return }
            guard UIApplication.shared.applicationState == .active else {
                self.pending = nil
                self.record("inactive")
                return
            }
            let active = self.power
            self.interrupted = false
            self.sampling = true
            let total = (1...request.rows).reduce(0, +)
            let marker = request.readScreen ? Int.random(in: 100000...999999) : 0
            self.window?.rootViewController = UIHostingController(rootView: BoardPage(request: request, sum: total, marker: marker))
            try? await Task.sleep(for: .seconds(request.readScreen ? 10 : 2))
            guard self.pending == request else { return }
            self.sampling = false
            self.pending = nil
            guard UIApplication.shared.applicationState == .active else { self.record("inactive"); return }
            let supply = Trial.Supply(onOpen: onOpen, active: active, beforeReply: self.power, interrupted: self.interrupted)
            let receipt = Trial.Receipt(id: request.id, sum: total, supply: supply, marker: marker)
            let ok = await UIApplication.shared.open(receipt.url)
            self.record(ok ? "reply-opened" : "reply-failed")
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        if pending != nil { record("interrupted") }
        pending = nil
        sampling = false
        UIDevice.current.isBatteryMonitoringEnabled = false
    }
}

private struct BoardPage: View {
    let request: Trial.Request?
    let sum: Int?
    let marker: Int
    var body: some View {
        NavigationStack {
            if let request, let sum {
                List {
                    if request.readScreen {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: "MIKA \(String(marker))").font(.system(.title, design: .monospaced).bold())
                                .accessibilityIdentifier("pc11-marker")
                            Text("请保持清单在前台，等待读屏和返回。")
                        }
                    }
                    Section("本机任务 · \(request.code)") {
                        LabeledContent("计算范围", value: "1 到 \(request.rows)")
                        LabeledContent("计算结果", value: String(sum)).font(.headline)
                    }
                    Label("正在返回豌豆单机", systemImage: "arrow.uturn.backward")
                    Section("测试清单") {
                        ForEach(1...request.rows, id: \.self) { number in
                            LabeledContent("第 \(number) 行", value: String(number))
                        }
                    }
                }.navigationTitle("单机清单")
            } else {
                ContentUnavailableView("等待测试", systemImage: "checklist", description: Text("请从「豌豆单机」发起验证。"))
            }
        }
    }
}
