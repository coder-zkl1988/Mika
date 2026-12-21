import SwiftUI
import UniformTypeIdentifiers

struct SkillsPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var editing: SkillItem?
    @State private var showImport = false
    @State private var showNew = false

    private var filtered: [SkillItem] {
        let q = search.trimmed
        return app.workspace.skills.filter {
            q.isEmpty ||
            $0.displayName.localizedCaseInsensitiveContains(q) ||
            $0.description.localizedCaseInsensitiveContains(q) ||
            $0.body.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        let _ = appLanguage
        List {
            Section {
                NavigationLink(value: Panel.teach) {
                    Label(L10n.text("教它做事", "教它做事", "Teach a skill"), systemImage: "hand.raised")
                }
                Button { showImport = true } label: {
                    Label(L10n.text("导入技能 (Markdown / URL / 文件)", "匯入技能 (Markdown / URL / 檔案)", "Import skill (Markdown / URL / File)"), systemImage: "square.and.arrow.down")
                }
            }

            if !filtered.isEmpty {
                Section(L10n.text("已有技能 · \(filtered.count)", "已有技能 · \(filtered.count)", "Skills · \(filtered.count)")) {
                    ForEach(filtered) { skill in
                        HStack(spacing: 12) {
                            Button { editing = skill } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(skill.displayName).font(.body.weight(.medium)).foregroundStyle(Brand.ink)
                                        Text(skill.origin.label)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Brand.fill, in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                    if !skill.description.isEmpty {
                                        Text(skill.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Toggle("", isOn: Binding(
                                get: { skill.enabled },
                                set: { _ in app.toggleSkill(id: skill.id) }
                            ))
                            .labelsHidden()
                        }
                        .swipeActions {
                            Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                                app.deleteSkill(id: skill.id)
                            }
                        }
                    }
                }
            }
            if filtered.isEmpty {
                Section {
                    ContentUnavailableView(
                        search.trimmed.isEmpty
                            ? L10n.text("还没有技能", "還沒有技能", "No skills yet")
                            : L10n.text("没有匹配的技能", "沒有符合的技能", "No matching skills"),
                        systemImage: "wrench.and.screwdriver",
                        description: Text(search.trimmed.isEmpty
                            ? L10n.text("通过「教它做事」或导入 SKILL.md，让助手按你的规范处理任务。", "透過「教它做事」或匯入 SKILL.md，讓助理按你的規範處理任務。", "Teach a workflow or import SKILL.md instructions.")
                            : L10n.text("换个关键词试试。", "換個關鍵字試試。", "Try a different search term."))
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .listRowBackground(Color.clear)
            }
        }
        .searchable(text: $search, prompt: L10n.text("搜索技能", "搜尋技能", "Search skills"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L10n.text("新建技能", "新增技能", "New skill"))
            }
        }
        .sheet(isPresented: $showNew) {
            SkillEditorSheet(skill: SkillItem(name: "", displayName: "", description: "", body: "", origin: .manual)) { saved in
                app.addSkill(saved)
                showNew = false
            } onCancel: { showNew = false }
        }
        .sheet(item: $editing) { item in
            SkillEditorSheet(skill: item) { saved in
                app.addSkill(saved)
                editing = nil
            } onDelete: {
                app.deleteSkill(id: item.id)
                editing = nil
            } onCancel: { editing = nil }
        }
        .sheet(isPresented: $showImport) {
            SkillImportSheet { imported in
                app.addSkill(imported)
                showImport = false
            } onCancel: { showImport = false }
        }
    }
}

private struct SkillEditorSheet: View {
    @State var skill: SkillItem
    let onSave: (SkillItem) -> Void
    var onDelete: (() -> Void)? = nil
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.text("基本信息", "基本資訊", "Details")) {
                    TextField(L10n.text("名称", "名稱", "Display name"), text: $skill.displayName)
                    TextField(L10n.text("简短说明", "簡短說明", "Description"), text: $skill.description, axis: .vertical)
                        .lineLimit(1...3)
                    Toggle(L10n.text("启用", "啟用", "Enabled"), isOn: $skill.enabled)
                }
                Section(L10n.text("步骤与指令正文 (Markdown)", "步驟與指令正文 (Markdown)", "Instructions (Markdown)")) {
                    TextEditor(text: $skill.body)
                        .font(.callout.monospaced())
                        .frame(minHeight: 200)
                }
                if let onDelete {
                    Section {
                        Button(L10n.text("删除技能", "刪除技能", "Delete skill"), role: .destructive, action: onDelete)
                    }
                }
            }
            .navigationTitle(skill.displayName.isEmpty ? L10n.text("新建技能", "新增技能", "New Skill") : skill.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save")) {
                        var final = skill
                        if final.name.trimmed.isEmpty {
                            let parsed = SkillMarkdownParser.parse(final.body, fallbackName: final.displayName)
                            final.name = parsed.name
                        }
                        onSave(final)
                    }
                    .disabled(skill.displayName.trimmed.isEmpty || skill.body.trimmed.isEmpty)
                }
            }
        }
    }
}

private struct SkillImportSheet: View {
    @Environment(AppStore.self) private var app
    let onImport: (SkillItem) -> Void
    let onCancel: () -> Void

    @State private var rawInput = ""
    @State private var preview: SkillItem?
    @State private var loading = false
    @State private var error: String?
    @State private var pickFile = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.text("粘贴 HTTPS 链接或 SKILL.md 全文", "貼上 HTTPS 連結或 SKILL.md 全文", "Paste HTTPS URL or SKILL.md content"), text: $rawInput, axis: .vertical)
                        .lineLimit(3...8)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button(L10n.text("解析 / 获取", "解析 / 取得", "Parse / Fetch")) {
                            parseInput()
                        }
                        .buttonStyle(.borderless)
                        .disabled(rawInput.trimmed.isEmpty || loading)
                        Spacer()
                        Button(L10n.text("选择 .md 文件", "選擇 .md 檔案", "Pick .md file")) {
                            pickFile = true
                        }
                        .buttonStyle(.borderless)
                        .disabled(loading)
                    }
                    if loading {
                        HStack { ProgressView(); Text(L10n.text("正在加载…", "正在載入…", "Loading…")).foregroundStyle(.secondary) }
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }

                if let preview {
                    Section(L10n.text("预览", "預覽", "Preview")) {
                        LabeledContent(L10n.text("名称", "名稱", "Name"), value: preview.displayName)
                        if !preview.description.isEmpty {
                            Text(preview.description).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(preview.body)
                            .font(.caption.monospaced())
                            .lineLimit(12)
                    }
                }
            }
            .navigationTitle(L10n.text("导入技能", "匯入技能", "Import Skill"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("加入技能", "加入技能", "Add")) {
                        if let preview { onImport(preview) }
                    }
                    .disabled(preview == nil)
                }
            }
            .fileImporter(isPresented: $pickFile, allowedContentTypes: [.plainText, .text, .data]) { result in
                switch result {
                case .success(let url):
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    if fileSize > 2 * 1024 * 1024 {
                        error = L10n.text("技能文件不能超过 2 MB。", "技能檔案不能超過 2 MB。", "Skill file must be under 2 MB.")
                        return
                    }
                    if let data = try? Data(contentsOf: url), data.count <= 2 * 1024 * 1024 {
                        let text = String(decoding: data, as: UTF8.self)
                        preview = SkillMarkdownParser.parse(text, fallbackName: url.deletingPathExtension().lastPathComponent,
                                                            origin: .import, source: url.lastPathComponent)
                        error = nil
                    } else {
                        error = L10n.text("无法读取所选文件。", "無法讀取所選檔案。", "Could not read selected file.")
                    }
                case .failure(let err):
                    error = err.localizedDescription
                }
            }
        }
    }

    private func parseInput() {
        error = nil
        let trimmed = rawInput.trimmed
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            let startURL: URL
            do {
                startURL = try Server.address(trimmed, allowPath: true)
            } catch {
                self.error = HiError.message(error)
                return
            }
            loading = true
            Task {
                defer { loading = false }
                do {
                    let (data, finalURL) = try await fetchSkillWithSafeRedirects(from: startURL)
                    let text = String(decoding: data, as: UTF8.self)
                    preview = SkillMarkdownParser.parse(text, fallbackName: finalURL.deletingPathExtension().lastPathComponent,
                                                        origin: .url, source: finalURL.absoluteString)
                } catch {
                    self.error = HiError.message(error)
                }
            }
        } else {
            preview = SkillMarkdownParser.parse(trimmed, origin: .import)
        }
    }

    private func fetchSkillWithSafeRedirects(from start: URL) async throws -> (Data, URL) {
        var current = start
        for _ in 0..<4 {
            var request = URLRequest(url: current)
            request.timeoutInterval = 30
            let (data, response) = try await app.api.http.urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw HiError.invalidResponse }
            if (300...399).contains(http.statusCode), let location = http.value(forHTTPHeaderField: "Location"),
               let resolved = URL(string: location, relativeTo: current)?.absoluteURL {
                current = try Server.address(resolved.absoluteString, allowPath: true)
                continue
            }
            try HTTPClient.check(response)
            guard data.count <= 2 * 1024 * 1024 else { throw HiError.fileTooLarge }
            return (data, current)
        }
        throw HiError.invalidResponse
    }
}

struct TeachPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var appLanguage

    @State private var goal = ""
    @State private var steps = ""
    @State private var summarizing = false
    @State private var draft: SkillItem?
    @State private var saved = false
    @State private var error: String?

    var body: some View {
        let _ = appLanguage
        Form {
            if saved, let draft {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.green)
                        Text(L10n.text("已学会「\(draft.displayName)」", "已學會「\(draft.displayName)」", "Learned “\(draft.displayName)”"))
                            .font(.headline)
                        Text(L10n.text("现在已启用，在后续对话中可以直接按这套做法为你处理同类任务。", "現在已啟用，在後續對話中可以直接按這套做法為你處理同類任務。", "Enabled now. WanDot will follow these steps in future conversations."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
                Section {
                    Button(L10n.text("继续教下一个", "繼續教下一個", "Teach another")) {
                        goal = ""
                        steps = ""
                        self.draft = nil
                        saved = false
                    }
                    Button(L10n.text("返回", "返回", "Done")) { dismiss() }
                }
            } else if var currentDraft = draft {
                Section(L10n.text("核对学到的技能", "核對學到的技能", "Review learned skill")) {
                    TextField(L10n.text("技能名称", "技能名稱", "Skill name"), text: Binding(
                        get: { currentDraft.displayName },
                        set: { currentDraft.displayName = $0; draft = currentDraft }
                    ))
                    TextField(L10n.text("适用场景", "適用場景", "Description"), text: Binding(
                        get: { currentDraft.description },
                        set: { currentDraft.description = $0; draft = currentDraft }
                    ))
                    TextEditor(text: Binding(
                        get: { currentDraft.body },
                        set: { currentDraft.body = $0; draft = currentDraft }
                    ))
                    .frame(minHeight: 180)
                }
                Section {
                    Button(L10n.text("保存并启用", "儲存並啟用", "Save & Enable")) {
                        app.addSkill(currentDraft)
                        saved = true
                    }
                    .disabled(currentDraft.displayName.trimmed.isEmpty || currentDraft.body.trimmed.isEmpty)

                    Button(L10n.text("重新整理", "重新整理", "Redo")) {
                        draft = nil
                    }
                }
            } else {
                Section {
                    TextField(L10n.text("想教新氧豌豆做什么？例如：整理周报格式", "想教新氧豌豆做什麼？例如：整理週報格式", "What task do you want to teach?"), text: $goal)
                    TextField(L10n.text("写下步骤、格式要求或注意事项…", "寫下步驟、格式要求或注意事項…", "Describe steps, formatting rules, or constraints…"), text: $steps, axis: .vertical)
                        .lineLimit(4...10)
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text(L10n.text("演示与说明", "示範與說明", "Goal & demonstration"))
                } footer: {
                    Text(L10n.text("填写后会自动整理成结构化技能，可在保存前修改细节。", "填寫後會自動整理成結構化技能，可在儲存前修改細節。", "Generates a structured skill you can review and edit before saving."))
                }

                Section {
                    Button {
                        summarizing = true
                        error = nil
                        Task {
                            defer { summarizing = false }
                            do {
                                draft = try await app.generateSkillDraft(goal: goal, demonstration: steps)
                            } catch {
                                self.error = HiError.message(error)
                            }
                        }
                    } label: {
                        HStack {
                            if summarizing { ProgressView().padding(.trailing, 6) }
                            Text(summarizing ? L10n.text("正在整理技能…", "正在整理技能…", "Drafting skill…") : L10n.text("整理成技能", "整理成技能", "Generate skill"))
                        }
                    }
                    .disabled(goal.trimmed.isEmpty || summarizing)
                }
            }
        }
    }
}
