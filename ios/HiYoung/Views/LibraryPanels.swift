import SwiftUI

struct HistoryPanel: View {
    @Environment(AppStore.self) private var app

    var body: some View {
        List {
            if let session = app.session {
                Section {
                    LabeledContent("企业账号", value: session.name)
                    HStack {
                        if app.syncing { ProgressView().controlSize(.small) }
                        if let message = app.syncError {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        } else if !app.isConnected {
                            Text("离线 · 可阅读已同步的记录").font(.footnote)
                        } else if app.enterprise.pendingCount > 0 {
                            Text("\(app.enterprise.pendingCount) 条更改待同步").font(.footnote)
                        } else if let last = app.lastSync {
                            Text("最近同步 \(last.formatted(date: .omitted, time: .standard))").font(.footnote)
                        } else { Text("同步企业会话与附件").font(.footnote) }
                        Spacer()
                        Button("立即同步") { app.synchronize() }.disabled(app.syncing)
                    }
                } footer: {
                    Text("同一账号的手机与电脑双向同步。附件原件单个不超过 200 MB，下载后可离线查看。")
                }

                let cloud = app.all.filter { $0.hasCloudCopy }
                Section("企业会话 · \(cloud.count)") {
                    if cloud.isEmpty { Text("暂无已同步的会话").foregroundStyle(.secondary) }
                    ForEach(cloud) { item in
                        HStack {
                            Button { app.open(item.id) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).lineLimit(1)
                                    Text(item.pending ? "等待上传" : "\(item.lines.count) 条消息 · \(item.files.count) 份附件")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Menu {
                                Button("移除云端记录和原件", systemImage: "icloud.slash", role: .destructive) { app.selectionToRemove = item }
                                    .disabled(app.generatingID == item.id)
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 38, height: 38).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless).accessibilityLabel("管理云端记录")
                        }
                    }
                }

                let local = app.all.filter { $0.remoteID == nil }
                Section {
                    if local.isEmpty { Text("暂无可上传的本机对话").foregroundStyle(.secondary) }
                    ForEach(local) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).lineLimit(1)
                                Text("\(item.lines.count) 条消息 · \(item.files.count) 份附件")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if app.transferring.contains(item.id) { ProgressView().controlSize(.small) }
                            else {
                                Button("同步") { app.selectionToUpload = item }
                                    .buttonStyle(.bordered).disabled(app.generatingID == item.id)
                            }
                        }
                    }
                } header: { Text("仅本机 · \(local.count)") } footer: {
                    Text("这里的历史记录不会自动上传。选中后将确认同步内容。")
                }
            } else {
                Section {
                    NavigationLink(value: Panel.account) { Label("登录企业账号", systemImage: "person.crop.circle") }
                } footer: {
                    Text("登录后可以在手机和电脑间同步新企业对话与附件。原有对话留在本机，由你逐条选择。")
                }
            }
        }
        .refreshable { app.synchronize(); await app.syncTask?.value }
    }
}

struct FilesPanel: View {
    @Environment(AppStore.self) private var app
    @State private var search = ""

    var body: some View {
        let threads = app.all.filter { item in
            item.files.contains { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        }
        List {
            ForEach(threads) { item in
                Section(item.title) {
                    ForEach(item.files.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { file in
                        FileRow(file: file, thread: item.id)
                    }
                }
            }
        }
        .overlay {
            if threads.isEmpty {
                ContentUnavailableView(search.isEmpty ? "暂无附件" : "未找到文件", systemImage: "folder",
                    description: Text(search.isEmpty ? "对话中的文件将在这里显示。点按云端附件即可下载原件。" : "换个文件名试试。"))
            }
        }
        .searchable(text: $search, prompt: "按文件名搜索")
    }
}

struct ArchivePanel: View {
    @Environment(AppStore.self) private var app

    var body: some View {
        let rows = app.all.filter(\.archived)
        List(rows) { item in
            HStack {
                Button { app.open(item.id) } label: { Text(item.title).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(.plain)
                Button("取消归档") { app.update(item) { $0.archived = false } }.buttonStyle(.bordered)
            }
        }
        .overlay {
            if rows.isEmpty { ContentUnavailableView("暂无归档对话", systemImage: "archivebox", description: Text("长按侧栏中的对话即可归档。")) }
        }
    }
}

struct SavedPanel: View {
    @Environment(AppStore.self) private var app
    @State private var title = ""
    @State private var text = ""
    private var items: [SavedTask] { (app.session == nil ? app.guest.tasks : app.enterprise.tasks) ?? [] }

    private func save(_ value: [SavedTask]) {
        let account = app.session != nil
        var library = account ? app.enterprise : app.guest
        library.tasks = value
        do {
            try app.commit(library, account: account)
            title = ""
            text = ""
        } catch { app.error = HiError.message(error) }
    }

    var body: some View {
        List {
            Section("快捷任务") {
                ForEach(Starter.allCases) { starter in
                    Button { app.draft.text = starter.prompt; app.panel = nil } label: {
                        Label(starter.title, systemImage: starter.icon)
                    }
                }
            }
            if !items.isEmpty {
                Section("我的任务") {
                    ForEach(items) { item in
                        Button { app.draft.text = item.text; app.panel = nil } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                Text(item.text).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { indexes in
                        var value = items
                        value.remove(atOffsets: indexes)
                        save(value)
                    }
                }
            }
            Section {
                TextField("任务名称", text: $title)
                TextField("写下经常使用的提示词", text: $text, axis: .vertical).lineLimit(2...8)
                Button("添加任务") {
                    save(items + [SavedTask(title: title.trimmed, text: text.trimmed)])
                }.disabled(title.trimmed.isEmpty || text.trimmed.isEmpty)
            } header: { Text("新建常用任务") } footer: { Text("点按任务将内容填入输入框，由你检查后发送。") }
        }
    }
}

struct UsagePanel: View {
    @Environment(AppStore.self) private var app
    var body: some View {
        Form {
            Section("本次对话") {
                LabeledContent("模型", value: app.current?.model ?? app.model?.label ?? "未配置")
                LabeledContent("消息", value: "\(app.current?.lines.count ?? 0)")
                LabeledContent("附件", value: "\(app.current?.files.count ?? 0)")
                if let size = app.model?.contextWindow { LabeledContent("模型上下文", value: "\(size.formatted()) tokens") }
            }
            Section("最近一次模型请求") {
                if let usage = app.current?.lastUsage {
                    LabeledContent("输入 Token", value: usage.input.formatted())
                    LabeledContent("输出 Token", value: usage.output.formatted())
                } else { Text("暂无服务端用量数据").foregroundStyle(.secondary) }
            }
            Section { NavigationLink("模型配置", value: Panel.models) }
        }
    }
}

struct AboutPanel: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 15) {
                    Wordmark(height: 34)
                    Text("iYoung Harness · iOS").font(.subheadline)
                    Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0")")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 24)
            }.listRowBackground(Color.clear)
            Section {
                NavigationLink("许可与声明") {
                    ScrollView {
                        ForEach(["NOTICE","LICENSE"], id: \.self) { name in
                            if let url = Bundle.main.url(forResource: name, withExtension: nil),
                               let string = try? String(contentsOf: url, encoding: .utf8) {
                                Text(string).textSelection(.enabled).font(.caption.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                            }
                        }
                    }.navigationTitle("许可与声明")
                }
            } footer: {
                Text("你选择的模型会收到发出的请求。新企业对话和附件原件会同步到企业账号，旧记录由你逐条选择。")
            }
        }
    }
}
