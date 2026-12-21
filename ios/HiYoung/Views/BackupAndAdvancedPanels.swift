import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ZIP FileDocument

struct ZipBackupDocument: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.zip] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Backup Panel

private struct PendingBackupImport: Identifiable {
    let id = UUID()
    let data: Data
    let manifest: BackupManifest
}

struct BackupPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var includeSecrets = false
    @State private var exportingDoc: ZipBackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var showContents = false
    @State private var statusMessage: String?
    @State private var pendingImport: PendingBackupImport?

    var body: some View {
        let _ = appLanguage
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label(L10n.text("备份为标准 ZIP 文件", "備份為標準 ZIP 檔案", "Backups are plain ZIP archives"), systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.semibold))
                    Text(L10n.text(
                        "ZIP 仅用于恢复 iOS 本机资料，不包含企业工作区。与 Android 共享资料请登录同一账号并开启服务端同步。备份未加密，请妥善保管。",
                        "ZIP 僅用於還原 iOS 本機資料，不包含企業工作區。與 Android 共用資料請登入同一帳號並啟用伺服器同步。備份未加密，請妥善保管。",
                        "This unencrypted ZIP restores local iOS data only, not the enterprise workspace. To sync with Android, use the same account on a supported server. Keep the archive private."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                Toggle(L10n.text("导出个人模型密钥、MCP 令牌和请求头值", "匯出個人模型金鑰、MCP 權杖與請求標頭值", "Include personal API keys, MCP tokens and header values"), isOn: $includeSecrets)
                Button {
                    do {
                        let (data, manifest) = try BackupService.exportArchive(app: app, includeSecrets: includeSecrets)
                        exportingDoc = ZipBackupDocument(data: data)
                        showExporter = true
                        statusMessage = L10n.text("已准备备份：\(manifest.threadCount) 段对话、\(manifest.attachmentCount) 份附件。", "已準備備份：\(manifest.threadCount) 段對話、\(manifest.attachmentCount) 份附件。", "Prepared backup: \(manifest.threadCount) chats, \(manifest.attachmentCount) files.")
                    } catch {
                        statusMessage = HiError.message(error)
                    }
                } label: {
                    Label(L10n.text("导出备份 (.zip)", "匯出備份 (.zip)", "Export backup (.zip)"), systemImage: "square.and.arrow.up")
                }

                Button {
                    showImporter = true
                } label: {
                    Label(L10n.text("从备份恢复", "從備份還原", "Restore from backup"), systemImage: "square.and.arrow.down")
                }
                .disabled(app.session != nil || app.restoringBackup)
                if app.session != nil {
                    Text(L10n.text("请先退出企业账号，再恢复本机备份。", "請先登出企業帳號，再還原本機備份。", "Sign out before restoring local data."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    showContents = true
                } label: {
                    Label(L10n.text("查看当前可备份内容", "查看目前可備份內容", "View backup contents"), systemImage: "doc.plaintext")
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportingDoc ?? ZipBackupDocument(),
            contentType: .zip,
            defaultFilename: "WanDot-Backup-\(Date().formatted(.iso8601.year().month().day()))"
        ) { result in
            switch result {
            case .success:
                statusMessage = L10n.text("备份已导出。", "備份已匯出。", "Backup exported.")
            case .failure(let err):
                statusMessage = err.localizedDescription
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let url):
                Task {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let values = try url.resourceValues(forKeys: [.fileSizeKey])
                        if let size = values.fileSize, size > 256 * 1024 * 1024 {
                            throw HiError.fileTooLarge
                        }
                        let (data, manifest) = try await Task.detached(priority: .userInitiated) {
                            let bytes = try Data(contentsOf: url)
                            guard bytes.count <= 256 * 1024 * 1024 else { throw HiError.fileTooLarge }
                            return (bytes, try BackupService.inspect(bytes))
                        }.value
                        pendingImport = PendingBackupImport(data: data, manifest: manifest)
                    } catch {
                        statusMessage = HiError.message(error)
                    }
                }
            case .failure(let err):
                statusMessage = err.localizedDescription
            }
        }
        .confirmationDialog(
            L10n.text("选择恢复方式", "選擇還原方式", "Choose restore mode"),
            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
            titleVisibility: .visible,
            presenting: pendingImport
        ) { item in
            Button(L10n.text("与现有数据合并", "與現有資料合併", "Merge with existing data")) {
                pendingImport = nil
                runRestore(item, mode: .merge)
            }
            Button(L10n.text("替换现有本机数据", "取代現有本機資料", "Replace existing local data"), role: .destructive) {
                pendingImport = nil
                runRestore(item, mode: .replace)
            }
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) { pendingImport = nil }
        } message: { item in
            let m = item.manifest
            Text(L10n.text(
                "备份含 \(m.threadCount) 段对话、\(m.memoryCount) 条记忆、\(m.skillCount) 个技能、\(m.planCount) 条计划和 \(m.attachmentCount) 份附件。",
                "備份含 \(m.threadCount) 段對話、\(m.memoryCount) 條記憶、\(m.skillCount) 個技能、\(m.planCount) 條計畫與 \(m.attachmentCount) 份附件。",
                "Archive contains \(m.threadCount) chats, \(m.memoryCount) memories, \(m.skillCount) skills, \(m.planCount) plans, and \(m.attachmentCount) files."
            ))
        }
        .sheet(isPresented: $showContents) {
            NavigationStack {
                List {
                    LabeledContent(L10n.text("本机对话", "本機對話", "Local chats"), value: "\(app.guest.threads.count)")
                    LabeledContent(L10n.text("项目", "專案", "Projects"), value: "\(app.backupWorkspace.projects.count)")
                    LabeledContent(L10n.text("记忆", "記憶", "Memories"), value: "\(app.backupWorkspace.memories.count)")
                    LabeledContent(L10n.text("技能", "技能", "Skills"), value: "\(app.backupWorkspace.skills.count)")
                    LabeledContent(L10n.text("定时计划", "定時計畫", "Plans"), value: "\(app.backupWorkspace.plans.count)")
                    LabeledContent(L10n.text("MCP 服务器", "MCP 伺服器", "MCP servers"), value: "\(app.backupWorkspace.mcpServers.count)")
                }
                .navigationTitle(L10n.text("备份内容", "備份內容", "Backup Contents"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("完成", "完成", "Done")) { showContents = false }
                    }
                }
            }
        }
    }

    private func runRestore(_ item: PendingBackupImport, mode: BackupRestoreMode) {
        Task {
            do {
                let m = try await BackupService.restore(item.data, mode: mode, into: app)
                statusMessage = L10n.text("恢复完成：已载入 \(m.threadCount) 段对话、\(m.memoryCount) 条记忆。", "還原完成：已載入 \(m.threadCount) 段對話、\(m.memoryCount) 條記憶。", "Restored \(m.threadCount) chats and \(m.memoryCount) memories.")
            } catch {
                statusMessage = HiError.message(error)
            }
        }
    }
}

// MARK: - Advanced & Proxy Panel

struct AdvancedPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var showProxy = false
    @State private var proxyText = ""
    @State private var proxyError: String?
    @State private var cacheCleared = false

    private var proxyDisplay: String {
        ProxyAddress.parse(app.workspace.proxyAddress)?.display ?? L10n.text("未设置", "未設定", "Not set")
    }

    var body: some View {
        let _ = appLanguage
        Form {
            Section {
                Button {
                    proxyText = app.workspace.proxyAddress
                    proxyError = nil
                    showProxy = true
                } label: {
                    LabeledContent {
                        Text(proxyDisplay).foregroundStyle(.secondary)
                    } label: {
                        Label(L10n.text("网络代理", "網路代理", "Network proxy"), systemImage: "network")
                    }
                }
                .buttonStyle(.plain)
            } footer: {
                Text(L10n.text("支持 http://、https:// 和 socks5://host:port。留空则直连。", "支援 http://、https:// 與 socks5://host:port。留空則直連。", "Supports http://, https://, and socks5://host:port. Leave blank for direct connection."))
            }

            Section(L10n.text("引导与存储", "引導與儲存", "Onboarding & storage")) {
                NavigationLink(value: Panel.welcome) {
                    Label(L10n.text("重新查看欢迎引导", "重新查看歡迎引導", "View welcome guide"), systemImage: "sparkles")
                }
                Button {
                    try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "HiYoungPreview"))
                    try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "HiYoungImports"))
                    cacheCleared = true
                } label: {
                    LabeledContent {
                        if cacheCleared { Text(L10n.text("已清理", "已清理", "Cleared")).foregroundStyle(.secondary) }
                    } label: {
                        Label(L10n.text("清理临时预览缓存", "清理暫存預覽快取", "Clear preview cache"), systemImage: "trash")
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showProxy) {
            NavigationStack {
                Form {
                    Section {
                        TextField("http://127.0.0.1:7890", text: $proxyText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let proxyError {
                            Text(proxyError).font(.caption).foregroundStyle(.red)
                        }
                    } footer: {
                        Text(L10n.text("仅保存协议、主机、端口及必要的代理认证，对所有模型和同步请求生效。", "僅儲存協定、主機、埠號與必要的代理驗證，對所有模型與同步請求生效。", "Applies to model requests, MCP, and Enterprise sync."))
                    }
                }
                .navigationTitle(L10n.text("网络代理", "網路代理", "Network Proxy"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel")) { showProxy = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("保存", "儲存", "Save")) {
                            do {
                                try app.setProxy(proxyText)
                                showProxy = false
                            } catch {
                                proxyError = HiError.message(error)
                            }
                        }
                        .disabled(!ProxyAddress.isValidInput(proxyText))
                    }
                }
            }
        }
    }
}

// MARK: - Language & Appearance Panel

struct LanguageAppearancePanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("appLanguage") private var appLanguageRaw = AppLanguage.system.rawValue
    @AppStorage("themeAccent") private var themeAccentRaw = ThemeAccent.ink.rawValue
    @AppStorage("skinOpacity") private var skinOpacity = 0.18
    @AppStorage("skinVersion") private var skinVersion = 0
    @State private var pickedSkin: PhotosPickerItem?

    private var currentLanguage: AppLanguage {
        AppLanguage(storedValue: appLanguageRaw)
    }

    var body: some View {
        let _ = appLanguage
        Form {
            Section(L10n.text("外观", "外觀", "Appearance")) {
                Picker(L10n.text("主题模式", "主題模式", "Theme"), selection: $appearance) {
                    Text(L10n.text("跟随系统", "跟隨系統", "System")).tag(0)
                    Text(L10n.text("浅色", "淺色", "Light")).tag(1)
                    Text(L10n.text("深色", "深色", "Dark")).tag(2)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section(L10n.text("强调色", "強調色", "Accent color")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                    ForEach(ThemeAccent.allCases) { accent in
                        let selected = themeAccentRaw == accent.rawValue
                        Button {
                            themeAccentRaw = accent.rawValue
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(accent.swatchColor)
                                    .frame(width: 18, height: 18)
                                Text(accent.label).font(.subheadline)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(selected ? Brand.fill : .clear, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Brand.ink : Brand.hair, lineWidth: selected ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            Section(L10n.text("背景图片", "背景圖片", "Chat background")) {
                let hasSkin = skinVersion >= 0 && SkinStorage.exists
                PhotosPicker(selection: $pickedSkin, matching: .images, preferredItemEncoding: .current) {
                    LabeledContent {
                        Text(hasSkin ? L10n.text("更换图片", "更換圖片", "Change") : L10n.text("未设置", "未設定", "Not set"))
                            .foregroundStyle(.secondary)
                    } label: {
                        Text(L10n.text("选择背景图片", "選擇背景圖片", "Choose background image")).foregroundStyle(Brand.ink)
                    }
                }
                if hasSkin {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.text("透明度", "透明度", "Opacity"))
                            Spacer()
                            Text("\(Int(skinOpacity * 100))%").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        Slider(value: $skinOpacity, in: 0.05...0.5)
                    }
                    Button(L10n.text("恢复纯色背景", "恢復純色背景", "Reset background"), role: .destructive) {
                        SkinStorage.clear()
                    }
                }
            }

            Section(L10n.text("语言", "語言", "Language")) {
                NavigationLink {
                    LanguagePickerView(selection: $appLanguageRaw)
                } label: {
                    LabeledContent(L10n.text("界面语言", "介面語言", "App language"), value: currentLanguage.nativeName)
                }
            }
        }
        .onChange(of: pickedSkin) {
            guard let item = pickedSkin else { return }
            Task {
                defer { pickedSkin = nil }
                do {
                    if let data = try await item.loadTransferable(type: Data.self) {
                        try SkinStorage.save(imageData: data)
                    }
                } catch {
                    app.error = HiError.message(error)
                }
            }
        }
    }
}

private struct LanguagePickerView: View {
    @Environment(\.appLanguage) private var appLanguage
    @Binding var selection: String

    var body: some View {
        let _ = appLanguage
        // A value saved by an older build may name a language that is no longer offered.
        let current = AppLanguage(storedValue: selection)
        List(AppLanguage.allCases) { lang in
            Button {
                selection = lang.rawValue
            } label: {
                HStack {
                    Text(lang.nativeName).foregroundStyle(Brand.ink)
                    Spacer()
                    if current == lang {
                        Image(systemName: "checkmark").font(.body.weight(.semibold))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .navigationTitle(L10n.text("界面语言", "介面語言", "App Language"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
