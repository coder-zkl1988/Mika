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
                    Text("\(file.sizeLabel) · \(local ? "可离线查看" : "下载原件")")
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
    var responding = false

    var body: some View {
        HStack(spacing: 6) {
            WandouAvatar(responding: responding)
            Text("豌豆").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityIdentifier("message.assistant.name")
        }
    }
}

struct Transcript: View {
    @Environment(AppStore.self) private var app
    let item: Conversation
    let hideKeyboard: () -> Void
    @State private var follow = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(item.lines.enumerated()), id: \.element.id) { index, line in
                        let next = index + 1 < item.lines.count ? item.lines[index + 1].body : nil
                        MessageBubble(bodyContent: line.body, thread: item.id, lineID: line.id,
                                      next: next?.role == .user ? next?.text : nil)
                    }
                    if app.generatingID == item.id {
                        VStack(alignment: .leading, spacing: 9) {
                            AssistantHeader(responding: true)
                            if app.streaming.isEmpty {
                                Text("正在思考…").font(.subheadline).foregroundStyle(.secondary)
                            } else {
                                let partial = MobileSurface.read(app.streaming, streaming: true)
                                if !partial.prose.isEmpty {
                                    Text(partial.prose).textSelection(.enabled).lineSpacing(5)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else if partial.cards.isEmpty { ProgressView() }
                                ForEach(partial.cards) { card in MobileCardView(card: card) }
                            }
                        }
                    } else if item.lines.last?.body.role == .user {
                        VStack(alignment: .leading, spacing: 8) {
                            if let reason = app.lastReplyError { Text(reason).font(.footnote).foregroundStyle(.secondary) }
                            Button { app.retry() } label: { Label("重新生成", systemImage: "arrow.clockwise") }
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
                    SymbolButton(symbol: "arrow.down", label: "回到底部", pointSize: 16) {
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
            .onChange(of: app.streaming) { if follow { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: app.generatingID) { if follow { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }
}

private struct MessageBubble: View {
    let bodyContent: VisibleMessage
    let thread: String

    let lineID: String
    let next: String?
    @Environment(AppStore.self) private var app

    private func assistantText(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    var body: some View {
        let isUser = bodyContent.role == .user
        let surface = isUser ? MobileSurface(prose: bodyContent.text) : MobileSurface.read(bodyContent.text)
        VStack(alignment: isUser ? .trailing : .leading, spacing: 9) {
            if !isUser { AssistantHeader() }
            ForEach(isUser ? bodyContent.files : []) { file in
                FileRow(file: file, thread: thread).padding(10).frame(maxWidth: 298)
                    .background(Brand.paper).overlay(RoundedRectangle(cornerRadius: 14).stroke(Brand.hair))
            }
            if !isUser && surface.delivery == nil && !bodyContent.files.isEmpty {
                MobileCardView(card: MobileCard(id: "files", component: "Delivery", title: "文件", summary: ""),
                               files: bodyContent.files, thread: thread)
            }
            if !bodyContent.text.isEmpty {
                if isUser {
                    Text(bodyContent.text).textSelection(.enabled).lineSpacing(3)
                        .padding(.horizontal, 15).padding(.vertical, 11)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 20))
                        .padding(.leading, 40)
                } else {
                    if !surface.prose.isEmpty {
                        Text(assistantText(surface.prose)).lineSpacing(5).textSelection(.enabled).tint(.accentColor)
                    }
                    ForEach(surface.cards) { card in
                        MobileCardView(card: card, files: bodyContent.files, thread: thread, next: next,
                            send: app.canReplyToCard(thread: thread, lineID: lineID) ? { answer in
                                app.replyToCard(answer, thread: thread, lineID: lineID)
                            } : nil)
                    }
                    HStack(spacing: 14) {
                        Button { UIPasteboard.general.string = surface.plain } label: {
                            Image(systemName: "doc.on.doc").frame(minWidth: 30, minHeight: 32)
                        }.accessibilityLabel("复制回复")
                        ShareLink(item: surface.plain) {
                            Image(systemName: "square.and.arrow.up").frame(minWidth: 30, minHeight: 32)
                        }.accessibilityLabel("分享回复")
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }
}

struct Composer: View {
    @Environment(AppStore.self) private var app
    @Environment(Dictation.self) private var voice
    let focus: FocusState<Bool>.Binding

    var body: some View {
        @Bindable var app = app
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
            VStack(spacing: 8) {
                if !app.draft.files.isEmpty || app.importing {
                    attachmentStrip
                }
                TextField(voice.listening ? "正在听…" : "打字，或点按说话", text: $app.draft.text, axis: .vertical)
                    .font(.body).lineLimit(1...5).focused(focus)
                    .padding(.horizontal, 14).padding(.top, 8).accessibilityIdentifier("composer")
                HStack(spacing: 0) {
                    Menu {
                        Button("从文件添加", systemImage: "folder") { app.showImporter = true }
                        Button("从相册选择", systemImage: "photo") { app.showPhotos = true }
                        Button("常用任务", systemImage: "star") { app.present(.saved) }
                    } label: {
                        Image(systemName: "plus").font(.system(size: 20, weight: .regular))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("添加附件").disabled(app.importing)
                    Spacer()
                    if voice.listening { Text("点按结束").font(.caption).foregroundStyle(.secondary) }
                    SymbolButton(symbol: voice.listening ? "stop.circle.fill" : "mic",
                                 label: voice.listening ? "结束语音" : "语音输入",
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
                    .accessibilityLabel(busy ? "停止生成" : "发送").accessibilityIdentifier("send")
                }
            }
            .padding(8).background(Brand.paper, in: RoundedRectangle(cornerRadius: 25))
            .overlay(RoundedRectangle(cornerRadius: 25).strokeBorder(Brand.hair))
            .shadow(color: .black.opacity(0.035), radius: 10, y: 3)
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
