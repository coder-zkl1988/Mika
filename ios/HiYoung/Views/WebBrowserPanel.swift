import QuickLook
import SwiftUI
import WebKit

struct WebCanvas: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private enum BrowserSheet: String, Identifiable, CaseIterable {
    case tabs, bookmarks, favorites, history, downloads, engine, privacy, ask
    var id: Self { self }
    var title: String {
        switch self {
        case .tabs: L10n.text("标签页", "標籤頁", "Tabs")
        case .bookmarks: L10n.text("书签", "書籤", "Bookmarks")
        case .favorites: L10n.text("常用网站", "常用網站", "Favorites")
        case .history: L10n.text("历史记录", "歷史記錄", "History")
        case .downloads: L10n.text("下载", "下載", "Downloads")
        case .engine: L10n.text("搜索引擎", "搜尋引擎", "Search engine")
        case .privacy: L10n.text("清除浏览数据", "清除瀏覽資料", "Clear browsing data")
        case .ask: L10n.text("询问新氧豌豆", "詢問新氧豌豆", "Ask WanDot")
        }
    }
    var icon: String {
        switch self {
        case .tabs: "square.on.square"
        case .bookmarks: "bookmark"
        case .favorites: "star"
        case .history: "clock.arrow.circlepath"
        case .downloads: "arrow.down.circle"
        case .engine: "magnifyingglass"
        case .privacy: "trash"
        case .ask: "sparkles"
        }
    }
}

struct WebBrowserPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.openURL) private var openURL
    let browser: WebBrowser
    @State private var input = ""
    @State private var siteInput = ""
    @State private var sheet: BrowserSheet?
    @FocusState private var editing: Bool
    private var hint: String { L10n.text("搜索或输入网址", "搜尋或輸入網址", "Search or enter an address") }

    var body: some View {
        @Bindable var browser = browser
        VStack(spacing: 0) {
            if let tab = browser.current {
                address(tab)
                if tab.loading { ProgressView().progressViewStyle(.linear) }
                ZStack {
                    if let web = tab.web { WebCanvas(view: web).id(ObjectIdentifier(web)) }
                    if tab.web == nil || editing { startPage(tab).background(Brand.paper) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let download = browser.lastDownload {
                    HStack {
                        Button {
                            sheet = .downloads
                            browser.lastDownload = nil
                        } label: {
                            Label(download.title, systemImage: "arrow.down.circle.fill").lineLimit(1)
                        }
                        Spacer()
                        Button {
                            browser.lastDownload = nil
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(L10n.text("关闭", "關閉", "Close"))
                    }.font(.subheadline).padding(.horizontal).frame(minHeight: 44).background(Brand.fill)
                } else if !browser.activeDownloads.isEmpty {
                    Button {
                        sheet = .downloads
                    } label: {
                        HStack {
                            ProgressView()
                            Text(L10n.text("正在下载", "正在下載", "Downloading"))
                        }.frame(minHeight: 44)
                    }
                }
                Divider()
                controls(tab)
            }
        }
        .onAppear {
            browser.visible = true
            browser.current?.restore()
        }
        .onDisappear {
            guard app.taskStage.source != .browser else {return}
            browser.visible = false
            browser.prompt?.resolve(nil)
            browser.prompt = nil
            browser.current?.web?.pauseAllMediaPlayback(completionHandler: nil)
        }
        .onChange(of: browser.prompt?.id) { siteInput = browser.prompt?.initial ?? "" }
        .alert(
            browser.prompt?.host ?? "",
            isPresented: Binding(get: { browser.prompt != nil }, set: { if !$0 { browser.prompt = nil } }),
            presenting: browser.prompt
        ) { request in
            if request.kind == .input { TextField("", text: $siteInput) }
            if request.kind != .notice { Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) { request.resolve(nil) } }
            Button(L10n.text("确定", "確定", "OK")) { request.resolve(siteInput) }
        } message: { request in
            Text(verbatim: request.message)
        }
        .onChange(of: browser.current?.link?.url, initial: true) {
            if !editing { input = browser.current?.link?.url.absoluteString ?? "" }
        }
        .onChange(of: editing) { if !editing { input = browser.current?.link?.url.absoluteString ?? "" } }
        .sheet(item: $sheet) { item in
            NavigationStack {
                Group {
                    if item == .ask, let tab = browser.current {
                        PageQuestion(tab: tab, browser: browser)
                    } else {
                        BrowserLibraryPanel(browser: browser, section: item)
                    }
                }
                .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("完成", "完成", "Done")) { sheet = nil } } }
            }
        }
        .alert(
            L10n.text("浏览器", "瀏覽器", "Browser"),
            isPresented: Binding(get: { browser.error != nil }, set: { if !$0 { browser.error = nil } })
        ) {
            Button(L10n.text("好", "好", "OK")) { browser.error = nil }
        } message: {
            Text(browser.error ?? "")
        }
        .confirmationDialog(
            L10n.text("离开浏览器打开其他应用？", "離開瀏覽器開啟其他應用程式？", "Open another app?"),
            isPresented: Binding(get: { browser.external != nil }, set: { if !$0 { browser.external = nil } }),
            titleVisibility: .visible, presenting: browser.external
        ) { url in
            Button(L10n.text("打开", "開啟", "Open")) { openURL(url) }
        } message: { url in
            Text(verbatim: String(url.absoluteString.prefix(256)))
        }
    }

    private func address(_ tab: WebTab) -> some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: tab.link?.url.scheme == "https" ? "lock" : "magnifyingglass").foregroundStyle(.secondary)
                TextField(hint, text: $input).focused($editing).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.webSearch).submitLabel(.go).accessibilityIdentifier("web.address")
                    .onSubmit { go(input, tab) }
                if editing {
                    Button {
                        input = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.accessibilityLabel(L10n.text("清空", "清除", "Clear"))
                } else if let web = tab.web {
                    Button {
                        if tab.loading { web.stopLoading() } else { web.reload() }
                    } label: {
                        Image(systemName: tab.loading ? "xmark" : "arrow.clockwise")
                    }
                    .accessibilityLabel(tab.loading ? L10n.text("停止", "停止", "Stop") : L10n.text("刷新", "重新整理", "Reload"))
                }
            }.padding(.horizontal, 14).frame(minHeight: 44).background(Brand.fill, in: Capsule())
            if editing { Button(L10n.text("取消", "取消", "Cancel")) { editing = false } }
        }.padding(.horizontal, 14).padding(.vertical, 8).foregroundStyle(Brand.ink)
    }

    private func go(_ value: String, _ tab: WebTab) {
        guard let url = browser.library.engine.resolve(value) else {
            browser.error = L10n.text(
                "请输入搜索词或有效的 HTTP、HTTPS 网址。", "請輸入搜尋詞或有效的 HTTP、HTTPS 網址。", "Enter a search term or HTTP(S) address.")
            return
        }
        editing = false
        tab.load(url)
    }

    private func startPage(_ tab: WebTab) -> some View {
        let searching = editing && !input.trimmed.isEmpty
        let pages = browser.library.history.filter {
            !searching || $0.title.localizedCaseInsensitiveContains(input)
                || $0.url.absoluteString.localizedCaseInsensitiveContains(input)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if searching {
                    Button {
                        go(input, tab)
                    } label: {
                        Label(input, systemImage: "arrow.up.right.circle").lineLimit(2)
                    }.accessibilityIdentifier("web.go")
                } else {
                    HStack {
                        Button {
                            sheet = .engine
                        } label: {
                            Label(browser.library.engine.name, systemImage: "magnifyingglass")
                        }
                        Spacer()
                        Button {
                            sheet = .favorites
                        } label: {
                            Label(BrowserSheet.favorites.title, systemImage: "plus.circle")
                        }
                    }.font(.subheadline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 16) {
                        ForEach(browser.library.favorites) { item in
                            Button {
                                go(item.url.absoluteString, tab)
                            } label: {
                                VStack {
                                    Text(String(item.title.prefix(1)).uppercased()).font(.title2.bold()).frame(
                                        width: 54, height: 54
                                    ).background(Brand.fill, in: RoundedRectangle(cornerRadius: 15))
                                    Text(item.title).font(.caption).lineLimit(1)
                                }
                            }
                        }
                    }
                    HStack {
                        Text(L10n.text("最近打开", "最近開啟", "Recently visited")).font(.headline)
                        Spacer()
                        Button(BrowserSheet.history.title) { sheet = .history }.font(.subheadline)
                    }
                }
                ForEach(Array(pages.prefix(searching ? 5 : 12))) { page in
                    Button {
                        go(page.url.absoluteString, tab)
                    } label: {
                        BrowserLinkRow(page: page)
                    }
                }
                if pages.isEmpty && !searching {
                    ContentUnavailableView(
                        hint, systemImage: "globe",
                        description: Text(
                            L10n.text(
                                "在网页下方点星光图标，可以询问当前页面。", "在網頁下方點星光圖示，可以詢問目前頁面。", "Tap the sparkles below a page to ask about it.")))
                }
            }.padding(20).foregroundStyle(Brand.ink)
        }.scrollDismissesKeyboard(.interactively)
    }

    private func controls(_ tab: WebTab) -> some View {
        HStack(spacing: 0) {
            Button {
                editing = false
                app.stopWindow()
                app.taskStage.show(.browser)
                app.live.show("browser",id:tab.id.uuidString,state:"running",app:app)
                app.panel = nil
            } label: {
                Image(systemName: "pip.enter").frame(maxWidth: .infinity)
            }.disabled(tab.web == nil).accessibilityLabel(L10n.text("小窗浏览", "小窗瀏覽", "Float over chat")).accessibilityIdentifier("web.float")
            Button {
                tab.web?.goBack()
            } label: {
                Image(systemName: "chevron.left").frame(maxWidth: .infinity)
            }.disabled(!tab.back).accessibilityLabel(L10n.text("后退", "返回", "Back"))
            Button {
                tab.web?.goForward()
            } label: {
                Image(systemName: "chevron.right").frame(maxWidth: .infinity)
            }.disabled(!tab.forward).accessibilityLabel(L10n.text("前进", "前進", "Forward"))
            Button {
                editing = false
                tab.home()
            } label: {
                Image(systemName: "house").frame(maxWidth: .infinity)
            }.accessibilityLabel(L10n.text("主页", "首頁", "Home"))
            Button {
                editing = false
                sheet = .ask
            } label: {
                Image(systemName: "sparkles").frame(maxWidth: .infinity)
            }.disabled(tab.link == nil || tab.loading).accessibilityLabel(BrowserSheet.ask.title).accessibilityIdentifier("web.ask")
            Button {
                editing = false
                sheet = .tabs
            } label: {
                Text(String(browser.tabs.count)).font(.caption.bold()).frame(width: 23, height: 23).overlay(
                    RoundedRectangle(cornerRadius: 6).stroke(lineWidth: 1.5)
                ).frame(maxWidth: .infinity)
            }.accessibilityLabel(BrowserSheet.tabs.title).accessibilityIdentifier("web.tabs")
            Menu {
                menu(tab)
            } label: {
                Image(systemName: "ellipsis.circle").frame(maxWidth: .infinity, minHeight: 44)
            }.accessibilityLabel(L10n.text("更多", "更多", "More")).accessibilityIdentifier("web.menu")
        }.font(.title3).buttonStyle(.plain).frame(minHeight: 52)
    }

    @ViewBuilder private func menu(_ tab: WebTab) -> some View {
        if let page = tab.link {
            let favorite = browser.library.favorites.contains { $0.url == page.url }
            let marked = browser.library.bookmarks.contains { $0.url == page.url }
            Section {
                ShareLink(item: page.url)
                Button(L10n.text("复制链接", "複製連結", "Copy link"), systemImage: "doc.on.doc") { UIPasteboard.general.url = page.url }
                Button(L10n.text("在外部打开", "在外部開啟", "Open externally"), systemImage: "safari") { openURL(page.url) }
                Button(L10n.text("页内查找", "頁內尋找", "Find on page"), systemImage: "text.magnifyingglass") {
                    tab.web?.findInteraction?.presentFindNavigator(showingReplace: false)
                }
                Button(
                    tab.desktop ? L10n.text("切回手机版", "切回手機版", "Mobile site") : L10n.text("桌面版网站", "桌面版網站", "Desktop site"),
                    systemImage: "desktopcomputer"
                ) {
                    let host = page.url.host()?.lowercased() ?? ""
                    if tab.desktop { browser.library.desktop.remove(host) } else { browser.library.desktop.insert(host) }
                    tab.web?.reload()
                }
                Button(
                    marked ? L10n.text("移除书签", "移除書籤", "Remove bookmark") : L10n.text("添加书签", "加入書籤", "Bookmark page"),
                    systemImage: marked ? "bookmark.fill" : "bookmark"
                ) {
                    if marked {
                        browser.library.bookmarks.removeAll { $0.url == page.url }
                    } else {
                        browser.library.bookmarks.insert(WebLink(title: page.title, url: page.url), at: 0)
                    }
                }.accessibilityIdentifier("web.bookmark")
                Button(
                    favorite ? L10n.text("移出常用网站", "移出常用網站", "Remove favorite") : L10n.text("加入常用网站", "加入常用網站", "Add favorite"),
                    systemImage: favorite ? "star.fill" : "star"
                ) {
                    if favorite {
                        browser.library.favorites.removeAll { $0.url == page.url }
                    } else {
                        browser.library.favorites.append(WebLink(title: page.title, url: page.url))
                    }
                }
            }
        }
        Section {
            ForEach(BrowserSheet.allCases.filter { ![.tabs, .ask].contains($0) }) { item in
                Button(item.title, systemImage: item.icon) {
                    editing = false
                    sheet = item
                }.accessibilityIdentifier("web." + item.rawValue)
            }
        }
    }
}

private struct BrowserLinkRow: View {
    let page: WebLink
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe").foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text(page.title).lineLimit(1)
                Text(page.url.host() ?? page.url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(page.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
        }.contentShape(Rectangle())
    }
}

private struct BrowserLibraryPanel: View {
    let browser: WebBrowser
    let section: BrowserSheet
    @Environment(\.dismiss) private var dismiss
    @State private var preview: URL?
    @State private var name = ""
    @State private var address = ""
    @State private var edit: WebLink?
    @State private var deleting: WebLink?
    @State private var confirm = false
    @State private var query = ""
    private var add: String { L10n.text("添加", "新增", "Add") }
    private var remove: String { L10n.text("删除", "刪除", "Delete") }
    private var engine: WebEngine { WebEngine(name: name.trimmed, template: address.trimmed) }
    private var links: [WebLink] {
        switch section {
        case .favorites: browser.library.favorites
        case .bookmarks: browser.library.bookmarks
        default: browser.library.history
        }
    }
    private var filtered: [WebLink] {
        links.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.url.absoluteString.localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        Group {
            switch section {
            case .tabs: tabs
            case .privacy: privacy
            case .downloads: downloads
            case .engine: engines
            default: collection
            }
        }
        .confirmationDialog(section.title, isPresented: $confirm, titleVisibility: .visible) {
            Button(L10n.text("确认清除", "確認清除", "Clear"), role: .destructive) {
                if section == .history {
                    browser.library.history = []
                } else {
                    Task {
                        await browser.clear(siteData: true)
                        dismiss()
                    }
                }
            }
        }
    }
    private var tabs: some View {
        List {
            Button(L10n.text("新建标签页", "新增標籤頁", "New tab"), systemImage: "plus") {
                browser.newTab()
                dismiss()
            }.accessibilityIdentifier("web.newTab")
            ForEach(browser.tabs) { tab in
                HStack {
                    Button {
                        browser.select(tab)
                        dismiss()
                    } label: {
                        Label(
                            tab.link?.title ?? L10n.text("起始页", "起始頁", "Start page"),
                            systemImage: tab === browser.current ? "checkmark.circle.fill" : "globe"
                        ).lineLimit(2)
                    }.buttonStyle(.plain)
                    Spacer()
                    Button {
                        browser.close(tab)
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless).accessibilityLabel(L10n.text("关闭标签页", "關閉標籤頁", "Close tab"))
                }
            }
        }
    }
    private var privacy: some View {
        Form {
            Button(L10n.text("清除缓存", "清除快取", "Clear cache")) {
                Task {
                    await browser.clear(siteData: false)
                    dismiss()
                }
            }
            Section {
                Button(L10n.text("清除网站数据", "清除網站資料", "Clear website data"), role: .destructive) { confirm = true }
            } footer: {
                Text(
                    L10n.text(
                        "关闭标签页并清除浏览历史、登录状态及缓存。书签、常用网站、下载和聊天记录会保留。", "關閉標籤頁並清除瀏覽歷史、登入狀態及快取。書籤、常用網站、下載和聊天記錄會保留。",
                        "Closes tabs and clears history, sign-ins and caches. Bookmarks, favorites, downloads and chats are kept."))
            }
        }
    }
    private var downloads: some View {
        List {
            ForEach(Array(browser.activeDownloads.keys), id: \.self) { id in
                HStack {
                    ProgressView()
                    Text(browser.activeDownloads[id] ?? "")
                    Spacer()
                    Button(L10n.text("取消", "取消", "Cancel")) { browser.cancel(id) }
                }
            }
            ForEach(browser.library.downloads) { page in
                let url = browser.localFile(page)
                HStack {
                    Button {
                        preview = url
                    } label: {
                        Label(page.title, systemImage: "doc").lineLimit(2)
                    }.buttonStyle(.plain)
                    Spacer()
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                }.swipeActions { Button(remove, role: .destructive) { deleting = page } }
            }
        }.quickLookPreview($preview)
            .overlay {
                if browser.library.downloads.isEmpty && browser.activeDownloads.isEmpty {
                    ContentUnavailableView(L10n.text("暂无下载", "暫無下載", "No downloads"), systemImage: "arrow.down.circle")
                }
            }
            .confirmationDialog(
                remove, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
            ) { page in
                Button(remove, role: .destructive) {
                    browser.deleteDownload(page)
                }
            } message: { page in
                Text(page.title)
            }
    }
    private var engines: some View {
        Form {
            ForEach(WebEngine.defaults + browser.library.custom) { item in
                Button {
                    browser.library.engine = item
                    dismiss()
                } label: {
                    HStack {
                        Text(item.name)
                        Spacer()
                        if browser.library.engine == item { Image(systemName: "checkmark") }
                    }
                }.swipeActions {
                    if browser.library.custom.contains(item) {
                        Button(remove, role: .destructive) {
                            if item == browser.library.engine { browser.library.engine = WebEngine.defaults[0] }
                            browser.library.custom.removeAll { $0.id == item.id }
                        }
                    }
                }
            }
            Section {
                TextField(L10n.text("名称", "名稱", "Name"), text: $name)
                TextField("https://example.com/?q={query}", text: $address).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(add) {
                    browser.library.custom.append(engine)
                    browser.library.engine = engine
                    dismiss()
                }
                .disabled(!engine.valid || (WebEngine.defaults + browser.library.custom).contains { $0.id == engine.id })
            } footer: {
                Text(
                    L10n.text(
                        "使用 HTTPS 地址，以 {query} 代表搜索词。", "使用 HTTPS 網址，以 {query} 代表搜尋詞。",
                        "Use an HTTPS URL with {query} for the search term."))
            }
        }
    }
    private var collection: some View {
        List {
            if section == .history, !links.isEmpty {
                Button(L10n.text("清空历史", "清空歷史", "Clear history"), role: .destructive) { confirm = true }
            }
            if section == .favorites {
                TextField(L10n.text("网站名称", "網站名稱", "Site name"), text: $name)
                TextField("https://", text: $address).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button(add) {
                    if let url = URL(string: address.trimmed), WebEngine.safe(url) {
                        browser.library.favorites.removeAll { $0.url == url }
                        browser.library.favorites.append(WebLink(title: name.trimmed, url: url))
                        name = ""
                        address = ""
                    }
                }.disabled(name.trimmed.isEmpty || URL(string: address.trimmed).map(WebEngine.safe) != true)
            }
            ForEach(filtered) { page in
                Button {
                    browser.current?.load(page.url)
                    dismiss()
                } label: {
                    BrowserLinkRow(page: page)
                }.buttonStyle(.plain)
                    .swipeActions {
                        Button(remove, role: .destructive) {
                            if section == .favorites {
                                browser.library.favorites.removeAll { $0.id == page.id }
                            } else if section == .history {
                                browser.library.history.removeAll { $0.id == page.id }
                            } else {
                                browser.library.bookmarks.removeAll { $0.id == page.id }
                            }
                        }
                        if section != .history {
                            Button(L10n.text("重命名", "重新命名", "Rename")) {
                                edit = page
                                name = page.title
                            }.tint(.blue)
                        }
                    }
                    .moveDisabled(!query.isEmpty || section == .history)
            }
            .onMove { source, destination in
                guard query.isEmpty else { return }
                if section == .favorites { browser.library.favorites.move(fromOffsets: source, toOffset: destination) }
                if section == .bookmarks { browser.library.bookmarks.move(fromOffsets: source, toOffset: destination) }
            }
            if filtered.isEmpty && section != .favorites {
                ContentUnavailableView(L10n.text("暂无记录", "暫無記錄", "No entries"), systemImage: section.icon)
            }
        }.searchable(text: $query)
            .alert(
                L10n.text("重命名", "重新命名", "Rename"), isPresented: Binding(get: { edit != nil }, set: { if !$0 { edit = nil } }),
                presenting: edit
            ) { page in
                TextField(page.title, text: $name)
                Button(L10n.text("保存", "儲存", "Save")) {
                    if let i = browser.library.bookmarks.firstIndex(where: { $0.id == page.id }) {
                        browser.library.bookmarks[i].title = name.trimmed
                    }
                    if let i = browser.library.favorites.firstIndex(where: { $0.id == page.id }) {
                        browser.library.favorites[i].title = name.trimmed
                    }
                    name = ""
                }.disabled(name.trimmed.isEmpty)
                Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) { name = "" }
            }
    }
}

private struct PageQuestion: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var tab: WebTab
    let browser: WebBrowser
    @State private var work: Task<Void, Never>?
    @State private var answer = ""
    @State private var problem: String?
    @State private var actionMode = false
    @State private var proposal: WebPageAction?
    private var previous: Conversation? { tab.askID.flatMap { browser.library.chats[$0] }.flatMap(app.conversation) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tab.link?.title ?? "").font(.headline)
                Picker(BrowserSheet.ask.title, selection: $actionMode) {
                    Text(L10n.text("网页问答", "網頁問答", "Ask")).tag(false)
                    Text(L10n.text("操作网页", "操作網頁", "Act on page")).tag(true)
                }.pickerStyle(.segmented).disabled(work != nil)
                if actionMode {
                    Text(
                        L10n.text(
                            "将页面控件名称和你的要求交给模型。每次仅建议一步，确认后才会点击或填写。请自行完成登录和支付。", "將頁面控制項名稱與你的要求交給模型。每次僅建議一步，確認後才會點擊或填寫。請自行完成登入和付款。",
                            "Your model receives control labels and your request. Review each click or text entry before it runs. Handle sign-ins and payments yourself."
                        )
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(
                        L10n.text(
                            "发送时会把页面正文或选中文字交给当前模型，并保存到对话。企业对话会同步。请勿发送私密内容。", "傳送時會將頁面正文或選取文字交給目前模型，並儲存到對話。企業對話會同步。請勿傳送私密內容。",
                            "Sending shares page text or the selection with your model and saves it in chat. Enterprise chats sync. Avoid private content."
                        )
                    ).font(.footnote).foregroundStyle(.secondary)
                    if !tab.selection.isEmpty {
                        Text(tab.selection).lineLimit(4).padding(12).background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))
                        Button(L10n.text("改用整页", "改用整頁", "Use full page")) { tab.selection = "" }
                    }
                }
                TextField(
                    actionMode
                        ? L10n.text("例如，点击下一页", "例如，點擊下一頁", "For example, click Next")
                        : L10n.text("针对这页提问", "針對此頁提問", "Ask about this page"), text: $tab.question, axis: .vertical
                ).lineLimit(2...6).textFieldStyle(.roundedBorder).accessibilityIdentifier("web.question").disabled(work != nil)
                if work != nil {
                    Button(L10n.text("停止", "停止", "Stop")) { work?.cancel() }
                } else {
                    Button(
                        actionMode ? L10n.text("预览操作", "預覽操作", "Preview action") : L10n.text("发送", "傳送", "Send"),
                        systemImage: "arrow.up.circle.fill"
                    ) { ask() }.buttonStyle(.borderedProminent).disabled(tab.question.trimmed.isEmpty).accessibilityIdentifier(
                        "web.send")
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if !actionMode, let previous {
                    Button(L10n.text("打开对话", "開啟對話", "Open chat"), systemImage: "bubble.left.and.bubble.right") {
                        app.open(previous.id)
                    }.disabled(work != nil).accessibilityIdentifier("web.openChat")
                }
                if !actionMode {
                    MarkdownText(markdown: answer.isEmpty ? previous?.lines.last?.body.text ?? "" : answer, streaming: work != nil)
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }.task { tab.selection = (try? await tab.text(selectionOnly: true)) ?? "" }
            .onDisappear { work?.cancel() }
            .alert(
                L10n.text("确认网页操作", "確認網頁操作", "Confirm action"),
                isPresented: Binding(get: { proposal != nil }, set: { if !$0 { proposal = nil } }), presenting: proposal
            ) { action in
                Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
                Button(L10n.text("执行", "執行", "Run")) {
                    work = Task {
                        defer { work = nil }
                        do {
                            try await tab.perform(action)
                            tab.question = ""
                            dismiss()
                        } catch {
                            problem = L10n.text("页面已变化，请重新预览。", "頁面已變更，請重新預覽。", "The page changed. Preview the action again.")
                        }
                    }
                }
            } message: { action in
                Text(verbatim: (action.url.host() ?? "") + "\n" + action.description)
            }
    }

    private func ask() {
        problem = nil
        answer = ""
        guard let page = tab.link, let key = tab.askID else { return }
        work = Task {
            defer { work = nil }
            do {
                if actionMode {
                    proposal = try await tab.propose(tab.question.trimmed, using: app)
                    return
                }
                let text = tab.selection.isEmpty ? try await tab.text(selectionOnly: false) : tab.selection
                guard key == tab.askID, tab.web?.url == page.url else { throw HiError.interrupted }
                let prompt = tab.question.trimmed + "\n\n[" + page.title + " · " + (page.url.host() ?? "") + "]\n" + text
                let result = try await app.answerExternal(title: page.title, text: prompt, threadID: previous?.id) { answer = $0 }
                browser.library.chats[key] = result.id
                answer = result.text
                tab.question = ""
            } catch { if !Task.isCancelled { problem = HiError.message(error) } }
        }
    }
}
