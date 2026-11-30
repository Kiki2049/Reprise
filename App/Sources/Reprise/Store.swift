import Foundation
import Observation
import TOMLKit

@Observable
final class Store {
    var projects: [Project] = []
    var states: [UUID: OpenState] = [:]
    var tabStates: [UUID: [OpenState]] = [:]   // chrome-window 条目里每个标签的状态
    var error: String? = nil
    var chromeDenied = false
    var accessibilityMissing = false

    /// 项目目录。默认 ~/Reprise/projects；`Reprise --projects <目录>` 可以临时换一个（演示、截图、测试用）
    static let root: URL = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--projects"), i + 1 < a.count {
            return URL(fileURLWithPath: NSString(string: a[i + 1]).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Reprise/projects")
    }()

    /// Obsidian vault 里放备忘的目录（PARA 的 Projects），可在设置里改
    var notesRoot: String {
        get { UserDefaults.standard.string(forKey: "notesRoot") ?? Store.defaultNotesRoot }
        set { UserDefaults.standard.set(newValue, forKey: "notesRoot") }
    }
    /// 没设置时为空：备忘就放在 ~/Reprise/projects/<项目>/notes.md
    static let defaultNotesRoot = ""

    init() { Store.migrateFromDeskFinger(); load() }

    /// 从改名前的 DeskFinger 迁移：项目目录和偏好设置（排序、备忘目录）
    private static func migrateFromDeskFinger() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let old = home.appendingPathComponent("DeskFinger/projects")
        if !fm.fileExists(atPath: root.path), fm.fileExists(atPath: old.path) {
            try? fm.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.moveItem(at: old, to: root)
        }
        let std = UserDefaults.standard
        if std.object(forKey: "projectOrder") == nil, std.object(forKey: "notesRoot") == nil,
           let legacy = UserDefaults(suiteName: "com.kiki.deskfinger") {
            if let order = legacy.stringArray(forKey: "projectOrder") { std.set(order, forKey: "projectOrder") }
            if let notes = legacy.string(forKey: "notesRoot") { std.set(notes, forKey: "notesRoot") }
        }
    }

    // MARK: 读写

    func load() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Store.root, withIntermediateDirectories: true)
        let dirs = (try? fm.contentsOfDirectory(at: Store.root, includingPropertiesForKeys: nil)) ?? []
        var out: [Project] = []
        for d in dirs {
            let f = d.appendingPathComponent("project.toml")
            guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
            do {
                var p = try TOMLDecoder().decode(Project.self, from: text)
                if p.name.isEmpty { p.name = d.lastPathComponent }
                out.append(p)
            } catch {
                self.error = "读取 \(d.lastPathComponent) 失败：\(error.localizedDescription)"
            }
        }
        let order = savedOrder
        projects = out.sorted { a, b in
            let ia = order.firstIndex(of: a.name) ?? Int.max, ib = order.firstIndex(of: b.name) ?? Int.max
            if ia != ib { return ia < ib }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    // MARK: 顺序与改名

    private static let isCustomRoot = CommandLine.arguments.contains("--projects")
    private var savedOrder: [String] {
        get { UserDefaults.standard.stringArray(forKey: Store.isCustomRoot ? "projectOrder.custom" : "projectOrder") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Store.isCustomRoot ? "projectOrder.custom" : "projectOrder") }
    }

    func move(from: IndexSet, to: Int) {
        projects.move(fromOffsets: from, toOffset: to)
        savedOrder = projects.map(\.name)
    }

    /// 改名 = 移动项目目录 + 更新配置。备忘文件留在原处（配置里记的是绝对路径）。
    @discardableResult
    func rename(_ p: Project, to raw: String) -> Project? {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != p.name, !name.contains("/"),
              !projects.contains(where: { $0.name == name }) else { return nil }
        let fm = FileManager.default
        let src = Store.root.appendingPathComponent(p.name), dst = Store.root.appendingPathComponent(name)
        do { try fm.moveItem(at: src, to: dst) } catch { self.error = "改名失败：\(error.localizedDescription)"; return nil }
        var q = p; q.name = name
        if let i = projects.firstIndex(where: { $0.id == p.id }) { projects[i] = q }
        save(q)
        savedOrder = projects.map(\.name)
        return q
    }

    func save(_ p: Project) {
        let dir = Store.root.appendingPathComponent(p.name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            let text = try TOMLEncoder(options: [.allowLiteralStrings, .allowMultilineStrings, .allowUnicodeStrings]).encode(p)
            try text.write(to: dir.appendingPathComponent("project.toml"), atomically: true, encoding: .utf8)
        } catch { self.error = "保存失败：\(error.localizedDescription)" }
        if let i = projects.firstIndex(where: { $0.id == p.id }) { projects[i] = p } else { projects.append(p) }
    }

    func create(name: String, icon: String, color: ProjectColor) -> Project {
        var p = Project(name: name, icon: icon, color: color.rawValue)
        p.notes = defaultNotesPath(for: name)
        save(p)
        savedOrder = projects.map(\.name)
        _ = notes(for: p) // 确保文件存在
        return p
    }

    func delete(_ p: Project) {
        let dir = Store.root.appendingPathComponent(p.name)
        try? FileManager.default.trashItem(at: dir, resultingItemURL: nil)
        projects.removeAll { $0.id == p.id }
    }

    /// 把一批条目从一个项目挪到另一个项目（追加到目标末尾）
    func move(_ items: [Item], from src: Project, to dst: Project) {
        let ids = Set(items.map(\.id))
        update(src) { $0.items.removeAll { ids.contains($0.id) } }
        update(dst) { $0.items.append(contentsOf: items) }
    }

    func update(_ p: Project, _ edit: (inout Project) -> Void) {
        var q = p; edit(&q); save(q)
    }

    // MARK: 备忘

    func defaultNotesPath(for name: String) -> String {
        if FileManager.default.fileExists(atPath: notesRoot) {
            return "\(notesRoot)/\(name)/\(name).md"
        }
        return Store.root.appendingPathComponent("\(name)/notes.md").path
    }

    func notesURL(for p: Project) -> URL {
        let path = p.notes.map { NSString(string: $0).expandingTildeInPath } ?? defaultNotesPath(for: p.name)
        return URL(fileURLWithPath: path)
    }

    func notes(for p: Project) -> String {
        let u = notesURL(for: p)
        if let s = try? String(contentsOf: u, encoding: .utf8) { return s }
        let initial = "# \(p.name)\n\n"
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? initial.write(to: u, atomically: true, encoding: .utf8)
        return initial
    }

    func saveNotes(_ text: String, for p: Project) {
        try? text.write(to: notesURL(for: p), atomically: true, encoding: .utf8)
    }

    // MARK: 状态刷新

    func refreshStates(for p: Project) {
        let items = p.items
        Task.detached(priority: .utility) {
            let snap = Launcher.Snapshot()
            var result: [UUID: OpenState] = [:]
            var tabResult: [UUID: [OpenState]] = [:]
            for it in items {
                result[it.id] = Launcher.state(of: it, snap)
                if it.kind == .chromeWindow { tabResult[it.id] = Launcher.tabStates(of: it, snap) }
            }
            let r = result, tr = tabResult
            let cd = snap.chromeDenied, am = snap.accessibilityMissing
            await MainActor.run {
                for (k, v) in r { self.states[k] = v }
                for (k, v) in tr { self.tabStates[k] = v }
                self.chromeDenied = cd; self.accessibilityMissing = am
            }
        }
    }
}
