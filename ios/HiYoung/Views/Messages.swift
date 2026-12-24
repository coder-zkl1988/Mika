import SwiftUI
import UniformTypeIdentifiers

struct FileRow: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    let file: Attachment
    let thread: String

    var body: some View {
        let _ = appLanguage
        let local = app.vault(thread).available(file, in: thread)
        let busy = app.transferring.contains(thread + file.sha256)
        Button { app.preview(file, id: thread) } label: {
            HStack(spacing: 10) {
                Image(systemName: file.symbol).foregroundStyle(CardPalette.accent).frame(width: 34, height: 36)
                    .background(CardPalette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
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
        .buttonStyle(.plain).disabled(busy).accessibilityLabel(L10n.text("\(file.name)，\(local ? "预览" : "下载原件")", "\(file.name)，\(local ? "預覽" : "下載原件")", "\(file.name), \(local ? "Preview" : "Download")"))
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
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            isLast && line.body.role == .assistant ? geometry.size.height : 0
                        } action: { height in
                            if height > 0 && follow { proxy.scrollTo("end", anchor: .bottom) }
                        }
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
                                MarkdownText(markdown: partial.prose, streaming: true).textSelection(.enabled)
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
            .onChange(of: app.bookmarkedLine) {
                guard let line = app.bookmarkedLine else { return }
                follow = false
                proxy.scrollTo(line, anchor: .center)
                app.bookmarkedLine = nil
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
                FileRow(file: file, thread: thread).padding(10).functionSurface().frame(maxWidth: 298)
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
                        MarkdownText(markdown: surface.prose, onQuote: { quote(surface.plain) }, onRowQuote: quote)
                            .contextMenu {
                                Button(L10n.text("复制", "複製", "Copy"), systemImage: "doc.on.doc") {
                                    UIPasteboard.general.string = surface.plain
                                }
                                quoteActions(surface.plain)
                            }
                            .contentShape(Rectangle())
                    }
                    ForEach(surface.cards) { card in
                        MobileCardView(card: card, files: bodyContent.files, thread: thread, next: next,
                            send: app.canReplyToCard(thread: thread, lineID: lineID) ? { answer in
                                app.replyToCard(answer, thread: thread, lineID: lineID)
                            } : nil)
                    }
                    if let change = app.memoryUndo, change.thread == thread, change.line == lineID {
                        HStack(spacing: 12) {
                            Button { app.present(.memory) } label: {
                                Label(L10n.text("记忆已更新", "記憶已更新", "Memory updated"), systemImage: "brain")
                            }
                            Button(L10n.text("撤销", "復原", "Undo")) { app.undoMemoryExtraction() }
                                .accessibilityIdentifier("memory.undo")
                        }
                        .font(.footnote).buttonStyle(.borderless)
                    }
                    if let onShowSteps { ReplyProgressLink(action: onShowSteps) }
                    ReplyActions(thread: thread, lineID: lineID, text: surface.prose, plain: surface.plain,
                                 latest: isLastAssistant, allowSuggestions: !surface.cards.contains(where: { $0.decision }),
                                 quote: { quote(surface.plain) }, select: { selectingText = true })
                        .id(lineID)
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
    @State private var serviceRequest: String?
    @State private var approvedDraft = ""
    @State private var approvedThread = ""
    @State private var showPhoneTools = false
    @State private var phoneSubmission: (thread: String, generation: UUID, draft: ChatDraft, text: String)?
    let dialogue: TaskDialogue
    @Environment(AppStore.self) private var app
    @Environment(Dictation.self) private var voice
    @Environment(\.appLanguage) private var appLanguage
    let focus: FocusState<Bool>.Binding

    var body: some View {
        let _ = appLanguage
        @Bindable var app = app
        let expanded = focus.wrappedValue || !app.draft.text.isEmpty || !app.draft.quotes.isEmpty || !app.draft.files.isEmpty || voice.listening
        let mcpToolCount = app.boundMCPTools().count
        let projectName = app.projectName(for: app.current?.projectID ?? app.activeProjectID)
        VStack(alignment: .leading, spacing: 7) {
            if dialogue.visible { TaskDialogueCard(chat: dialogue) }
            EnterpriseServiceBar()
            if let route = app.imageRouteNote {
                Button { app.present(.models) } label: {
                    Label(route, systemImage: "photo").font(.caption).multilineTextAlignment(.leading)
                }.accessibilityIdentifier("composer.imageRoute")
            }
            if expanded, let model = app.model {
                HStack(spacing: 8) {
                    Button { app.present(.models) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: app.session == nil ? "cpu" : "building.2")
                            Text(model.label).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.down").font(.system(size: 10))
                            Spacer(minLength: 0)
                            if app.session != nil {
                                let cloud = app.current?.hasCloudCopy ?? true
                                Label(cloud ? L10n.text("企业同步", "企業同步", "Enterprise sync") : L10n.text("仅本机", "僅本機", "Local only"), systemImage: cloud ? "icloud" : "iphone")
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
                                Text(L10n.text("推理 · \(config.effort.label)", "推理 · \(config.effort.label)", "Reasoning · \(config.effort.label)"))
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Brand.fill, in: Capsule()).frame(minHeight: 36)
                        }
                        .fixedSize().accessibilityLabel(L10n.text("推理强度", "推理強度", "Reasoning effort")).accessibilityValue(config.effort.label)
                        .accessibilityIdentifier("composer.effort")
                    }
                }
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
                if app.session != nil, let current = app.current, !current.hasCloudCopy {
                    Text(L10n.text("记录只保存在本机。发送时，企业模型会收到对话上下文。", "記錄只保存在本機。傳送時，企業模型會收到對話上下文。", "This chat stays on this device. When you send, the enterprise model receives the conversation context."))
                        .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
            }
            if expanded && (projectName != nil || mcpToolCount > 0) {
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
                HStack(spacing: 0) {
                    Menu {
                        ForEach(["asr", "image_gen", "video_gen"], id: \.self) { role in
                            if app.serviceEnabled(role) {
                                Button(serviceName(role), systemImage: role == "asr" ? "waveform" : role == "image_gen" ? "photo" : "film") {
                                    approvedDraft = app.draft.text
                                    approvedThread = app.currentID
                                    serviceRequest = role
                                }.disabled(app.enterpriseAudio.active || voice.listening || app.generatingID != nil ||
                                           (role != "asr" && (!app.draft.files.isEmpty || !app.draft.quotes.isEmpty || app.visibleMedia?.terminal == false)))
                            }
                        }
                        Button(L10n.text("选择模型", "選擇模型", "Choose model"), systemImage: "cpu") { app.present(.models) }
                        Button(L10n.text("从文件添加", "從檔案新增", "Add from Files"), systemImage: "folder") { app.showImporter = true }
                        Button(L10n.text("从相册选择", "從相簿選擇", "Choose from Photos"), systemImage: "photo") { app.showPhotos = true }
                        Button(L10n.text("本机工具", "本機工具", "iPhone tools"), systemImage: "iphone.gen3") {
                            focus.wrappedValue = false
                            dialogue.close()
                            showPhoneTools = true
                        }
                        .disabled(app.generatingID != nil || voice.listening)
                        .accessibilityIdentifier("composer.phone")
                        Button(Panel.taskWindow.title,systemImage:"rectangle.on.rectangle"){app.present(.taskWindow)}
                        Button(L10n.text("飞书任务", "飛書任務", "Feishu tasks"), systemImage: "cloud") {
                            focus.wrappedValue = false
                            dialogue.begin("/task", app)
                        }
                        Button(L10n.text("常用任务", "常用任務", "Saved tasks"), systemImage: "star") { app.present(.saved) }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 20, weight: .regular))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.text("添加附件", "新增附件", "Add attachment")).disabled(app.importing)
                    let hint = app.current == nil ? L10n.text("发消息…", "傳送訊息…", "Message…") : L10n.text("继续追问…", "繼續追問…", "Ask a follow-up…")
                    TextField(voice.listening ? L10n.text("正在听…", "正在聽…", "Listening…") : hint, text: $app.draft.text, axis: .vertical)
                    .font(.body).lineLimit(1...5).focused(focus)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5).accessibilityIdentifier("composer")
                    SymbolButton(symbol: voice.listening ? "stop.circle.fill" : "mic",
                                 label: voice.listening ? L10n.text("结束语音", "結束語音", "Stop dictation") : L10n.text("语音输入", "語音輸入", "Voice input"),
                                 pointSize: 20) { voice.toggle(app: app) }.disabled(app.enterpriseAudio.active)
                    let busy = app.generatingID != nil
                    let ready = app.canSend && !app.importing
                    Button {
                        voice.stop()
                        if busy { app.stopReply() } else {
                            focus.wrappedValue = false
                            let text = app.draft.text.trimmed
                            if app.draft.quotes.isEmpty, app.draft.files.isEmpty, !app.restoringBackup, TaskDialogue.matches(text), app.session != nil || text == "/task" || text == "飞书任务" {
                                if dialogue.begin(text, app), app.session != nil { app.draft.text = "" }
                            } else { dialogue.close(); app.send() }
                        }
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
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background { ChatGlass(cornerRadius: 26) }
            .padding(.top, 40)
            .overlay(alignment: .top) {
                ComposerPet(dialogue: dialogue, listening: voice.listening)
                    .opacity(app.showDrawer ? 0 : 1)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .confirmationDialog(serviceRequest.map(serviceName) ?? "", isPresented: Binding(
            get: { serviceRequest != nil }, set: { if !$0 { serviceRequest = nil } }), titleVisibility: .visible,
            presenting: serviceRequest) { role in
            Button(role == "asr" ? L10n.text("开始录音", "開始錄音", "Start recording") : serviceName(role)) {
                guard app.currentID == approvedThread, app.draft.text == approvedDraft else { return }
                if role == "asr" { app.enterpriseAudio.record(app) }
                else if approvedDraft.trimmed.isEmpty { app.error = L10n.text("请先在输入框填写生成要求。", "請先填寫產生要求。", "Enter your prompt first.") }
                else { app.createMedia(role) }
            }
        } message: { role in
            Text(role == "asr" ? L10n.text("录音结束后将音频发送到企业服务，最长 119 秒。", "錄音結束後會上傳至企業服務，最長 119 秒。", "Audio goes to your enterprise when recording ends, up to 119 seconds.") :
                    L10n.text("只发送输入框的文字，可能产生费用。", "只傳送輸入框的文字，可能產生費用。", "Only your draft text is sent. Charges may apply."))
        }
        .sheet(isPresented: $showPhoneTools, onDismiss: {
            // A fast local model can propose a review before the draft sheet finishes closing.
            defer { phoneSubmission = nil }
            guard let submission = phoneSubmission, app.currentID == submission.thread,
                  app.generation == submission.generation, app.draft == submission.draft,
                  app.communicationActive, app.generatingID == nil else { return }
            app.draft.text = submission.text
            app.send(learn: false, phoneTools: true)
        }) {
            PhoneToolsDraft(app: app) { text in
                phoneSubmission = (app.currentID, app.generation, app.draft, text)
            }
        }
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
                            }.accessibilityLabel(L10n.text("移除\(file.name)", "移除\(file.name)", "Remove \(file.name)"))
                        }
                        .font(.footnote).padding(.horizontal, 8)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }.scrollIndicators(.hidden)
            if !app.draft.files.isEmpty {
                Text(L10n.text("PDF 和文本提取文字，视觉模型可看图片。其他附件仅向模型提供文件名。", "PDF 和文字會擷取文字內容，視覺模型可看圖片。其他附件僅向模型提供檔名。", "Text is extracted from PDFs and text files, and vision models can see images. Other attachments only send their file name to the model."))
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6)
            }
        }
        .padding(.horizontal, 4)
    }
}
