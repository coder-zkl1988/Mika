import SwiftUI

struct MobileCardView: View {
    let card: MobileCard
    var files: [Attachment] = []
    var thread = ""
    var next: String?
    var send: ((String) -> Void)?
    @State private var picked = Set<Int>()
    @Environment(\.appLanguage) private var appLanguage

    private var icon: String {
        switch card.component {
        case "Confirmation": "checkmark.shield"
        case "Progress": "clock"
        case "Data": "chart.bar"
        case "Weather": "cloud.sun"
        case "Delivery": "doc.text"
        default: "checklist"
        }
    }

    var body: some View {
        let _ = appLanguage
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                    .foregroundStyle(CardPalette.accent).frame(width: 32, height: 32).background(CardPalette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(card.title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if card.component == "Progress" {
                    Text("\(card.completed) / \(card.labels.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if !card.summary.isEmpty { Text(card.summary).font(.subheadline).foregroundStyle(.secondary) }
            switch card.component {
            case "Progress": steps
            case "Data": chart
            case "Weather":
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(card.value(0)).font(.title.weight(.medium))
                    Text(card.value(1) + " – " + card.value(2)).font(.subheadline).foregroundStyle(.secondary)
                }.monospacedDigit()
            case "Delivery":
                if files.isEmpty {
                    Text(L10n.text("这条消息没有可用的附件原件。", "這則訊息沒有可用的附件原件。", "This message has no attachment originals available.")).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(files) { file in FileRow(file: file, thread: thread).padding(.horizontal,12).padding(.vertical,5).background(Brand.fill,in:RoundedRectangle(cornerRadius:14)) }
            default: decision
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .functionSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("a2ui-" + card.component)
        .onChange(of: card) { picked.removeAll() }
    }

    private var decision: some View {
        let selection = send == nil ? card.selected(next) : picked
        return VStack(spacing: 8) {
            ForEach(card.labels.indices, id: \.self) { i in
                let chosen = selection.contains(i)
                Button {
                    if card.multiple {
                        if !picked.insert(i).inserted { picked.remove(i) }
                    } else { picked = [i] }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: chosen ? (card.multiple ? "checkmark.square.fill" : "checkmark.circle.fill") : (card.multiple ? "square" : "circle"))
                            .foregroundStyle(chosen ? CardPalette.accent : Brand.ink.opacity(0.45))
                        Text(card.labels[i]).font(.subheadline).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 46)
                    .background(chosen ? CardPalette.accent.opacity(0.12) : Brand.fill, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(send == nil)
                .opacity(send == nil && !chosen ? 0.58 : 1)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("a2ui-option-\(i)")
            }
            if let send {
                Button { send(card.reply(picked)) } label: {
                    Label(L10n.text("发送", "傳送", "Send"), systemImage: "arrow.up.circle.fill").font(.subheadline.weight(.semibold))
                        .frame(minWidth: 64, minHeight: 44)
                }
                .buttonStyle(CardPrimary()).disabled(picked.isEmpty)
                .accessibilityIdentifier("a2ui-send")
            }
        }
    }

    @ViewBuilder private var steps: some View {
        meter(Double(card.completed) / Double(card.labels.count))
        ForEach(card.labels.indices, id: \.self) { i in
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(i < card.completed ? CardPalette.color("success") : Brand.fill)
                    if i < card.completed {
                        Image(systemName: "checkmark").foregroundStyle(Brand.paper).font(.caption.bold())
                    } else { Text(String(i + 1)).font(.caption.monospacedDigit()) }
                }.frame(width: 22, height: 22)
                Text(card.labels[i]).font(.subheadline.weight(i == card.completed ? .semibold : .regular))
                    .foregroundStyle(i > card.completed ? Brand.ink.opacity(0.62) : Brand.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(i < card.completed ? L10n.text("已完成", "已完成", "Done") : L10n.text("未完成", "未完成", "Not done"))
        }
    }

    private var chart: some View {
        let peak = card.values.map { abs($0) }.max() ?? 0
        return ForEach(card.labels.indices, id: \.self) { i in
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(card.labels[i]).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(card.value(i)).font(.subheadline.monospacedDigit().weight(.semibold))
                }
                meter(peak > 0 ? abs(card.values[i]) / peak : 0, negative: card.values[i] < 0)
            }.accessibilityElement(children: .combine)
        }
    }

    private func meter(_ fraction: Double, negative: Bool = false) -> some View {
        GeometryReader { geo in
            Capsule().fill(Brand.fill).overlay(alignment: .leading) {
                Capsule().fill(negative ? CardPalette.color("warning") : CardPalette.accent).frame(width: geo.size.width * fraction)
            }
        }.frame(height: 7).accessibilityHidden(true)
    }
}
