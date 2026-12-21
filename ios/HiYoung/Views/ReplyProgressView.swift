import SwiftUI

struct ReplyProgressView: View {
    let steps: [ReplyProgress.Step]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(steps) { step in
                HStack(spacing: 8) {
                    Group {
                        switch step.status {
                        case .running: ProgressView().controlSize(.mini)
                        case .done: Image(systemName: "checkmark")
                        case .failed: Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        case .stopped: Image(systemName: "stop.circle")
                        }
                    }
                    .frame(width: 18)
                    .accessibilityHidden(true)
                    Text(verbatim: label(step)).lineLimit(2)
                    Spacer(minLength: 4)
                    if let end = step.ended {
                        elapsed(from: step.started, to: end)
                    } else {
                        TimelineView(.periodic(from: step.started, by: 1)) { time in
                            elapsed(from: step.started, to: time.date)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reply.step")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background { ChatGlass() }
    }

    private func elapsed(from start: Date, to end: Date) -> some View {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        let value = seconds == 0 ? "<1" : String(seconds)
        return Text(verbatim: value + L10n.text(" 秒", " 秒", "s")).monospacedDigit().fixedSize()
    }

    private func label(_ step: ReplyProgress.Step) -> String {
        let action: String
        switch step.kind {
        case .attachments:
            if step.status == .running { return L10n.text("正在处理附件", "正在處理附件", "Processing attachments") }
            action = L10n.text("附件处理", "附件處理", "Attachment processing")
        case .model:
            if step.status == .running { return L10n.text("正在生成回复", "正在產生回覆", "Generating reply") }
            action = L10n.text("模型请求", "模型請求", "Model request")
        case .tool(let name):
            action = name.isEmpty ? L10n.text("未知工具", "未知工具", "Unknown tool") : name
        }
        switch step.status {
        case .running: return L10n.text("正在调用 ", "正在呼叫 ", "Running ") + action
        case .done: return action + L10n.text("已完成", "已完成", " completed")
        case .failed: return action + L10n.text("失败", "失敗", " failed")
        case .stopped: return action + L10n.text("已停止", "已停止", " stopped")
        }
    }
}
