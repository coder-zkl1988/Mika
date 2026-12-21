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
        case .active: L10n.text("未归档", "未歸檔", "Unarchived")
        case .archived: L10n.text("已归档", "已歸檔", "Archived")
        }
    }
}

private struct DrawerLabel: View {
    let title: String
    let icon: String
    var expanded: Bool?
    var value: String?
    var nested = false

    var body: some View {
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
                Text(value).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).layoutPriority(-1)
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
}

// The divider is part of the saved order. History belongs to the signed-in account
// and stays above these shortcuts, just as it does in Android's DrawerNavList.
enum DrawerShortcut: String, CaseIterable {
    case browser, saved, plans, files, more, teach, project

    static func order(_ stored: String, hasProjects: Bool) -> [Self] {
        let keys = stored.split(separator: ",").compactMap { Self(rawValue: String($0)) }
        var result = [Self]()
        let added = [Self.browser].filter { !keys.contains($0) }
        for key in (keys.contains(.more) ? added + keys : []) + allCases {
            if key == .project && hasProjects { continue }
            if !result.contains(key) { result.append(key) }
        }
        return result
    }

    func moved(in order: [Self], to index: Int) -> [Self] {
        guard self != .more, order.contains(self) else { return order }
        var rest = order.filter { $0 != self }
        rest.insert(self, at: max(0, min(rest.count, index)))
        return rest
    }

    var icon: String {
        switch self {
        case .browser: "globe"
        case .saved: "star"
        case .plans: "clock"
        case .more: "square.grid.2x2"
        case .files: "doc.text"
        case .teach: "hand.raised"
        case .project: "folder.badge.plus"
        }
    }

    var panel: Panel? {
        switch self {
        case .browser: .web
        case .saved: .saved
        case .plans: .plans
        case .files: .files
        case .teach: .teach
        case .project, .more: nil
        }
    }
}

private struct DrawerShortcuts: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("drawer.more") private var more = false
    @AppStorage("drawer.order") private var stored = ""
    @ScaledMetric(relativeTo: .subheadline) private var scaledHeight: CGFloat = 48
    @GestureState private var drag: (key: DrawerShortcut, dy: CGFloat)?
    let createProject: () -> Void

    private var height: CGFloat { max(48, scaledHeight) }
    private var order: [DrawerShortcut] { DrawerShortcut.order(stored, hasProjects: !app.workspace.projects.isEmpty) }
    private var expanded: Bool { more || drag != nil }

    private func moved(_ key: DrawerShortcut, by dy: CGFloat) -> [DrawerShortcut] {
        let start = order.firstIndex(of: key) ?? 0
        return key.moved(in: order, to: start + Int((dy / height).rounded()))
    }

    private func save(_ keys: [DrawerShortcut]) {
        stored = keys.map(\.rawValue).joined(separator: ",")
    }

    private func open(_ key: DrawerShortcut) {
        if let panel = key.panel { app.present(panel) }
        else if key == .project { createProject() }
    }

    private func reorder(_ key: DrawerShortcut) -> some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($drag) { value, state, _ in
                if case let .second(true, movement) = value {
                    state = (key, movement?.translation.height ?? 0)
                }
            }
            .onEnded { value in
                if case let .second(true, movement?) = value {
                    save(moved(key, by: movement.translation.height))
                }
            }
    }

    var body: some View {
        let _ = language
        let preview = drag.map { moved($0.key, by: $0.dy) } ?? order
        let divider = preview.firstIndex(of: .more) ?? 0
        let visible = expanded ? preview : Array(preview.prefix(divider + 1))
        VStack(spacing: 0) {
            ForEach(visible, id: \.self) { key in
                let index = preview.firstIndex(of: key) ?? 0
                let nested = index > divider
                if key == .more {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { more.toggle() }
                    } label: {
                        DrawerLabel(title: L10n.text("更多", "更多", "More"), icon: key.icon, expanded: expanded,
                                    value: expanded ? L10n.text("长按拖动排序", "長按拖動排序", "Long-press to reorder") : nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("drawer.more")
                    .accessibilityValue(expanded ? L10n.text("已展开", "已展開", "Expanded") : L10n.text("已收起", "已收合", "Collapsed"))
                    .frame(height: height)
                } else {
                    let active = drag?.key == key
                    let start = order.firstIndex(of: key) ?? index
                    let title = key.panel?.title ?? L10n.text("新建项目", "新增專案", "New project")
                    // A moving Button can still fire when released over its new frame.
                    // Recognize an actual tap independently of the long press and drag.
                    DrawerLabel(title: title, icon: key.icon, nested: nested)
                        .frame(height: height)
                        .background(active ? Brand.paper : .clear, in: RoundedRectangle(cornerRadius: 13))
                        .shadow(color: .black.opacity(active ? 0.14 : 0), radius: 6, y: 2)
                        .offset(y: active ? (drag?.dy ?? 0) + CGFloat(start - index) * height : 0)
                        .zIndex(active ? 1 : 0)
                        .onTapGesture { open(key) }
                        .simultaneousGesture(reorder(key))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { open(key) }
                        .accessibilityIdentifier("drawer." + key.rawValue)
                        .accessibilityActions {
                            if index > 0 {
                                Button(L10n.text("上移", "上移", "Move up")) { save(key.moved(in: order, to: index - 1)) }
                            }
                            if index + 1 < order.count {
                                Button(L10n.text("下移", "下移", "Move down")) { save(key.moved(in: order, to: index + 1)) }
                            }
                            Button(nested ? L10n.text("放到侧边栏", "放到側邊欄", "Show in sidebar") : L10n.text("从侧边栏移走", "從側邊欄移走", "Remove from sidebar")) {
                                save(key.moved(in: order, to: divider))
                            }
                        }
                }
            }
        }
        .background(alignment: .bottom) {
            if expanded {
                RoundedRectangle(cornerRadius: 16).fill(Brand.fill)
                    .frame(height: CGFloat(preview.count - divider) * height)
            }
        }
    }
}

struct ChatDrawer: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var search = ""
    @State private var searchFilter: SearchArchiveFilter = .all
    @FocusState private var searching: Bool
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
    private func searchResults(in threads: [Conversation]) -> [Conversation] {
        let query = search.trimmed
        return threads.filter { thread in
            switch searchFilter {
            case .all: break
            case .active: if thread.archived { return false }
            case .archived: if !thread.archived { return false }
            }
            return query.isEmpty || thread.title.localizedCaseInsensitiveContains(query) ||
                thread.lines.contains { $0.body.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        let _ = appLanguage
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
                    let threads = app.all
                    if !filterMode && !selecting { actions }
                    if filterMode {
                        let matches = searchResults(in: threads)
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
                        let active = threads.filter { !$0.archived }
                        let idle = active.filter { $0.id != app.generatingID }
                        section(L10n.text("进行中", "進行中", "Running"), rows: active.filter { $0.id == app.generatingID })
                        if !app.workspace.projects.isEmpty {
                            projectsSection(threads: idle)
                        }
                        let rows = idle.filter { $0.projectID == nil || app.projectName(for: $0.projectID) == nil }
                        section(L10n.text("置顶", "置頂", "Pinned"), rows: rows.filter(\.pinned))
                        section(L10n.text("最近", "最近", "Recent"), rows: rows.filter { !$0.pinned })
                        let archivedCount = threads.count - active.count
                        if !selecting && archivedCount > 0 {
                            Button { app.present(.archived) } label: {
                                DrawerLabel(title: L10n.text("归档", "歸檔", "Archive"), icon: "archivebox", value: String(archivedCount))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("drawer.archive")
                        }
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
        .alert(L10n.text("新建项目", "新增專案", "New project"), isPresented: $creatingProject) {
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
                searchFilter = .all
                searching = false
                selecting = false
                selectedIDs.removeAll()
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            if app.session != nil {
                Button { app.present(.history) } label: {
                    DrawerLabel(title: Panel.history.title, icon: "icloud",
                                 value: app.enterprise.pendingCount > 0 ? L10n.text("\(app.enterprise.pendingCount) 待同步", "\(app.enterprise.pendingCount) 待同步", "\(app.enterprise.pendingCount) pending") : nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("drawer.history")
            }
            DrawerShortcuts {
                newProjectName = ""
                creatingProject = true
            }
        }
        .padding(.top, 4)
    }

    private func projectsSection(threads: [Conversation]) -> some View {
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
                let projectThreads = threads.filter { $0.projectID == project.id }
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
                    if projectThreads.isEmpty {
                        Text(L10n.text("暂无对话", "暫無對話", "No chats yet")).font(.subheadline).foregroundStyle(.secondary)
                            .padding(.leading, 24).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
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
            Button(item.archived ? L10n.text("取消归档", "取消歸檔", "Unarchive") : L10n.text("归档", "歸檔", "Archive"), systemImage: "archivebox") {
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

            Button(L10n.text("归档", "歸檔", "Archive")) {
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
                        .accessibilityLabel(L10n.text("清空搜索", "清除搜尋", "Clear search"))
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            if filterMode {
                Button(L10n.text("取消", "取消", "Cancel")) { search = ""; searchFilter = .all; searching = false }.padding(.horizontal, 4)
            } else {
                SymbolButton(symbol: "gearshape", label: L10n.text("设置", "設定", "Settings")) { app.present(.settings) }
                    .frame(width: 48, height: 48).background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
    }
}
