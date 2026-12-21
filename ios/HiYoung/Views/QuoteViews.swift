import SwiftUI

private struct QuotedPassage: View {
    let quote: ChatQuote
    var focused = false

    var body: some View {
        Text(verbatim: quote.text)
            .font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                Capsule().fill(focused ? Brand.lime : Brand.ink.opacity(0.32)).frame(width: 3)
            }
            .accessibilityLabel((quote.from == .user
                ? L10n.text("引用你的话：", "引用你的話：", "Quoting you: ")
                : L10n.text("引用回复：", "引用回覆：", "Quoting the reply: ")) + quote.text)
    }
}

struct SentQuotes: View {
    let quotes: [ChatQuote]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(quotes.indices, id: \.self) { i in
                let item = quotes[i]
                VStack(alignment: .leading, spacing: 3) {
                    QuotedPassage(quote: item)
                    if !item.note.isEmpty {
                        Text(verbatim: item.note).font(.subheadline).padding(.leading, 10)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
    }
}

struct QuoteDraftView: View {
    @Binding var quotes: [ChatQuote]
    @FocusState private var focused: UUID?
    @ScaledMetric(relativeTo: .footnote) private var rowHeight: CGFloat = 56

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(quotes) { item in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 2) {
                                QuotedPassage(quote: item, focused: focused == item.id).lineLimit(1)
                                TextField(L10n.text("添加批注…", "加入批註…", "Add a note…"), text: note(for: item.id))
                                    .font(.subheadline).padding(.leading, 10).focused($focused, equals: item.id)
                                    .submitLabel(.done).accessibilityIdentifier("quote.note")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button { quotes.removeAll { $0.id == item.id } } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel(L10n.text("移除引用", "移除引用", "Remove quote"))
                            .accessibilityValue(String(item.text.prefix(50))).accessibilityIdentifier("quote.remove")
                        }
                        .frame(minHeight: rowHeight).id(item.id)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(156, rowHeight * CGFloat(min(2, quotes.count))))
            .onChange(of: quotes.last?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
        .padding(.leading, 4)
        Divider().padding(.horizontal, 12)
    }

    // A focused field can write back after deletion or a conversation switch.
    private func note(for id: UUID) -> Binding<String> {
        Binding(get: { quotes.first { $0.id == id }?.note ?? "" }, set: { value in
            if let index = quotes.firstIndex(where: { $0.id == id }) { quotes[index].note = value }
        })
    }
}

struct SwipeToQuote: ViewModifier {
    let quote: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag = Drag()
    private struct Drag {
        var distance: CGFloat = 0
        var ticked = false
        var vertical = false
    }
    private let threshold: CGFloat = 68

    private func distance(_ translation: CGSize) -> CGFloat {
        -translation.width > abs(translation.height) * 1.6 ? -translation.width : 0
    }

    func body(content: Content) -> some View {
        content
            .offset(x: reduceMotion ? 0 : -min(52, drag.distance * 0.7))
            .background(alignment: .trailing) {
                if drag.distance > 0 {
                    Image(systemName: "quote.bubble.fill").font(.subheadline)
                        .foregroundStyle(drag.distance >= threshold ? Color.black : Brand.ink)
                        .frame(width: 34, height: 34)
                        .background(drag.distance >= threshold ? Brand.lime : Brand.fill, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .animation(reduceMotion || drag.distance > 0 ? nil : .snappy(duration: 0.2), value: drag.distance)
            .simultaneousGesture(DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .updating($drag) { value, state, _ in
                    if abs(value.translation.height) > abs(value.translation.width) { state.vertical = true }
                    state.distance = state.vertical ? 0 : distance(value.translation)
                    if state.distance >= threshold { state.ticked = true }
                }
                .onEnded { value in
                    if !drag.vertical && distance(value.translation) >= threshold { quote() }
                })
            .sensoryFeedback(.selection, trigger: drag.ticked) { !$0 && $1 }
            .accessibilityAction(named: Text(L10n.text("引用回复", "引用回覆", "Quote reply")), quote)
    }
}

struct QuoteSelectionSheet: View {
    let text: String
    let quote: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected = ""

    var body: some View {
        NavigationStack {
            SelectablePassage(text: text, selected: $selected).padding(.horizontal, 14)
                .navigationTitle(L10n.text("选择文字", "選擇文字", "Select text"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.text("取消", "取消", "Cancel")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.text("引用并批注", "引用並批註", "Quote & annotate")) {
                            quote(selected)
                            dismiss()
                        }
                        .disabled(selected.trimmed.isEmpty).accessibilityIdentifier("quote.selection.add")
                    }
                }
        }
    }
}

// SwiftUI Text on iOS 17 doesn't expose the selection to the app.
private struct SelectablePassage: UIViewRepresentable {
    let text: String
    @Binding var selected: String

    func makeCoordinator() -> Coordinator { Coordinator(selected: $selected) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.text = text
        view.delegate = context.coordinator
        view.accessibilityIdentifier = "quote.selection.text"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}

    final class Coordinator: NSObject, UITextViewDelegate {
        private let selected: Binding<String>
        init(selected: Binding<String>) { self.selected = selected }

        func textViewDidChangeSelection(_ textView: UITextView) {
            selected.wrappedValue = textView.selectedTextRange.flatMap { textView.text(in: $0) } ?? ""
        }
    }
}
