import SwiftUI
import UserNotifications

/// Per-reply state is local to this device. No message content goes into preferences.
enum ReplyKey {
    static func make(_ thread: String, _ line: String) -> String { "reply." + (thread + "/" + line).fingerprint }
    static func bookmarked(_ thread: String, _ line: String) -> Bool {
        UserDefaults.standard.bool(forKey: make(thread, line) + ".saved")
    }
}

struct ReplyActions: View {
    let thread: String
    let lineID: String
    let text: String
    let plain: String
    let latest: Bool
    let allowSuggestions: Bool
    let quote: () -> Void
    let select: () -> Void
    @Environment(AppStore.self) private var app
    @State private var reading = ReplyReading(blocks: [])
    @State private var saved = false
    @State private var copied = false
    @State private var sheet: Panel?
    @State private var review: Date?
    @State private var checked = Set<Int>()
    enum Panel: Int, Identifiable { case links, checklist, reminder; var id: Int { rawValue } }
    private var key: String { ReplyKey.make(thread, lineID) }
    private var reminderKey: String { "wandot.review." + key }
    private var checklistTitle: String { L10n.text("核对清单", "核對清單", "Checklist") }
    private var linksTitle: String { L10n.text("查看依据", "查看依據", "Sources") }
    private var reminderTitle: String { L10n.text("提醒我复盘", "提醒我複盤", "Remind me") }
    private var hasChecks: Bool { !reading.checks.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if latest && allowSuggestions && hasChecks {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) { suggestions }
                    VStack(alignment: .leading, spacing: 6) { suggestions }
                }
            }
            if let review, review > Date() {
                HStack {
                    Label(review.formatted(date: .abbreviated, time: .shortened), systemImage: "bell.badge")
                    Button(L10n.text("撤销提醒", "撤銷提醒", "Undo reminder")) {
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderKey])
                        UserDefaults.standard.removeObject(forKey: reminderKey)
                        self.review = nil
                    }
                }.font(.footnote)
            }
            HStack(spacing: 1) {
                if !reading.sources.isEmpty {
                    Button { sheet = .links } label: {
                        ViewThatFits(in: .horizontal) {
                            Label(linksTitle, systemImage: "book").fixedSize()
                            Image(systemName: "book").accessibilityLabel(linksTitle)
                        }.font(.footnote).frame(minWidth: 40, minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("reply.sources")
                    Spacer(minLength: 2)
                }
                Button {
                    UIPasteboard.general.string = plain
                    copied = true
                } label: { icon(copied ? "checkmark" : "doc.on.doc") }
                    .accessibilityLabel(L10n.text("复制回复", "複製回覆", "Copy reply"))
                    .task(id: copied) {
                        guard copied else { return }
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        copied = false
                    }
                Button(action: quote) { icon("quote.bubble") }
                    .accessibilityLabel(L10n.text("引用回复", "引用回覆", "Quote reply"))
                Button {
                    saved.toggle()
                    UserDefaults.standard.set(saved, forKey: key + ".saved")
                } label: { icon(saved ? "bookmark.fill" : "bookmark") }
                    .accessibilityIdentifier("reply.bookmark")
                    .accessibilityLabel(saved ? L10n.text("取消收藏", "取消收藏", "Unsave") : L10n.text("收藏回复", "收藏回覆", "Save reply"))
                if latest {
                    Button { app.regenerateLastReply(threadID: thread) } label: { icon("arrow.clockwise") }
                        .accessibilityLabel(L10n.text("重新生成", "重新產生", "Regenerate"))
                }
                Menu {
                    if app.serviceEnabled("tts"), app.inEnterprise(thread) {
                        Button(serviceName("tts"), systemImage: "speaker.wave.2") { app.enterpriseAudio.read(plain, app: app) }
                            .disabled(app.enterpriseAudio.active)
                    }
                    ShareLink(item: plain) { Label(L10n.text("分享回复", "分享回覆", "Share reply"), systemImage: "square.and.arrow.up") }
                    Button(L10n.text("选择文字", "選擇文字", "Select text"), systemImage: "text.cursor", action: select)
                    if hasChecks { Button(checklistTitle, systemImage: "checklist") { sheet = .checklist } }
                    Button(reminderTitle, systemImage: "bell") { sheet = .reminder }
                } label: { icon("ellipsis") }.accessibilityLabel(L10n.text("更多操作", "更多操作", "More actions"))
            }
            .buttonStyle(.plain).foregroundStyle(.secondary).font(.subheadline)
            .opacity(latest || saved || !reading.sources.isEmpty ? 1 : 0.8)
        }
        .task(id: text) {
            saved = ReplyKey.bookmarked(thread, lineID)
            checked = Set(UserDefaults.standard.array(forKey: key + ".checks") as? [Int] ?? [])
            review = UserDefaults.standard.object(forKey: reminderKey) as? Date
            let source = text
            let value = await Task.detached(priority: .userInitiated) {
                ReplyReading(blocks: MarkdownParser.parse(source))
            }.value
            if !Task.isCancelled { reading = value }
        }
        .sheet(item: $sheet) { panel in
            switch panel {
            case .links:
                NavigationStack {
                    List(reading.sources) { ref in
                        Link(destination: ref.url) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: ref.title).foregroundStyle(Brand.ink)
                                Text(verbatim: ref.url.host ?? "").foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                    .navigationTitle(linksTitle).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(L10n.text("完成", "完成", "Done")) { sheet = nil } }
                }.presentationDetents([.medium, .large])
            case .checklist:
                NavigationStack {
                    List {
                        Section {
                            ForEach(reading.checks.indices, id: \.self) { index in
                                Button {
                                    if !checked.insert(index).inserted { checked.remove(index) }
                                    UserDefaults.standard.set(checked.sorted(), forKey: key + ".checks")
                                } label: {
                                    Label(reading.checks[index], systemImage: checked.contains(index) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(checked.contains(index) ? .secondary : .primary)
                                }.accessibilityIdentifier("check.\(index)")
                            }
                        } header: { Text("\(checked.count) / \(reading.checks.count)") }
                    }.navigationTitle(checklistTitle).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(L10n.text("完成", "完成", "Done")) { sheet = nil } }
                }.presentationDetents([.medium, .large])
            case .reminder:
                ReviewReminder(thread: thread, identifier: reminderKey, summary: reading.summary.isEmpty ? String(plain.trimmed.prefix(96)) : reading.summary) { date in
                    review = date
                    sheet = nil
                }
            }
        }
    }

    private func icon(_ systemName: String) -> some View {
        Image(systemName: systemName).frame(minWidth: 42, minHeight: 44).contentShape(Rectangle())
    }

    @ViewBuilder private var suggestions: some View {
        Button { sheet = .checklist } label: { Label(checklistTitle, systemImage: "checklist") }
            .accessibilityIdentifier("reply.checklist").modifier(SuggestionStyle())
        Button { sheet = .reminder } label: { Label(reminderTitle, systemImage: "calendar") }
            .accessibilityIdentifier("reply.reminder").modifier(SuggestionStyle())
    }
}

private struct SuggestionStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(.plain).font(.subheadline).padding(.horizontal, 13).frame(minHeight: 39)
            .overlay(Capsule().strokeBorder(Brand.hair)).contentShape(Capsule()).fixedSize(horizontal: true, vertical: false)
    }
}

private struct ReviewReminder: View {
    let thread: String
    let identifier: String
    let summary: String
    let onSave: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var app
    @State private var dates = ReplyReading.reviewDates(now: .now)
    @State private var selected = 0
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(verbatim: summary).lineLimit(3) }
                Section {
                    ForEach(dates.indices, id: \.self) { i in
                        Button { selected = i } label: {
                            HStack {
                                Text(dates[i].formatted(date: .abbreviated, time: .shortened))
                                Spacer()
                                if i == selected { Image(systemName: "checkmark") }
                            }
                        }.foregroundStyle(Brand.ink)
                    }
                } footer: { Text(L10n.text("仅在本机通知，点按打开本对话。", "僅在本機通知，點按打開本對話。", "A local notification opens this chat.")) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(L10n.text("设置复盘提醒", "設定複盤提醒", "Review reminder")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("确认提醒", "確認提醒", "Confirm")) { Task { await schedule() } }
                        .disabled(saving || !dates.indices.contains(selected)).accessibilityIdentifier("review.confirm")
                }
            }
        }.interactiveDismissDisabled(saving).presentationDetents([.medium, .large])
    }

    private func schedule() async {
        guard !saving, dates.indices.contains(selected) else { return }
        let date = dates[selected]
        saving = true
        defer { saving = false }
        guard await PlanScheduler.shared.requestPermissionIfNeeded() else {
            error = L10n.text("请在系统设置中开启通知后重试。", "請在系統設定中開啟通知後重試。", "Enable notifications in Settings and try again.")
            return
        }
        guard date > Date(), app.currentID == thread else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.text("复盘提醒", "複盤提醒", "Review reminder")
        content.body = L10n.text("点按查看之前的回复。", "點按查看先前的回覆。", "Tap to revisit your conversation.")
        content.sound = .default
        content.userInfo = ["reviewThread": thread, "owner": app.session?.owner ?? "guest"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: date), repeats: false)
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            UserDefaults.standard.set(date, forKey: identifier)
            onSave(date)
        } catch { self.error = L10n.text("提醒未保存，请重试。", "提醒未儲存，請重試。", "Could not save reminder. Try again.") }
    }
}
