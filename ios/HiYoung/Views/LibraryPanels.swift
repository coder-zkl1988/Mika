import SwiftUI
import UniformTypeIdentifiers

struct HistoryPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var inspecting: Conversation?

    private func matches(_ item: Conversation) -> Bool {
        let q = search.trimmed
        guard !q.isEmpty else { return true }
        return item.title.localizedCaseInsensitiveContains(q) ||
            item.lines.contains { $0.body.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let _ = appLanguage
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

                let cloud = app.all.filter { $0.hasCloudCopy && matches($0) }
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
                                Button(L10n.text("预览消息内容", "預覽訊息內容", "Preview messages"), systemImage: "eye") { inspecting = item }
                                Button("移除云端记录和原件", systemImage: "icloud.slash", role: .destructive) { app.selectionToRemove = item }
                                    .disabled(app.generatingID == item.id)
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 38, height: 38).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless).accessibilityLabel("管理云端记录")
                        }
                    }
                }

                let local = app.all.filter { $0.remoteID == nil && matches($0) }
                Section {
                    if local.isEmpty { Text("暂无可上传的本机对话").foregroundStyle(.secondary) }
                    ForEach(local) { item in
                        HStack {
                            Button { inspecting = item } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).lineLimit(1).foregroundStyle(Brand.ink)
                                    Text("\(item.lines.count) 条消息 · \(item.files.count) 份附件")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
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
        .searchable(text: $search, prompt: L10n.text("搜索云端与本机记录", "搜尋雲端與本機記錄", "Search history"))
        .refreshable { app.synchronize(); await app.syncTask?.value }
        .sheet(item: $inspecting) { thread in
            NavigationStack {
                List(thread.lines) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.body.role == .user ? L10n.text("用户", "使用者", "User") : AppName.displayName())
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        if line.body.role == .user {
                            let parsed = ChatQuote.parse(line.body.text)
                            if !parsed.items.isEmpty { SentQuotes(quotes: parsed.items) }
                            if !parsed.words.isEmpty { Text(verbatim: parsed.words).font(.subheadline) }
                        } else {
                            Text(MobileSurface.read(line.body.text).plain).font(.subheadline)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .navigationTitle(thread.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.text("关闭", "關閉", "Close")) { inspecting = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("打开对话", "開啟對話", "Open")) {
                            inspecting = nil
                            app.open(thread.id)
                        }
                    }
                }
            }
        }
    }
}

enum FileTypeFilter: String, CaseIterable, Identifiable {
    case all, image, document, media, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: L10n.text("全部", "全部", "All")
        case .image: L10n.text("图片", "圖片", "Images")
        case .document: L10n.text("文档", "文件", "Docs")
        case .media: L10n.text("音视频", "音視訊", "Media")
        case .other: L10n.text("其他", "其他", "Other")
        }
    }

    func matches(_ file: Attachment) -> Bool {
        switch self {
        case .all: return true
        case .image: return file.type.conforms(to: .image)
        case .document: return file.type.conforms(to: .pdf) || file.type.conforms(to: .text)
        case .media: return file.type.conforms(to: .audio) || file.type.conforms(to: .movie)
        case .other:
            return !FileTypeFilter.image.matches(file) &&
                !FileTypeFilter.document.matches(file) &&
                !FileTypeFilter.media.matches(file)
        }
    }
}

struct FilesPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var filter: FileTypeFilter = .all

    private func matchingFiles(in item: Conversation) -> [Attachment] {
        item.files.filter { file in
            filter.matches(file) && (search.trimmed.isEmpty || file.name.localizedCaseInsensitiveContains(search.trimmed))
        }
    }

    var body: some View {
        let _ = appLanguage
        let threads = app.all.filter { !matchingFiles(in: $0).isEmpty }
        List {
            Section {
                Picker("", selection: $filter) {
                    ForEach(FileTypeFilter.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)

            ForEach(threads) { item in
                Section {
                    ForEach(matchingFiles(in: item)) { file in
                        HStack(spacing: 8) {
                            FileRow(file: file, thread: item.id)
                            Button {
                                app.open(item.id)
                            } label: {
                                Image(systemName: "bubble.right")
                                    .font(.caption)
                                    .frame(width: 30, height: 30)
                                    .background(Brand.fill, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text("在对话中查看", "在對話中查看", "View in chat"))
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        if let proj = app.projectName(for: item.projectID) {
                            Text("\(proj) / \(item.title)")
                        } else {
                            Text(item.title)
                        }
                        if item.archived {
                            Text(L10n.text("· 已归档", "· 已封存", "· Archived"))
                        }
                    }
                }
            }
        }
        .overlay {
            if threads.isEmpty {
                ContentUnavailableView(search.isEmpty && filter == .all ? "暂无附件" : "未找到文件", systemImage: "folder",
                    description: Text(search.isEmpty && filter == .all ? "对话中的文件将在这里显示。点按云端附件即可下载原件。" : "换个筛选条件或文件名试试。"))
            }
        }
        .searchable(text: $search, prompt: "按文件名搜索")
    }
}

struct ArchivePanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""

    private var filtered: [Conversation] {
        let q = search.trimmed
        return app.all.filter { $0.archived && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q)) }
    }

    private enum ArchiveBucket: CaseIterable {
        case week, month, older
        var title: String {
            switch self {
            case .week: L10n.text("本周", "本週", "This week")
            case .month: L10n.text("本月", "本月", "This month")
            case .older: L10n.text("更早", "更早", "Earlier")
            }
        }
    }

    private func bucket(for date: Date) -> ArchiveBucket {
        let diff = Date().timeIntervalSince(date)
        if diff <= 7 * 86400 { return .week }
        if diff <= 30 * 86400 { return .month }
        return .older
    }

    var body: some View {
        let _ = appLanguage
        List {
            ForEach(ArchiveBucket.allCases, id: \.self) { group in
                let rows = filtered.filter { bucket(for: $0.date) == group }
                if !rows.isEmpty {
                    Section(group.title) {
                        ForEach(rows) { item in
                            HStack {
                                Button { app.open(item.id) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title).lineLimit(2).foregroundStyle(Brand.ink)
                                        if let proj = app.projectName(for: item.projectID) {
                                            Text(proj).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                Button("取消归档") { app.update(item) { $0.archived = false } }.buttonStyle(.bordered)
                            }
                            .swipeActions {
                                if item.remoteID == nil {
                                    Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                                        app.deleteLocal(item)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? "暂无归档对话" : L10n.text("没有匹配的归档对话", "沒有符合的封存對話", "No matching archived chats"),
                    systemImage: "archivebox",
                    description: Text("长按侧栏中的对话即可归档。")
                )
            }
        }
        .searchable(text: $search, prompt: L10n.text("搜索已归档对话", "搜尋已封存對話", "Search archived"))
    }
}

struct TaskFillSheet: View {
    let task: SavedTask
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var values: [String: String] = [:]
    private var fields: [String] { TaskTemplate.fields(task.text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(fields, id: \.self) { field in
                        TextField(field, text: Binding(
                            get: { values[field] ?? "" },
                            set: { values[field] = $0 }
                        ))
                    }
                } header: {
                    Text(L10n.text("填写变量", "填寫變數", "Fill variables"))
                } footer: {
                    if let preview = TaskTemplate.render(task.text, values: values) {
                        Text(preview).font(.caption)
                    } else {
                        Text(task.text).font(.caption)
                    }
                }
            }
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("填入输入框", "填入輸入框", "Use prompt")) {
                        if let rendered = TaskTemplate.render(task.text, values: values) {
                            onSubmit(rendered)
                        }
                    }
                    .disabled(TaskTemplate.render(task.text, values: values) == nil)
                }
            }
        }
    }
}

struct SavedPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var title = ""
    @State private var text = ""
    @State private var fillIn = true
    @State private var editing: SavedTask?
    @State private var fillTarget: SavedTask?

    private var items: [SavedTask] { (app.session == nil ? app.guest.tasks : app.enterprise.tasks) ?? [] }

    private func save(_ value: [SavedTask]) {
        app.saveTasks(value)
        title = ""
        text = ""
    }

    private func activate(_ task: SavedTask) {
        if task.isTemplate {
            fillTarget = task
        } else {
            app.draft.text = task.text
            app.panel = nil
        }
    }

    var body: some View {
        let _ = appLanguage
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
                        Button { activate(item) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title).foregroundStyle(Brand.ink)
                                    if item.isTemplate {
                                        Text(L10n.text("模板", "範本", "Template"))
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Brand.fill, in: Capsule())
                                    }
                                }
                                Text(item.text).font(.caption).lineLimit(2).foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button(L10n.text("编辑", "編輯", "Edit"), systemImage: "pencil") { editing = item }
                            Button(L10n.text("删除", "刪除", "Delete"), systemImage: "trash", role: .destructive) {
                                save(items.filter { $0.id != item.id })
                            }
                        }
                    }
                    .onDelete { indexes in
                        var value = items
                        value.remove(atOffsets: indexes)
                        save(value)
                    }
                    .onMove { from, to in
                        var value = items
                        value.move(fromOffsets: from, toOffset: to)
                        save(value)
                    }
                }
            }
            Section {
                TextField("任务名称", text: $title)
                TextField("写下经常使用的提示词，可用 {{变量}} 填空", text: $text, axis: .vertical).lineLimit(2...8)
                if !TaskTemplate.fields(text).isEmpty {
                    Toggle(L10n.text("使用时弹窗填空", "使用時彈窗填空", "Prompt to fill {{variables}}"), isOn: $fillIn)
                }
                Button("添加任务") {
                    save(items + [SavedTask(title: title.trimmed, text: text.trimmed, fillIn: fillIn)])
                }.disabled(title.trimmed.isEmpty || text.trimmed.isEmpty)
            } header: { Text("新建常用任务") } footer: { Text("点按任务将内容填入输入框，由你检查后发送。") }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !items.isEmpty { EditButton() }
            }
        }
        .sheet(item: $editing) { item in
            SavedTaskEditSheet(task: item) { updated in
                save(items.map { $0.id == updated.id ? updated : $0 })
                editing = nil
            } onCancel: { editing = nil }
        }
        .sheet(item: $fillTarget) { item in
            TaskFillSheet(task: item) { rendered in
                app.draft.text = rendered
                fillTarget = nil
                app.panel = nil
            } onCancel: { fillTarget = nil }
        }
    }
}

private struct SavedTaskEditSheet: View {
    @State var task: SavedTask
    let onSave: (SavedTask) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField(L10n.text("任务名称", "任務名稱", "Task name"), text: $task.title)
                TextField(L10n.text("提示词内容", "提示詞內容", "Prompt"), text: $task.text, axis: .vertical).lineLimit(3...10)
                if !TaskTemplate.fields(task.text).isEmpty {
                    Toggle(L10n.text("使用时弹窗填空", "使用時彈窗填空", "Prompt to fill {{variables}}"), isOn: Binding(
                        get: { task.fillIn ?? true },
                        set: { task.fillIn = $0 }
                    ))
                }
            }
            .navigationTitle(L10n.text("编辑常用任务", "編輯常用任務", "Edit Saved Task"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save")) { onSave(task) }
                        .disabled(task.title.trimmed.isEmpty || task.text.trimmed.isEmpty)
                }
            }
        }
    }
}

struct ProjectsPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var newName = ""
    @State private var showCreate = false
    @State private var renaming: Project?
    @State private var renameText = ""

    var body: some View {
        let _ = appLanguage
        List {
            ForEach(app.workspace.projects) { project in
                let threads = app.all.filter { $0.projectID == project.id && !$0.archived }
                Section {
                    if threads.isEmpty {
                        Text(L10n.text("还没有对话", "還沒有對話", "No conversations yet")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(threads) { thread in
                            Button { app.open(thread.id) } label: {
                                HStack {
                                    Text(thread.title).lineLimit(1).foregroundStyle(Brand.ink)
                                    Spacer()
                                    Text(thread.date, style: .date).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button {
                        app.newChat(projectID: project.id)
                    } label: {
                        Label(L10n.text("在此项目中新建对话", "在此專案中新增對話", "New chat in project"), systemImage: "square.and.pencil")
                    }
                } header: {
                    HStack {
                        Text("\(project.name) · \(threads.count)")
                        Spacer()
                        Menu {
                            Button(L10n.text("重命名", "重新命名", "Rename"), systemImage: "pencil") {
                                renameText = project.name
                                renaming = project
                            }
                            Button(L10n.text("删除项目", "刪除專案", "Delete project"), systemImage: "trash", role: .destructive) {
                                app.deleteProject(id: project.id)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
        }
        .overlay {
            if app.workspace.projects.isEmpty {
                ContentUnavailableView(
                    L10n.text("暂无项目", "暫無專案", "No projects yet"),
                    systemImage: "folder",
                    description: Text(L10n.text("创建项目将相关对话归组，在侧栏集中管理。", "建立專案將相關對話歸組，在側欄集中管理。", "Group related chats into projects."))
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { newName = ""; showCreate = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L10n.text("新建项目", "新增專案", "New project"))
            }
        }
        .alert(L10n.text("新建项目", "新增專案", "New Project"), isPresented: $showCreate) {
            TextField(L10n.text("项目名称", "專案名稱", "Project name"), text: $newName)
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("创建", "建立", "Create")) { app.createProject(name: newName) }
                .disabled(newName.trimmed.isEmpty)
        }
        .alert(L10n.text("重命名项目", "重新命名專案", "Rename Project"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L10n.text("项目名称", "專案名稱", "Project name"), text: $renameText)
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("保存", "儲存", "Save")) {
                if let p = renaming { app.renameProject(id: p.id, name: renameText) }
            }
            .disabled(renameText.trimmed.isEmpty)
        }
    }
}
