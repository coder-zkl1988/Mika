import Darwin
import Foundation
import SwiftUI
import UIKit

/// A one-shot substitute for the board executable. Never runs inside the paired host.
@main @MainActor final class ServiceApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var done = false

    private func selfWiFi() -> UInt32? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var cursor = list
        while let item = cursor {
            defer { cursor = item.pointee.ifa_next }
            guard String(cString: item.pointee.ifa_name) == "en0", Int32(item.pointee.ifa_flags) & IFF_UP != 0,
                  let addr = item.pointee.ifa_addr, Int32(addr.pointee.sa_family) == AF_INET else { continue }
            return addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr.bigEndian }
        }
        return nil
    }
    private func show(_ text: String) {
        window?.rootViewController = UIHostingController(rootView: VStack(spacing: 15) {
            Text("单机清单").font(.title)
            Text(text)
            Text("仅检查本机默认配对端口，不读取凭据。")
                .foregroundStyle(.secondary).font(.footnote)
        }.padding())
    }
    func application(_ app: UIApplication, didFinishLaunchingWithOptions info: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        show("等待本机服务检查")
        window?.makeKeyAndVisible()
        return true
    }
    func applicationDidBecomeActive(_ application: UIApplication) {
        guard !done, ProcessInfo.processInfo.arguments.contains("--rp-greeting-only") else { return }
        done = true
        show("正在核对开发者服务")
        Task { @MainActor in
            let ipv6 = ProcessInfo.processInfo.arguments.contains("--ipv6-only")
            let wifi = ProcessInfo.processInfo.arguments.contains("--self-wifi")
            let local = wifi ? selfWiFi() ?? 0 : 0
            let code = await Task.detached { wifi && local == 0 ? 12 : mika_local_rp_greeting(ipv6, local) }.value
            let status = ["已收到配对服务响应", "端口无法连接", "未收到有效配对服务响应", "配对服务响应超时", "无法检查",
                "对端提前关闭连接", "连接被重置", "写入前连接已关闭", "系统拒绝访问", "连接中断", "响应不符合握手格式", "无法解析服务响应", "没有符合条件的本机接口"]
            show(status.indices.contains(Int(code)) ? status[Int(code)] : "无法识别结果")
            let output = URL.documentsDirectory.appending(path: "rp-greeting.json")
            let evidence: [String: Double] = ["wifi": wifi ? 1 : 0, "family": ipv6 ? 6 : 4, "code": Double(code), "timestamp": Date().timeIntervalSince1970]
            try? JSONEncoder().encode(evidence).write(to: output, options: [.atomic, .completeFileProtection])
        }
    }
}
