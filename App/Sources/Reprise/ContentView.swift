import SwiftUI

struct ContentView: View {
    @Environment(Store.self) private var store
    @State private var selection: String?
    @State private var showNotes = true
    @State private var showNewProject = false
    @State private var projectToDelete: Project?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            if let id = selection, let p = store.projects.first(where: { $0.id == id }) {
                ProjectDetailView(project: p, showNotes: $showNotes, projectSelection: $selection)
                    .navigationSplitViewColumnWidth(min: 480, ideal: 640)
            } else {
                emptyDetail
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showNewProject) {
            NewProjectSheet { name, icon, color in
                let p = store.create(name: name, icon: icon, color: color)
                selection = p.id
            }
        }
        .confirmationDialog("删除项目 “\(projectToDelete?.name ?? "")”？", isPresented: Binding(get: { projectToDelete != nil }, set: { if !$0 { projectToDelete = nil } }), titleVisibility: .visible) {
            Button("移到废纸篓", role: .destructive) {
                if let p = projectToDelete { store.delete(p); if selection == p.id { selection = nil } }
            }
        } message: { Text("备忘文件会保留。") }
        .onAppear { if selection == nil { selection = store.projects.first?.id } }
        .onReceive(NotificationCenter.default.publisher(for: .dfNewProject)) { _ in showNewProject = true }
        .onReceive(NotificationCenter.default.publisher(for: .dfToggleNotes)) { _ in showNotes.toggle() }
        .alert("出错", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("好") {}
        } message: { Text(store.error ?? "") }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section {
                ForEach(store.projects) { p in
                    Label {
                        Text(p.name).font(.system(size: 13))
                    } icon: {
                        Image(systemName: p.symbol).foregroundStyle(p.tint)
                    }
                    .tag(p.id)
                    .contextMenu {
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([Store.root.appendingPathComponent(p.name)])
                        }
                        Divider()
                        Button("删除…", role: .destructive) { projectToDelete = p }
                    }
                }
                .onMove { from, to in store.move(from: from, to: to) }
            } header: {
                Text("项目").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { showNewProject = true } label: {
                    Label("新建项目", systemImage: "plus").font(.system(size: 12))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private var emptyDetail: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2").font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
            Text("选择或新建一个项目").font(.system(size: 13)).foregroundStyle(.secondary)
            Button("新建项目") { showNewProject = true }.controlSize(.small)
        }
    }
}
