import Charts
import SwiftUI

enum UsageRangeOption: String, CaseIterable, Identifiable {
    case h24, d7, d30, d90, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .h24: "24h"
        case .d7: L10n.text("7天", "7天", "7d")
        case .d30: L10n.text("30天", "30天", "30d")
        case .d90: L10n.text("90天", "90天", "90d")
        case .custom: L10n.text("自定义", "自訂", "Custom")
        }
    }
}

private struct UsageChartBucket: Identifiable {
    let id: String
    let label: String
    let total: Int
}

private struct UsageModelRank: Identifiable {
    let id: String
    let model: String
    let provider: String
    let input: Int
    let output: Int
    let requests: Int
    var total: Int { input + output }
}

struct UsagePanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.colorScheme) private var colorScheme
    @State private var scopeTab = 0
    @State private var range: UsageRangeOption = .d7
    @State private var customFrom = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var customTo = Date()

    var body: some View {
        let _ = appLanguage
        Form {
            Section {
                Picker("", selection: $scopeTab) {
                    Text(L10n.text("本次对话", "本次對話", "This chat")).tag(0)
                    Text(L10n.text("全局用量", "全域用量", "Global")).tag(1)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)

            if scopeTab == 0 {
                conversationSection
            } else {
                globalSection
            }
        }
    }

    @ViewBuilder
    private var conversationSection: some View {
        Section(L10n.text("本次对话", "本次對話", "Conversation")) {
            LabeledContent(L10n.text("模型", "模型", "Model"), value: app.current?.model ?? app.model?.label ?? L10n.text("未配置", "未設定", "Not set"))
            LabeledContent(L10n.text("消息", "訊息", "Messages"), value: "\(app.current?.lines.count ?? 0)")
            LabeledContent(L10n.text("附件", "附件", "Attachments"), value: "\(app.current?.files.count ?? 0)")
            if let size = app.model?.contextWindow {
                LabeledContent(L10n.text("模型上下文", "模型上下文", "Context window"), value: "\(size.formatted()) tokens")
                if let lastIn = app.current?.lastUsage?.input, size > 0 {
                    let ratio = min(1.0, Double(lastIn) / Double(size))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L10n.text("最近请求上下文占用", "最近請求上下文佔用", "Last request context"))
                            Spacer()
                            Text("\(Int(ratio * 100))%").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        ProgressView(value: ratio)
                    }
                    .padding(.vertical, 4)
                }
            }
        }

        Section(L10n.text("对话累计 Token", "對話累計 Token", "Conversation total")) {
            if let total = app.current?.totalUsage {
                LabeledContent(L10n.text("合计", "合計", "Total"), value: total.total.formatted())
                LabeledContent(L10n.text("输入 Token", "輸入 Token", "Input"), value: total.input.formatted())
                LabeledContent(L10n.text("输出 Token", "輸出 Token", "Output"), value: total.output.formatted())
            } else {
                Text(L10n.text("暂无累计记录", "暫無累計記錄", "No cumulative usage yet")).foregroundStyle(.secondary)
            }
        }

        Section(L10n.text("最近一次模型请求", "最近一次模型請求", "Latest request")) {
            if let usage = app.current?.lastUsage {
                LabeledContent(L10n.text("输入 Token", "輸入 Token", "Input tokens"), value: usage.input.formatted())
                LabeledContent(L10n.text("输出 Token", "輸出 Token", "Output tokens"), value: usage.output.formatted())
            } else {
                Text(L10n.text("暂无服务端用量数据", "暫無伺服器端用量資料", "No server usage yet")).foregroundStyle(.secondary)
            }
        }
        Section { NavigationLink(L10n.text("模型配置", "模型設定", "Model settings"), value: Panel.models) }
    }

    @ViewBuilder
    private var globalSection: some View {
        let records = filteredRecords()
        let totalIn = records.reduce(0) { $0 + $1.input }
        let totalOut = records.reduce(0) { $0 + $1.output }
        let totalAll = totalIn + totalOut
        let buckets = makeBuckets(records)
        let ranks = makeRanks(records)

        Section {
            Picker("", selection: $range) {
                ForEach(UsageRangeOption.allCases) { opt in
                    Text(opt.label).tag(opt)
                }
            }
            .pickerStyle(.segmented)

            if range == .custom {
                DatePicker(L10n.text("开始", "開始", "From"), selection: $customFrom, displayedComponents: .date)
                DatePicker(L10n.text("结束", "結束", "To"), selection: $customTo, in: customFrom..., displayedComponents: .date)
            }
        }

        Section(L10n.text("总览", "總覽", "Summary")) {
            LabeledContent(L10n.text("总 Token", "總 Token", "Total tokens"), value: compactTokens(totalAll))
            LabeledContent(L10n.text("输入 / 输出", "輸入 / 輸出", "Input / Output"), value: "\(compactTokens(totalIn)) / \(compactTokens(totalOut))")
            LabeledContent(L10n.text("请求次数", "請求次數", "Requests"), value: "\(records.count)")
        }

        if !buckets.isEmpty {
            Section(L10n.text("趋势分布", "趨勢分佈", "Trend")) {
                Chart(buckets) { item in
                    BarMark(
                        x: .value("Time", item.label),
                        y: .value("Tokens", item.total)
                    )
                    .foregroundStyle(Brand.accent(for: themeAccent, colorScheme: colorScheme))
                    .cornerRadius(4)
                }
                .frame(height: 170)
                .padding(.vertical, 6)
            }
        }

        Section(L10n.text("按模型排行", "按模型排行", "By model")) {
            if ranks.isEmpty {
                Text(L10n.text("所选时段内暂无用量记录", "所選時段內暫無用量記錄", "No usage in selected range")).foregroundStyle(.secondary)
            } else {
                ForEach(ranks) { item in
                    let share = totalAll > 0 ? Double(item.total) / Double(totalAll) : 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(item.model).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(compactTokens(item.total)).font(.subheadline.monospacedDigit())
                        }
                        ProgressView(value: share)
                        Text("\(item.provider) · \(item.requests) \(L10n.text("次", "次", "req")) · \(Int(share * 100))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func filteredRecords() -> [UsageRecord] {
        let now = Date()
        let start: Date
        let end: Date
        switch range {
        case .h24:
            start = now.addingTimeInterval(-24 * 3600); end = now
        case .d7:
            start = now.addingTimeInterval(-7 * 24 * 3600); end = now
        case .d30:
            start = now.addingTimeInterval(-30 * 24 * 3600); end = now
        case .d90:
            start = now.addingTimeInterval(-90 * 24 * 3600); end = now
        case .custom:
            start = Calendar.current.startOfDay(for: customFrom)
            end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: customTo)) ?? now
        }
        return app.workspace.usageLedger.filter { $0.timestamp >= start && $0.timestamp <= end }
    }

    private func makeBuckets(_ records: [UsageRecord]) -> [UsageChartBucket] {
        guard !records.isEmpty else { return [] }
        let cal = Calendar.current
        if range == .h24 {
            let grouped = Dictionary(grouping: records) { record -> Date in
                let comps = cal.dateComponents([.year, .month, .day, .hour], from: record.timestamp)
                return cal.date(from: comps) ?? record.timestamp
            }
            return grouped.keys.sorted().map { hourDate in
                let total = (grouped[hourDate] ?? []).reduce(0) { $0 + $1.total }
                let hour = cal.component(.hour, from: hourDate)
                return UsageChartBucket(id: "\(Int(hourDate.timeIntervalSince1970))", label: String(format: "%02d", hour), total: total)
            }
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd"
        let grouped = Dictionary(grouping: records) { record in
            cal.startOfDay(for: record.timestamp)
        }
        return grouped.keys.sorted().suffix(14).map { day in
            let total = (grouped[day] ?? []).reduce(0) { $0 + $1.total }
            return UsageChartBucket(id: fmt.string(from: day), label: fmt.string(from: day), total: total)
        }
    }

    private func makeRanks(_ records: [UsageRecord]) -> [UsageModelRank] {
        let grouped = Dictionary(grouping: records) { "\($0.provider)\n\($0.model)" }
        return grouped.map { key, rows in
            let first = rows[0]
            return UsageModelRank(
                id: key,
                model: first.model,
                provider: first.provider,
                input: rows.reduce(0) { $0 + $1.input },
                output: rows.reduce(0) { $0 + $1.output },
                requests: rows.count
            )
        }
        .sorted { $0.total > $1.total }
    }

    private func compactTokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000) }
        return "\(count)"
    }
}
