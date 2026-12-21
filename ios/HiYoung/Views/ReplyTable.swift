import SwiftUI

struct ReplyTable: View {
    let header: [AttributedString]
    let rows: [[AttributedString]]
    let alignment: [PresentationIntent.TableColumn.Alignment]
    let interactive: Bool
    let select: (ReplyTableRow) -> Void
    let expand: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var compactWidth: CGFloat = 84

    var body: some View {
        let wide = header.count > 2
        let longLabels = rows.contains { ($0.first?.characters.count ?? 0) > 9 }
        let stacked = typeSize.isAccessibilitySize
        let right = ReplyReading.isNumericColumn(rows, column: 1)
        VStack(alignment: .leading, spacing: 0) {
            if wide {
                Button(action: expand) {
                    HStack {
                        Text(L10n.text("共 \(header.count) 列", "共 \(header.count) 欄", "\(header.count) columns"))
                        Spacer()
                        Label(L10n.text("完整表格", "完整表格", "Full table"), systemImage: "arrow.up.left.and.arrow.down.right")
                    }.font(.footnote.weight(.medium)).padding(13).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("table.expand")
            }
            if !stacked {
                cells(header, longLabels: longLabels, right: right, heading: true)
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary).background(Brand.fill)
            }
            ForEach(rows.indices, id: \.self) { index in
                Rectangle().fill(Brand.hair).frame(height: 0.5).accessibilityHidden(true)
                let row = rows[index]
                Button { select(ReplyTableRow(index: index, header: header, row: row)) } label: {
                    Group {
                        if stacked {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(0..<min(2, row.count), id: \.self) { c in
                                    Text(header[c]).font(.caption).foregroundStyle(.secondary)
                                    Text(verbatim: String(row[c].characters)).font(.body)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        } else { cells(row, longLabels: longLabels, right: right, heading: false) }
                    }
                    .font(.subheadline).foregroundStyle(Brand.glyph).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!interactive).accessibilityIdentifier("table.row.\(index)")
            }
        }
        .background(Brand.paper).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Brand.hair))
    }

    private func side(_ column: Int, numeric: Bool) -> TextAlignment {
        if alignment.indices.contains(column) {
            if alignment[column] == .center { return .center }
            if alignment[column] == .right { return .trailing }
        }
        return numeric ? .trailing : .leading
    }

    private func cell(_ value: AttributedString, side: TextAlignment, width: CGFloat) -> some View {
        // Keep links in row details. A tap anywhere on the preview should select the row.
        Text(verbatim: String(value.characters)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(side)
            .frame(minWidth: 0, maxWidth: width, alignment: side == .center ? .center : side == .trailing ? .trailing : .leading)
    }

    private func cells(_ row: [AttributedString], longLabels: Bool, right: Bool, heading: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            cell(row[0], side: side(0, numeric: false), width: longLabels ? .infinity : compactWidth).fontWeight(.medium)
            cell(row[1], side: side(1, numeric: right), width: .infinity)
            if interactive {
                Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.tertiary)
                    .frame(width: 10, height: 20).opacity(heading ? 0 : 1).accessibilityHidden(true)
            }
        }
        .frame(minHeight: heading ? 20 : 28, alignment: .leading)
        .padding(.horizontal, 13).padding(.vertical, heading ? 8 : 11)
    }
}

struct ReplyRowSheet: View {
    let row: ReplyTableRow
    let quote: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(row.fields.indices, id: \.self) { i in
                        let field = row.fields[i]
                        VStack(alignment: .leading, spacing: 5) {
                            Text(field.label).font(.footnote).foregroundStyle(.secondary)
                            Text(field.value.characters.isEmpty ? AttributedString("—") : field.value)
                                .font(.body).lineSpacing(5).textSelection(.enabled)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button { quote(row.excerpt) } label: {
                    Label(L10n.text("引用这一行追问", "引用這一列追問", "Quote row and ask"), systemImage: "quote.bubble")
                        .font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                        .background(Brand.ink, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(Brand.paper)
                }.disabled(row.excerpt.isEmpty).accessibilityIdentifier("table.quote").padding(.horizontal, 18).padding(.bottom, 10)
            }
            .navigationTitle(L10n.text("行详情", "資料詳情", "Row details")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L10n.text("关闭", "關閉", "Close")) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
