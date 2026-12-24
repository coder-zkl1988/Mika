import SwiftUI

private let services = ["asr", "tts", "image_gen", "video_gen"]

func serviceName(_ role: String) -> String {
    switch role {
    case "image_gen": L10n.text("生成图片", "產生圖片", "Generate image")
    case "video_gen": L10n.text("生成视频", "產生影片", "Generate video")
    case "tts": L10n.text("企业朗读", "企業朗讀", "Enterprise read aloud")
    default: L10n.text("企业语音转写", "企業語音轉寫", "Enterprise transcription")
    }
}

struct EnterpriseServiceSettings: View {
    @Environment(AppStore.self) private var app
    var body: some View {
        Section {
            ForEach(services, id: \.self) { role in
                if app.offersService(role) {
                    Toggle(serviceName(role), isOn: Binding(get: { app.serviceEnabled(role) },
                        set: { app.toggleService(role, enabled: $0) })).accessibilityIdentifier("services." + role)
                } else {
                    LabeledContent(serviceName(role), value: L10n.text("未开放", "未開放", "Unavailable"))
                }
            }
        } header: { Text(L10n.text("企业服务", "企業服務", "Enterprise services")) }
          footer: { Text(L10n.text("已按账号授权配置。在对话的＋菜单中主动使用。系统听写保持不变，朗读不会自动播放。",
            "已按帳號授權設定。從對話的＋選單手動使用。系統聽寫保持不變，朗讀不會自動播放。",
            "Configured for this account. Use the + menu to start. System dictation is unchanged. No automatic playback.")) }
    }
}

struct EnterpriseServiceBar: View {
    @Environment(AppStore.self) private var app
    var body: some View {
        if app.enterpriseAudio.active {
            HStack {
                if app.enterpriseAudio.recording {
                    Button(L10n.text("结束并上传转写", "結束並上傳轉寫", "Finish and transcribe")) { app.enterpriseAudio.finish(app) }
                } else { ProgressView() }
                Spacer()
                Button(L10n.text("停止", "停止", "Stop"), role: .cancel) { app.enterpriseAudio.stop() }
            }
        }
        if let job = app.visibleMedia {
            VStack(alignment: .leading) {
                HStack {
                    Text(serviceName(job.role)).fontWeight(.medium)
                    Spacer()
                    if app.mediaBusy.contains(app.currentID) { ProgressView() }
                    else { Text(status(job.status)) }
                }
                if app.serviceEnabled(job.role) {
                    HStack {
                        if !job.terminal {
                            Button(L10n.text("查询进度", "查詢進度", "Check status")) { app.mediaRequest("status", job: job) }
                            Button(L10n.text("请求取消", "請求取消", "Request cancellation"), role: .destructive) { app.mediaRequest("cancel", job: job) }
                        } else if job.status == "done" {
                            Button(L10n.text("查看产物", "檢視成品", "Open result")) { app.mediaRequest("download", job: job) }
                        }
                    }.disabled(app.mediaBusy.contains(app.currentID))
                } else { Text(L10n.text("当前服务不可用", "目前服務不可用", "Service unavailable")) }
            }.font(.subheadline).padding(10).background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func status(_ value: String) -> String {
        switch value {
        case "queued": L10n.text("排队中", "排隊中", "Queued")
        case "running": L10n.text("生成中", "產生中", "Generating")
        case "done": L10n.text("已完成", "已完成", "Ready")
        case "failed": L10n.text("失败", "失敗", "Failed")
        case "cancelled": L10n.text("已取消", "已取消", "Cancelled")
        case "expired": L10n.text("已过期", "已過期", "Expired")
        default: L10n.text("结果待核实", "結果待核實", "Unconfirmed")
        }
    }
}
