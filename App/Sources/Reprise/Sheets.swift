import SwiftUI

// MARK: - 新建项目

struct NewProjectSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreate: (String, String, ProjectColor) -> Void
    @State private var name = ""
    @State private var icon = "folder"
    @State private var color: ProjectColor = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建项目").font(.system(size: 15, weight: .semibold))
            TextField("项目名", text: $name).textFieldStyle(.roundedBorder).onSubmit(create)
            IconColorPicker(icon: $icon, color: $color)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("创建", action: create).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func create() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        onCreate(n, icon, color); dismiss()
    }
}

// MARK: - 添加 / 编辑条目

struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let original: Item?
    let onSave: (Item) -> Void

    @State private var kind: ItemKind = .editor
    @State private var title = ""
    @State private var app = "code"
    @State private var remote = ""     // "" 表示本地
    @State private var path = ""
    @State private var tabDrafts: [TabDraft] = [TabDraft()]
    @State private var url = ""
    @State private var cmd = ""
    @State private var cwd = ""
    @State private var key = ""
    @State private var page = ""
    @State private var zoteroQuery = ""
    @State private var zoteroResults: [ZoteroAPI.Hit] = []
    @State private var zoteroBusy = false
    @State private var zoteroError: String?

    private let hosts = Launcher.sshHosts()

    init(item: Item?, onSave: @escaping (Item) -> Void) {
        self.original = item; self.onSave = onSave
        if let it = item {
            _kind = State(initialValue: it.kind); _title = State(initialValue: it.title)
            _app = State(initialValue: it.app ?? "code"); _remote = State(initialValue: it.remote ?? "")
            _path = State(initialValue: it.path ?? ""); _tabDrafts = State(initialValue: TabDraft.from(it))
            _url = State(initialValue: it.url ?? ""); _cmd = State(initialValue: it.cmd ?? ""); _cwd = State(initialValue: it.cwd ?? "")
            _key = State(initialValue: it.key ?? ""); _page = State(initialValue: it.page.map(String.init) ?? "")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(original == nil ? "添加条目" : "编辑条目").font(.system(size: 15, weight: .semibold))
                Spacer()
                Picker("", selection: $kind) {
                    ForEach(ItemKind.displayOrder) { k in Label(k.sectionTitle, systemImage: k.symbol).tag(k) }
                }
                .labelsHidden().frame(width: 130).disabled(original != nil)
                .onChange(of: kind) { _, _ in
                    guard original == nil else { return }
                    title = ""; path = ""; remote = ""; tabDrafts = [TabDraft()]; url = ""; cmd = ""; cwd = ""; key = ""; page = ""
                    zoteroQuery = ""; zoteroResults = []; zoteroError = nil
                }
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()
            if kind == .zotero { zoteroSearch }
            Form {
                TextField("标题", text: $title)
                switch kind {
                case .editor:
                    Picker("编辑器", selection: $app) { Text("VS Code").tag("code"); Text("Cursor").tag("cursor") }
                    remotePicker
                    TextField("目录", text: $path)
                case .ghostty:
                    remotePicker
                    TextField("目录", text: $path)
                case .chromeWindow:
                    EmptyView()
                case .zotero:
                    TextField("附件 key", text: $key).font(.system(.body, design: .monospaced))
                    TextField("页码", text: $page)
                case .url:
                    TextField("网址", text: $url)
                case .shell:
                    EmptyView()
                }
            }
            .formStyle(.grouped)
            .frame(height: kind == .chromeWindow ? 74 : (kind == .zotero ? 150 : 190))
            if kind == .chromeWindow { tabsEditor }
            Divider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(original == nil ? "添加" : "保存", action: save).keyboardShortcut(.defaultAction).disabled(!valid)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: kind == .chromeWindow ? 560 : 480)
    }

    // 网页窗口的标签列表：一行一个标签，左标题右网址
    private var tabsEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("标签页").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Text("\(tabDrafts.count)").font(.system(size: 12)).foregroundStyle(.tertiary)
                Spacer()
                Button { tabDrafts.append(TabDraft()) } label: {
                    Label("添加标签", systemImage: "plus").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("标题").frame(width: 170, alignment: .leading)
                    Text("网址")
                    Spacer()
                }
                .font(.system(size: 11)).foregroundStyle(.tertiary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach($tabDrafts) { $t in
                            HStack(spacing: 8) {
                                TextField("", text: $t.title).textFieldStyle(.plain)
                                    .font(.system(size: 12)).frame(width: 170)
                                TextField("", text: $t.url).textFieldStyle(.plain)
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                                    .truncationMode(.middle)
                                Button { tabDrafts.removeAll { $0.id == t.id } } label: {
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                                }
                                .buttonStyle(.plain).foregroundStyle(.tertiary).help("移除这个标签")
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            Divider().padding(.leading, 10)
                        }
                    }
                }
                .frame(height: 168)
            }
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            Text("标题留空时按网址显示。打开项目时这些标签会放进同一个 Chrome 窗口。")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
    }

    private var cleanTabs: [TabDraft] {
        tabDrafts.map { TabDraft(id: $0.id, title: $0.title.trimmingCharacters(in: .whitespaces), url: $0.url.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.url.isEmpty }
    }

    private var remotePicker: some View {
        Picker("位置", selection: $remote) {
            Text("本地").tag("")
            if !hosts.isEmpty { Divider() }
            ForEach(hosts, id: \.self) { Text($0).tag($0) }
        }
    }

    private var zoteroSearch: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索 Zotero 文献", text: $zoteroQuery).textFieldStyle(.plain).onSubmit(searchZotero)
                if zoteroBusy { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            if let e = zoteroError { Text(e).font(.caption).foregroundStyle(.red) }
            if !zoteroResults.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(zoteroResults) { h in
                            let chosen = !key.isEmpty && key == h.attachmentKey
                            Button {
                                key = h.attachmentKey ?? ""; title = h.title
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(h.title).font(.system(size: 12)).lineLimit(2)
                                        Text(h.attachmentKey == nil ? "没有 PDF 附件" : h.creators)
                                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if chosen { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 5).fill(chosen ? Color.accentColor.opacity(0.12) : .clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(h.attachmentKey == nil)
                        }
                    }
                }
                .frame(height: 180)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
            }
        }
        .padding(.horizontal, 20).padding(.top, 12)
    }

    private func searchZotero() {
        zoteroBusy = true; zoteroError = nil
        Task {
            do { zoteroResults = try await ZoteroAPI.search(zoteroQuery) }
            catch { zoteroError = "无法连接 Zotero：\(error.localizedDescription)" }
            zoteroBusy = false
        }
    }

    private var defaultTitle: String {
        switch kind {
        case .editor, .ghostty: return (path as NSString).lastPathComponent
        case .chromeWindow:
            let first = cleanTabs.first
            return first.flatMap { $0.title.isEmpty ? URL(string: $0.url)?.host : $0.title } ?? ""
        case .url: return URL(string: url)?.host ?? ""
        case .shell: return cmd
        case .zotero: return ""
        }
    }

    private var valid: Bool {
        switch kind {
        case .editor, .ghostty: !path.isEmpty
        case .chromeWindow: !cleanTabs.isEmpty
        case .zotero: !key.isEmpty
        case .url: URL(string: url) != nil && !url.isEmpty
        case .shell: !cmd.isEmpty
        }
    }

    private func save() {
        var it = original ?? Item(kind: kind, title: "")
        it.kind = kind
        it.title = title.isEmpty ? defaultTitle : title
        let keepTitles = it.tabTitles
        it.app = nil; it.remote = nil; it.path = nil; it.tabs = nil; it.url = nil; it.cmd = nil; it.cwd = nil; it.key = nil; it.page = nil
        it.tabTitles = keepTitles
        switch kind {
        case .editor: it.app = app; it.remote = remote.isEmpty ? nil : remote; it.path = path
        case .ghostty: it.remote = remote.isEmpty ? nil : remote; it.path = path
        case .chromeWindow:
            let ts = cleanTabs
            it.tabs = ts.map(\.url)
            it.tabTitles = ts.map(\.title)
        case .zotero: it.key = key; it.page = Int(page)
        case .url: it.url = url
        case .shell: it.cmd = cmd; it.cwd = cwd.isEmpty ? nil : cwd
        }
        onSave(it); dismiss()
    }
}

// MARK: - 标签草稿

struct TabDraft: Identifiable {
    var id = UUID()
    var title = ""
    var url = ""

    static func from(_ it: Item) -> [TabDraft] {
        let tabs = it.tabs ?? []
        let titles = it.tabTitles ?? []
        let out = tabs.indices.map { i in TabDraft(title: titles.indices.contains(i) ? titles[i] : "", url: tabs[i]) }
        return out.isEmpty ? [TabDraft()] : out
    }
}

// MARK: - 图标 + 颜色选择（新建项目和项目页头部共用）

struct IconColorPicker: View {
    @Binding var icon: String
    @Binding var color: ProjectColor

    static let icons = ["folder", "flask", "doc.text", "terminal", "chart.xyaxis.line", "brain", "car", "cube",
                        "graduationcap", "book", "hammer", "paintbrush", "globe", "briefcase", "star", "bolt"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("图标").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 6), count: 8), spacing: 6) {
                ForEach(Self.icons, id: \.self) { s in
                    Button { icon = s } label: {
                        Image(systemName: s).font(.system(size: 13))
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 6).fill(icon == s ? color.color.opacity(0.2) : Color.primary.opacity(0.04)))
                            .foregroundStyle(icon == s ? color.color : .secondary)
                    }.buttonStyle(.plain)
                }
            }
            Text("颜色").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.top, 4)
            HStack(spacing: 8) {
                ForEach(ProjectColor.allCases) { c in
                    Button { color = c } label: {
                        Circle().fill(c.color).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(.primary.opacity(color == c ? 0.6 : 0), lineWidth: 2).padding(-3))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
