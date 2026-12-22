import ActivityKit
import SwiftUI
import WidgetKit

private func phrase(_ zh: String, _ tw: String, _ en: String) -> String {
  let locale = Locale.preferredLanguages.first ?? "en"
  return locale.hasPrefix("zh")
    ? (locale.contains("Hant") || locale.contains("TW") || locale.contains("HK") ? tw : zh) : en
}
private struct Summary {
  let context: ActivityViewContext<LiveAttributes>
  var title: String {
    switch context.attributes.kind {
    case "cloud": return phrase("飞书任务", "飛書任務", "Feishu task")
    case "remote": return phrase("任务视窗", "任務視窗", "Task viewer")
    case "browser", "cloudBrowser": return phrase("网页任务", "網頁任務", "Browser task")
    default: return phrase("新氧豌豆", "新氧豌豆", "WanDot")
    }
  }
  var detail: String {
    if context.isStale { return phrase("打开查看最新状态", "開啟查看最新狀態", "Open for current status") }
    switch context.state.phase {
    case "waiting", "waiting_answer", "waiting_device":
      return phrase("等待你确认", "等待你確認", "Needs your attention")
    case "tool": return phrase("正在使用工具", "正在使用工具", "Using tools")
    case "paused": return phrase("已暂停", "已暫停", "Paused")
    case "failed", "uncertain": return phrase("需要核实结果", "需要核實結果", "Check the result")
    case "done", "succeeded": return phrase("已完成", "已完成", "Completed")
    case "stopped": return phrase("已停止", "已停止", "Stopped")
    default: return phrase("进行中", "進行中", "In progress")
    }
  }
  var icon: String {
    switch context.state.phase {
    case "waiting", "waiting_answer", "waiting_device", "uncertain", "failed":
      return "exclamationmark.circle.fill"
    case "done", "succeeded": return "checkmark.circle.fill"
    case "paused": return "pause.circle.fill"
    default: return context.attributes.kind == "remote" ? "display" : "sparkles"
    }
  }
  var step: String {
    context.state.step > 0
      ? phrase(
        "第 \(context.state.step) 步", "第 \(context.state.step) 步", "Step \(context.state.step)") : ""
  }
  @MainActor @ViewBuilder var actions: some View {
    HStack {
      if let url = context.attributes.link(stop: false) {
        Link(destination: url) {
          Label(phrase("查看", "查看", "View"), systemImage: "arrow.up.forward")
        }
      }
      Spacer()
      if let url = context.attributes.link(stop: true) {
        Link(destination: url) {
          Label(phrase("停止", "停止", "Stop"), systemImage: "stop.circle").foregroundStyle(.red)
        }
      }
    }.font(.subheadline.weight(.medium))
  }
}
@main struct LiveTasks: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LiveAttributes.self) { context in
      let status = Summary(context: context)
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Image(systemName: status.icon).foregroundStyle(Color.accentColor)
          Text(status.title).font(.headline)
          Spacer()
          Text(status.step).font(.caption.monospacedDigit())
        }
        Text(status.detail).font(.subheadline)
        status.actions
      }.padding(16).widgetURL(context.attributes.link(stop: false))
    } dynamicIsland: { context in
      let status = Summary(context: context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(status.title, systemImage: status.icon).font(.headline)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(status.step).font(.caption.monospacedDigit())
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 10) {
            Text(status.detail).font(.subheadline)
            status.actions
          }.padding(.horizontal, 6)
        }
      } compactLeading: {
        Image(systemName: status.icon).foregroundStyle(.mint)
      } compactTrailing: {
        Text(status.detail).font(.caption2).lineLimit(1)
      } minimal: {
        Image(systemName: status.icon).foregroundStyle(.mint)
      }
      .widgetURL(context.attributes.link(stop: false))
    }
  }
}
