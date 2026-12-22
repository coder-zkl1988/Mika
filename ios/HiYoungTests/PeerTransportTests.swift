import XCTest
import WebKit
@testable import WanDot

final class PeerTransportTests: XCTestCase {
    private final class SenderNavigation: NSObject, WKNavigationDelegate {
        let loaded = XCTestExpectation(description: "Sender finished loading")
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded.fulfill() }
    }
    @MainActor func testDataChannelFromPairedDesktop() async throws {
        let page = WKWebView(frame: .zero)
        let navigation = SenderNavigation()
        page.navigationDelegate = navigation
        defer { page.navigationDelegate = nil; page.stopLoading() }
        page.loadHTMLString("<!doctype html><title>Local peer</title>", baseURL: URL(string: "https://sender.invalid/"))
        await fulfillment(of: [navigation.loaded], timeout: 15)
        let documentTitle = try await page.evaluateJavaScript("document.title") as? String
        XCTAssertEqual(documentTitle, "Local peer")
        func run(_ source: String, _ args: [String: Any] = [:]) async throws -> String {
            try await withCheckedThrowingContinuation { continuation in
                page.callAsyncJavaScript(source, arguments: args, in: nil, in: .page) { result in
                    switch result {
                    case .success(let value): continuation.resume(returning: value as? String ?? "")
                    case .failure(let error): continuation.resume(throwing: error)
                    }
                }
            }
        }
        let offer = try await run("""
        const pc = window.pc = new RTCPeerConnection();
        window.dc = pc.createDataChannel('wandot.v1');
        window.dc.onmessage = event => { window.last = event.data };
        await pc.setLocalDescription(await pc.createOffer());
        if (pc.iceGatheringState !== 'complete') await new Promise(resolve => {
          setTimeout(resolve, 2000);
          pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') resolve() }
        });
        return pc.localDescription.sdp
        """)
        XCTAssertFalse(offer.isEmpty)
        let peer = DevicePeer()
        defer { peer.stop() }
        let response = await peer.accept(offer) { message in
            ["type": "ack", "id": message["id"] as? String ?? "missing"]
        }
        let answer = try XCTUnwrap(response)
        _ = try await run("await pc.setRemoteDescription({type:'answer',sdp:answer})", ["answer": answer])
        for _ in 0..<200 where !peer.active { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(peer.active)
        let result = try await run("""
        dc.send('.' + JSON.stringify({ type:'message', id:'fixture', text:'test' }));
        for(let i=0;i<60&&!window.last;i++) await new Promise(resolve=>setTimeout(resolve,50));
        return window.last ? JSON.parse(last.slice(1)).id : 'timeout';
        """)
        XCTAssertEqual(result, "fixture")
        _ = try await run("dc.close();pc.close()")
        for _ in 0..<100 where peer.active { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(peer.active)
    }
}
