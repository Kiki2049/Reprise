import SwiftUI
import TOMLKit

@main
struct RepriseApp: App {
    @State private var store = Store()

    init() {
        // 调试用：Reprise --dump-toml <项目名>  把编码结果打到 stdout 后退出
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--dump-toml"), i + 1 < a.count {
            let s = Store()
            if let p = s.projects.first(where: { $0.name == a[i + 1] }) {
                print((try? TOMLEncoder(options: [.allowLiteralStrings, .allowMultilineStrings, .allowUnicodeStrings]).encode(p)) ?? "encode failed")
            } else { print("no such project") }
            exit(0)
        }
        if let i = a.firstIndex(of: "--states"), i + 1 < a.count {
            // 调试用：打印每个条目的打开状态判断
            let s = Store()
            if let p = s.projects.first(where: { $0.name == a[i + 1] }) {
                let snap = Launcher.Snapshot()
                var lines: [String] = []
                lines.append("time: \(Date())")
                lines.append("accessibility trusted: \(!snap.accessibilityMissing)   chromeDenied: \(snap.chromeDenied)")
                lines.append("chrome tabs: \(snap.chromeTabs.count)  chromeError: \(snap.chromeError ?? "none")")
                lines.append("bundle: \(Bundle.main.bundlePath)")
                lines.append("editor windows: \(snap.editorWindows)")
                lines.append("zotero tabs: \(snap.zoteroTabs?.count ?? -1) live: \(snap.zoteroLive) running: \(snap.zoteroRunning)")
                lines.append("ghostty: \(snap.ghostty)")
                for it in p.items { lines.append("\(it.kind.rawValue) \(it.title) -> \(Launcher.state(of: it, snap))") }
                let text = lines.joined(separator: "\n") + "\n"
                print(text)
                // 从 Finder/open 启动时看不到 stdout，顺手写进文件
                try? text.write(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Reprise/debug.log"), atomically: true, encoding: .utf8)
            }
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Reprise") {
            ContentView()
                .environment(store)
                .frame(minWidth: 760, minHeight: 480)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}          // 去掉 File 里的 New / Open
            CommandGroup(replacing: .help) {}             // 去掉 Help
            CommandGroup(replacing: .toolbar) {}          // 去掉 View 里的工具栏项
            CommandGroup(replacing: .sidebar) {}          // 去掉 View 里的侧栏项（View 菜单随之消失）
            CommandMenu("项目") {
                Button("新建项目…") { NotificationCenter.default.post(name: .dfNewProject, object: nil) }
                    .keyboardShortcut("n", modifiers: .command)
                Divider()
                Button("全部打开") { NotificationCenter.default.post(name: .dfOpenAll, object: nil) }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("全部关闭…") { NotificationCenter.default.post(name: .dfCloseAll, object: nil) }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                Divider()
                Button("打开所选") { NotificationCenter.default.post(name: .dfOpenSelected, object: nil) }
                    .keyboardShortcut("o", modifiers: .command)
                Button("关闭所选") { NotificationCenter.default.post(name: .dfCloseSelected, object: nil) }
                    .keyboardShortcut("w", modifiers: [.command, .option])
                Divider()
                Button("引入当前状态…") { NotificationCenter.default.post(name: .dfImport, object: nil) }
                    .keyboardShortcut("i", modifiers: .command)
                Button("添加条目…") { NotificationCenter.default.post(name: .dfAddItem, object: nil) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("刷新状态") { NotificationCenter.default.post(name: .dfRefresh, object: nil) }
                    .keyboardShortcut("r", modifiers: .command)
                Button("显示 / 隐藏备忘") { NotificationCenter.default.post(name: .dfToggleNotes, object: nil) }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView().environment(store)
        }
    }
}

extension Notification.Name {
    static let dfNewProject = Notification.Name("df.newProject")
    static let dfOpenAll = Notification.Name("df.openAll")
    static let dfCloseAll = Notification.Name("df.closeAll")
    static let dfOpenSelected = Notification.Name("df.openSelected")
    static let dfCloseSelected = Notification.Name("df.closeSelected")
    static let dfImport = Notification.Name("df.import")
    static let dfAddItem = Notification.Name("df.addItem")
    static let dfRefresh = Notification.Name("df.refresh")
    static let dfToggleNotes = Notification.Name("df.toggleNotes")
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @State private var notesRoot = ""

    var body: some View {
        Form {
            Section {
                LabeledContent("备忘目录") {
                    HStack(spacing: 8) {
                        Text(notesRoot.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Button("选择…") {
                            let p = NSOpenPanel()
                            p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
                            p.directoryURL = URL(fileURLWithPath: notesRoot)
                            if p.runModal() == .OK, let u = p.url { notesRoot = u.path; store.notesRoot = u.path }
                        }.controlSize(.small)
                    }
                }
                LabeledContent("项目配置") {
                    HStack(spacing: 8) {
                        Text("~/Reprise/projects").font(.system(size: 12)).foregroundStyle(.secondary)
                        Button("在 Finder 中显示") { NSWorkspace.shared.open(Store.root) }.controlSize(.small)
                    }
                }
            } footer: {
                Text("新项目的备忘保存为 备忘目录/项目名/项目名.md。条目保存在 project.toml。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Zotero 插件") {
                    HStack(spacing: 8) {
                        Text("读取阅读器标签").font(.system(size: 12)).foregroundStyle(.secondary)
                        Button("显示安装文件") {
                            let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Reprise/zotero-plugin/reprise-bridge.xpi")
                            NSWorkspace.shared.activateFileViewerSelecting([u])
                        }.controlSize(.small)
                    }
                }
                LabeledContent("辅助功能权限") {
                    HStack(spacing: 8) {
                        Text("读取编辑器窗口、控制 Ghostty").font(.system(size: 12)).foregroundStyle(.secondary)
                        Button("打开系统设置") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }.controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .onAppear { notesRoot = store.notesRoot }
    }
}

extension ProjectColor {
    var color: Color {
        switch self {
        case .gray: .gray
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        }
    }
}

extension Project {
    var tint: Color { ProjectColor(rawValue: color ?? "")?.color ?? .gray }
}
