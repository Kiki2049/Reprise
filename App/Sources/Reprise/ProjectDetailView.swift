import SwiftUI

struct ProjectDetailView: View {
    @Environment(Store.self) private var store
    let project: Project
    @Binding var showNotes: Bool
    @Binding var projectSelection: String?
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var pickingIcon = false
    @FocusState private var nameFocused: Bool

    @State private var editingItem: Item?
    @State private var editingTab: TabRef?          // 正在编辑的标签
    @State private var syncingItem: Item?           // 正在用 Chrome 窗口更新的网页条目
    @State private var addingItem = false
    @State private var importing = false
    @State private var opening = false

    private var grouped: [(ItemKind, [Item])] {
        ItemKind.displayOrder.compactMap { k in
            let xs = project.items.filter { $0.kind == k }
            return xs.isEmpty ? nil : (k, xs)
        }
    }

    @State private var closing = false
    @State private var collapsed: Set<UUID> = []   // 折叠起来的网页窗口
    @State private var selection: Set<RowRef> = []   // 选中的条目 / 标签
    @State private var anchor: RowRef?               // ⇧ 连选的起点

    var body: some View {
        listeners(chrome(content))
    }

    private var content: some View {
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 18)
                if store.chromeDenied || store.accessibilityMissing {
                    permissionBanner.padding(.horizontal, 28).padding(.bottom, 16)
                }
                if project.items.isEmpty {
                    emptyItems
                } else {
                    ForEach(grouped, id: \.0) { kind, items in
                        section(kind, items).padding(.horizontal, 20).padding(.bottom, 14)
                    }
                }
                Spacer(minLength: 0)
            }
            // 撑满可视区域：全屏时内容铺满，点内容下方的空白也能取消选中
            .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { selection = []; anchor = nil }
        }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(project.name)
    }

    /// 工具栏、侧栏、各个 sheet
    private func chrome<V: View>(_ v: V) -> some View {
        v.toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { store.refreshStates(for: project) } label: { Image(systemName: "arrow.clockwise") }
                    .help("刷新打开状态")
                Button { importing = true } label: { Label("引入当前状态", systemImage: "square.and.arrow.down") }
                    .help("引入现在开着的窗口和标签 ⌘I")
                Button { addingItem = true } label: { Image(systemName: "plus") }
                    .help("添加条目 ⌘⇧N")
                Button { showNotes.toggle() } label: { Image(systemName: "sidebar.trailing") }
                    .help("备忘")
            }
        }
        .inspector(isPresented: $showNotes) {
            NotesView(project: project).inspectorColumnWidth(min: 260, ideal: 320, max: 480)
        }
        .sheet(isPresented: $importing) {
            ImportSheet(project: project) { new in store.update(project) { $0.items.append(contentsOf: new) } }
        }
        .sheet(isPresented: $addingItem) {
            ItemEditorSheet(item: nil) { new in store.update(project) { $0.items.append(new) } }
        }
        .sheet(item: $editingItem) { it in
            ItemEditorSheet(item: it) { edited in
                store.update(project) { p in if let i = p.items.firstIndex(where: { $0.id == it.id }) { p.items[i] = edited } }
            }
        }
        .sheet(isPresented: $closing) {
            CloseSheet(project: project, items: openItems) { chosen in closeItems(chosen) }
        }
        .sheet(item: $syncingItem) { it in
            SyncWindowSheet(item: it) { updated in mutateItem(it) { $0 = updated } }
        }
        .sheet(item: $editingTab) { ref in
            if let it = project.items.first(where: { $0.id == ref.item }), let url = it.tabs?[maybe: ref.index] {
                TabEditorSheet(title: (it.tabTitles ?? [])[maybe: ref.index] ?? "", url: url) { t, u in
                    mutateItem(it) { $0.setTab(ref.index, url: u, title: t) }
                }
            }
        }
    }

    /// 定时刷新、菜单命令、键盘
    private func listeners<V: View>(_ v: V) -> some View {
        v.task(id: project.id) {
            // 进入项目立刻刷新，之后每 5 秒刷一次；窗口在后台时 SwiftUI 会自动暂停这个 task
            while !Task.isCancelled {
                store.refreshStates(for: project)
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .onDeleteCommand { deleteItems(selectedItems); deleteTabs(selectedTabs) }
        .onChange(of: project.items) { (_: [Item], _: [Item]) in pruneSelection() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshStates(for: project)
        }
        .onReceive(NotificationCenter.default.publisher(for: .dfOpenAll)) { _ in if !project.items.isEmpty && !opening { openAll() } }
        .onReceive(NotificationCenter.default.publisher(for: .dfCloseAll)) { _ in if !openItems.isEmpty { closing = true } }
        .onReceive(NotificationCenter.default.publisher(for: .dfOpenSelected)) { _ in
            if !selectedItems.isEmpty { openItems(selectedItems) }
            if !selectedTabs.isEmpty { openTabs(selectedTabs) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dfCloseSelected)) { _ in
            closeItems(selectedItems.filter { store.states[$0.id] == .open })
            closeTabs(selectedTabs.filter { tabState($0.0, $0.1) == .open })
        }
        .onReceive(NotificationCenter.default.publisher(for: .dfImport)) { _ in importing = true }
        .onReceive(NotificationCenter.default.publisher(for: .dfAddItem)) { _ in addingItem = true }
        .onReceive(NotificationCenter.default.publisher(for: .dfRefresh)) { _ in store.refreshStates(for: project) }
    }

    // MARK: 头部

    private var header: some View {
        // 够宽时一行；窄了按钮换到下一行
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) { identity; Spacer(minLength: 16); actions }
            VStack(alignment: .leading, spacing: 12) { identity; actions }
        }
    }

    /// 图标（点击换图标/颜色）+ 名字（点击改名）+ 概要
    private var identity: some View {
        HStack(alignment: .center, spacing: 14) {
            Button { pickingIcon = true } label: {
                RoundedRectangle(cornerRadius: 8)
                    .fill(project.tint.opacity(0.18))
                    .frame(width: 40, height: 40)
                    .overlay(Image(systemName: project.symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(project.tint))
            }
            .buttonStyle(.plain).help("换图标和颜色")
            .popover(isPresented: $pickingIcon, arrowEdge: .bottom) {
                IconColorPicker(
                    icon: Binding(get: { project.symbol }, set: { v in store.update(project) { $0.icon = v } }),
                    color: Binding(get: { ProjectColor(rawValue: project.color ?? "") ?? .blue },
                                   set: { v in store.update(project) { $0.color = v.rawValue } }))
                .padding(16)
            }
            VStack(alignment: .leading, spacing: 3) {
                if editingName {
                    TextField("", text: $nameDraft)
                        .textFieldStyle(.plain).font(.system(size: 20, weight: .semibold))
                        .focused($nameFocused)
                        .onSubmit(commitRename)
                        .onExitCommand { editingName = false }
                        .onChange(of: nameFocused) { _, f in if !f && editingName { commitRename() } }
                } else {
                    Text(project.name).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                        .contentShape(Rectangle())
                        .onTapGesture { nameDraft = project.name; editingName = true; nameFocused = true }
                        .help("点击改名")
                }
                Text(summary).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .layoutPriority(1)
        }
    }

    private func commitRename() {
        editingName = false
        guard nameDraft.trimmingCharacters(in: .whitespaces) != project.name else { return }
        if let q = store.rename(project, to: nameDraft) { projectSelection = q.id }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                closing = true
            } label: {
                Label("全部关闭", systemImage: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 2)
            }
            .buttonStyle(.bordered)
            .disabled(openItems.isEmpty || opening)
            .help("关掉这个项目开着的窗口和标签 ⌘⇧W")
            Button {
                openAll()
            } label: {
                Label(opening ? "正在打开…" : "全部打开", systemImage: "play.fill")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(project.tint)
            .disabled(project.items.isEmpty || opening)
            .help("⌘↩")
        }
        .fixedSize()
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要授权").font(.system(size: 12, weight: .medium))
                Text([store.accessibilityMissing ? "辅助功能：读取编辑器窗口、控制 Ghostty" : nil,
                      store.chromeDenied ? "自动化：读取 Chrome 标签页" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("授权") { Launcher.requestPermissions(); store.refreshStates(for: project) }.controlSize(.small)
            Button("系统设置") {
                let pane = store.accessibilityMissing ? "Privacy_Accessibility" : "Privacy_Automation"
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
            }.controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.orange.opacity(0.25)))
    }

    private var summary: String {
        let open = project.items.filter { store.states[$0.id] == .open }.count
        return "\(project.items.count) 个条目" + (open > 0 ? " · \(open) 个已打开" : "")
    }

    // MARK: 分组

    private func section(_ kind: ItemKind, _ items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 10, weight: .semibold))
                Text(kind.sectionTitle).font(.system(size: 11, weight: .medium))
                Text("\(items.count)").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.bottom, 4)
            Divider().padding(.horizontal, 8)
            ForEach(items) { it in
                row(it, kind: kind)
                if kind == .chromeWindow, !collapsed.contains(it.id) { tabRows(it) }
            }
        }
    }

    private var emptyItems: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(project.tint.opacity(0.10)).frame(width: 56, height: 56)
                Image(systemName: "tray.and.arrow.down").font(.system(size: 24, weight: .regular)).foregroundStyle(project.tint)
            }
            VStack(spacing: 6) {
                Text("从现在开着的窗口开始").font(.system(size: 15, weight: .semibold))
                VStack(spacing: 2) {
                    Text("Reprise 会扫描 Chrome、Cursor、Ghostty 和 Zotero，把你正在用的窗口、标签和论文收进 \(project.name)。")
                    Text("只需点一下，就能回到现在的工作状态。")
                }
                .font(.system(size: 12.5)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineSpacing(3)
                .frame(maxWidth: 360)
            }
            HStack(spacing: 10) {
                Button { importing = true } label: {
                    Label("引入当前状态", systemImage: "square.and.arrow.down").padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent).tint(project.tint)
                Button("手动添加") { addingItem = true }
            }
            .controlSize(.regular)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .padding(.vertical, 20)
    }

    // MARK: 动作

    private func expandedBinding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(id) },
                set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }

    private func row(_ it: Item, kind: ItemKind) -> some View {
        let st: OpenState = store.states[it.id] ?? .unknown
        let sel: Bool = selection.contains(.item(it.id))
        let exp: Binding<Bool>? = kind == .chromeWindow ? expandedBinding(it.id) : nil
        return ItemRow(item: it, state: st, selected: sel, expanded: exp, onClick: { click(.item(it.id)) }) { itemMenu(it) }
    }

    @ViewBuilder private func tabRows(_ it: Item) -> some View {
        let tabs: [String] = it.tabs ?? []
        let ts: [OpenState] = store.tabStates[it.id] ?? []
        ForEach(tabs.indices, id: \.self) { i in
            TabRow(item: it, index: i, state: ts.indices.contains(i) ? ts[i] : .unknown,
                   selected: selection.contains(.tab(it.id, i)), onClick: { click(.tab(it.id, i)) }) {
                tabMenu(it, i)
            }
        }
    }

    /// 标签的右键菜单。右键的标签在多选里就对所有选中的标签操作，否则只对它自己。
    @ViewBuilder private func tabMenu(_ it: Item, _ i: Int) -> some View {
        let targets: [(Item, Int)] = (selection.contains(.tab(it.id, i)) && selectedTabs.count > 1) ? selectedTabs : [(it, i)]
        let multi = targets.count > 1
        let openable = targets.filter { tabState($0.0, $0.1) == .open }
        let n = it.tabs?.count ?? 0
        let windows = project.items.filter { $0.kind == .chromeWindow }
        Button(multi ? "在新窗口打开 \(targets.count) 个标签" : "打开") { openTabs(targets) }
        if !openable.isEmpty { Button(multi ? "关闭 \(openable.count) 个标签" : "关闭标签") { closeTabs(openable) } }
        if !multi {
            Button("拷贝网址") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(it.tabs?[maybe: i] ?? "", forType: .string)
            }
            Divider()
            Button("编辑…") { editingTab = TabRef(item: it.id, index: i) }
            Button("上移") { mutateItem(it) { $0.moveTab(i, by: -1) } }.disabled(i == 0)
            Button("下移") { mutateItem(it) { $0.moveTab(i, by: 1) } }.disabled(i >= n - 1)
        }
        Menu("移到窗口") {
            ForEach(windows.filter { w in !(targets.count == 1 && w.id == it.id) }) { w in
                Button(w.title) { moveTabs(targets, to: w.id) }
            }
            Divider()
            Button(multi ? "拆成一个新窗口" : "拆成新窗口") { moveTabs(targets, to: nil) }
        }
        Divider()
        Button(multi ? "删除 \(targets.count) 个标签" : "删除标签", role: .destructive) { deleteTabs(targets) }
    }

    private func tabState(_ it: Item, _ i: Int) -> OpenState {
        (store.tabStates[it.id] ?? [])[maybe: i] ?? .unknown
    }

    private func openTabs(_ tabs: [(Item, Int)]) {
        let urls: [String] = tabs.compactMap { it, i in it.tabs?[maybe: i] }
        guard !urls.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            Launcher.chromeOpen(urls)
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func closeTabs(_ tabs: [(Item, Int)]) {
        guard !tabs.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            for (it, i) in tabs { Launcher.closeTab(it, index: i, snap) }
            try? await Task.sleep(for: .seconds(1))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    /// 删除一批标签：同一窗口里按索引从大到小删，免得错位
    private func deleteTabs(_ tabs: [(Item, Int)]) {
        guard !tabs.isEmpty else { return }
        store.update(project) { p in removeTabs(tabs, from: &p) }
    }

    /// 把一批标签挪到另一个窗口条目；dst 为 nil 则一起拆成一个新的窗口条目
    private func moveTabs(_ tabs: [(Item, Int)], to dst: UUID?) {
        guard !tabs.isEmpty else { return }
        let moved: [(url: String, title: String)] = tabs.compactMap { it, i in
            guard let u: String = it.tabs?[maybe: i] else { return nil }
            return (u, (it.tabTitles ?? [])[maybe: i] ?? "")
        }
        store.update(project) { p in
            removeTabs(tabs, from: &p)
            if let dst, let d = p.items.firstIndex(where: { $0.id == dst }) {
                for m in moved { p.items[d].appendTab(url: m.url, title: m.title) }
            } else if let first = moved.first {
                let name = first.title.isEmpty ? (URL(string: first.url)?.host ?? first.url) : first.title
                p.items.append(Item(kind: .chromeWindow, title: name, tabs: moved.map(\.url), tabTitles: moved.map(\.title)))
            }
        }
    }

    private func removeTabs(_ tabs: [(Item, Int)], from p: inout Project) {
        var byItem: [UUID: [Int]] = [:]
        for (it, i) in tabs { byItem[it.id, default: []].append(i) }
        for (id, idxs) in byItem {
            guard let k = p.items.firstIndex(where: { $0.id == id }) else { continue }
            for i in Set(idxs).sorted(by: >) { p.items[k].removeTab(i) }
        }
        p.items.removeAll { $0.kind == .chromeWindow && $0.tabs == nil }   // 标签全没了的窗口一起去掉
    }

    private func mutateItem(_ it: Item, _ edit: @escaping (inout Item) -> Void) {
        store.update(project) { p in
            guard let k = p.items.firstIndex(where: { $0.id == it.id }) else { return }
            edit(&p.items[k])
            if p.items[k].kind == .chromeWindow, p.items[k].tabs == nil { p.items.remove(at: k) }   // 标签全没了就连窗口一起去掉
        }
    }

    private var openItems: [Item] { project.items.filter { store.states[$0.id] == .open } }
    /// 当前可见的行顺序（条目 + 展开的标签），⇧ 连选按它算
    private var orderedRows: [RowRef] {
        grouped.flatMap { kind, items in
            items.flatMap { it -> [RowRef] in
                var rows: [RowRef] = [.item(it.id)]
                if kind == .chromeWindow, !collapsed.contains(it.id) {
                    rows += (it.tabs ?? []).indices.map { RowRef.tab(it.id, $0) }
                }
                return rows
            }
        }
    }
    private var selectedItems: [Item] { project.items.filter { selection.contains(.item($0.id)) } }
    private var selectedTabs: [(Item, Int)] {
        selection.compactMap { ref -> (Item, Int)? in
            guard case let .tab(id, i) = ref, let it = project.items.first(where: { $0.id == id }),
                  it.tabs?.indices.contains(i) == true else { return nil }
            return (it, i)
        }
        .sorted { a, b in
            let ra = orderedRows.firstIndex(of: .tab(a.0.id, a.1)) ?? 0, rb = orderedRows.firstIndex(of: .tab(b.0.id, b.1)) ?? 0
            return ra < rb
        }
    }

    /// 条目变化后去掉已经不存在的选中项
    private func pruneSelection() {
        selection = selection.filter { ref in
            switch ref {
            case .item(let id): return project.items.contains { $0.id == id }
            case .tab(let id, let i): return project.items.first { $0.id == id }?.tabs?.indices.contains(i) == true
            }
        }
    }

    /// 单击选中；⌘ 切换；⇧ 从锚点连选
    private func click(_ ref: RowRef) {
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if selection.contains(ref) { selection.remove(ref) } else { selection.insert(ref) }
            anchor = ref
        } else if mods.contains(.shift), let a = anchor,
                  let i = orderedRows.firstIndex(of: a), let j = orderedRows.firstIndex(of: ref) {
            selection = Set(orderedRows[min(i, j)...max(i, j)])
        } else {
            selection = [ref]; anchor = ref
        }
    }

    /// 右键菜单：右键的条目在多选里就对整组操作，否则只对它自己
    @ViewBuilder private func itemMenu(_ it: Item) -> some View {
        let targets = (selection.contains(.item(it.id)) && selectedItems.count > 1) ? selectedItems : [it]
        let multi = targets.count > 1
        let openable = targets.filter { store.states[$0.id] == .open }
        Button(multi ? "打开 \(targets.count) 项" : "打开") { openItems(targets) }
        if !openable.isEmpty {
            Button(multi ? "关闭 \(openable.count) 项" : closeTitle(it)) { closeItems(openable) }
        }
        if !multi { Button("编辑…") { editingItem = it } }
        if !multi, it.kind == .chromeWindow { Button("从 Chrome 窗口更新…") { syncingItem = it } }
        let others = store.projects.filter { $0.id != project.id }
        if !others.isEmpty {
            Menu("移到项目") {
                ForEach(others) { q in
                    Button { store.move(targets, from: project, to: q) } label: {
                        Label(q.name, systemImage: q.symbol)
                    }
                }
            }
        }
        Divider()
        Button(multi ? "删除 \(targets.count) 项" : "删除", role: .destructive) { deleteItems(targets) }
    }

    private func closeTitle(_ it: Item) -> String {
        switch it.kind {
        case .chromeWindow: "关闭这些标签"
        case .zotero: "关闭阅读标签"
        case .editor: "关闭窗口"
        case .ghostty: "关闭终端"
        case .url, .shell: "关闭"
        }
    }

    private func deleteItems(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let ids = Set(items.map(\.id))
        store.update(project) { $0.items.removeAll { ids.contains($0.id) } }
    }

    private func openItems(_ items: [Item]) {
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            for it in items { Launcher.launch(it, snap) }
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func closeItems(_ items: [Item]) {
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            for it in items { Launcher.close(it, snap) }
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func closeTab(_ it: Item, _ i: Int) {
        Task.detached(priority: .userInitiated) {
            Launcher.closeTab(it, index: i, Launcher.Snapshot())
            try? await Task.sleep(for: .seconds(1))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func launchTab(_ it: Item, _ i: Int) {
        Task.detached(priority: .userInitiated) {
            Launcher.chromeTab(it, index: i, Launcher.Snapshot())
            try? await Task.sleep(for: .seconds(1.2))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func launch(_ it: Item) {
        Task.detached(priority: .userInitiated) {
            Launcher.launch(it)
            try? await Task.sleep(for: .seconds(1.5))
            await MainActor.run { store.refreshStates(for: project) }
        }
    }

    private func openAll() {
        opening = true
        let items = project.items
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            for it in items { Launcher.launch(it, snap) }
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run { opening = false; store.refreshStates(for: project) }
        }
    }
}

// MARK: - 行

struct ItemRow<Menu: View>: View {
    let item: Item
    let state: OpenState
    let selected: Bool
    var expanded: Binding<Bool>? = nil   // 网页窗口：是否展开标签列表
    let onClick: () -> Void
    @ViewBuilder let menu: () -> Menu
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            statusDot.frame(width: 14)
            icon.frame(width: 18, height: 18)
            Text(item.title).font(.system(size: 13)).lineLimit(1).layoutPriority(1)
            Text(item.subtitle).font(.system(size: 12)).foregroundStyle(.tertiary)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if let expanded {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { expanded.wrappedValue.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain).help(expanded.wrappedValue ? "收起标签" : "展开标签")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(selected ? Color.accentColor.opacity(0.16) : (hover ? Color.primary.opacity(0.06) : .clear)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: onClick)
        .contextMenu { menu() }
    }

    @ViewBuilder private var statusDot: some View {
        switch state {
        case .open: Circle().fill(.green).frame(width: 7, height: 7).help("已打开")
        case .closed: Circle().strokeBorder(.quaternary, lineWidth: 1.5).frame(width: 7, height: 7)
        case .unknown: Circle().fill(.quaternary).frame(width: 4, height: 4)
        }
    }

    @ViewBuilder private var icon: some View {
        if let img = Launcher.appIcon(for: item) {
            Image(nsImage: img).resizable().interpolation(.high)
        } else {
            Image(systemName: item.kind.symbol).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 标签行（网页窗口下的第三级）

enum RowRef: Hashable {
    case item(UUID)
    case tab(UUID, Int)
}

struct TabRef: Identifiable, Hashable {
    let item: UUID
    let index: Int
    var id: String { "\(item)-\(index)" }
}

extension Array {
    subscript(maybe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

struct TabRow<Menu: View>: View {
    let item: Item
    let index: Int
    let state: OpenState
    let selected: Bool
    let onClick: () -> Void
    @ViewBuilder let menu: () -> Menu
    @State private var hover = false

    private var url: String { item.tabs?[index] ?? "" }
    private var host: String { URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "") ?? "" }

    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 32)   // 对齐到父行的标题位置
            statusDot.frame(width: 14)
            Text(item.tabLabel(index)).font(.system(size: 12.5)).lineLimit(1).truncationMode(.tail)
            if !host.isEmpty, item.tabLabel(index) != host {
                Text(host).font(.system(size: 11.5)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(selected ? Color.accentColor.opacity(0.16) : (hover ? Color.primary.opacity(0.06) : .clear)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: onClick)
        .help(url)
        .contextMenu { menu() }
    }

    @ViewBuilder private var statusDot: some View {
        switch state {
        case .open: Circle().fill(.green).frame(width: 6, height: 6).help("已打开")
        case .closed: Circle().strokeBorder(.quaternary, lineWidth: 1.5).frame(width: 6, height: 6)
        case .unknown: Circle().fill(.quaternary).frame(width: 4, height: 4)
        }
    }
}

// MARK: - 关闭确认

struct CloseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let items: [Item]
    let onClose: ([Item]) -> Void
    @State private var chosen: Set<UUID> = []

    private static let safeKinds: Set<ItemKind> = [.chromeWindow, .zotero]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("关闭 \(project.name) 开着的内容").font(.system(size: 15, weight: .semibold))
                Text("网页和论文默认勾上。编辑器和终端关掉会影响没保存的文件和正在跑的命令，需要你自己勾。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ItemKind.displayOrder, id: \.self) { kind in
                        let group = items.filter { $0.kind == kind }
                        if !group.isEmpty {
                            Text(kind.sectionTitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 2)
                            ForEach(group) { it in
                                Toggle(isOn: Binding(
                                    get: { chosen.contains(it.id) },
                                    set: { if $0 { chosen.insert(it.id) } else { chosen.remove(it.id) } })) {
                                    HStack(spacing: 8) {
                                        Text(it.title).font(.system(size: 13)).lineLimit(1)
                                        Text(closeHint(it)).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .padding(.horizontal, 20).padding(.vertical, 4)
                            }
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            .frame(minHeight: 120, maxHeight: 320)
            Divider()
            HStack {
                Button(chosen.count == items.count ? "全不选" : "全选") {
                    if chosen.count == items.count { chosen = [] } else { chosen = Set(items.map(\.id)) }
                }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor).font(.system(size: 12))
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "关闭" : "关闭 \(chosen.count) 项") {
                    onClose(items.filter { chosen.contains($0.id) }); dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 440)
        .onAppear { chosen = Set(items.filter { Self.safeKinds.contains($0.kind) }.map(\.id)) }
    }

    private func closeHint(_ it: Item) -> String {
        switch it.kind {
        case .chromeWindow: return "\(it.tabs?.count ?? 0) 个标签"
        case .zotero: return "阅读标签"
        case .editor: return "窗口 ⌘⇧W，有未保存文件会弹提示"
        case .ghostty: return "结束这个终端里的 shell"
        case .url, .shell: return ""
        }
    }
}

// MARK: - 编辑单个标签

struct TabEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var title: String
    @State var url: String
    let onSave: (String, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("编辑标签").font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()
            Form {
                TextField("标题", text: $title)
                TextField("网址", text: $url)
            }
            .formStyle(.grouped)
            .frame(height: 110)
            Divider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { onSave(title.trimmingCharacters(in: .whitespaces), url.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 460)
    }
}
