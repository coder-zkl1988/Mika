import SwiftUI

// Shared presentation only. Actions and attachment access remain with their owning views.
enum CardPalette {
  static func tone(_ state: String?) -> String {
    switch state {
    case "failed", "uncertain", "blocked", "missed", "waiting_device", "waiting_answer":
      return "warning"
    case "succeeded", "active", "sent": return "success"
    case "stopped", "paused", "cancelled", "consumed": return "neutral"
    default: return "info"
    }
  }
  static let accent = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.49, green: 0.76, blue: 1, alpha: 1)
        : UIColor(red: 0.09, green: 0.36, blue: 0.76, alpha: 1)
    })
  static func color(_ tone: String?) -> Color {
    switch tone {
    case "warning":
      return Color(
        uiColor: UIColor {
          $0.userInterfaceStyle == .dark
            ? .systemOrange : UIColor(red: 0.66, green: 0.30, blue: 0.02, alpha: 1)
        })
    case "success":
      return Color(
        uiColor: UIColor {
          $0.userInterfaceStyle == .dark
            ? .systemMint : UIColor(red: 0.03, green: 0.46, blue: 0.31, alpha: 1)
        })
    case "neutral": return Brand.ink.opacity(0.72)
    default: return accent
    }
  }
  static func icon(_ symbol: String?, tone: String? = nil) -> String {
    switch symbol {
    case "device": return "desktopcomputer"
    case "destination": return "paperplane"
    case "cloud": return "cloud"
    case "clock": return "clock"
    case "task": return "checklist"
    case "calendar": return "calendar"
    case "warning": return "exclamationmark.triangle"
    case "answer": return "bubble.left"
    case "create": return "plus"
    case "execution":
      return tone == "success"
        ? "checkmark.circle" : tone == "warning" ? "exclamationmark.circle" : "clock"
    case "pause": return "pause.circle"
    case "stop": return "stop.circle"
    default: return "arrow.right.circle"
    }
  }
}

extension View {
  func functionSurface() -> some View {
    self.frame(maxWidth: .infinity, alignment: .leading)
      .background(Brand.paper, in: RoundedRectangle(cornerRadius: 20))
      .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Brand.hair))
  }
  func cardInset(_ tint: Color = CardPalette.accent) -> some View {
    self.frame(maxWidth: .infinity, alignment: .leading).padding(12)
      .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
  }
}
struct CardPrimary: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.subheadline.weight(.semibold)).frame(
      maxWidth: .infinity, minHeight: 46
    )
    .foregroundStyle(Brand.paper).background(Brand.ink, in: RoundedRectangle(cornerRadius: 12))
    .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.36)
  }
}
struct CardFact: View {
  let text: String
  let symbol: String
  var tone: String = "info"
  var body: some View {
    let tint = CardPalette.color(tone)
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      Image(systemName: CardPalette.icon(symbol, tone: tone)).frame(width: 20).accessibilityHidden(
        true)
      Text(text).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }.foregroundStyle(tint).cardInset(tint)
  }
}
struct DialogueSummary: View {
  let panel: DialogueCard.Panel
  private var status: [DialogueCard.Panel.Row] {
    guard panel.rows.contains(where: { $0.symbol == "execution" }) else { return [] }
    return panel.rows.filter { $0.symbol == "execution" || $0.symbol == "destination" }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(panel.heading).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
      if !status.isEmpty {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) { badges }
          VStack(alignment: .leading, spacing: 6) { badges }
        }
      }
      ForEach(panel.rows.indices, id: \.self) { i in
        let row = panel.rows[i]
        if status.isEmpty || (row.symbol != "execution" && row.symbol != "destination") {
          if row.tone == "neutral" {
            Label(row.text, systemImage: CardPalette.icon(row.symbol)).font(.subheadline)
              .foregroundStyle(.secondary)
          } else {
            CardFact(text: row.text, symbol: row.symbol, tone: row.tone)
          }
        }
      }
      if let result = panel.result, !result.isEmpty {
        CardResult(text: result)
      }
    }.padding(.bottom, 4)
  }
  @ViewBuilder private var badges: some View {
    ForEach(status.indices, id: \.self) { i in
      let row = status[i]
      CardBadge(text: row.text, symbol: row.symbol, tone: row.tone)
    }
  }
}
struct CardBadge: View {
  let text, symbol, tone: String
  var body: some View {
    let tint = CardPalette.color(tone)
    HStack(spacing: 5) {
      Image(systemName: CardPalette.icon(symbol, tone: tone)).accessibilityHidden(true)
      Text(text)
    }
    .font(.footnote.weight(.medium)).foregroundStyle(tint).padding(.horizontal, 10).padding(
      .vertical, 6
    )
    .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
  }
}
struct DialogueAction: View {
  let action: DialogueCard.Choice
  let tap: () -> Void
  var body: some View {
    if action.style == "primary" {
      Button(action.label, action: tap).buttonStyle(CardPrimary())
    } else {
      let danger = action.style == "danger"
      let tint = danger ? Color.red : CardPalette.color(action.tone)
      Button(action: tap) {
        HStack(spacing: 10) {
          Image(systemName: CardPalette.icon(action.symbol)).foregroundStyle(tint).frame(width: 21)
          VStack(alignment: .leading, spacing: 3) {
            Text(action.name ?? action.label).font(.subheadline.weight(.medium))
              .multilineTextAlignment(.leading).foregroundStyle(danger ? Color.red : Brand.ink)
            if let reference = action.reference {
              Text(reference).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
          if let badge = action.badge {
            Text(badge).font(.caption.weight(.medium)).foregroundStyle(tint).padding(.horizontal, 7)
              .padding(.vertical, 4).background(tint.opacity(0.10), in: Capsule()).fixedSize(
                horizontal: false, vertical: true)
          }
          Image(systemName: action.style == "input" ? "pencil" : "chevron.right").font(
            .caption.weight(.medium)
          ).foregroundStyle(.secondary)
        }.padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 46).background(
          Brand.fill, in: RoundedRectangle(cornerRadius: 12)
        ).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(
        [action.name ?? action.label, action.badge, action.reference].compactMap { $0 }.joined(
          separator: ", "))
    }
  }
}

/// Group peer shortcuts only. Confirmations and destructive operations retain their own row.
struct DialogueActions: View {
  let kind: String
  let items: [DialogueCard.Choice]
  let select: (DialogueCard.Choice) -> Void
  private var shortcuts: [DialogueCard.Choice] {
    let group = items.filter {
      (kind == "menu" && $0.style == "input")
        || (kind == "choice" && $0.style == "normal" && $0.symbol == "clock")
    }
    return (2...3).contains(group.count) ? group : []
  }
  var body: some View {
    let grouped = Set(shortcuts.map(\.token))
    if !grouped.isEmpty {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { tiles }
        VStack(spacing: 8) { tiles }
      }
    }
    ForEach(items.filter { !grouped.contains($0.token) }, id: \.token) { item in
      DialogueAction(action: item) { select(item) }
    }
  }
  @ViewBuilder private var tiles: some View {
    ForEach(shortcuts, id: \.token) { item in
      Button {
        select(item)
      } label: {
        HStack(spacing: 6) {
          if kind == "menu" {
            Image(systemName: CardPalette.icon(item.symbol)).accessibilityHidden(true)
          }
          Text(item.label).monospacedDigit()
        }.font(.subheadline.weight(.semibold)).foregroundStyle(CardPalette.accent)
          .frame(maxWidth: .infinity, minHeight: 48).background(
            CardPalette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
      }.buttonStyle(.plain)
    }
  }
}

private struct CardResult: View {
  let text: String
  @State private var expanded = false
  @State private var fullHeight: CGFloat = 0
  @State private var visibleHeight: CGFloat = 0
  private var content: some View {
    Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).fixedSize(
      horizontal: false, vertical: true)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      content.lineLimit(expanded ? nil : 3).textSelection(.enabled)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          visibleHeight = $0
        }
        .background {
          content.lineLimit(nil).hidden().accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) {
              $0.size.height
            } action: {
              fullHeight = $0
            }
        }
      if expanded || fullHeight > visibleHeight + 1 {
        Button {
          expanded.toggle()
        } label: {
          Label(
            expanded ? L10n.text("收起", "收起", "Collapse") : L10n.text("展开", "展開", "Expand"),
            systemImage: expanded ? "chevron.up" : "chevron.down"
          )
          .font(.footnote.weight(.medium)).frame(minHeight: 44)
        }.foregroundStyle(CardPalette.accent).accessibilityIdentifier("dialogue.result.expand")
      }
    }
  }
}
