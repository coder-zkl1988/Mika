import SwiftUI

enum SidebarGeometry {
    static func width(_ available: CGFloat) -> CGFloat {
        min(max(0, available - 64), max(248, min(304, available * 0.74)))
    }
}

private struct DrawerAction: View {
    let title: String
    let icon: String
    var expanded: Bool?
    var value: String?
    var nested = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(expanded == true ? Brand.paper : Brand.ink.opacity(0.85))
                    .background(expanded == true ? Brand.ink : (nested ? Brand.paper : Brand.fill),
                                in: RoundedRectangle(cornerRadius: 10))
                Text(title).font(.system(.subheadline, design: .default, weight: .medium))
                    .lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let value {
                    Text(value).font(.caption2).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 78)
                }
                if let expanded {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 48)
            .padding(.leading, 6).padding(.trailing, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ChatDrawer: View {
    @Environment(AppStore.self) private var app
    @State private var search = ""
    @FocusState private var searching: Bool
    @AppStorage("drawer.more") private var more = false
    @State private var renaming: Conversation?
    @State private var title = ""
    @State private var deleting: Conversation?

    private var filterMode: Bool { searching || !search.isEmpty }
    private var matches: [Conversation] {
        app.all.filter { thread in
            guard !search.trimmed.isEmpty else { return !thread.archived }
            return thread.title.localizedCaseInsensitiveContains(search.trimmed) ||
                thread.lines.contains { $0.body.text.localizedCaseInsensitiveContains(search.trimmed) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    Wordmark(height: 24, drawer: true)
                    Wordmark(height: 22, drawer: true)
                    Wordmark(height: 19, drawer: true)
                    Wordmark(height: 16, drawer: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { app.newChat() } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Brand.paper).frame(width: 38, height: 38)
                        .background(Brand.ink, in: RoundedRectangle(cornerRadius: 12))
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("新对话").accessibilityIdentifier("drawer.new")
            }
            .padding(.leading, 22).padding(.trailing, 12).frame(height: 64)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !filterMode { actions }
                    if filterMode {
                        section("搜索结果", rows: matches)
                        if matches.isEmpty {
                            Text("没有找到相关对话").font(.subheadline).foregroundStyle(.secondary).padding(.top, 42)
                        }
                    } else {
                        let rows = matches
                        section("置顶", rows: rows.filter(\.pinned))
                        section("最近", rows: rows.filter { !$0.pinned })
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .background(Brand.paper.ignoresSafeArea())
        .alert("重命名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("对话名称", text: $title)
            Button("取消", role: .cancel) {}
            Button("保存") { if let renaming { app.rename(renaming, title: title) } }.disabled(title.trimmed.isEmpty)
        }
        .alert("删除本机对话？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { if let deleting { app.deleteLocal(deleting) } }
        } message: { Text("这条本机记录及其应用内附件将被删除，已另存的文件会保留。") }
        .onChange(of: app.showDrawer) { if !app.showDrawer { search = ""; searching = false } }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            DrawerAction(title: app.session?.name ?? "登录企业账号", icon: "person.crop.circle",
                         value: app.session?.tenantName) { app.present(.account) }
                .accessibilityIdentifier("drawer.account")
            DrawerAction(title: "模型配置", icon: "cpu", value: app.model?.label) { app.present(.models) }
                .accessibilityIdentifier("drawer.models")
            DrawerAction(title: "云端记录", icon: "icloud", value: app.enterprise.pendingCount > 0 ? "\(app.enterprise.pendingCount) 待同步" : nil) {
                app.present(.history)
            }
            DrawerAction(title: "常用任务", icon: "star") { app.present(.saved) }
            DrawerAction(title: "文件", icon: "doc.text") { app.present(.files) }
            VStack(spacing: 0) {
                DrawerAction(title: "更多", icon: "square.grid.2x2", expanded: more) {
                    withAnimation(.easeInOut(duration: 0.22)) { more.toggle() }
                }
                .accessibilityValue(more ? "已展开" : "已收起")
                if more {
                    DrawerAction(title: "已归档", icon: "archivebox", nested: true) { app.present(.archived) }
                    DrawerAction(title: "用量与上下文", icon: "chart.bar", nested: true) { app.present(.usage) }
                    DrawerAction(title: "关于 iYoung", icon: "info.circle", nested: true) { app.present(.about) }
                }
            }
            .background(more ? Brand.fill : .clear, in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func section(_ name: String, rows: [Conversation]) -> some View {
        if !rows.isEmpty {
            HStack(spacing: 12) {
                Text(name).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                Rectangle().fill(Brand.hair).frame(height: 0.5)
            }
            .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 6)
            ForEach(rows) { item in
                Button { app.open(item.id) } label: {
                    HStack(spacing: 8) {
                        if item.archived { Image(systemName: "archivebox").font(.caption) }
                        if app.generatingID == item.id { Circle().fill(Brand.lime).frame(width: 7, height: 7) }
                        Text(item.title).font(.subheadline.weight(app.activeID == item.id ? .medium : .regular))
                            .lineLimit(1).foregroundStyle(Brand.ink.opacity(0.86))
                        Spacer(minLength: 0)
                        Text(item.date, format: Calendar.current.isDateInToday(item.date) ? .dateTime.hour().minute() : .dateTime.month().day())
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(app.activeID == item.id ? Brand.fill : .clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(item.pinned ? "取消置顶" : "置顶", systemImage: "pin") { app.update(item) { $0.pinned.toggle() } }
                    Button(item.archived ? "取消归档" : "归档", systemImage: "archivebox") { app.update(item) { $0.archived.toggle() } }
                    Button("重命名", systemImage: "pencil") { title = item.title; renaming = item }
                    if item.hasCloudCopy {
                        Button("移除云端记录", systemImage: "icloud.slash", role: .destructive) { app.selectionToRemove = item }
                            .disabled(app.generatingID == item.id)
                    } else {
                        if app.session != nil {
                            Button("同步到企业账号", systemImage: "icloud.and.arrow.up") { app.selectionToUpload = item }
                        }
                        Button("删除本机记录", systemImage: "trash", role: .destructive) { deleting = item }
                            .disabled(app.generatingID == item.id)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索对话", text: $search).font(.subheadline).focused($searching)
                    .submitLabel(.search).autocorrectionDisabled().accessibilityIdentifier("historySearch")
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("清空")
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            if filterMode {
                Button("取消") { search = ""; searching = false }.padding(.horizontal, 4)
            } else {
                SymbolButton(symbol: "gearshape", label: "设置") { app.present(.settings) }
                    .frame(width: 48, height: 48).background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}
