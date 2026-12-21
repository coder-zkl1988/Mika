import SwiftUI

struct PersonaPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var draft = PersonaConfig()
    @State private var loaded = false
    @State private var owner: UUID?

    private var nicknameValid: Bool {
        PersonaPromptBuilder.nicknameAccepted(draft.nickname)
    }

    private var promptTooLong: Bool {
        draft.prompt.utf16.count > PersonaPromptBuilder.maxPromptChars
    }

    var body: some View {
        Form {
            Section {
                TextField(AppName.displayName(for: appLanguage), text: $draft.nickname)
                    .onChange(of: draft.nickname) {
                        draft.nickname = draft.nickname.replacingOccurrences(of: "\n", with: " ")
                        persistIfValid()
                    }
                    .accessibilityIdentifier("persona.nickname")
            } header: {
                Text(L10n.text("称呼", "稱呼", "Assistant name"))
            } footer: {
                if nicknameValid {
                    Text(L10n.text(
                        "模型自称的名字，留空默认使用「\(AppName.displayName(for: appLanguage))」，不影响应用本身名称。",
                        "模型自稱的名字，留空預設使用「\(AppName.displayName(for: appLanguage))」，不影響應用程式本身名稱。",
                        "How the assistant refers to itself. Leave blank for \(AppName.displayName(for: appLanguage))."
                    ))
                } else {
                    Text(L10n.text(
                        "最多 \(PersonaPromptBuilder.maxNickname) 个字符，仅支持字母、数字、空格和 · - 符号。",
                        "最多 \(PersonaPromptBuilder.maxNickname) 個字元，僅支援字母、數字、空格與 · - 符號。",
                        "Up to \(PersonaPromptBuilder.maxNickname) characters (letters, digits, spaces, and · or -)."
                    ))
                    .foregroundStyle(.red)
                }
            }

            Section(L10n.text("基础风格", "基礎風格", "Base style")) {
                ForEach(PersonaBase.allCases, id: \.self) { option in
                    Button {
                        draft.base = option
                        persistIfValid()
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.label).foregroundStyle(Brand.ink)
                                Text(option.description).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if draft.base == option {
                                Image(systemName: "checkmark").font(.body.weight(.semibold))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section(L10n.text("表达调节", "表達調節", "Tuning")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("表情符号", "表情符號", "Emoji")).font(.subheadline)
                    Picker("", selection: $draft.emoji) {
                        ForEach(PersonaLevel.allCases, id: \.self) { level in
                            Text(level.label(for: .emoji)).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.emoji) { persistIfValid() }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("回答篇幅", "回答篇幅", "Response length")).font(.subheadline)
                    Picker("", selection: $draft.length) {
                        ForEach(PersonaLevel.allCases, id: \.self) { level in
                            Text(level.label(for: .length)).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.length) { persistIfValid() }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("说明详略", "說明詳略", "Progress detail")).font(.subheadline)
                    Picker("", selection: $draft.progress) {
                        ForEach(PersonaLevel.allCases, id: \.self) { level in
                            Text(level.label(for: .progress)).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.progress) { persistIfValid() }
                }
                .padding(.vertical, 4)
            }

            Section {
                TextEditor(text: $draft.prompt)
                    .frame(minHeight: 130)
                    .onChange(of: draft.prompt) { persistIfValid() }
                    .accessibilityIdentifier("persona.prompt")
            } header: {
                Text(L10n.text("自定义指令", "自訂指令", "Custom instructions"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if promptTooLong {
                        Text(L10n.text(
                            "指令超过 \(PersonaPromptBuilder.maxPromptChars) 字上限，超出部分暂未保存。",
                            "指令超過 \(PersonaPromptBuilder.maxPromptChars) 字上限，超出部分暫未儲存。",
                            "Exceeds \(PersonaPromptBuilder.maxPromptChars) characters; changes will not save until shortened."
                        ))
                        .foregroundStyle(.red)
                    } else if draft.prompt.utf16.count > PersonaPromptBuilder.maxPromptChars * 9 / 10 {
                        Text("\(draft.prompt.utf16.count) / \(PersonaPromptBuilder.maxPromptChars)")
                    }
                    Text(L10n.text(
                        "从下一条消息开始对新旧对话生效；仅影响说话方式，不改变事实与安全规则。",
                        "從下一則訊息開始對新舊對話生效；僅影響說話方式，不改變事實與安全規則。",
                        "Applies from the next message. Affects style only, not factual or safety rules."
                    ))
                }
            }

            if !draft.isDefault {
                Section {
                    Button(L10n.text("恢复默认风格", "恢復預設風格", "Reset to default"), role: .destructive) {
                        draft = PersonaConfig()
                        app.updatePersona(draft)
                    }
                }
            }
        }
        .onAppear {
            if !loaded {
                draft = app.workspace.persona
                owner = app.generation
                loaded = true
            }
        }
        .onChange(of: app.workspace.persona) { old, new in
            if draft == old && owner == app.generation { draft = new }
        }
    }

    private func persistIfValid() {
        guard loaded, owner == app.generation else { return }
        var next = app.workspace.persona
        next.base = draft.base
        next.emoji = draft.emoji
        next.length = draft.length
        next.progress = draft.progress
        if nicknameValid { next.nickname = draft.nickname.trimmed }
        if !promptTooLong { next.prompt = draft.prompt.trimmed }
        app.updatePersona(next)
    }
}

struct MemoryPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var editing: MemoryItem?
    @State private var adding = false
    @State private var kind: MemoryKind = .fact
    @State private var content = ""

    private var filtered: [MemoryItem] {
        let q = search.trimmed
        return app.workspace.memories.filter { q.isEmpty || $0.text.localizedCaseInsensitiveContains(q) }
            .sorted { ($0.pinned ? 0 : 1, -$0.updatedAt) < ($1.pinned ? 0 : 1, -$1.updatedAt) }
    }

    var body: some View {
        let _ = appLanguage
        List {
            Section {
                Toggle(L10n.text("自动提取记忆", "自動擷取記憶", "Automatically save memories"), isOn: Binding(
                    get: { app.workspace.autoRemember != false }, set: { app.setAutoRemember($0) }
                ))
                .accessibilityIdentifier("memory.autoRemember")
                if let message = app.memoryError {
                    Text(L10n.text("上次提取失败：", "上次擷取失敗：", "Last extraction failed: ") + message)
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text(L10n.text(
                    "回复后，当前模型会另行处理你刚输入的文字和相关记忆，可能产生额外费用。可在回复下撤销。关闭后仍会使用已保存的记忆。",
                    "回覆後，目前模型會另外處理你剛輸入的文字和相關記憶，可能產生額外費用。可在回覆下復原。關閉後仍會使用已儲存的記憶。",
                    "After a reply, your model processes your latest text and related memories in a separate request that may cost extra. You can undo changes below the reply. Turning this off keeps existing memories in use."
                ))
            }
            ForEach(MemoryKind.allCases, id: \.self) { group in
                let rows = filtered.filter { $0.kind == group }
                if !rows.isEmpty {
                    Section(group.label) {
                        ForEach(rows) { item in
                            Button {
                                editing = item
                                kind = item.kind
                                content = item.text
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.text).foregroundStyle(Brand.ink)
                                    }
                                    Spacer(minLength: 0)
                                    if item.pinned {
                                        Image(systemName: "pin.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .leading) {
                                Button(item.pinned ? L10n.text("取消置顶", "取消置頂", "Unpin") : L10n.text("置顶", "置頂", "Pin")) {
                                    app.toggleMemoryPin(item.id)
                                }
                                .tint(.orange)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                                    app.deleteMemory(id: item.id)
                                }
                            }
                        }
                    }
                }
            }
            if filtered.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? L10n.text("暂无记忆", "暫無記憶", "No memories yet") : L10n.text("没有匹配的记忆", "沒有符合的記憶", "No matching memories"),
                    systemImage: "brain",
                    description: Text(L10n.text(
                        "添加关于你的背景、偏好或常用做法，助手会在回复时参考。",
                        "新增關於你的背景、偏好或常用做法，助理會在回覆時參考。",
                        "Add facts, preferences, or procedures for the assistant to remember."
                    ))
                )
            }
        }
        .searchable(text: $search, prompt: L10n.text("搜索记忆", "搜尋記憶", "Search memories"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    kind = .fact
                    content = ""
                    adding = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(L10n.text("添加记忆", "新增記憶", "Add memory"))
            }
        }
        .sheet(isPresented: $adding) {
            memoryEditor(title: L10n.text("添加记忆", "新增記憶", "Add Memory")) {
                app.addMemory(kind: kind, text: content)
                adding = false
            } onCancel: { adding = false }
        }
        .sheet(item: $editing) { item in
            memoryEditor(title: L10n.text("编辑记忆", "編輯記憶", "Edit Memory"), existing: item) {
                var updated = item
                updated.kind = kind
                updated.text = content
                app.updateMemory(updated)
                editing = nil
            } onCancel: { editing = nil }
        }
    }

    private func memoryEditor(title: String, existing: MemoryItem? = nil, onSave: @escaping () -> Void, onCancel: @escaping () -> Void) -> some View {
        NavigationStack {
            Form {
                Picker(L10n.text("分类", "分類", "Category"), selection: $kind) {
                    ForEach(MemoryKind.allCases, id: \.self) { k in
                        Text(k.label).tag(k)
                    }
                }
                TextField(L10n.text("写下要记住的内容…", "寫下要記住的內容…", "What should WanDot remember?"), text: $content, axis: .vertical)
                    .lineLimit(3...8)
                let length = content.trimmed.unicodeScalars.count
                Text("\(length) / 500").font(.footnote).foregroundStyle(length > 500 ? Color.red : Color.secondary)
                if let existing {
                    Section {
                        Button(existing.pinned ? L10n.text("取消置顶", "取消置頂", "Unpin") : L10n.text("置顶这条记忆", "置頂這條記憶", "Pin memory")) {
                            app.toggleMemoryPin(existing.id)
                            editing = nil
                        }
                        Button(L10n.text("删除这条记忆", "刪除這條記憶", "Delete memory"), role: .destructive) {
                            app.deleteMemory(id: existing.id)
                            editing = nil
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save"), action: onSave)
                        .disabled(content.trimmed.isEmpty || content.trimmed.unicodeScalars.count > 500)
                }
            }
        }
    }
}
