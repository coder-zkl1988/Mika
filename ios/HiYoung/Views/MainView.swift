import SwiftUI
import PhotosUI
import QuickLook
import Network

struct ImportedPhoto: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { input in
            let source = input.file
            let folder = URL.temporaryDirectory.appending(path: "HiYoungImports/\(Identifier.make())")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dest = folder.appending(path: source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: dest)
            return ImportedPhoto(url: dest)
        }
    }
}

struct MainView: View {
    @Environment(AppStore.self) private var app
    @Environment(Dictation.self) private var voice
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @Environment(\.appLanguage) private var appLanguage
    @AppStorage("onboardingDone") private var onboardingDone = false
    @AppStorage("skinOpacity") private var skinOpacity = 0.18
    @AppStorage("skinVersion") private var skinVersion = 0
    @FocusState private var focus: Bool
    @State private var photo: PhotosPickerItem?
    @State private var drag: CGFloat = 0
    @State private var monitoring = NWPathMonitor()
    @State private var dialogue = TaskDialogue()
    @State private var showWelcome = false
    @State private var showingBookmarks = false
    @State private var showingChatSync = false
    @State private var skinImage: UIImage?

    var body: some View {
        let _ = appLanguage
        @Bindable var app = app
        GeometryReader { proxy in
            let width = SidebarGeometry.width(proxy.size.width)
            let offset = max(0, min(width, (app.showDrawer ? width : 0) + drag))
            let progress = offset / max(1, width)
            let edge: CGFloat = direction == .rightToLeft ? -1 : 1
            ZStack(alignment: .leading) {
                Brand.paper.ignoresSafeArea()
                ChatDrawer()
                    .frame(width: width).offset(x: (offset - width) * edge)
                    .accessibilityHidden(!app.showDrawer)
                chat
                    .frame(width: proxy.size.width)
                    .background {
                        ZStack {
                            Brand.paper
                            if let skinImage {
                                Image(uiImage: skinImage)
                                    .resizable()
                                    .scaledToFill()
                                    .opacity(skinOpacity)
                            }
                        }
                        .ignoresSafeArea()
                    }
                    .blur(radius: 2.5 * progress)
                    .overlay {
                        if progress > 0 {
                            Button { app.showDrawer = false } label: {
                                Brand.ink.opacity(progress * 0.085).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(L10n.text("收起侧栏", "收合側欄", "Close drawer"))
                            .accessibilityIdentifier("drawer.close")
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 32 * progress, style: .continuous))
                    .shadow(color: .black.opacity(0.115 * progress), radius: 12, x: -2)
                    .scaleEffect(x: 1, y: 1 - 0.04 * progress)
                    .offset(x: offset * edge)
            }
            .simultaneousGesture(swipe(width, screenWidth: proxy.size.width, edge: edge))
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: app.showDrawer)
            .clipped()
            .overlay {
                if app.taskStage.visible && !app.showDrawer && app.panel == nil && phase == .active {
                    TaskWindow().id(app.generation)
                }
            }
            .accessibilityAction(.escape) { if app.showDrawer { app.showDrawer = false } }
        }
        .foregroundStyle(Brand.ink)
        .background(Brand.paper.ignoresSafeArea())
        .sheet(item: Binding(get: { app.phoneSession?.pending }, set: { _ in })) { proposal in
            if let session = app.phoneSession {
                PhoneReview(session: session, proposal: proposal)
            }
        }
        .sheet(isPresented: $showingBookmarks) {
            NavigationStack {
                if let item = app.current {
                    let marks = item.lines.filter { $0.body.role == .assistant && ReplyKey.bookmarked(item.id, $0.id) }
                    List(marks) { line in
                        Button { showingBookmarks = false; app.bookmarkedLine = line.id } label: {
                            Text(verbatim: MobileSurface.read(line.body.text).plain).lineLimit(3)
                        }.foregroundStyle(Brand.ink)
                    }
                    .overlay { if marks.isEmpty { Text(L10n.text("还没有收藏回复", "還沒有收藏回覆", "No saved replies")).foregroundStyle(.secondary) } }
                    .navigationTitle(L10n.text("本对话收藏", "本對話收藏", "Saved replies")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(L10n.text("完成", "完成", "Done")) { showingBookmarks = false } }
                }
            }
        }
        .modifier(DiscoveryAlert())
        .sheet(item: $app.panel) { destination in
            Panels(start: destination)
        }
        .sheet(item: $app.pendingTemplateTask) { task in
            TaskFillSheet(task: task) { rendered in
                app.draft.text = rendered
                app.pendingTemplateTask = nil
                focus = true
            } onCancel: { app.pendingTemplateTask = nil }
        }
        .fullScreenCover(isPresented: $showWelcome) {
            WelcomeView {
                onboardingDone = true
                showWelcome = false
            }
        }
        .fileImporter(isPresented: $app.showImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): app.importFiles(urls)
            case .failure: app.error = L10n.text("无法读取所选文件。", "無法讀取所選檔案。", "Could not read selected file.")
            }
        }
        .photosPicker(isPresented: $app.showPhotos, selection: $photo, matching: .images, preferredItemEncoding: .current)
        .onChange(of: photo) {
            guard let selected = photo else { return }
            let context = app.generation, id = app.currentID
            Task {
                defer { photo = nil }
                do {
                    guard let result = try await selected.loadTransferable(type: ImportedPhoto.self) else { throw HiError.corruptFile }
                    if context == app.generation, id == app.currentID {
                        app.importFiles([result.url], temporary: true)
                    } else { try? FileManager.default.removeItem(at: result.url) }
                } catch { app.error = HiError.message(error) }
            }
        }
        .onOpenURL { url in app.live.accept(url,app:app,chat:dialogue) }
        .alert(L10n.text("停止当前任务或结束查看？","停止目前任務或結束檢視？","Stop task or end viewing?"),isPresented:Binding(get:{app.live.confirming},set:{app.live.confirming=$0})) {
            Button(L10n.text("停止","停止","Stop"),role:.destructive){app.live.confirm()}
            Button(L10n.text("取消","取消","Cancel"),role:.cancel){}
        }
        .onChange(of: skinVersion) {
            skinImage = SkinStorage.loadImage()
        }
        .onChange(of: app.showDrawer) { if app.showDrawer { focus = false; voice.stop(); app.enterpriseAudio.stop() } }
        .onChange(of: app.panel) {
            if app.panel != nil {focus=false;voice.stop(); app.enterpriseAudio.stop()}
            if app.panel == .web, app.taskStage.visible {app.stopWindow()}
        }
        .onChange(of: app.currentID) {
            voice.stop(); app.enterpriseAudio.stop()
            if app.phoneSession != nil, app.generatingID != app.currentID { app.stopReply() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            if app.phoneSession != nil { app.stopReply() }
        }
        .onChange(of: phase) {
            if phase == .active { app.foreground(); app.resumeChannels() }
            else if phase == .background {
                voice.stop(); app.enterpriseAudio.stop(); focus = false
                app.communicationActive = false
                // Backgrounding must never leave a confirmation usable when the phone is unlocked.
                app.phoneSession?.stop()
                if app.taskStage.source == .remote {app.stopWindow(keepCloud:true)}
                if app.taskStage.source == .browser,let tab=app.storedBrowser?.current {
                    app.live.show("browser",id:tab.id.uuidString,state:"paused",app:app)
                }
                app.deviceLink.stopSharing()
                app.channels?.background()
            }
        }
        .onAppear { [app] in
            app.start()
            app.live.restore(app)
            if phase != .background { app.resumeChannels() }
            skinImage = SkinStorage.loadImage()
            if !onboardingDone && app.session == nil && app.personal == nil {
                showWelcome = true
            }
            if !app.workspace.mcpServers.isEmpty {
                Task { await app.testAllEnabledMCPServers() }
            }
            monitoring.pathUpdateHandler = { [weak app] path in
                let reachable = path.status == .satisfied
                Task { @MainActor in
                    guard let app else { return }
                    let restored = !app.isConnected && reachable
                    app.isConnected = reachable
                    if restored { app.foreground() }
                }
            }
            monitoring.start(queue: DispatchQueue(label: "HiYoung.Reachability"))
        }
        .onDisappear { monitoring.cancel() }
        .task(id: phase) {
            while phase == .active && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(40)) } catch { break }
                if app.isConnected && app.session != nil && !app.syncing { app.synchronize() }
            }
        }
        .modifier(Feedback(inPanel: false))
    }

    private func swipe(_ width: CGFloat, screenWidth: CGFloat, edge: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { gesture in
                let x = gesture.translation.width * edge
                guard abs(x) > abs(gesture.translation.height) * 1.6 else { return }
                let nearEdge = edge > 0 ? gesture.startLocation.x < 36 : gesture.startLocation.x > screenWidth - 36
                guard app.showDrawer ? x <= 0 : nearEdge && x >= 0 else { return }
                focus = false
                drag = x
            }
            .onEnded { gesture in
                guard drag != 0 else { return }
                let movement = gesture.predictedEndTranslation.width * edge
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                    if abs(movement) > width * 0.4 || abs(drag) > width * 0.4 { app.showDrawer = drag > 0 }
                    drag = 0
                }
            }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            if let item = app.current {
                let transcript = Transcript(item: item) { focus = false }.id(item.id)
                    .environment(\.openURL, OpenURLAction { url in
                        guard WebEngine.safe(url) else { return .systemAction }
                        app.webBrowser.newTab(url)
                        app.present(.web)
                        return .handled
                    })
                if #available(iOS 26.0, *) {
                    transcript
                        .safeAreaBar(edge: .top, spacing: 0) { header }
                        .scrollEdgeEffectStyle(.soft, for: .top)
                } else {
                    header
                    transcript
                }
            } else {
                header
                if app.taskStage.visible && !app.taskStage.minimized {
                    Brand.paper.frame(maxWidth:.infinity,maxHeight:.infinity).onTapGesture{focus=false}
                } else {
                    HomeView(choose: select, showSuggestions: !dialogue.visible && !focus && app.draft.text.isEmpty, showingCard: dialogue.visible)
                    .contentShape(Rectangle()).onTapGesture { focus = false }
                }
            }
            Composer(dialogue: dialogue, focus: $focus)
                .onChange(of: app.currentID + app.generation.uuidString) { _, _ in
                    dialogue.close()
                    dialogue = TaskDialogue()
                }
        }
        .allowsHitTesting(!app.showDrawer).accessibilityHidden(app.showDrawer)
    }

    private func select(_ item: Starter) {
        app.draft.text = item.prompt
        if item == .file { app.showImporter = true } else { focus = true }
    }

    // Inset only the glass. The controls keep their full 44-point touch targets.
    private var headerGlass: some View {
        ChatGlass(cornerRadius: 12).padding(4).allowsHitTesting(false)
    }

    private var syncsChat: Bool { app.current?.hasCloudCopy ?? (app.session != nil) }

    private var syncTitle: String {
        if app.current?.removing == true { return L10n.text("正在移除云端副本", "正在移除雲端副本", "Removing cloud copy") }
        if !syncsChat { return L10n.text("仅本机", "僅本機", "Local only") }
        if app.current?.pending == true { return L10n.text("等待同步", "等待同步", "Waiting to sync") }
        return L10n.text("企业同步", "企業同步", "Enterprise sync")
    }

    private var syncNotice: String {
        if syncsChat {
            return L10n.text("发送后，对话和附件原件会同步到同一企业账号的其他设备。草稿不会同步。", "傳送後，對話和附件原件會同步到同一企業帳號的其他裝置。草稿不會同步。", "Sent messages and original attachments sync across devices on this enterprise account. Drafts stay on this device.")
        }
        return L10n.text("这条对话不会自动同步。发送时，企业模型会收到对话上下文。", "這條對話不會自動同步。傳送時，企業模型會收到對話上下文。", "This chat does not sync automatically. When you send a message, the enterprise model receives the chat context.")
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                SymbolButton(symbol: "line.3.horizontal", label: L10n.text("菜单", "選單", "Menu")) { app.showDrawer = true }
                    .accessibilityIdentifier("drawer.open")
                SymbolButton(symbol: "square.and.pencil", label: L10n.text("新对话", "新對話", "New chat")) { app.newChat() }
                    .accessibilityIdentifier("chat.new")
            }
            .background { headerGlass }
            Spacer(minLength: 8)
            Button { app.present(.usage) } label: {
                BrandTitle().padding(.horizontal, 12).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(L10n.text("查看对话用量", "查看對話用量", "View usage"))
            .background { headerGlass }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                SymbolButton(symbol: voice.listening ? "stop.circle" : "waveform", label: L10n.text("语音输入", "語音輸入", "Voice input")) { voice.toggle(app: app) }
                Menu {
                    if app.session != nil {
                        Button(syncTitle, systemImage: syncsChat ? "icloud" : "iphone") { showingChatSync = true }
                            .accessibilityIdentifier("chat.sync")
                    }
                    Button(L10n.text("企业账号", "企業帳號", "Enterprise account"), systemImage: "person.crop.circle") { app.present(.account) }
                    Button(Panel.history.title, systemImage: "icloud") { app.present(.history) }
                    Button(L10n.text("对话用量", "對話用量", "Usage"), systemImage: "chart.bar") { app.present(.usage) }
                    if let item = app.current {
                        Button(L10n.text("本对话收藏", "本對話收藏", "Saved replies"), systemImage: "bookmark") { showingBookmarks = true }
                        Button(item.pinned ? L10n.text("取消置顶", "取消置頂", "Unpin") : L10n.text("置顶对话", "置頂對話", "Pin chat"), systemImage: "pin") {
                            app.update(item) { $0.pinned.toggle() }
                        }
                        if !app.workspace.projects.isEmpty {
                            Menu(L10n.text("移至项目", "移至專案", "Move to project"), systemImage: "folder") {
                                if item.projectID != nil {
                                    Button(L10n.text("移出项目", "移出專案", "Remove from project")) { app.assignConversation(item.id, projectID: nil) }
                                }
                                ForEach(app.workspace.projects) { project in
                                    Button(project.name) { app.assignConversation(item.id, projectID: project.id) }
                                }
                            }
                        }
                        ShareLink(item: item.messages.map { $0.role == .assistant ? MobileSurface.read($0.text).plain : $0.text }.joined(separator: "\n\n")) {
                            Label(L10n.text("分享对话文字", "分享對話文字", "Share text"), systemImage: "square.and.arrow.up")
                        }
                        ShareLink(item: app.exportMarkdown(for: item)) {
                            Label(L10n.text("导出 Markdown", "匯出 Markdown", "Export Markdown"), systemImage: "doc.richtext")
                        }
                    }
                    Button(L10n.text("设置", "設定", "Settings"), systemImage: "gearshape") { app.present(.settings) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(L10n.text("更多", "更多", "More"))
                .alert(syncTitle, isPresented: $showingChatSync) {
                    Button(L10n.text("知道了", "知道了", "OK"), role: .cancel) {}
                } message: { Text(syncNotice) }
            }
            .background { headerGlass }
        }
        .padding(.horizontal, 4)
    }
}

struct Feedback: ViewModifier {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    let inPanel: Bool

    func body(content: Content) -> some View {
        let active = inPanel == (app.panel != nil)
        content
            .alert(AppName.displayName(for: appLanguage), isPresented: Binding(get: { active && app.error != nil && app.browser == nil },
                set: { if !$0 { app.error = nil } })) {
                Button(L10n.text("知道了", "知道了", "OK"), role: .cancel) {}
            } message: { Text(app.error ?? "") }
            .alert(L10n.text("同步这条本机对话？", "同步這條本機對話？", "Sync this local chat?"), isPresented: Binding(get: { active && app.selectionToUpload != nil },
                set: { if !$0 { app.selectionToUpload = nil } }), presenting: app.selectionToUpload) { item in
                Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
                Button(L10n.text("同步", "同步", "Sync")) { app.uploadOld(item) }
            } message: { item in
                Text(L10n.text("将「\(item.title)」的可见消息和 \(item.files.count) 份附件原件同步到当前企业账号。其余本机对话保持不变。", "將「\(item.title)」的可見訊息與 \(item.files.count) 份附件原件同步到目前企業帳號。其餘本機對話維持不變。", "Sync visible messages and \(item.files.count) attachments from “\(item.title)” to your enterprise account."))
            }
            .alert(L10n.text("移除云端记录和附件原件？", "移除雲端記錄與附件原件？", "Remove cloud copy?"), isPresented: Binding(get: { active && app.selectionToRemove != nil },
                set: { if !$0 { app.selectionToRemove = nil } }), presenting: app.selectionToRemove) { item in
                Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
                Button(L10n.text("移除云端副本", "移除雲端副本", "Remove cloud copy"), role: .destructive) { app.removeCloud(item) }
            } message: { _ in
                Text(L10n.text("各设备原有的本地会话和你另存的文件会保留。其他设备将在下次同步时移除云端副本。", "各裝置原有的本機會話與你另存的檔案會保留。其他裝置將在下次同步時移除雲端副本。", "Original local conversations and saved files remain on each device."))
            }
            .sheet(isPresented: Binding(get: { active && app.showPreview != nil }, set: { if !$0 { app.clearPreview() } })) {
                if let url = app.showPreview {
                    NavigationStack {
                        DocumentPreview(file: url).navigationTitle(url.lastPathComponent)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("完成", "完成", "Done")) { app.clearPreview() } }
                                ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
                            }
                    }
                }
            }
    }
}

private struct DocumentPreview: UIViewControllerRepresentable {
    let file: URL
    final class Source: NSObject, QLPreviewControllerDataSource {
        let file: URL
        init(file: URL) { self.file = file }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            file as NSURL
        }
    }
    func makeCoordinator() -> Source { Source(file: file) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let view = QLPreviewController()
        view.dataSource = context.coordinator
        return view
    }
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}
}
