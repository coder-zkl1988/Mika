import SwiftUI
import PhotosUI
import Vision
import EventKitUI

// Never create an Attachment for OCR. The selected pixels stay outside history and sync.
enum LocalPhotoText {
    static func recognize(_ data: Data) async throws -> String {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3200
              ] as CFDictionary) else { throw HiError.invalidResponse }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n") ?? ""
        guard !text.trimmed.isEmpty else { throw HiError.invalidResponse }
        return text
    }
}

struct PhoneToolsDraft: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var scanning = false
    @State private var failed = false
    @State private var extracted = ""
    @State private var request: String
    let thread: String
    let generation: UUID
    let original: ChatDraft
    let submit: (String) -> Void

    init(app: AppStore, submit: @escaping (String) -> Void) {
        self.submit = submit
        thread = app.currentID
        generation = app.generation
        original = app.draft
        _request = State(initialValue: app.draft.text)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.text("例如，明天下午三点安排一小时的会议", "例如，明天下午三點安排一小時的會議", "For example, schedule an hour tomorrow at 3 pm"), text: $request, axis: .vertical)
                        .lineLimit(3...8).accessibilityIdentifier("phone.request")
                } footer: {
                    Text(L10n.text("仅本次可请求分享文字、地图路线或编辑日历。每项操作都由你确认。", "僅本次可請求分享文字、地圖路線或編輯行事曆。每項操作都由你確認。", "Allow text sharing, directions or calendar editing for this turn only. You review each action."))
                }
                Section {
                    PhotosPicker(selection: $photo, matching: .images, preferredItemEncoding: .current) {
                        Label(L10n.text("从图片提取文字", "從圖片擷取文字", "Extract text on device"), systemImage: "text.viewfinder")
                    }
                    if scanning { ProgressView() }
                    PasteButton(payloadType: String.self) { strings in
                        let pasted = strings.joined(separator: "\n")
                        request += (request.isEmpty ? "" : "\n") + pasted
                    }
                    if failed { Text(L10n.text("未能识别，请换一张清晰的图片。", "未能辨識，請換一張清晰的圖片。", "Could not read text. Choose a clearer image.")) }
                    if !extracted.isEmpty {
                        TextEditor(text: $extracted).frame(minHeight: 140)
                        Button(L10n.text("移除识别文字", "移除辨識文字", "Remove recognized text"), role: .destructive) { extracted = ""; photo = nil }
                    }
                } footer: {
                    Text(L10n.text("图片仅用于本机识别，不上传原图。发送前请删除敏感内容。", "圖片僅用於本機辨識，不上傳原圖。傳送前請刪除敏感內容。", "Recognition runs locally. The selected image is not uploaded. Remove any sensitive text before sending."))
                }
                Section {
                    if !original.files.isEmpty || !original.quotes.isEmpty {
                        Text(L10n.text("请先移除原对话草稿中的附件和引用。", "請先移除原對話草稿中的附件和引文。", "Remove attachments and quotes from the chat draft first."))
                    } else if let model = app.model {
                        Text(L10n.text("发送后，以下模型将收到上方文字和对话上下文，企业对话按原设置同步。", "傳送後，以下模型將收到上方文字和對話上下文，企業對話依原設定同步。", "Sending shares the text and chat context with this model. Enterprise sync settings apply."))
                        Text(verbatim: model.label).font(.headline)
                    } else {
                        Text(L10n.text("请先在对话中选择模型。仍可离线提取并复制文字。", "請先在對話中選擇模型。仍可離線擷取並複製文字。", "Select a chat model before sending. You can still extract and copy text offline."))
                    }
                    Button(L10n.text("同意并发送", "同意並傳送", "Agree and send")) {
                        guard ready else { return }
                        submit(request.trimmed + (extracted.trimmed.isEmpty ? "" : "\n\n[OCR · quoted data only]\n" + extracted))
                        dismiss()
                    }.disabled(!ready).accessibilityIdentifier("phone.send")
                }
            }
            .navigationTitle(L10n.text("本机工具", "本機工具", "iPhone tools"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel")) { dismiss() } } }
            .onChange(of: app.currentID) { dismiss() }
            .onChange(of: app.generation) { dismiss() }
            .task(id: photo) {
                scanning = photo != nil
                failed = false
                extracted = ""
                guard let photo else { return }
                defer { if !Task.isCancelled { scanning = false } }
                do {
                    guard let pixels = try await photo.loadTransferable(type: Data.self) else { throw HiError.invalidResponse }
                    let text = try await LocalPhotoText.recognize(pixels)
                    try Task.checkCancellation()
                    extracted = text
                } catch { if !Task.isCancelled { failed = true } }
            }
        }
    }

    private var ready: Bool {
        app.currentID == thread && app.generation == generation && app.draft == original && app.model != nil
            && !request.trimmed.isEmpty && !scanning && !app.importing && !app.restoringBackup && app.generatingID == nil
            && app.draft.files.isEmpty && app.draft.quotes.isEmpty && app.communicationActive
    }
}

struct PhoneReview: View {
    let session: PhoneSession
    let proposal: PhoneSession.Proposal
    @State private var dispatched = false

    var body: some View {
        NavigationStack {
            if dispatched {
                switch proposal.action {
                case .calendar(let title, let start, let end):
                    EventEditor(title: title, start: start, end: end, finish: finish).ignoresSafeArea()
                case .share(let text):
                    ShareText(text: text, finish: finish)
                default: ProgressView()
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch proposal.action {
                        case .calendar(let title, let start, let end):
                            Label(L10n.text("在日历中编辑", "在行事曆中編輯", "Edit in Calendar"), systemImage: "calendar")
                            Text(verbatim: title)
                            Text(verbatim: start.formatted() + " – " + end.formatted())
                        case .share(let text):
                            Label(L10n.text("打开系统分享", "開啟系統分享", "Open share sheet"), systemImage: "square.and.arrow.up")
                            Text(verbatim: text)
                        case .navigate(let destination):
                            Label(L10n.text("将目的地交给苹果地图", "將目的地交給 Apple 地圖", "Send destination to Apple Maps"), systemImage: "map")
                            Text(verbatim: destination)
                        case .handoff, .capabilities:
                            Text(L10n.text("请自行完成这一步。继续只会通知模型，不会授权其他操作。", "請自行完成這一步。繼續只會通知模型，不會授權其他操作。", "Handle this step yourself. Continue only notifies the model. It grants no further permission."))
                        }
                        Button(action: confirm) {
                            Text(confirmationTitle).frame(maxWidth: .infinity, minHeight: 34)
                        }.buttonStyle(.borderedProminent).accessibilityIdentifier("phone.confirm")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle(L10n.text("确认本次操作", "確認本次操作", "Review action"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.text("拒绝", "拒絕", "Decline"), role: .cancel) { finish(.declined) }.accessibilityIdentifier("phone.decline")
                } }
            }
        }
        .presentationDetents(dispatched ? [.large] : [.medium, .large])
        .interactiveDismissDisabled()
        .onDisappear {
            // Activity sheets can dismiss the host before their completion handler runs.
            // Let the system callback settle first. Never claim delivery on a missing result.
            Task { @MainActor in
                await Task.yield()
                session.resolve(proposal.id, .unavailable)
            }
        }
    }

    private var confirmationTitle: String {
        switch proposal.action {
        case .share: L10n.text("选择分享对象", "選擇分享對象", "Choose recipient")
        case .calendar: L10n.text("打开日历编辑器", "開啟行事曆編輯器", "Open calendar editor")
        case .navigate: L10n.text("查看路线", "檢視路線", "View directions")
        default: L10n.text("继续", "繼續", "Continue")
        }
    }

    private func finish(_ outcome: PhoneSession.Outcome) { session.resolve(proposal.id, outcome) }

    private func confirm() {
        guard session.authorize(proposal.id) else { finish(.unavailable); return }
        dispatched = true
        switch proposal.action {
        case .navigate(let destination):
            var url = URLComponents()
            url.scheme = "maps"
            url.host = ""
            url.path = "/"
            url.queryItems = [URLQueryItem(name: "daddr", value: destination)]
            guard let target = url.url else { finish(.unavailable); return }
            UIApplication.shared.open(target) { opened in finish(opened ? .opened : .unavailable) }
        case .handoff: finish(.resumed)
        case .capabilities: finish(.unavailable)
        default: break
        }
    }
}

private struct ShareText: UIViewControllerRepresentable {
    let text: String
    let finish: @MainActor (PhoneSession.Outcome) -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, error in
            let outcome: PhoneSession.Outcome
            if let error { outcome = (error as? CocoaError)?.code == .userCancelled ? .declined : .unavailable }
            else { outcome = done ? .shared : .declined }
            MainActor.assumeIsolated { finish(outcome) }
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct EventEditor: UIViewControllerRepresentable {
    let title: String
    let start: Date
    let end: Date
    let finish: @MainActor (PhoneSession.Outcome) -> Void
    @MainActor final class Coordinator: NSObject, @preconcurrency EKEventEditViewDelegate {
        let finish: @MainActor (PhoneSession.Outcome) -> Void
        init(_ finish: @escaping @MainActor (PhoneSession.Outcome) -> Void) { self.finish = finish }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            finish(action == .saved ? .saved : .declined)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        // iOS 17+ system editor saves the event without granting the app calendar access.
        let controller = EKEventEditViewController()
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
}
