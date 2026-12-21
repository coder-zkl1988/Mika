import SwiftUI
import UniformTypeIdentifiers

struct FileRow: View {
    @Environment(AppStore.self) private var app
    let file: Attachment
    let thread: String

    var body: some View {
        let local = app.vault(thread).available(file, in: thread)
        let busy = app.transferring.contains(thread + file.sha256)
        Button { app.preview(file, id: thread) } label: {
            HStack(spacing: 10) {
                Image(systemName: file.symbol).frame(width: 34, height: 36)
                    .background(Brand.fill, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.name).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Text("\(file.sizeLabel) · \(local ? L10n.text("可离线查看", "可離線查看", "Offline ready") : L10n.text("下载原件", "下載原件", "Download"))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) }
                else {
                    Image(systemName: local ? "arrow.up.right" : "arrow.down.circle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy).accessibilityLabel("\(file.name)，\(local ? "预览" : "下载原件")")
    }
}

private struct AssistantHeader: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    var responding = false

    private var assistantName: String {
        let custom = app.workspace.persona.nickname.trimmed
        if !custom.isEmpty {
            return PersonaPromptBuilder.nickname(custom, fallback: AppName.displayName(for: appLanguage))
        }
        return AppName.displayName(for: appLanguage)
    }

    var body: some View {
        HStack(spacing: 6) {
            WandouAvatar(responding: responding)
            Text(verbatim: assistantName).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityIdentifier("message.assistant.name")
        }
    }
}

private struct ReplyProgressLink: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(L10n.text("查看执行过程", "查看執行過程", "View steps"))
                Image(systemName: "chevron.forward").imageScale(.small)
            }
            .font(.footnote).foregroundStyle(.secondary)
            .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("reply.details")
    }
}

struct Transcript: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    let item: Conversation
    let hideKeyboard: () -> Void
    @State private var follow = true
    @State private var editingLine: ChatLine?
    @State private var editedText = ""
    @State private var showingSteps = false

    var body: some View {
        let _ = appLanguage
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(item.lines.enumerated()), id: \.element.id) { index, line in
                        let next = index + 1 < item.lines.count ? item.lines[index + 1].body : nil
                        let isLast = index == item.lines.count - 1
                        let hasDetails = isLast && line.body.role == .assistant && index > 0 &&
                            item.lines[index - 1].id == app.replyProgress.questionID && app.replyProgress.hasDetails
                        MessageBubble(
                            bodyContent: line.body, thread: item.id, lineID: line.id,
                            next: next?.role == .user ? next?.text : nil,
                            isLastAssistant: isLast && line.body.role == .assistant && app.generatingID == nil,
                            onShowSteps: hasDetails ? { showingSteps = true } : nil,
                            onEditUserMessage: {
                                editingLine = line
                                editedText = ChatQuote.parse(line.body.text).words
                            }
                        )
                    }
                    if app.generatingID == item.id {
                        VStack(alignment: .leading, spacing: 9) {
                            let partial = MobileSurface.read(app.streaming, streaming: true)
                            let waiting = partial.prose.trimmed.isEmpty && partial.cards.isEmpty
                            HStack(spacing: 8) {
                                AssistantHeader(responding: waiting)
                                if waiting { ReplyActivityView(progress: app.replyProgress) }
                            }
                            if !partial.prose.isEmpty {
                                Text(partial.prose).textSelection(.enabled).lineSpacing(5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(partial.cards) { card in MobileCardView(card: card) }
                            if app.replyProgress.hasDetails { ReplyProgressLink { showingSteps = true } }
                        }
                    } else if item.lines.last?.body.role == .user {
                        VStack(alignment: .leading, spacing: 8) {
                            if item.lines.last?.id == app.replyProgress.questionID, let reason = app.lastReplyError {
                                Text(reason).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button { app.retry() } label: { Label(L10n.text("重新生成", "重新產生", "Regenerate"), systemImage: "arrow.clockwise") }
                                .font(.subheadline.weight(.medium)).buttonStyle(.bordered)
                                .disabled(app.generatingID != nil)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                        .onAppear { follow = true }
                }
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { hideKeyboard() }
            .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { gesture in
                if gesture.translation.height > 15 { follow = false }
            })
            .overlay(alignment: .bottomTrailing) {
                if !follow {
                    SymbolButton(symbol: "arrow.down", label: L10n.text("回到底部", "回到底部", "Scroll to bottom"), pointSize: 16) {
                        follow = true
                        withAnimation { proxy.scrollTo("end") }
                    }
                    .background(Brand.paper, in: Circle()).shadow(color: .black.opacity(0.10), radius: 6)
                    .padding(.trailing, 18).padding(.bottom, 12)
                }
            }
            .onChange(of: item.lines.last?.id, initial: true) {
                if item.lines.last?.body.role == .user { follow = true }
                if follow { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: app.replyProgress.hasDetails) {
                if follow && app.generatingID == item.id { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: app.streaming) { if follow { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: app.generatingID) { if follow { proxy.scrollTo("end", anchor: .bottom) } }
        }
        .sheet(isPresented: $showingSteps) {
            NavigationStack {
                ScrollView {
                    ReplyProgressView(steps: app.replyProgress.currentSteps).padding()
                }
                .navigationTitle(L10n.text("执行过程", "執行過程", "Steps"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("完成", "完成", "Done")) { showingSteps = false }
                    }
                }
            }
        }
        .sheet(item: $editingLine) { line in
            NavigationStack {
                Form {
                    Section {
                        TextEditor(text: $editedText).frame(minHeight: 140)
                    } footer: {
                        Text(L10n.text("重新发送后，该消息之后的回复将重新生成。", "重新傳送後，該訊息之後的回覆將重新產生。", "Resending will regenerate responses after this message."))
                    }
                }
                .navigationTitle(L10n.text("编辑并重发", "編輯並重發", "Edit & Resend"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel")) { editingLine = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("重新发送", "重新傳送", "Resend")) {
                            app.editAndResend(threadID: item.id, lineID: line.id, newText: editedText)
                            editingLine = nil
                        }
                        .disabled(editedText.trimmed.isEmpty)
                    }
                }
            }
        }
    }
}

private struct MessageBubble: View {
    let bodyContent: VisibleMessage
    let thread: String
    let lineID: String
    let next: String?
    var isLastAssistant: Bool = false
    let onShowSteps: (() -> Void)?
    var onEditUserMessage: () -> Void = {}
    @Environment(AppStore.self) private var app

    @State private var selectingText = false

    private func quote(_ text: String) {
        guard app.currentID == thread else { return }
        app.draft.quote(text, from: bodyContent.role)
    }

    @ViewBuilder private func quoteActions(_ text: String) -> some View {
        Button(L10n.text("引用回复", "引用回覆", "Quote"), systemImage: "quote.bubble") { quote(text) }
        Button(L10n.text("选择文字", "選擇文字", "Select text"), systemImage: "text.cursor") { selectingText = true }
            .accessibilityIdentifier("quote.select")
    }

    private func assistantText(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    var body: some View {
        let isUser = bodyContent.role == .user
        let parsed = isUser ? ChatQuote.parse(bodyContent.text) : nil
        let surface = parsed.map { MobileSurface(prose: $0.words) } ?? MobileSurface.read(bodyContent.text)
        VStack(alignment: isUser ? .trailing : .leading, spacing: 9) {
            if !isUser { AssistantHeader() }
            if let parsed, !parsed.items.isEmpty {
                SentQuotes(quotes: parsed.items).padding(.leading, 40)
            }
            ForEach(isUser ? bodyContent.files : []) { file in
                FileRow(file: file, thread: thread).padding(10).frame(maxWidth: 298)
                    .background(Brand.paper).overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.hair))
            }
            if !isUser && surface.delivery == nil && !bodyContent.files.isEmpty {
                MobileCardView(card: MobileCard(id: "files", component: "Delivery", title: L10n.text("文件", "檔案", "Files"), summary: ""),
                               files: bodyContent.files, thread: thread)
            }
            if !surface.plain.isEmpty {
                if isUser {
                    Text(verbatim: surface.prose).lineSpacing(3)
                        .padding(.horizontal, 15).padding(.vertical, 11)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 20))
                        .contextMenu {
                            Button(L10n.text("复制", "複製", "Copy"), systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = surface.prose
                            }
                            if app.generatingID == nil {
                                Button(L10n.text("编辑并重发", "編輯並重發", "Edit & resend"), systemImage: "pencil") {
                                    onEditUserMessage()
                                }
                            }
                            quoteActions(surface.prose)
                            Button(L10n.text("存为常用任务", "存為常用任務", "Save as task"), systemImage: "star") {
                                let existing = (app.session == nil ? app.guest.tasks : app.enterprise.tasks) ?? []
                                let title = String(surface.prose.trimmed.prefix(24))
                                app.saveTasks(existing + [SavedTask(title: title, text: surface.prose)])
                            }
                        }
                        .padding(.leading, 40)
                        .modifier(SwipeToQuote { quote(surface.prose) })
                } else {
                    if !surface.prose.isEmpty {
                        Text(assistantText(surface.prose)).lineSpacing(5).tint(.accentColor)
                            .contextMenu {
                                Button(L10n.text("复制", "複製", "Copy"), systemImage: "doc.on.doc") {
                                    UIPasteboard.general.string = surface.plain
                                }
                                quoteActions(surface.plain)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            .modifier(SwipeToQuote { quote(surface.plain) })
                    }
                    ForEach(surface.cards) { card in
                        MobileCardView(card: card, files: bodyContent.files, thread: thread, next: next,
                            send: app.canReplyToCard(thread: thread, lineID: lineID) ? { answer in
                                app.replyToCard(answer, thread: thread, lineID: lineID)
                            } : nil)
                    }
                    if let onShowSteps { ReplyProgressLink(action: onShowSteps) }
                    HStack(spacing: 14) {
                        Button { UIPasteboard.general.string = surface.plain } label: {
                            Image(systemName: "doc.on.doc").frame(minWidth: 30, minHeight: 32)
                        }.accessibilityLabel(L10n.text("复制回复", "複製回覆", "Copy reply"))
                        ShareLink(item: surface.plain) {
                            Image(systemName: "square.and.arrow.up").frame(minWidth: 30, minHeight: 32)
                        }.accessibilityLabel(L10n.text("分享回复", "分享回覆", "Share reply"))
                        Button { quote(surface.plain) } label: {
                            Image(systemName: "quote.bubble").frame(minWidth: 30, minHeight: 32)
                        }.accessibilityLabel(L10n.text("引用回复", "引用回覆", "Quote reply"))
                        if isLastAssistant {
                            Button { app.regenerateLastReply(threadID: thread) } label: {
                                Image(systemName: "arrow.clockwise").frame(minWidth: 30, minHeight: 32)
                            }.accessibilityLabel(L10n.text("重新生成", "重新產生", "Regenerate"))
                        }
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .sheet(isPresented: $selectingText) {
            QuoteSelectionSheet(text: surface.plain, quote: quote)
        }
    }
}

struct Composer: View {
    @Environment(AppStore.self) private var app
    @Environment(Dictation.self) private var voice
    @Environment(\.appLanguage) private var appLanguage
    let focus: FocusState<Bool>.Binding

    var body: some View {
        let _ = appLanguage
        @Bindable var app = app
        let mcpToolCount = app.boundMCPTools().count
        let projectName = app.projectName(for: app.current?.projectID ?? app.activeProjectID)
        VStack(alignment: .leading, spacing: 7) {
            if let model = app.model {
                HStack(spacing: 8) {
                    Button { app.present(.models) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: app.session == nil ? "cpu" : "building.2")
                            Text(model.label).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.down").font(.system(size: 10))
                            Spacer(minLength: 0)
                            if app.session != nil {
                                let cloud = app.current?.hasCloudCopy ?? true
                                Label(cloud ? "企业同步" : "仅本机", systemImage: cloud ? "icloud" : "iphone")
                            }
                        }
                        .frame(minHeight: app.session == nil ? 36 : 0).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if app.session == nil, let config = app.personal {
                        Menu {
                            PersonalEffortPicker(selection: Binding(get: { config.effort }, set: { app.setPersonalEffort($0) }))
                                .pickerStyle(.inline)
                                .labelsHidden()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                Text("推理 · \(config.effort.label)")
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Brand.fill, in: Capsule()).frame(minHeight: 36)
                        }
                        .fixedSize().accessibilityLabel("推理强度").accessibilityValue(config.effort.label)
                        .accessibilityIdentifier("composer.effort")
                    }
                }
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
                if app.session != nil, let current = app.current, !current.hasCloudCopy {
                    Text("记录只保存在本机。发送时，企业模型会收到对话上下文。")
                        .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
            }
            if projectName != nil || mcpToolCount > 0 {
                HStack(spacing: 8) {
                    if let projectName {
                        Button { app.present(.projects) } label: {
                            Label(projectName, systemImage: "folder")
                                .font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Brand.fill, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    if mcpToolCount > 0 {
                        Button { app.present(.mcp) } label: {
                            Label("MCP · \(mcpToolCount)", systemImage: "link")
                                .font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Brand.fill, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
                .foregroundStyle(.secondary).padding(.horizontal, 6)
            }
            VStack(spacing: 8) {
                if !app.draft.quotes.isEmpty {
                    QuoteDraftView(quotes: $app.draft.quotes).id(app.currentID)
                }
                if !app.draft.files.isEmpty || app.importing {
                    attachmentStrip
                }
                TextField(voice.listening ? L10n.text("正在听…", "正在聽…", "Listening…") : L10n.text("打字，或点按说话", "打字，或點按說話", "Message or tap mic to speak"), text: $app.draft.text, axis: .vertical)
                    .font(.body).lineLimit(1...5).focused(focus)
                    .padding(.horizontal, 14).padding(.top, 8).accessibilityIdentifier("composer")
                HStack(spacing: 0) {
                    Menu {
                        Button(L10n.text("从文件添加", "從檔案新增", "Add from Files"), systemImage: "folder") { app.showImporter = true }
                        Button(L10n.text("从相册选择", "從相簿選擇", "Choose from Photos"), systemImage: "photo") { app.showPhotos = true }
                        Button(L10n.text("常用任务", "常用任務", "Saved tasks"), systemImage: "star") { app.present(.saved) }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 20, weight: .regular))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.text("添加附件", "新增附件", "Add attachment")).disabled(app.importing)
                    Spacer()
                    if voice.listening { Text(L10n.text("点按结束", "點按結束", "Tap to stop")).font(.caption).foregroundStyle(.secondary) }
                    SymbolButton(symbol: voice.listening ? "stop.circle.fill" : "mic",
                                 label: voice.listening ? L10n.text("结束语音", "結束語音", "Stop dictation") : L10n.text("语音输入", "語音輸入", "Voice input"),
                                 pointSize: 20) { voice.toggle(app: app) }
                    let busy = app.generatingID != nil
                    let ready = app.canSend && !app.importing
                    Button {
                        voice.stop()
                        if busy { app.stopReply() } else { focus.wrappedValue = false; app.send() }
                    } label: {
                        Image(systemName: busy ? "stop.fill" : "arrow.up").font(.system(size: busy ? 14 : 19, weight: .semibold))
                            .foregroundStyle(ready || busy ? Brand.paper : .secondary.opacity(0.52))
                            .frame(width: 36, height: 36)
                            .background(ready || busy ? Brand.ink : Brand.fill, in: Circle())
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .buttonStyle(.plain).disabled(!busy && !ready)
                    .accessibilityLabel(busy ? L10n.text("停止生成", "停止產生", "Stop") : L10n.text("发送", "傳送", "Send")).accessibilityIdentifier("send")
                }
            }
            .padding(8)
            .background { ChatGlass(cornerRadius: 25) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private var attachmentStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if app.importing { ProgressView().padding(.horizontal, 8) }
                    ForEach(app.draft.files) { file in
                        HStack(spacing: 6) {
                            Image(systemName: file.symbol)
                            Text(file.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 146)
                            Button { app.discardFile(file) } label: {
                                Image(systemName: "xmark.circle.fill").frame(width: 26, height: 32)
                            }.accessibilityLabel("移除\(file.name)")
                        }
                        .font(.footnote).padding(.horizontal, 8)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }.scrollIndicators(.hidden)
            if !app.draft.files.isEmpty {
                Text("PDF 和文本提取文字，视觉模型可看图片。其他附件仅向模型提供文件名。")
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6)
            }
        }
        .padding(.horizontal, 4)
    }
}
