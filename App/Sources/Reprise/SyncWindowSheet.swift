import SwiftUI

/// “从 Chrome 窗口更新”：把一个网页条目的标签记录和现在开着的某个 Chrome 窗口对齐。
/// 新开的标签默认加入，窗口里已经关掉的旧记录默认移除，都可以逐个改。
struct SyncWindowSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: Item
    let onSave: (Item) -> Void

    struct Win: Identifiable {
        let id: Int
        var tabs: [(url: String, title: String)]
        var matches: Int   // 条目里有几条记录能在这个窗口找到
    }
    struct Row: Identifiable {
        let id = UUID()
        var url: String
        var title: String
        var recorded: Int?   // 对应条目里第几条记录；nil 表示窗口里新开的
        var live: Bool       // 现在是否开在窗口里
        var keep: Bool
    }

    @State private var wins: [Win] = []
    @State private var chosen: Int?
    @State private var rows: [Row] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("从 Chrome 窗口更新「\(item.title)」").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text("勾上的标签成为这个条目的新记录。窗口里新开的默认加入，已经关掉的默认移除。")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
            Divider()
            if loading {
                VStack { Spacer(); ProgressView("正在读取 Chrome…").controlSize(.small); Spacer() }.frame(maxWidth: .infinity, minHeight: 200)
            } else if let error {
                VStack { Spacer(); Text(error).foregroundStyle(.secondary); Spacer() }.frame(maxWidth: .infinity, minHeight: 200)
            } else {
                if wins.count > 1 {
                    Picker("窗口", selection: Binding(get: { chosen ?? wins[0].id }, set: { chosen = $0; build() })) {
                        ForEach(wins) { w in
                            Text("\(w.tabs.first?.title ?? "")（\(w.tabs.count) 个标签，\(w.matches) 个与记录相同）").tag(w.id)
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    Divider()
                }
                List {
                    ForEach(rows.indices, id: \.self) { i in
                        Toggle(isOn: Binding(get: { rows[i].keep }, set: { rows[i].keep = $0 })) {
                            HStack(spacing: 8) {
                                Text(rows[i].title.isEmpty ? rows[i].url : rows[i].title).font(.system(size: 13)).lineLimit(1)
                                Text(URL(string: rows[i].url)?.host?.replacingOccurrences(of: "www.", with: "") ?? "")
                                    .font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                                Spacer()
                                tag(rows[i])
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Text("\(rows.filter(\.keep).count) 个标签").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("更新") { save() }.keyboardShortcut(.defaultAction)
                    .disabled(loading || error != nil || !rows.contains(where: \.keep))
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 560, height: 440)
        .task { load() }
    }

    @ViewBuilder private func tag(_ r: Row) -> some View {
        if r.recorded == nil {
            Text("新开").font(.system(size: 10, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.accentColor.opacity(0.15), in: Capsule()).foregroundStyle(Color.accentColor)
        } else if !r.live {
            Text("已关闭").font(.system(size: 10, weight: .medium)).padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.secondary.opacity(0.15), in: Capsule()).foregroundStyle(.secondary)
        }
    }

    // MARK: 读取

    private func load() {
        let recorded = item.tabs ?? []
        Task.detached(priority: .userInitiated) {
            let snap = Launcher.Snapshot()
            let grouped = Dictionary(grouping: snap.chromeTabs, by: \.win)
            var out: [Win] = []
            for w in grouped.keys.sorted() {
                let tabs = grouped[w]!.sorted { $0.tab < $1.tab }
                    .filter { !$0.url.hasPrefix("chrome://") && $0.url != "about:blank" }
                    .map { (url: $0.url, title: $0.title) }
                guard !tabs.isEmpty else { continue }
                let m = recorded.filter { r in tabs.contains { $0.url.hasPrefix(r) } }.count
                out.append(Win(id: w, tabs: tabs, matches: m))
            }
            // 和记录重合最多的窗口排在前面并默认选中
            out.sort { ($0.matches, -$0.id) > ($1.matches, -$1.id) }
            let result = out
            let err: String? = snap.chromeDenied ? "没有控制 Chrome 的权限，请在「系统设置 › 隐私与安全性 › 自动化」里允许。"
                : result.isEmpty ? "Chrome 里没有开着的窗口。" : nil
            await MainActor.run {
                wins = result; chosen = result.first?.id; error = err; loading = false
                build()
            }
        }
    }

    /// 按选中的窗口生成行：窗口里的标签按窗口顺序，记录里有但窗口里没有的排在后面
    private func build() {
        guard let w = wins.first(where: { $0.id == chosen }) else { rows = []; return }
        var it = item; it.alignTitles()
        let recorded = it.tabs ?? [], titles = it.tabTitles ?? []
        var usedRecord = Set<Int>()
        var out: [Row] = []
        for t in w.tabs {
            let hit = recorded.indices.first { !usedRecord.contains($0) && t.url.hasPrefix(recorded[$0]) }
            if let hit { usedRecord.insert(hit) }
            // 记录里的标题可能是用户改过的，非空就沿用
            let title = hit.flatMap { titles[$0].isEmpty ? nil : titles[$0] } ?? t.title
            out.append(Row(url: hit.map { recorded[$0] } ?? t.url, title: title, recorded: hit, live: true, keep: true))
        }
        for i in recorded.indices where !usedRecord.contains(i) {
            out.append(Row(url: recorded[i], title: titles[i], recorded: i, live: false, keep: false))
        }
        rows = out
    }

    private func save() {
        var it = item
        let kept = rows.filter(\.keep)
        it.tabs = kept.map(\.url)
        it.tabTitles = kept.map(\.title)
        onSave(it)
        dismiss()
    }
}
