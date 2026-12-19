import SwiftUI

enum SidebarGeometry {
    static func width(_ available: CGFloat) -> CGFloat {
        min(max(0, available - 64), max(248, min(304, available * 0.74)))
    }
}

enum SearchArchiveFilter: String, CaseIterable, Identifiable {
    case all, active, archived
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: L10n.text("全部", "全部", "All")
        case .active: L10n.text("未归档", "未封存", "Active")
        case .archived: L10n.text("已归档", "已封存", "Archived")
        }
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
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var searchFilter: SearchArchiveFilter = .all
    @FocusState private var searching: Bool
    @AppStorage("drawer.more") private var more = false
    @State private var renaming: Conversation?
    @State private var title = ""
    @State private var deleting: Conversation?
    @State private var selecting = false
    @State private var selectedIDs = Set<String>()
    @State private var confirmBatchDelete = false
    @State private var expandedProjects = Set<String>()
    @State private var creatingProject = false
    @State private var newProjectName = ""

    private var filterMode: Bool { searching || !search.isEmpty }
    private var matches: [Conversation] {
        app.all.filter { thread in
            if filterMode {
                switch searchFilter {
                case .all: break
                case .active: if thread.archived { return false }
                case .archived: if !thread.archived { return false }
                }
            } else if thread.archived {
                return false
            }
            guard !search.trimmed.isEmpty else { return true }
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
                if selecting {
                    Button(L10n.text("取消", "取消", "Cancel")) {
                        selecting = false
                        selectedIDs.removeAll()
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 8)
                } else {
                    Button { app.newChat() } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Brand.paper).frame(width: 38, height: 38)
                            .background(Brand.ink, in: RoundedRectangle(cornerRadius: 12))
                            .frame(width: 48, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(L10n.text("新对话", "新對話", "New chat")).accessibilityIdentifier("drawer.new")
                }
            }
            .padding(.leading, 22).padding(.trailing, 12).frame(height: 64)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !filterMode && !selecting { actions }
                    if filterMode {
                        Picker("", selection: $searchFilter) {
                            ForEach(SearchArchiveFilter.allCases) { f in
                                Text(f.label).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 8)
                        .padding(.top, 8)

                        section(L10n.text("搜索结果", "搜尋結果", "Search results"), rows: matches)
                        if matches.isEmpty {
                            Text(L10n.text("没有找到相关对话", "沒有找到相關對話", "No matching chats"))
                                .font(.subheadline).foregroundStyle(.secondary).padding(.top, 42)
                        }
                    } else {
                        if !app.workspace.projects.isEmpty {
                            projectsSection
                        }
                        let rows = matches.filter { $0.projectID == nil || app.projectName(for: $0.projectID) == nil }
                        section(L10n.text("置顶", "置頂", "Pinned"), rows: rows.filter(\.pinned))
                        section(L10n.text("最近", "最近", "Recent"), rows: rows.filter { !$0.pinned })
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            if selecting {
                batchFooter
            } else {
                footer
            }
        }
        .background(Brand.paper.ignoresSafeArea())
        .alert(L10n.text("重命名", "重新命名", "Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L10n.text("对话名称", "對話名稱", "Chat name"), text: $title)
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("保存", "儲存", "Save")) { if let renaming { app.rename(renaming, title: title) } }.disabled(title.trimmed.isEmpty)
        }
        .alert(L10n.text("新建项目", "新增專案", "New Project"), isPresented: $creatingProject) {
            TextField(L10n.text("项目名称", "專案名稱", "Project name"), text: $newProjectName)
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("创建", "建立", "Create")) {
                if let created = app.createProject(name: newProjectName) {
                    expandedProjects.insert(created.id)
                }
            }
            .disabled(newProjectName.trimmed.isEmpty)
        }
        .alert(L10n.text("删除本机对话？", "刪除本機對話？", "Delete local chat?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) { if let deleting { app.deleteLocal(deleting) } }
        } message: { Text(L10n.text("这条本机记录及其应用内附件将被删除，已另存的文件会保留。", "這條本機記錄及其應用程式內附件將被刪除，已另存的檔案會保留。", "This local chat and its attachments will be deleted.")) }
        .alert(L10n.text("删除所选本机对话？", "刪除所選本機對話？", "Delete selected local chats?"), isPresented: $confirmBatchDelete) {
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                app.batchDeleteLocal(selectedIDs)
                selecting = false
                selectedIDs.removeAll()
            }
        } message: {
            let localCount = selectedIDs.filter { id in
                if let thread = app.conversation(id) {
                    return thread.remoteID == nil && app.generatingID != id
                }
                return false
            }.count
            Text(L10n.text(
                "将删除 \(localCount) 条仅保存在本机的对话及其应用内附件（已同步至云端的对话会保留）。",
                "將刪除 \(localCount) 條僅儲存在本機的對話及其應用程式內附件（已同步至雲端的對話會保留）。",
                "This deletes \(localCount) local-only chats and their attachments. Cloud-synced chats are kept."
            ))
        }
        .onChange(of: app.showDrawer) {
            if !app.showDrawer {
                search = ""
                searching = false
                selecting = false
                selectedIDs.removeAll()
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            DrawerAction(title: app.session?.name ?? L10n.text("登录企业账号", "登入企業帳號", "Sign in with Enterprise"), icon: "person.crop.circle",
                         value: app.session?.tenantName) { app.present(.account) }
                .accessibilityIdentifier("drawer.account")
            DrawerAction(title: L10n.text("模型配置", "模型設定", "Models"), icon: "cpu", value: app.model?.label) { app.present(.models) }
                .accessibilityIdentifier("drawer.models")
            DrawerAction(title: L10n.text("云端记录", "雲端記錄", "Cloud History"), icon: "icloud",
                         value: app.enterprise.pendingCount > 0 ? L10n.text("\(app.enterprise.pendingCount) 待同步", "\(app.enterprise.pendingCount) 待同步", "\(app.enterprise.pendingCount) pending") : nil) {
                app.present(.history)
            }
            DrawerAction(title: L10n.text("常用任务", "常用任務", "Saved Tasks"), icon: "star") { app.present(.saved) }
            DrawerAction(title: L10n.text("定时计划", "定時計畫", "Scheduled Plans"), icon: "clock") { app.present(.plans) }
            DrawerAction(title: L10n.text("文件", "檔案", "Files"), icon: "doc.text") { app.present(.files) }
            VStack(spacing: 0) {
                DrawerAction(title: L10n.text("更多", "更多", "More"), icon: "square.grid.2x2", expanded: more) {
                    withAnimation(.easeInOut(duration: 0.22)) { more.toggle() }
                }
                .accessibilityValue(more ? "已展开" : "已收起")
                if more {
                    DrawerAction(title: L10n.text("教它做事", "教它做事", "Teach"), icon: "hand.raised", nested: true) { app.present(.teach) }
                    DrawerAction(title: L10n.text("技能", "技能", "Skills"), icon: "wrench.and.screwdriver", nested: true) { app.present(.skills) }
                    DrawerAction(title: L10n.text("记忆", "記憶", "Memory"), icon: "book", nested: true) { app.present(.memory) }
                    DrawerAction(title: L10n.text("人格", "人格", "Persona"), icon: "person", nested: true) { app.present(.persona) }
                    DrawerAction(title: app.workspace.projects.isEmpty ? L10n.text("新建项目", "新增專案", "New project") : L10n.text("管理项目", "管理專案", "Projects"), icon: "folder.badge.plus", nested: true) {
                        if app.workspace.projects.isEmpty {
                            newProjectName = ""
                            creatingProject = true
                        } else {
                            app.present(.projects)
                        }
                    }
                    DrawerAction(title: L10n.text("已归档", "已封存", "Archived"), icon: "archivebox", nested: true) { app.present(.archived) }
                    DrawerAction(title: L10n.text("用量与上下文", "用量與上下文", "Usage & Context"), icon: "chart.bar", nested: true) { app.present(.usage) }
                    DrawerAction(title: L10n.text("关于\(AppName.displayName(for: appLanguage))", "關於\(AppName.displayName(for: appLanguage))", "About \(AppName.displayName(for: appLanguage))"), icon: "info.circle", nested: true) { app.present(.about) }
                }
            }
            .background(more ? Brand.fill : .clear, in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.top, 4)
    }

    private var projectsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(L10n.text("项目", "專案", "Projects")).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                Rectangle().fill(Brand.hair).frame(height: 0.5)
                Button {
                    newProjectName = ""
                    creatingProject = true
                } label: {
                    Image(systemName: "plus").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                .accessibilityLabel(L10n.text("新建项目", "新增專案", "New project"))
            }
            .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 6)

            ForEach(app.workspace.projects) { project in
                let projectThreads = matches.filter { $0.projectID == project.id }
                let expanded = expandedProjects.contains(project.id)
                HStack(spacing: 8) {
                    Button {
                        if expanded { expandedProjects.remove(project.id) } else { expandedProjects.insert(project.id) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: expanded ? "folder.fill" : "folder").font(.subheadline)
                            Text(project.name).font(.subheadline.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(projectThreads.count)").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10).frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        app.newChat(projectID: project.id)
                    } label: {
                        Image(systemName: "plus.circle").font(.subheadline).foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("在项目中新建对话", "在專案中新增對話", "New chat in project"))
                }
                if expanded {
                    ForEach(projectThreads) { item in
                        conversationRow(item, indented: true)
                    }
                }
            }
        }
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
                conversationRow(item)
            }
        }
    }

    private func conversationRow(_ item: Conversation, indented: Bool = false) -> some View {
        let isSelected = selectedIDs.contains(item.id)
        return Button {
            if selecting {
                if isSelected { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
            } else {
                app.open(item.id)
            }
        } label: {
            HStack(spacing: 8) {
                if selecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Brand.ink : .secondary)
                }
                if item.archived { Image(systemName: "archivebox").font(.caption) }
                if app.generatingID == item.id { Circle().fill(Brand.lime).frame(width: 7, height: 7) }
                Text(item.title).font(.subheadline.weight(app.activeID == item.id ? .medium : .regular))
                    .lineLimit(1).foregroundStyle(Brand.ink.opacity(0.86))
                Spacer(minLength: 0)
                Text(item.date, format: Calendar.current.isDateInToday(item.date) ? .dateTime.hour().minute() : .dateTime.month().day())
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.leading, indented ? 24 : 12)
            .padding(.trailing, 12)
            .frame(minHeight: 44)
            .background(app.activeID == item.id && !selecting ? Brand.fill : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(item.pinned ? L10n.text("取消置顶", "取消置頂", "Unpin") : L10n.text("置顶", "置頂", "Pin"), systemImage: "pin") {
                app.update(item) { $0.pinned.toggle() }
            }
            Button(item.archived ? L10n.text("取消归档", "取消封存", "Unarchive") : L10n.text("归档", "封存", "Archive"), systemImage: "archivebox") {
                app.update(item) { $0.archived.toggle() }
            }
            Button(L10n.text("重命名", "重新命名", "Rename"), systemImage: "pencil") { title = item.title; renaming = item }
            if !app.workspace.projects.isEmpty {
                Menu(L10n.text("移至项目", "移至專案", "Move to project"), systemImage: "folder") {
                    if item.projectID != nil {
                        Button(L10n.text("移出项目", "移出專案", "Remove from project")) { app.assignConversation(item.id, projectID: nil) }
                    }
                    ForEach(app.workspace.projects) { project in
                        Button(project.name) { app.assignConversation(item.id, projectID: project.id) }
                    }
                }
            }
            Button(L10n.text("多选", "多選", "Select multiple"), systemImage: "checkmark.circle") {
                selecting = true
                selectedIDs = [item.id]
            }
            if item.hasCloudCopy {
                Button(L10n.text("移除云端记录", "移除雲端記錄", "Remove cloud copy"), systemImage: "icloud.slash", role: .destructive) { app.selectionToRemove = item }
                    .disabled(app.generatingID == item.id)
            } else {
                if app.session != nil {
                    Button(L10n.text("同步到企业账号", "同步到企業帳號", "Sync to enterprise"), systemImage: "icloud.and.arrow.up") { app.selectionToUpload = item }
                }
                Button(L10n.text("删除本机记录", "刪除本機記錄", "Delete local"), systemImage: "trash", role: .destructive) { deleting = item }
                    .disabled(app.generatingID == item.id)
            }
        }
    }

    private var batchFooter: some View {
        HStack(spacing: 12) {
            Button(L10n.text("置顶", "置頂", "Pin")) {
                app.batchPin(selectedIDs, pinned: true)
                selecting = false; selectedIDs.removeAll()
            }
            .disabled(selectedIDs.isEmpty)

            Button(L10n.text("归档", "封存", "Archive")) {
                app.batchArchive(selectedIDs, archived: true)
                selecting = false; selectedIDs.removeAll()
            }
            .disabled(selectedIDs.isEmpty)

            if !app.workspace.projects.isEmpty {
                Menu(L10n.text("项目", "專案", "Project")) {
                    Button(L10n.text("移出项目", "移出專案", "None")) {
                        app.batchAssignProject(selectedIDs, projectID: nil)
                        selecting = false; selectedIDs.removeAll()
                    }
                    ForEach(app.workspace.projects) { p in
                        Button(p.name) {
                            app.batchAssignProject(selectedIDs, projectID: p.id)
                            selecting = false; selectedIDs.removeAll()
                        }
                    }
                }
                .disabled(selectedIDs.isEmpty)
            }

            Spacer()

            Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                confirmBatchDelete = true
            }
            .disabled(selectedIDs.isEmpty)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Brand.fill)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L10n.text("搜索对话", "搜尋對話", "Search chats"), text: $search).font(.subheadline).focused($searching)
                    .submitLabel(.search).autocorrectionDisabled().accessibilityIdentifier("historySearch")
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel(L10n.text("清空", "清除", "Clear"))
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            if filterMode {
                Button(L10n.text("取消", "取消", "Cancel")) { search = ""; searching = false }.padding(.horizontal, 4)
            } else {
                SymbolButton(symbol: "gearshape", label: L10n.text("设置", "設定", "Settings")) { app.present(.settings) }
                    .frame(width: 48, height: 48).background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}
