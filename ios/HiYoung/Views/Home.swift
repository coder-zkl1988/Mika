import SwiftUI

enum Starter: String, CaseIterable, Identifiable {
    case plan, file, ideas
    var id: Self { self }
    var title: String {
        switch self {
        case .plan: L10n.text("梳理今天的工作", "梳理今天的工作", "Plan today’s tasks")
        case .file: L10n.text("整理 PDF 摘要", "整理 PDF 摘要", "Summarize a PDF")
        case .ideas: L10n.text("起草一封邮件", "起草一封郵件", "Draft an email")
        }
    }
    var icon: String {
        switch self {
        case .plan: "checklist"
        case .file: "doc.text"
        case .ideas: "envelope"
        }
    }
    var prompt: String {
        switch self {
        case .plan: L10n.text("帮我把今天要做的事按优先级排好，并标出需要先确认的事项。\n", "幫我把今天要做的事按優先順序排好，並標出需要先確認的事項。\n", "Help me prioritize today's tasks and highlight items that need confirmation first.\n")
        case .file: L10n.text("请总结这份 PDF 的要点，列出关键结论和待办事项。", "請總結這份 PDF 的要點，列出關鍵結論與待辦事項。", "Summarize the key points, conclusions, and action items from this PDF.")
        case .ideas: L10n.text("帮我起草一封简短、得体的邮件。收件人和主要内容是：", "幫我起草一封簡短、得體的郵件。收件人與主要內容是：", "Draft a concise, polite email. Recipient and key points:")
        }
    }
}

struct HomeView: View {
    @Environment(AppStore.self) private var app
    let choose: (Starter) -> Void
    var showSuggestions = true
    var showingCard = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.appLanguage) private var appLanguage

    private static func greeting(_ hour: Int) -> String {
        switch hour {
        case 5..<11: L10n.text("早上好", "早安", "Good morning")
        case 11..<14: L10n.text("中午好", "午安", "Good afternoon")
        case 14..<18: L10n.text("下午好", "午安", "Good afternoon")
        case 18..<24: L10n.text("晚上好", "晚安", "Good evening")
        default: L10n.text("夜深了", "夜深了", "Good night")
        }
    }

    var body: some View {
        let _ = appLanguage
        let customTasks = (app.session == nil ? app.guest.tasks : app.enterprise.tasks) ?? []
        GeometryReader { proxy in
            if showingCard && (proxy.size.height < 200 || typeSize.isAccessibilitySize) {
                if proxy.size.height >= 54 {
                    HiMark(size: min(78, proxy.size.height * 0.65), animated: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                suggestions(in: proxy, customTasks: customTasks)
            }
        }
    }

    private func suggestions(in proxy: GeometryProxy, customTasks: [SavedTask]) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 12)
                HiMark(size: proxy.size.height < 430 ? 78 : 112, animated: true)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let hour = Calendar.current.component(.hour, from: context.date)
                    Text(L10n.text("\(Self.greeting(hour))，今天想做点什么？", "\(Self.greeting(hour))，今天想做點什麼？", "\(Self.greeting(hour)), what can I help with?"))
                        .font(.title2.weight(.semibold)).tracking(-0.35)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.76)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 18)
                if showSuggestions {
                    VStack(spacing: 10) {
                        ForEach(Starter.allCases) { item in
                            Button { choose(item) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.icon).font(.system(size: 17, weight: .regular))
                                        .foregroundStyle(.secondary).frame(width: 21)
                                    Text(item.title).font(.body).multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 17).padding(.vertical, 12).frame(minHeight: 50)
                                .background(Brand.paper)
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.hair, lineWidth: 1))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("starter.\(item.rawValue)")
                        }
                        if let firstCustom = customTasks.first {
                            Button {
                                if firstCustom.isTemplate {
                                    app.pendingTemplateTask = firstCustom
                                } else {
                                    app.draft.text = firstCustom.text
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "star").font(.system(size: 17, weight: .regular))
                                        .foregroundStyle(.secondary).frame(width: 21)
                                    Text(firstCustom.title).font(.body).multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 17).padding(.vertical, 12).frame(minHeight: 50)
                                .background(Brand.paper)
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Brand.hair, lineWidth: 1))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 344).padding(.top, 32)
                }
                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            .padding(.horizontal, 28)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
    }
}

struct SymbolButton: View {
    let symbol: String
    let label: String
    var pointSize: CGFloat = 19
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: pointSize, weight: .medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }
}
