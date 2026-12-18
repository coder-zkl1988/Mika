import SwiftUI
import PhotosUI
import QuickLook
import Network

private struct ImportedPhoto: Transferable {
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
    @FocusState private var focus: Bool
    @State private var photo: PhotosPickerItem?
    @State private var drag: CGFloat = 0
    @State private var monitoring = NWPathMonitor()

    var body: some View {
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
                    .background(Brand.paper)
                    .blur(radius: 2.5 * progress)
                    .overlay {
                        if progress > 0 {
                            Button { app.showDrawer = false } label: {
                                Brand.ink.opacity(progress * 0.085).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel("收起侧栏")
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
            .accessibilityAction(.escape) { if app.showDrawer { app.showDrawer = false } }
        }
        .foregroundStyle(Brand.ink).tint(Brand.ink)
        .background(Brand.paper.ignoresSafeArea())
        .sheet(item: $app.panel) { destination in
            Panels(start: destination)
        }
        .fileImporter(isPresented: $app.showImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): app.importFiles(urls)
            case .failure: app.error = "无法读取所选文件。"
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
        .onChange(of: app.showDrawer) { if app.showDrawer { focus = false; voice.stop() } }
        .onChange(of: app.panel) { if app.panel != nil { focus = false; voice.stop() } }
        .onChange(of: app.currentID) { voice.stop() }
        .onChange(of: phase) {
            if phase == .active { app.foreground() }
            else if phase == .background { voice.stop(); focus = false }
        }
        .onAppear { [app] in
            app.start()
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
            header
            if let item = app.current {
                Transcript(item: item) { focus = false }.id(item.id)
            } else {
                HomeView(choose: select, showSuggestions: !focus && app.draft.text.isEmpty)
                    .contentShape(Rectangle()).onTapGesture { focus = false }
            }
            Composer(focus: $focus)
        }
        .allowsHitTesting(!app.showDrawer).accessibilityHidden(app.showDrawer)
    }

    private func select(_ item: Starter) {
        app.draft.text = item.prompt
        if item == .file { app.showImporter = true } else { focus = true }
    }

    private var header: some View {
        ZStack {
            Button { app.present(.usage) } label: {
                BrandTitle().frame(height: 44).padding(.horizontal, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("查看对话用量")
            HStack(spacing: 0) {
                SymbolButton(symbol: "line.3.horizontal", label: "菜单") { app.showDrawer = true }
                    .accessibilityIdentifier("drawer.open")
                SymbolButton(symbol: "square.and.pencil", label: "新对话") { app.newChat() }
                    .accessibilityIdentifier("chat.new")
                Spacer()
                SymbolButton(symbol: voice.listening ? "stop.circle" : "waveform", label: "语音输入") { voice.toggle(app: app) }
                Menu {
                    Button("选择模型", systemImage: "cpu") { app.present(.models) }
                    Button("企业账号", systemImage: "person.crop.circle") { app.present(.account) }
                    Button("云端记录", systemImage: "icloud") { app.present(.history) }
                    if let item = app.current {
                        Button(item.pinned ? "取消置顶" : "置顶对话", systemImage: "pin") { app.update(item) { $0.pinned.toggle() } }
                        ShareLink(item: item.messages.map { $0.role == .assistant ? MobileSurface.read($0.text).plain : $0.text }.joined(separator: "\n\n")) {
                            Label("分享对话文字", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button("设置", systemImage: "gearshape") { app.present(.settings) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("更多")
            }
        }
        .frame(height: 52).padding(.horizontal, 10)
    }
}

struct Feedback: ViewModifier {
    @Environment(AppStore.self) private var app
    let inPanel: Bool

    func body(content: Content) -> some View {
        let active = inPanel == (app.panel != nil)
        content
            .alert("iYoung", isPresented: Binding(get: { active && app.error != nil && app.browser == nil },
                set: { if !$0 { app.error = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: { Text(app.error ?? "") }
            .alert("同步这条本机对话？", isPresented: Binding(get: { active && app.selectionToUpload != nil },
                set: { if !$0 { app.selectionToUpload = nil } }), presenting: app.selectionToUpload) { item in
                Button("取消", role: .cancel) {}
                Button("同步") { app.uploadOld(item) }
            } message: { item in
                Text("将「\(item.title)」的可见消息和 \(item.files.count) 份附件原件同步到当前企业账号。其余本机对话保持不变。")
            }
            .alert("移除云端记录和附件原件？", isPresented: Binding(get: { active && app.selectionToRemove != nil },
                set: { if !$0 { app.selectionToRemove = nil } }), presenting: app.selectionToRemove) { item in
                Button("取消", role: .cancel) {}
                Button("移除云端副本", role: .destructive) { app.removeCloud(item) }
            } message: { _ in
                Text("各设备原有的本地会话和你另存的文件会保留。其他设备将在下次同步时移除云端副本。")
            }
            .sheet(isPresented: Binding(get: { active && app.showPreview != nil }, set: { if !$0 { app.clearPreview() } })) {
                if let url = app.showPreview {
                    NavigationStack {
                        DocumentPreview(file: url).navigationTitle(url.lastPathComponent)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) { Button("完成") { app.clearPreview() } }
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
