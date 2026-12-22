import CryptoKit
import Foundation
import Observation
import WebKit

struct WebLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var url: URL
    var date = Date()
}

struct WebEngine: Identifiable, Codable, Equatable {
    var name: String
    var template: String
    var id: String { template }
    static let defaults = [
        WebEngine(name: "Bing", template: "https://www.bing.com/search?q={query}"),
        WebEngine(name: "Google", template: "https://www.google.com/search?q={query}"),
        WebEngine(name: "DuckDuckGo", template: "https://duckduckgo.com/?q={query}"),
        WebEngine(name: "Baidu", template: "https://www.baidu.com/s?wd={query}"),
    ]

    static func safe(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && !(url.host()?.isEmpty ?? true) && url.user == nil
            && url.password == nil
    }

    var valid: Bool {
        guard !name.trimmed.isEmpty, template.components(separatedBy: "{query}").count == 2,
            let a = URL(string: template.replacingOccurrences(of: "{query}", with: "a")),
            let b = URL(string: template.replacingOccurrences(of: "{query}", with: "b"))
        else { return false }
        return Self.safe(a) && a.scheme == "https" && a.host() == b.host() && a.port == b.port && a.fragment == nil
    }

    func resolve(_ raw: String) -> URL? {
        let input = raw.trimmed
        guard !input.isEmpty, input.count <= 8192 else { return nil }
        if let url = URL(string: input), Self.safe(url) { return url }
        if !input.contains(where: { $0.isWhitespace }), !input.contains("://"),
            let candidate = URL(string: "https://" + input), Self.safe(candidate), let host = candidate.host(),
            host.contains(".") || host == "localhost" || host.contains(":")
        {
            return candidate
        }
        guard URL(string: input)?.scheme == nil, valid,
            let encoded = input.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return nil }
        return URL(string: template.replacingOccurrences(of: "{query}", with: encoded))
    }
}

struct WebLibrary: Codable {
    var storeID = UUID()
    var history = [WebLink]()
    var bookmarks = [WebLink]()
    var favorites = [WebLink]()
    struct SavedTab: Codable {
        let id: UUID
        let link: WebLink?
    }
    var tabs = [SavedTab]()
    var selected: UUID?
    var desktop = Set<String>()
    var engine = WebEngine.defaults[0]
    var custom = [WebEngine]()
    var downloads = [WebLink]()
    var chats = [String: String]()

    mutating func record(_ link: WebLink) {
        guard WebEngine.safe(link.url) else { return }
        history.removeAll { $0.url == link.url }
        history.insert(link, at: 0)
        history = Array(history.prefix(300))
    }
}

@MainActor @Observable
final class WebBrowser: NSObject {
    let root: URL
    let dataStore: WKWebsiteDataStore
    var library: WebLibrary { didSet { save() } }
    var tabs = [WebTab]()
    var current: WebTab?
    var error: String?
    var external: URL?
    var prompt: SitePrompt?
    var activeDownloads = [UUID: String]()
    var lastDownload: WebLink?
    @ObservationIgnored var transfers = [UUID: WKDownload]()
    @ObservationIgnored var paths = [UUID: URL]()
    @ObservationIgnored private var saveEnabled = true
    var visible = false
    var folder: URL { root.appending(path: "Downloads", directoryHint: .isDirectory) }
    static let maxBytes: Int64 = 20 * 1024 * 1024
    static func scope(_ owner: String) -> String { SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined() }

    init(directory: URL, owner: String) {
        root = directory.appending(path: "Web/" + Self.scope(owner), directoryHint: .isDirectory)
        let file = root.appending(path: "library.json")
        let existing = try? JSONDecoder().decode(WebLibrary.self, from: Data(contentsOf: file))
        let initial = existing ?? WebLibrary()
        library = initial
        dataStore = WKWebsiteDataStore(forIdentifier: initial.storeID)
        super.init()
        if existing == nil && FileManager.default.fileExists(atPath: file.path) {
            saveEnabled = false
            error = L10n.text("无法读取浏览器数据，已暂停保存。", "無法讀取瀏覽器資料，已暫停儲存。", "Browser data unavailable. Saving is paused.")
        }
        tabs = initial.tabs.map { WebTab(browser: self, id: $0.id, link: $0.link) }
        current = tabs.first { $0.id == initial.selected }
        if current == nil { newTab() }
    }

    private func save() {
        guard saveEnabled else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var info = URLResourceValues()
            info.isExcludedFromBackup = true
            var dir = root
            try dir.setResourceValues(info)
            try JSONEncoder().encode(library).write(
                to: root.appending(path: "library.json"), options: [.atomic, .completeFileProtection])
        } catch { self.error = L10n.text("浏览器数据保存失败", "瀏覽器資料儲存失敗", "Could not save browser data") }
    }

    func syncTabs() {
        var value = library
        value.tabs = tabs.map { WebLibrary.SavedTab(id: $0.id, link: $0.link) }
        value.selected = current?.id
        library = value
    }

    func select(_ tab: WebTab) {
        if current !== tab { current?.web?.pauseAllMediaPlayback(completionHandler: nil) }
        current = tab
        syncTabs()
        if visible { tab.restore() }
    }

    func newTab(_ url: URL? = nil) {
        let tab = WebTab(browser: self)
        tabs.append(tab)
        select(tab)
        if let url { tab.load(url) }
    }

    func close(_ tab: WebTab) {
        tab.stop()
        tabs.removeAll { $0.id == tab.id }
        if current === tab { current = tabs.last }
        if tabs.isEmpty {
            newTab()
        } else {
            syncTabs()
            if visible { current?.restore() }
        }
    }

    func suspend() {
        visible = false
        prompt?.resolve(nil)
        prompt = nil
        for tab in tabs { tab.stop() }
        for id in Array(transfers.keys) { cancel(id) }
    }

    func clear(siteData: Bool) async {
        let types: Set<String> =
            siteData ? WKWebsiteDataStore.allWebsiteDataTypes() : [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
        if siteData {
            suspend()
            tabs.removeAll()
            current = nil
            library.history = []
            library.chats = [:]
            library.desktop = []
            newTab()
            visible = true
        }
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    func cancel(_ id: UUID) {
        let download = transfers.removeValue(forKey: id)
        download?.cancel { _ in }
        activeDownloads[id] = nil
        if let url = paths.removeValue(forKey: id) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    }

    func deleteDownload(_ entry: WebLink) {
        let directory = localFile(entry).deletingLastPathComponent()
        do {
            if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
            if lastDownload?.id == entry.id { lastDownload = nil }
            library.downloads.removeAll { $0.id == entry.id }
        } catch { self.error = L10n.text("无法删除文件", "無法刪除檔案", "Could not delete the file") }
    }

    func localFile(_ entry: WebLink) -> URL {
        folder.appending(path: entry.id.uuidString).appendingPathComponent(entry.url.lastPathComponent)
    }
}

@MainActor @Observable
final class WebTab: NSObject, Identifiable {
    let id: UUID
    weak var browser: WebBrowser?
    var link: WebLink?
    var automating = false
    var loading = false
    var back = false
    var forward = false
    var desktop = false
    var question = ""
    var selection = ""
    var web: WKWebView?
    var askID: String? { link?.url.absoluteString }
    @ObservationIgnored private var observations = [NSKeyValueObservation]()

    init(browser: WebBrowser, id: UUID = UUID(), link: WebLink? = nil) {
        self.id = id
        self.browser = browser
        self.link = link
        super.init()
    }

    func restore() { if web == nil, let link { load(link.url) } }

    func stop() {
        web?.pauseAllMediaPlayback(completionHandler: nil)
        observations.removeAll()
        web?.stopLoading()
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        web = nil
        loading = false
        back = false
        forward = false
    }

    func home() {
        stop()
        link = nil
        selection = ""
        question = ""
        browser?.syncTabs()
    }

    func load(_ url: URL) {
        guard let browser, WebEngine.safe(url) else { return }
        if web == nil {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = automating ? .nonPersistent() : browser.dataStore
            config.allowsInlineMediaPlayback = true
            let view = WKWebView(frame: .zero, configuration: config)
            view.navigationDelegate = self
            view.uiDelegate = self
            view.allowsBackForwardNavigationGestures = true
            view.isFindInteractionEnabled = true
            web = view
            observations = [\WKWebView.canGoBack, \WKWebView.canGoForward, \WKWebView.isLoading].map { path in
                view.observe(path) { [weak self] _, _ in
                    Task { @MainActor in
                        guard let self, let view = self.web else { return }
                        self.loading = view.isLoading
                        self.back = view.canGoBack
                        self.forward = view.canGoForward
                    }
                }
            }
            observations.append(
                view.observe(\.title) { [weak self] _, _ in
                    Task { @MainActor in self?.updateTitle() }
                })
            observations.append(
                view.observe(\.url) { [weak self] _, _ in
                    Task { @MainActor in self?.updateLocation() }
                })
        }
        loading = true
        web?.load(URLRequest(url: url))
    }

    func text(selectionOnly: Bool) async throws -> String {
        guard let web, let link, link.url == web.url, !web.isLoading else { throw HiError.invalidResponse }
        let source =
            selectionOnly ? "String(window.getSelection()).slice(0,12000)" : "(document.body?.innerText || '').slice(0,24000)"
        let result: String = try await withCheckedThrowingContinuation { continuation in
            web.evaluateJavaScript(source, in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value as? String ?? "")
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
        let text = result.trimmed
        guard self.web === web, web.url == link.url, !text.isEmpty else { throw HiError.invalidResponse }
        return text
    }

    // pushState and hash navigation may not call didFinish. Don't carry a selection
    // or a pending question into the next document within a single-page app.
    private func updateLocation() {
        guard let web, let url = web.url, WebEngine.safe(url), !web.isLoading, let browser,
            let old = link, old.url != url, old.url.host() == url.host()
        else { return }
        selection = ""
        question = ""
        let title = String((web.title?.trimmed.nonEmptyWeb ?? old.title).prefix(200))
        link = WebLink(id: id, title: title, url: url)
        browser.library.record(WebLink(title: title, url: url))
        browser.syncTabs()
    }

    private func updateTitle() {
        guard let web, let url = web.url, !web.isLoading, link?.url == url,
            let title = web.title?.trimmed.nonEmptyWeb, let browser
        else { return }
        let display = String(title.prefix(200))
        guard link?.title != display else { return }
        link?.title = display
        if let i = browser.library.history.firstIndex(where: { $0.url == url }) { browser.library.history[i].title = display }
        browser.syncTabs()
    }
}

extension WebTab: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        let eligible =
            browser?.visible == true && browser?.current === self && frame.isMainFrame && origin.protocol == "https"
            && origin.host == webView.url?.host() && origin.port == (webView.url?.port ?? 0)
        decisionHandler(eligible ? .prompt : .deny)
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        guard let url = action.request.url, let browser else {
            decisionHandler(.cancel, preferences)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if automating && (action.shouldPerformDownload || (action.targetFrame?.isMainFrame != false &&
            (!BrowserAgent.allowed(url) || action.request.httpMethod != "GET"))) {
            automating = false
            decisionHandler(.cancel, preferences)
            return
        }
        if action.shouldPerformDownload && (WebEngine.safe(url) || scheme == "blob") {
            decisionHandler(.download, preferences)
            return
        }
        if action.targetFrame?.isMainFrame == false && ["about", "data", "blob"].contains(scheme) {
            decisionHandler(.allow, preferences)
            return
        }
        guard WebEngine.safe(url) else {
            if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame, browser.visible, browser.current === self,
                !["file", "data", "javascript", "blob", "about", "x-apple.systempreferences", "prefs", "http", "https"].contains(
                    scheme)
            {
                browser.external = url
            }
            decisionHandler(.cancel, preferences)
            return
        }
        if action.targetFrame?.isMainFrame == true {
            desktop = browser.library.desktop.contains(url.host()?.lowercased() ?? "")
            preferences.preferredContentMode = desktop ? .desktop : .mobile
        }
        decisionHandler(.allow, preferences)
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if action.targetFrame == nil, action.navigationType == .linkActivated, let url = action.request.url,
            WebEngine.safe(url), browser?.current === self
        {
            if automating { load(url) } else { browser?.newTab(url) }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let attachment =
            (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains(
                "attachment") == true
        if !response.canShowMIMEType || attachment {
            if automating {
                automating = false
                decisionHandler(.cancel)
            } else if response.response.expectedContentLength > WebBrowser.maxBytes {
                downloadError()
                decisionHandler(.cancel)
            } else {
                decisionHandler(.download)
            }
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let url = webView.url, WebEngine.safe(url) else { return }
        if link?.url != url {
            selection = ""
            question = ""
        }
        link = WebLink(id: id, title: url.host() ?? url.absoluteString, url: url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url, WebEngine.safe(url), let browser else { return }
        let page = WebLink(
            title: String((webView.title?.trimmed.nonEmptyWeb ?? url.host() ?? url.absoluteString).prefix(200)), url: url)
        link = WebLink(id: id, title: page.title, url: url)
        browser.library.record(page)
        browser.syncTabs()
        Task { @MainActor [weak self, weak webView] in
            guard let webView, let self, let title = try? await webView.evaluateJavaScript("document.title") as? String,
                !title.isEmpty, self.web === webView, self.link?.url == url, webView.url == url,
                let browser = self.browser, self.link?.title != title
            else { return }
            self.link?.title = String(title.prefix(200))
            if let i = browser.library.history.firstIndex(where: { $0.url == url }) {
                browser.library.history[i].title = String(title.prefix(200))
            }
            browser.syncTabs()
        }
    }

    private func failure(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled || (error as NSError).code == 102 { return }
        automating = false
        loading = false
        browser?.error = L10n.text(
            "网页未能载入，请检查网址或网络。", "網頁未能載入，請檢查網址或網路。", "Could not load the page. Check the address or connection.")
        if link == nil { stop() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failure(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failure(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { accept(download) }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        accept(download)
    }
    private func accept(_ download: WKDownload) {
        guard let browser, browser.visible, browser.current === self else {
            download.cancel { _ in }
            return
        }
        download.delegate = browser
    }
    private func downloadError() { browser?.error = WebBrowser.downloadFailure }

    private func showPrompt(_ prompt: SitePrompt, frame: WKFrameInfo) {
        guard let browser, browser.visible, browser.current === self, browser.prompt == nil,
            frame.isMainFrame, frame.securityOrigin.host == web?.url?.host()
        else {
            prompt.resolve(nil)
            return
        }
        browser.prompt = prompt
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        showPrompt(
            SitePrompt(message: message, host: frame.securityOrigin.host, kind: .notice) { _ in completionHandler() }, frame: frame)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        showPrompt(
            SitePrompt(message: message, host: frame.securityOrigin.host, kind: .confirm) { value in completionHandler(value != nil)
            }, frame: frame)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        showPrompt(
            SitePrompt(
                message: prompt, host: frame.securityOrigin.host, kind: .input, initial: defaultText ?? "",
                callback: completionHandler), frame: frame)
    }
}

@MainActor final class SitePrompt: Identifiable {
    enum Kind { case notice, confirm, input }
    let message: String
    let host: String
    let kind: Kind
    let initial: String
    private var callback: (@MainActor (String?) -> Void)?
    init(message: String, host: String, kind: Kind, initial: String = "", callback: @escaping @MainActor (String?) -> Void) {
        self.message = String(message.prefix(1000))
        self.host = host
        self.kind = kind
        self.initial = initial
        self.callback = callback
    }
    func resolve(_ value: String?) {
        let finish = callback
        callback = nil
        finish?(value)
    }
}

extension String {
    fileprivate var nonEmptyWeb: String? { isEmpty ? nil : self }
}

extension WebBrowser: WKDownloadDelegate {
    static var downloadFailure: String {
        L10n.text("下载失败，仅支持不超过 20 MB 的文件。", "下載失敗，僅支援不超過 20 MB 的檔案。", "Download failed. The file limit is 20 MB.")
    }

    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
        completionHandler: @escaping @MainActor (URL?) -> Void
    ) {
        let id = UUID()
        let name = String((suggestedFilename as NSString).lastPathComponent.prefix(128))
        guard visible, response.expectedContentLength <= Self.maxBytes, !name.hasPrefix("."), !name.isEmpty else {
            error = Self.downloadFailure
            completionHandler(nil)
            return
        }
        let dir = folder.appending(path: id.uuidString)
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            self.error = Self.downloadFailure
            completionHandler(nil)
            return
        }
        activeDownloads[id] = name
        transfers[id] = download
        let file = dir.appendingPathComponent(name)
        paths[id] = file
        completionHandler(file)
        Task { [weak self, weak download] in
            while let download, self?.transfers[id] != nil {
                if download.progress.completedUnitCount > Self.maxBytes {
                    self?.cancel(id)
                    self?.error = Self.downloadFailure
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let id = transfers.first(where: { $0.value === download })?.key, let url = paths[id] else { return }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= Self.maxBytes else {
            cancel(id)
            error = Self.downloadFailure
            return
        }
        transfers[id] = nil
        paths[id] = nil
        activeDownloads[id] = nil
        let entry = WebLink(id: id, title: url.lastPathComponent, url: url)
        library.downloads.insert(entry, at: 0)
        lastDownload = entry
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let id = transfers.first(where: { $0.value === download })?.key else { return }
        cancel(id)
        self.error = Self.downloadFailure
    }
}
