import SwiftUI

enum Starter: String, CaseIterable, Identifiable {
    case plan, file, ideas
    var id: Self { self }
    var title: String {
        switch self {
        case .plan: "梳理今天的工作"
        case .file: "整理 PDF 摘要"
        case .ideas: "起草一封邮件"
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
        case .plan: "帮我把今天要做的事按优先级排好，并标出需要先确认的事项。\n"
        case .file: "请总结这份 PDF 的要点，列出关键结论和待办事项。"
        case .ideas: "帮我起草一封简短、得体的邮件。收件人和主要内容是："
        }
    }
}

struct HomeView: View {
    let choose: (Starter) -> Void
    var showSuggestions = true
    @Environment(\.dynamicTypeSize) private var typeSize
    private static func greeting(_ hour: Int) -> String {
        switch hour {
        case 5..<11: "早上好"
        case 11..<14: "中午好"
        case 14..<18: "下午好"
        case 18..<24: "晚上好"
        default: "夜深了"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    HiMark(size: proxy.size.height < 430 ? 78 : 112, animated: true)
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let hour = Calendar.current.component(.hour, from: context.date)
                        Text("\(Self.greeting(hour))，今天想做点什么？")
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
