import Foundation

enum ItemKind: String, Codable, CaseIterable, Identifiable {
    case editor, ghostty, chromeWindow = "chrome-window", zotero, url, shell
    var id: String { rawValue }

    var sectionTitle: String {
        switch self {
        case .editor: "编辑器"
        case .ghostty: "终端"
        case .chromeWindow: "网页"
        case .zotero: "论文"
        case .url: "链接"
        case .shell: "命令"
        }
    }
    var symbol: String {
        switch self {
        case .editor: "chevron.left.forwardslash.chevron.right"
        case .ghostty: "terminal"
        case .chromeWindow: "globe"
        case .zotero: "doc.text"
        case .url: "link"
        case .shell: "command"
        }
    }
    static let displayOrder: [ItemKind] = [.editor, .ghostty, .chromeWindow, .zotero, .url]   // .shell 仍可解析旧配置，但不再展示
}

struct Item: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: ItemKind
    var title: String
    var tabs: [String]? = nil
    var tabTitles: [String]? = nil   // 与 tabs 一一对应的页面标题（引入时记录）
    var app: String? = nil
    var remote: String? = nil
    var path: String? = nil
    var key: String? = nil
    var page: Int? = nil
    var url: String? = nil
    var cmd: String? = nil
    var cwd: String? = nil

    enum CodingKeys: String, CodingKey { case kind, title, tabs, tabTitles, app, remote, path, key, page, url, cmd, cwd }

    /// 一行灰色小字，说明这个条目指向哪里
    // MARK: 标签操作（chrome-window）

    /// 让 tabTitles 与 tabs 一一对齐，缺的补空串
    mutating func alignTitles() {
        let n = tabs?.count ?? 0
        var t = tabTitles ?? []
        if t.count > n { t = Array(t.prefix(n)) }
        while t.count < n { t.append("") }
        tabTitles = n == 0 ? nil : t
    }
    mutating func removeTab(_ i: Int) {
        alignTitles()
        guard tabs?.indices.contains(i) == true else { return }
        tabs?.remove(at: i); tabTitles?.remove(at: i)
        if tabs?.isEmpty == true { tabs = nil; tabTitles = nil }
    }
    mutating func moveTab(_ i: Int, by delta: Int) {
        alignTitles()
        guard let n = tabs?.count, (0..<n).contains(i), (0..<n).contains(i + delta) else { return }
        tabs?.swapAt(i, i + delta); tabTitles?.swapAt(i, i + delta)
    }
    mutating func setTab(_ i: Int, url: String, title: String) {
        alignTitles()
        guard tabs?.indices.contains(i) == true else { return }
        tabs?[i] = url; tabTitles?[i] = title
    }
    mutating func appendTab(url: String, title: String) {
        alignTitles()
        tabs = (tabs ?? []) + [url]; tabTitles = (tabTitles ?? []) + [title]
    }

    /// 第 i 个标签的显示名：有记录的页面标题优先，否则用去掉协议的网址。
    func tabLabel(_ i: Int) -> String {
        if let t = tabTitles, t.indices.contains(i), !t[i].isEmpty { return t[i] }
        guard let tabs, tabs.indices.contains(i) else { return "" }
        let u = tabs[i]
        if let url = URL(string: u), let host = url.host {
            let path = url.path == "/" ? "" : url.path
            return host.replacingOccurrences(of: "www.", with: "") + path
        }
        return u
    }

    var subtitle: String {
        switch kind {
        case .editor:
            let a = (app ?? "code") == "cursor" ? "Cursor" : "VS Code"
            return [a, remote, path].compactMap { $0 }.joined(separator: " · ")
        case .ghostty:
            return [remote ?? "本地", path].compactMap { $0 }.joined(separator: " · ")
        case .chromeWindow:
            let hosts = (tabs ?? []).compactMap { URL(string: $0)?.host?.replacingOccurrences(of: "www.", with: "") }
            let uniq = NSOrderedSet(array: hosts).array as? [String] ?? hosts
            let n = tabs?.count ?? 0
            if n <= 1 { return uniq.first ?? (tabs?.first ?? "") }
            return "\(n) 个标签 · " + uniq.prefix(3).joined(separator: ", ") + (uniq.count > 3 ? " …" : "")
        case .zotero:
            return "Zotero · \(key ?? "")" + (page.map { " · p.\($0)" } ?? "")
        case .url:
            return url ?? ""
        case .shell:
            return [cwd, cmd].compactMap { $0 }.joined(separator: " $ ")
        }
    }
}

struct Project: Codable, Identifiable, Hashable {
    var name: String
    var icon: String? = nil      // SF Symbol
    var color: String? = nil     // 见 ProjectColor
    var notes: String? = nil     // 备忘 markdown 的绝对路径；为空则用默认位置
    var items: [Item] = []

    var id: String { name }
    var symbol: String { icon ?? "folder" }

    init(name: String, icon: String? = nil, color: String? = nil, notes: String? = nil, items: [Item] = []) {
        self.name = name; self.icon = icon; self.color = color; self.notes = notes; self.items = items
    }

    // 配置里没有 items 字段（比如条目全被挪走后手改过文件）也要能读
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
    }
}

enum ProjectColor: String, CaseIterable, Identifiable {
    case gray, blue, purple, pink, red, orange, yellow, green, teal
    var id: String { rawValue }
}

enum OpenState { case open, closed, unknown }
