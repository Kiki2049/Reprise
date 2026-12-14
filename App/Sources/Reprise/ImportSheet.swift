import SwiftUI

/// “引入当前状态”：扫描现在开着的东西，勾选后变成项目条目
struct ImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let onImport: ([Item]) -> Void

    struct Cand: Identifiable {
        let id = UUID()
        var item: Item
        var selected: Bool
        var tabSel: [Bool] = []       // chrome-window 每个标签是否勾选
        var zoteroTitle: String? = nil // zotero 需要在引入时解析出附件 key
    }

    @State private var cands: [Cand] = []
    @State private var loading = true
    @State private var importing = false
    @State private var failures: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("引入当前状态").font(.system(size: 15, weight: .semibold))
                    Text("勾选要加入 \(project.name) 的内容。已在项目里的不再列出。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).disabled(loading)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()
            if loading {
                VStack { Spacer(); ProgressView("正在扫描…").controlSize(.small); Spacer() }
                    .frame(maxWidth: .infinity)
            } else if cands.isEmpty {
                VStack { Spacer(); Text("没有可引入的内容").foregroundStyle(.secondary); Spacer() }.frame(maxWidth: .infinity)
            } else {
                List {
                    ForEach(ItemKind.displayOrder) { kind in
                        let idx = cands.indices.filter { cands[$0].item.kind == kind }
                        if !idx.isEmpty {
                            Section {
                                ForEach(idx, id: \.self) { i in row(i) }
                            } header: {
                                Text(kind.sectionTitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
            if !failures.isEmpty {
                Divider()
                Text(failures.joined(separator: "\n")).font(.system(size: 11)).foregroundStyle(.red).padding(.horizontal, 20).padding(.vertical, 6)
            }
            Divider()
            HStack {
                Text("\(selectedCount) 项").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(importing ? "正在引入…" : "引入", action: doImport).keyboardShortcut(.defaultAction)
                    .disabled(selectedCount == 0 || importing)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 560, height: 480)
        .task { reload() }
    }

    private var selectedCount: Int { cands.filter(\.selected).count }

    @ViewBuilder private func row(_ i: Int) -> some View {
        let c = cands[i]
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { cands[i].selected }, set: { cands[i].selected = $0 })) {
                HStack(spacing: 8) {
                    if let img = Launcher.appIcon(for: c.item) { Image(nsImage: img).resizable().frame(width: 16, height: 16) }
                    Text(c.item.title).font(.system(size: 13)).lineLimit(1)
                    Text(c.item.subtitle).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
            }
            .toggleStyle(.checkbox)
            if c.item.kind == .chromeWindow, let tabs = c.item.tabs, tabs.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(tabs.indices, id: \.self) { t in
                        Toggle(isOn: Binding(get: { cands[i].tabSel[t] }, set: { cands[i].tabSel[t] = $0 })) {
                            HStack(spacing: 6) {
                                Text(c.item.tabTitles?[t] ?? tabs[t]).font(.system(size: 11)).lineLimit(1)
                                Text(URL(string: tabs[t])?.host?.replacingOccurrences(of: "www.", with: "") ?? "")
                                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        .toggleStyle(.checkbox).controlSize(.small).disabled(!c.selected)
                    }
                }
                .padding(.leading, 22)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: 扫描

    private func reload() {
        loading = true; failures = []
        let existing = project.items
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            var out: [Cand] = []

            // Chrome：每个窗口一组
            let wins = Dictionary(grouping: snap.chromeTabs, by: \.win)
            for w in wins.keys.sorted() {
                let tabs = wins[w]!.sorted { $0.tab < $1.tab }
                    .filter { !$0.url.hasPrefix("chrome://") && $0.url != "about:blank" }
                guard !tabs.isEmpty else { continue }
                let urls = tabs.map(\.url)
                let titles = tabs.map { $0.title.isEmpty ? (URL(string: $0.url)?.host ?? $0.url) : $0.title }
                // 单标签用页面标题；多标签用第一个标签的标题代表整组
                let title = urls.count == 1 ? titles[0] : titles[0]
                let item = Item(kind: .chromeWindow, title: title, tabs: urls, tabTitles: titles)
                let dup = existing.contains { $0.kind == .chromeWindow && Set($0.tabs ?? []) == Set(urls) }
                if !dup { out.append(Cand(item: item, selected: false, tabSel: urls.map { _ in true })) }
            }

            // 编辑器：候选来自 storage.json，正在开着的默认勾选
            for (app, uri) in Launcher.editorFolderCandidates() {
                guard let item = Launcher.editorItem(app: app, uri: uri) else { continue }
                let dup = existing.contains { $0.kind == .editor && $0.path == item.path && ($0.remote ?? "") == (item.remote ?? "") && ($0.app ?? "code") == (item.app ?? "code") }
                if dup { continue }
                let open = Launcher.state(of: item, snap) == .open
                out.append(Cand(item: item, selected: open))
            }

            // Ghostty
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var seen = Set<String>()
            for s in snap.ghostty {
                var item: Item
                if let ssh = s.ssh { item = Item(kind: .ghostty, title: ssh, remote: ssh, path: "~") }
                else if let cwd = s.cwd { item = Item(kind: .ghostty, title: (cwd as NSString).lastPathComponent, path: cwd.replacingOccurrences(of: home, with: "~")) }
                else { continue }
                let k = "\(item.remote ?? "")|\(item.path ?? "")"
                guard !seen.contains(k) else { continue }; seen.insert(k)
                let dup = existing.contains { $0.kind == .ghostty && ($0.remote ?? "") == (item.remote ?? "") && $0.path == item.path }
                if dup { continue }
                out.append(Cand(item: item, selected: false))   // 终端默认不勾：开着的 shell 多半是临时的
            }

            // Zotero：有插件时直接拿到附件 key；没有插件时 key 在引入时按标题查
            for t in snap.zoteroTabs ?? [] {
                let title = t.title.components(separatedBy: " - ").first ?? t.title
                guard !existing.contains(where: { $0.kind == .zotero && ($0.title == title || ($0.key != nil && $0.key == t.key)) }) else { continue }
                out.append(Cand(item: Item(kind: .zotero, title: title, key: t.key), selected: false, zoteroTitle: t.title))
            }

            let result = out
            await MainActor.run { cands = result; loading = false }
        }
    }

    // MARK: 引入

    private func doImport() {
        importing = true
        let chosen = cands.filter(\.selected)
        Task {
            var items: [Item] = []
            var fails: [String] = []
            for c in chosen {
                var it = c.item
                if it.kind == .chromeWindow, let tabs = it.tabs {
                    let keep = c.tabSel
                    it.tabs = zip(tabs, keep).filter(\.1).map(\.0)
                    if let ts = it.tabTitles, ts.count == tabs.count { it.tabTitles = zip(ts, keep).filter(\.1).map(\.0) }
                    if it.tabs?.isEmpty ?? true { continue }
                    if let first = it.tabTitles?.first { it.title = first }
                }
                if it.kind == .zotero, it.key == nil {
                    if let hit = try? await ZoteroAPI.search(it.title).first(where: { $0.attachmentKey != nil }) {
                        it.key = hit.attachmentKey; it.title = hit.title
                    } else { fails.append("Zotero 中没有这篇的 PDF：\(it.title)"); continue }
                }
                items.append(it)
            }
            failures = fails
            importing = false
            if !items.isEmpty { onImport(items) }
            if fails.isEmpty { dismiss() }
        }
    }
}

extension Launcher {
    /// VS Code / Cursor 最近打开过的目录（storage.json），返回 (app, folderUri)
    static func editorFolderCandidates() -> [(String, String)] {
        var out: [(String, String)] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        for (app, dir) in [("code", "Code"), ("cursor", "Cursor")] {
            let f = home.appendingPathComponent("Library/Application Support/\(dir)/User/globalStorage/storage.json")
            guard let d = try? Data(contentsOf: f), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            var uris: [String] = []
            if let bw = j["backupWorkspaces"] as? [String: Any], let folders = bw["folders"] as? [[String: Any]] {
                uris += folders.compactMap { $0["folderUri"] as? String }
            }
            if let ws = j["windowsState"] as? [String: Any], let wins = ws["openedWindows"] as? [[String: Any]] {
                uris += wins.compactMap { $0["folder"] as? String }
            }
            var seen = Set<String>()
            for u in uris where !seen.contains(u) { seen.insert(u); out.append((app, u)) }
        }
        return out
    }

    /// 把 folderUri 解析成编辑器条目：file:///… 或 vscode-remote://ssh-remote+HOST/path（Cursor 的 HOST 是 hex 编码的 JSON）
    static func editorItem(app: String, uri: String) -> Item? {
        guard let decoded = uri.removingPercentEncoding else { return nil }
        if decoded.hasPrefix("file://") {
            let p = String(decoded.dropFirst(7))
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            return Item(kind: .editor, title: (p as NSString).lastPathComponent, app: app, path: p.replacingOccurrences(of: home, with: "~"))
        }
        guard decoded.hasPrefix("vscode-remote://ssh-remote+") else { return nil }
        let rest = decoded.dropFirst("vscode-remote://ssh-remote+".count)
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        var host = String(rest[..<slash]); let path = String(rest[slash...])
        if host.allSatisfy(\.isHexDigit), host.count % 2 == 0, host.count > 8 {
            let bytes = stride(from: 0, to: host.count, by: 2).compactMap { i -> UInt8? in
                let s = host.index(host.startIndex, offsetBy: i); return UInt8(host[s..<host.index(s, offsetBy: 2)], radix: 16)
            }
            if let j = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any], let h = j["hostName"] as? String { host = h }
        }
        return Item(kind: .editor, title: "\(host) \((path as NSString).lastPathComponent)", app: app, remote: host, path: path)
    }
}
