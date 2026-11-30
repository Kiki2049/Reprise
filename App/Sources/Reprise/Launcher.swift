import AppKit
import ApplicationServices
import Foundation

/// 把"条目"变成真正打开的窗口。逻辑和 bin/reprise 一致。
enum Launcher {

    // MARK: 原语

    @discardableResult
    static func run(_ exe: String, _ args: [String], cwd: String? = nil) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = [exe] + args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        p.environment = env
        if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: NSString(string: cwd).expandingTildeInPath) }
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated(unsafe) static var lastScriptError: String?

    @discardableResult
    static func osascript(_ source: String) -> String? {
        var err: NSDictionary?
        let script = NSAppleScript(source: source)
        let out = script?.executeAndReturnError(&err)
        if let err {
            let msg = "\(err[NSAppleScript.errorNumber] ?? "") \(err[NSAppleScript.errorMessage] ?? err)"
            lastScriptError = msg
            NSLog("osascript error: %@", msg)
            return nil
        }
        return out?.stringValue
    }

    static func open(_ url: String) {
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    // MARK: 当前状态快照（一次扫描，供所有条目判断"是否已打开"）

    struct Snapshot {
        var chromeTabs: [(win: Int, tab: Int, url: String, title: String)] = []
        var ghostty: [(pid: Int32, cwd: String?, ssh: String?)] = []
        var editorWindows: [(app: String, title: String)] = []   // 窗口标题，如 "main.py — myproject [SSH: myhost]"
        var zoteroTabs: [ZoteroTab]? = nil   // 阅读器标签；nil 表示读不到
        var zoteroLive = false               // true：来自 Reprise Bridge 插件（实时）；false：来自 session.json（可能过时）
        var zoteroRunning = false
        var chromeDenied = false          // 自动化权限（控制 Chrome）被拒或未授权
        var chromeError: String? = nil
        var accessibilityMissing = false  // 辅助功能权限缺失（读编辑器窗口、控制 Ghostty 都要）

        init() {
            accessibilityMissing = !AXIsProcessTrusted()
            Launcher.lastScriptError = nil
            chromeTabs = Launcher.chromeTabs()
            chromeError = Launcher.lastScriptError
            if let e = Launcher.lastScriptError, e.contains("-1743") || e.contains("-10004") || e.contains("不允许") || e.contains("not allowed") || e.contains("not authorized") {
                chromeDenied = true
            }
            ghostty = Launcher.ghosttySessions()
            editorWindows = Launcher.editorWindows()
            zoteroRunning = Launcher.isRunning("org.zotero.zotero")
            if !zoteroRunning { zoteroTabs = [] }
            else if let live = Launcher.zoteroBridgeTabs() { zoteroTabs = live; zoteroLive = true }
            else { zoteroTabs = Launcher.zoteroReaderTabs() }
        }
    }

    struct ZoteroTab { let title: String; let key: String?; let parentKey: String? }

    static func state(of it: Item, _ s: Snapshot) -> OpenState {
        switch it.kind {
        case .chromeWindow:
            let tabs = it.tabs ?? []
            guard !tabs.isEmpty else { return .unknown }
            return tabs.allSatisfy { t in s.chromeTabs.contains { $0.url.hasPrefix(t) } } ? .open : .closed
        case .ghostty:
            return ghosttyMatch(it, s.ghostty) != nil ? .open : .closed
        case .editor:
            guard it.path != nil else { return .unknown }
            return editorWindow(it, s) != nil ? .open : .closed
        case .zotero:
            guard let tabs = s.zoteroTabs else { return .unknown }
            if s.zoteroLive {
                return tabs.contains { $0.key == it.key || ($0.parentKey != nil && $0.parentKey == it.key) } ? .open : .closed
            }
            // session.json 只在 Zotero 自己保存时更新，关掉的标签可能还留在里面，只能当“可能开着”
            return tabs.contains { $0.title.hasPrefix(it.title) } ? .unknown : .closed
        case .url, .shell:
            return .unknown
        }
    }

    /// 项目条目对应的编辑器窗口（app 名 + 窗口标题），没开则 nil
    static func editorWindow(_ it: Item, _ s: Snapshot) -> (app: String, title: String)? {
        guard let path = it.path else { return nil }
        let app = (it.app == "cursor") ? "Cursor" : "Code"
        let folder = (path as NSString).lastPathComponent.lowercased()
        return s.editorWindows.first { w in
            guard w.app == app else { return false }
            let t = w.title.lowercased()
            guard t.contains(folder) else { return false }
            if let host = it.remote { return t.contains("ssh: \(host.lowercased())") }
            return !t.contains("[ssh:")
        }
    }

    // MARK: 关闭

    /// 关掉条目对应的窗口 / 标签。只动项目里记录的那部分，不碰别的。
    static func close(_ it: Item, _ s: Snapshot) {
        switch it.kind {
        case .chromeWindow:
            // 按窗口分组，索引从大到小关，避免关掉一个之后后面的索引错位
            var byWindow: [Int: [Int]] = [:]
            for u in it.tabs ?? [] {
                for t in s.chromeTabs where t.url.hasPrefix(u) { byWindow[t.win, default: []].append(t.tab) }
            }
            var src = "tell application \"Google Chrome\"\n"
            for (w, tabs) in byWindow.sorted(by: { $0.key > $1.key }) {
                for t in Set(tabs).sorted(by: >) { src += " close tab \(t) of window \(w)\n" }
            }
            src += "end tell"
            if !byWindow.isEmpty { osascript(src) }
        case .zotero:
            guard let key = it.key else { return }
            zoteroBridgeClose(key: key)
        case .editor:
            guard let w = editorWindow(it, s) else { return }
            let title = w.title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            osascript("""
            tell application "System Events"
              tell process "\(w.app)"
                set frontmost to true
                perform action "AXRaise" of (first window whose name is "\(title)")
                delay 0.2
                keystroke "w" using {command down, shift down}
              end tell
            end tell
            """)
        case .ghostty:
            // 给顶层 shell 发 SIGHUP，相当于关掉这个终端标签；shell 会把信号转给里面的作业
            if let pid = ghosttyMatch(it, s.ghostty) { kill(pid, SIGHUP) }
        case .url, .shell:
            break
        }
    }

    /// 只关网页条目里的某一个标签
    static func closeTab(_ it: Item, index: Int, _ s: Snapshot) {
        guard let tabs = it.tabs, tabs.indices.contains(index) else { return }
        let hits = s.chromeTabs.filter { $0.url.hasPrefix(tabs[index]) }
        guard !hits.isEmpty else { return }
        var src = "tell application \"Google Chrome\"\n"
        for h in hits.sorted(by: { ($0.win, $0.tab) > ($1.win, $1.tab) }) { src += " close tab \(h.tab) of window \(h.win)\n" }
        src += "end tell"
        osascript(src)
    }

    static func zoteroBridgeClose(key: String) {
        guard let url = URL(string: "http://localhost:23119/reprise/close") else { return }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["key": key])
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 2.5)
    }

    // MARK: 打开

    static func launch(_ it: Item) {
        let snap = Snapshot()
        launch(it, snap)
    }

    static func launch(_ it: Item, _ s: Snapshot) {
        switch it.kind {
        case .chromeWindow: chromeWindow(it, s)
        case .editor: editor(it)
        case .zotero:
            guard let key = it.key else { return }
            var u = "zotero://open-pdf/library/items/\(key)"
            if let p = it.page { u += "?page=\(p)" }
            open(u)
        case .ghostty: ghostty(it, s)
        case .url: if let u = it.url { open(u) }
        case .shell: if let c = it.cmd { run("/bin/zsh", ["-lc", c], cwd: it.cwd) }
        }
    }

    // MARK: Chrome

    /// 注意：tell Chrome 块里裸词 tab 是 Chrome 的“标签页”类，不是制表符，分隔符必须写成 "\\t"
    static func chromeTabs() -> [(win: Int, tab: Int, url: String, title: String)] {
        let src = """
        tell application "Google Chrome"
          if not running then return ""
          set out to ""
          repeat with wi from 1 to count of windows
            set w to window wi
            repeat with ti from 1 to count of tabs of w
              set out to out & wi & "\\t" & ti & "\\t" & (URL of tab ti of w) & "\\t" & (title of tab ti of w) & linefeed
            end repeat
          end repeat
          return out
        end tell
        """
        guard let out = osascript(src) else { return [] }
        return out.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false)
            guard f.count >= 3, let w = Int(f[0]), let t = Int(f[1]) else { return nil }
            return (w, t, String(f[2]), f.count > 3 ? String(f[3]) : "")
        }
    }

    static func tabStates(of it: Item, _ s: Snapshot) -> [OpenState] {
        (it.tabs ?? []).map { t in s.chromeTabs.contains { $0.url.hasPrefix(t) } ? .open : .closed }
    }

    /// 打开或聚焦条目里的某一个标签：已开则切过去；窗口在但标签没开则在该窗口里新建；否则开新窗口只放这个标签。
    /// 在一个新的 Chrome 窗口里打开这些网址。不做去重：用户要的就是“项目窗口永远是新的一组”。
    static func chromeOpen(_ urls: [String]) {
        guard let first = urls.first else { return }
        func q(_ u: String) -> String { u.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        var src = "tell application \"Google Chrome\"\n activate\n set w to make new window\n set URL of active tab of w to \"\(q(first))\"\n"
        for u in urls.dropFirst() { src += " make new tab at end of tabs of w with properties {URL:\"\(q(u))\"}\n" }
        src += " set active tab index of w to 1\n set index of w to 1\n activate\nend tell"
        osascript(src)
    }

    static func chromeTab(_ it: Item, index: Int, _ s: Snapshot) {
        guard let tabs = it.tabs, tabs.indices.contains(index) else { return }
        chromeOpen([tabs[index]])
    }

    static func chromeWindow(_ it: Item, _ s: Snapshot) {
        chromeOpen(it.tabs ?? [])
    }

    // MARK: 编辑器

    static func editor(_ it: Item) {
        guard let path = it.path else { return }
        var args: [String] = []
        if let r = it.remote { args += ["--remote", "ssh-remote+\(r)"] }
        args.append(path)
        run(it.app ?? "code", args)
    }

    static func editorFolders() -> [String] {
        var out: [String] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        for app in ["Code", "Cursor"] {
            let f = home.appendingPathComponent("Library/Application Support/\(app)/User/globalStorage/storage.json")
            guard let d = try? Data(contentsOf: f),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            if let bw = j["backupWorkspaces"] as? [String: Any], let folders = bw["folders"] as? [[String: Any]] {
                out += folders.compactMap { $0["folderUri"] as? String }
            }
            if let ws = j["windowsState"] as? [String: Any], let wins = ws["openedWindows"] as? [[String: Any]] {
                out += wins.compactMap { $0["folder"] as? String }
            }
        }
        return out.compactMap { $0.removingPercentEncoding }
    }

    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// VS Code / Cursor 当前所有窗口的标题（需要辅助功能权限）
    static func editorWindows() -> [(app: String, title: String)] {
        var out: [(String, String)] = []
        for (app, bid) in [("Code", "com.microsoft.VSCode"), ("Cursor", "com.todesktop.230313mzl4w4u92")] {
            guard isRunning(bid) else { continue }
            let src = "tell application \"System Events\" to tell process \"\(app)\" to get name of every window"
            guard let r = osascript(src) else { continue }
            // NSAppleScript 把 list 拼成 ", " 分隔的字符串；标题里极少出现 ", "，够用
            for t in r.components(separatedBy: ", ") where !t.isEmpty { out.append((app, t)) }
        }
        return out
    }

    static let zoteroProfileDir: URL? = {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Zotero/Profiles")
        let dirs = (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return dirs.first { $0.lastPathComponent.hasSuffix(".default") } ?? dirs.first
    }()

    /// 实时标签：需要装 zotero-plugin/reprise-bridge.xpi
    static func zoteroBridgeTabs() -> [ZoteroTab]? {
        // 旧版插件（DeskFinger Bridge）还挂在 /deskfinger/tabs，没换插件前也能用
        zoteroBridgeTabs(path: "/reprise/tabs") ?? zoteroBridgeTabs(path: "/deskfinger/tabs")
    }

    private static func zoteroBridgeTabs(path: String) -> [ZoteroTab]? {
        guard let u = URL(string: "http://localhost:23119" + path) else { return nil }
        var req = URLRequest(url: u); req.timeoutInterval = 1.5
        let sem = DispatchSemaphore(value: 0)
        var result: [ZoteroTab]? = nil
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            defer { sem.signal() }
            guard let data, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
            result = arr.compactMap { d in
                guard let t = d["title"] as? String else { return nil }
                return ZoteroTab(title: t, key: d["key"] as? String, parentKey: d["parentKey"] as? String)
            }
        }.resume()
        sem.wait()
        return result
    }

    /// 兜底：profile/session.json 里的阅读器标签标题（Zotero 不是每次开关标签都写它）
    static func zoteroReaderTabs() -> [ZoteroTab]? {
        guard let dir = zoteroProfileDir,
              let d = try? Data(contentsOf: dir.appendingPathComponent("session.json")),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let wins = j["windows"] as? [[String: Any]] else { return nil }
        return wins.flatMap { ($0["tabs"] as? [[String: Any]]) ?? [] }
            .filter { ($0["type"] as? String) == "reader" }
            .compactMap { ($0["title"] as? String).map { ZoteroTab(title: $0, key: nil, parentKey: nil) } }
    }

    // MARK: Ghostty

    static func ghosttySessions() -> [(pid: Int32, cwd: String?, ssh: String?)] {
        let ps = run("ps", ["-axo", "pid=,ppid=,args="])
        struct P { let ppid: Int32; let exe: String; let args: String }
        var procs: [Int32: P] = [:]
        for line in ps.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { continue }
            let args = String(f[2])
            procs[pid] = P(ppid: ppid, exe: String(args.split(separator: " ").first ?? ""), args: args)
        }
        var children: [Int32: [Int32]] = [:]
        for (pid, p) in procs { children[p.ppid, default: []].append(pid) }
        func base(_ s: String) -> String { String((s as NSString).lastPathComponent.drop(while: { $0 == "-" })) }

        var res: [(Int32, String?, String?)] = []
        for (ip, p) in procs where p.exe.hasSuffix("Ghostty.app/Contents/MacOS/ghostty") {
            var stack = [ip]
            while let x = stack.popLast() {
                for c in children[x] ?? [] {
                    stack.append(c)
                    guard let cp = procs[c] else { continue }
                    let b = base(cp.exe)
                    let parentBase = procs[cp.ppid].map { base($0.exe) } ?? ""
                    if ["zsh", "bash", "fish"].contains(b), ["login", "ghostty"].contains(parentBase) {
                        res.append((ip, cwd(of: c), nil))
                    } else if b == "ssh" {
                        let host = cp.args.split(separator: " ").dropFirst().first { !$0.hasPrefix("-") }
                        if let host { res.append((ip, nil, String(host.split(separator: "@").last ?? host))) }
                    }
                }
            }
        }
        return res
    }

    static func cwd(of pid: Int32) -> String? {
        let out = run("lsof", ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"])
        return out.split(separator: "\n").first { $0.hasPrefix("n") }.map { String($0.dropFirst()) }
    }

    static func ghosttyMatch(_ it: Item, _ sessions: [(pid: Int32, cwd: String?, ssh: String?)]) -> Int32? {
        if let r = it.remote { return sessions.first { $0.ssh == r }?.pid }
        guard let p = it.path else { return nil }
        let want = NSString(string: p).expandingTildeInPath
        return sessions.first { $0.cwd == want }?.pid
    }

    static func ghostty(_ it: Item, _ s: Snapshot) {
        if let pid = ghosttyMatch(it, s.ghostty) {
            osascript("tell application \"System Events\" to set frontmost of (first process whose unix id is \(pid)) to true")
            return
        }
        if let r = it.remote {
            let cmd = "ssh -t \(r) 'cd \(it.path ?? "~") && exec $SHELL -l'"
            osascript("""
            tell application "Ghostty" to activate
            delay 0.4
            tell application "System Events" to tell process "Ghostty"
              keystroke "t" using command down
              delay 0.5
              keystroke "\(cmd)"
              key code 36
            end tell
            """)
        } else if let p = it.path {
            // 交给正在运行的 Ghostty（等同拖文件夹到 Dock 图标），不新起实例
            NSWorkspace.shared.open([URL(fileURLWithPath: NSString(string: p).expandingTildeInPath)],
                                    withApplicationAt: URL(fileURLWithPath: "/Applications/Ghostty.app"),
                                    configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: 图标

    static func appIcon(for it: Item) -> NSImage? {
        let path: String?
        switch it.kind {
        case .chromeWindow: path = "/Applications/Google Chrome.app"
        case .editor: path = (it.app == "cursor") ? "/Applications/Cursor.app" : "/Applications/Visual Studio Code.app"
        case .zotero: path = "/Applications/Zotero.app"
        case .ghostty: path = "/Applications/Ghostty.app"
        case .url:
            if let u = it.url.flatMap(URL.init(string:)), let app = NSWorkspace.shared.urlForApplication(toOpen: u) { path = app.path } else { path = nil }
        case .shell: path = nil
        }
        guard let path, FileManager.default.fileExists(atPath: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
    }

    /// 主动触发两个系统权限弹窗：辅助功能 + 控制 Chrome 的自动化
    @MainActor static func requestPermissions() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
        osascript("tell application \"Google Chrome\" to if it is running then return count of windows")
        osascript("tell application \"System Events\" to return count of processes")
    }

    /// 从 ~/.ssh/config 读 Host 名，给添加条目时做下拉
    static func sshHosts() -> [String] {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/config")
        guard let s = try? String(contentsOf: f, encoding: .utf8) else { return [] }
        return s.split(separator: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.lowercased().hasPrefix("host "), !t.contains("*") else { return nil }
            return String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        }
    }
}
