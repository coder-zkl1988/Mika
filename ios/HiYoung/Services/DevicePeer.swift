import Foundation
import Observation
import WebKit

/// No microphone or camera access. Only the app's bundled data channel page is loaded.
@MainActor @Observable final class DevicePeer {
    private final class Listener: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        @MainActor func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard let owner, owner.web === webView else { return }
            owner.stop()
        }
        weak var owner: DevicePeer?
        @MainActor func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let owner, let web = message.webView, owner.web === web,
                  let raw = message.body as? String, raw.utf8.count <= 320000,
                  let event = try? JSONDecoder().decode([String: String].self, from: Data(raw.utf8)),
                  let value = event["value"] else { return }
            switch event["kind"] {
            case "ready":
                web.callAsyncJavaScript("await answerPeer(sdp)", arguments: ["sdp": owner.offer], in: nil, in: .page) { _ in }
            case "answer": owner.answer = value
            case "open": owner.active = true
            case "closed", "failed": owner.stop()
            case "data":
                guard owner.active, let input = try? JSONSerialization.jsonObject(with: Data(value.utf8)) as? ChannelJSON,
                      let type = input["type"] as? String, ["desk.request", "check", "message", "ack", "disconnect"].contains(type),
                      let response = owner.handle?(input), let bytes = try? JSONSerialization.data(withJSONObject: response),
                      owner.web === web else { return }
                web.callAsyncJavaScript("sendPeer(reply)", arguments: ["reply": String(decoding: bytes, as: UTF8.self)], in: nil, in: .page) { _ in }
            default: break
            }
        }
    }
    private var web: WKWebView?
    private var offer = ""
    private var answer: String?
    private var handle: ((ChannelJSON) -> ChannelJSON)?
    private(set) var active = false

    func accept(_ sdp: String, handle: @escaping (ChannelJSON) -> ChannelJSON) async -> String? {
        stop()
        guard (1...30000).contains(sdp.utf8.count), let file = Bundle.main.url(forResource: "DevicePeer", withExtension: "html"),
              let html = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        self.handle = handle; offer = sdp
        let listener = Listener()
        listener.owner = self
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(listener, name: "devicePeer")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = listener
        web = view
        view.loadHTMLString(html, baseURL: URL(string: "https://wandot-peer.invalid/"))
        for _ in 0..<120 {
            if self.web !== view { return nil }
            if Task.isCancelled { break }
            if let answer { return answer }
            try? await Task.sleep(for: .milliseconds(50))
        }
        if web === view { stop() }
        return nil
    }
    func stop() {
        web?.navigationDelegate = nil
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "devicePeer")
        web?.stopLoading(); web = nil; handle = nil; active = false; answer = nil; offer = ""
    }
}
