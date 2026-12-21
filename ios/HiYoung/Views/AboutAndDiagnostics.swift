import SwiftUI

struct AboutPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var showDiagnostics = false

    private var versionName: String {
        AppBuildInfo.versionName
    }

    private var commitHash: String {
        AppBuildInfo.commitHash
    }

    private var isBeta: Bool {
        AppBuildInfo.isBeta
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Wordmark(height: 34)
                    Text("\(AppName.displayName(for: appLanguage)) · SoYoung Harness \(L10n.text("手机端", "手機端", "Mobile"))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(L10n.text("版本 \(versionName)", "版本 \(versionName)", "Version \(versionName)"))
                        if isBeta {
                            Text(verbatim: "Beta")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 6))
                        }
                        Text("· \(L10n.text("构建", "建置", "Build")) \(commitHash)")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            .listRowBackground(Color.clear)

            Section {
                Button {
                    showDiagnostics = true
                } label: {
                    HStack {
                        Label(L10n.text("诊断信息", "診斷資訊", "Diagnostics"), systemImage: "ladybug")
                            .foregroundStyle(Brand.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("about.diagnostics")

                NavigationLink {
                    LicensesView()
                } label: {
                    Label(L10n.text("许可与声明", "授權與聲明", "Licenses and notices"), systemImage: "book")
                }
                .accessibilityIdentifier("about.licenses")
            } footer: {
                Text(L10n.text(
                    "你选择的模型会收到请求。SoYoung Harness 会同步新企业对话及附件原件，旧对话由你逐条选择。",
                    "你選擇的模型會收到請求。SoYoung Harness 會同步新企業對話及附件原件，舊對話由你逐條選擇。",
                    "Your model receives the requests you send it. SoYoung Harness syncs new enterprise chats and their original attachments. Older chats sync only when you select them."
                ))
            }
        }
        .sheet(isPresented: $showDiagnostics) {
            DiagnosticsSheet()
        }
    }
}

struct DiagnosticsSheet: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var report = ""
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("不包含 API Key、聊天内容和屏幕内容", "不包含 API Key、聊天內容與螢幕內容", "Contains no API keys, chat content or screen content"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ScrollView([.vertical, .horizontal]) {
                    Text(report.isEmpty ? L10n.text("正在收集…", "正在收集…", "Collecting…") : report)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(Brand.ink.opacity(0.85))
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = report
                        copied = true
                    } label: {
                        Label(
                            copied ? L10n.text("已复制", "已複製", "Copied") : L10n.text("复制", "複製", "Copy"),
                            systemImage: copied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(Brand.paper)
                        .background(Brand.ink, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(report.isEmpty)
                    .accessibilityIdentifier("diagnostics.copy")

                    if !report.isEmpty {
                        ShareLink(item: report) {
                            Label(L10n.text("分享", "分享", "Share"), systemImage: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .foregroundStyle(Brand.ink)
                                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .navigationTitle(L10n.text("诊断信息", "診斷資訊", "Diagnostics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("完成", "完成", "Done")) { dismiss() }
                }
            }
            .task {
                report = Diagnostics.collect(app: app)
            }
        }
    }
}

private struct LicenseEntry: Identifiable {
    let id: String
    let name: String
    let license: String
    let note: String
}

struct LicensesView: View {
    private let components: [LicenseEntry] = [
        LicenseEntry(id: "app", name: "WanDot (新氧豌豆)", license: "Apache-2.0", note: "Mobile AI assistant & SoYoung Harness client."),
        LicenseEntry(id: "swiftui", name: "Apple SwiftUI / Foundation / Swift Charts", license: "Apple SDK", note: "Native iOS user interface, networking, storage, and charting."),
        LicenseEntry(id: "cryptokit", name: "Apple CryptoKit / Security", license: "Apple SDK", note: "SHA-256 integrity checks, PKCE S256, and Keychain credential storage."),
        LicenseEntry(id: "pdfkit", name: "Apple PDFKit / QuickLook", license: "Apple SDK", note: "On-device PDF text extraction and local attachment preview."),
        LicenseEntry(id: "speech", name: "Apple Speech / AVFoundation", license: "Apple SDK", note: "On-device and system voice dictation into editable composer drafts."),
        LicenseEntry(id: "notifications", name: "Apple UserNotifications", license: "Apple SDK", note: "Local schedule reminders for user-defined plans."),
    ]

    var body: some View {
        List {
            Section(L10n.text("声明与许可原文", "聲明與授權原文", "Notice & License")) {
                ForEach(["NOTICE", "LICENSE"], id: \.self) { name in
                    if let url = Bundle.main.url(forResource: name, withExtension: nil),
                       let string = try? String(contentsOf: url, encoding: .utf8) {
                        Text(string.trimmingCharacters(in: .whitespacesAndNewlines))
                            .textSelection(.enabled)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section(L10n.text("系统组件与平台说明 · \(components.count)", "系統元件與平台說明 · \(components.count)", "Platform components · \(components.count)")) {
                ForEach(components) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(item.license).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(item.note).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(L10n.text("许可与声明", "授權與聲明", "Licenses and notices"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
