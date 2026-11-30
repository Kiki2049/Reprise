import SwiftUI
import WebKit

struct NotesView: View {
    @Environment(Store.self) private var store
    let project: Project
    @State private var text = ""
    @State private var editing = false
    @State private var saveTask: Task<Void, Never>?
    @State private var loadedFor: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("备忘").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $editing) {
                    Text("预览").tag(false)
                    Text("编辑").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.mini).frame(width: 96)
                Button {
                    let path = store.notesURL(for: project).path
                    if let enc = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                       let u = URL(string: "obsidian://open?path=\(enc)") { NSWorkspace.shared.open(u) }
                } label: { Image(systemName: "arrow.up.forward.app").font(.system(size: 11)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("在 Obsidian 中打开")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            if editing {
                TextEditor(text: $text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 8).padding(.vertical, 6)
            } else {
                MarkdownPreview(markdown: text)
                    .onTapGesture(count: 2) { editing = true }
            }
        }
        .task(id: project.id) {
            loadedFor = nil
            text = store.notes(for: project)
            editing = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").count <= 1
            loadedFor = project.id
        }
        .onChange(of: text) { _, new in
            guard loadedFor == project.id else { return }
            saveTask?.cancel()
            saveTask = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { store.saveNotes(new, for: project) }
            }
        }
    }
}

/// 用 WKWebView + marked.js 渲染 markdown，样式跟随系统深浅色
struct MarkdownPreview: NSViewRepresentable {
    let markdown: String

    func makeNSView(context: Context) -> WKWebView {
        let wv = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        wv.setValue(false, forKey: "drawsBackground")
        wv.navigationDelegate = context.coordinator
        wv.loadHTMLString(Self.page, baseURL: nil)
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        context.coordinator.pending = markdown
        context.coordinator.flush(wv)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var ready = false
        var pending: String?
        func webView(_ wv: WKWebView, didFinish navigation: WKNavigation!) { ready = true; flush(wv) }
        func flush(_ wv: WKWebView) {
            guard ready, let md = pending else { return }
            pending = nil
            let data = try! JSONSerialization.data(withJSONObject: [md])
            let json = String(decoding: data, as: UTF8.self)
            wv.evaluateJavaScript("render(\(json)[0])")
        }
        func webView(_ wv: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let u = action.request.url {
                NSWorkspace.shared.open(u); decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
    }

    static let page = """
    <!doctype html><html><head><meta charset="utf-8">
    <style>
      :root { color-scheme: light dark; }
      html, body { margin: 0; background: transparent; }
      body { font: 13px/1.6 -apple-system, "PingFang SC", system-ui; color: -apple-system-label; padding: 10px 14px 24px; -webkit-user-select: text; }
      h1, h2, h3, h4 { font-weight: 600; line-height: 1.3; margin: 1.1em 0 .4em; }
      h1 { font-size: 17px; } h2 { font-size: 15px; } h3 { font-size: 13.5px; } h4 { font-size: 13px; }
      h1:first-child, h2:first-child { margin-top: .2em; }
      p, ul, ol, blockquote, pre, table { margin: .35em 0 .6em; }
      ul, ol { padding-left: 1.4em; } li { margin: .12em 0; }
      li.task { list-style: none; margin-left: -1.3em; } li.task input { margin: 0 .5em 0 0; vertical-align: -1px; }
      a { color: -apple-system-blue; text-decoration: none; } a:hover { text-decoration: underline; }
      code { font: 12px ui-monospace, "SF Mono", Menlo; background: rgba(127,127,127,.14); padding: .1em .35em; border-radius: 4px; }
      pre { background: rgba(127,127,127,.12); padding: 10px 12px; border-radius: 6px; overflow-x: auto; }
      pre code { background: none; padding: 0; }
      blockquote { border-left: 3px solid rgba(127,127,127,.4); margin-left: 0; padding: .1em .9em; color: -apple-system-secondary-label; }
      hr { border: 0; border-top: 1px solid rgba(127,127,127,.3); margin: 1em 0; }
      table { border-collapse: collapse; font-size: 12.5px; } th, td { border: 1px solid rgba(127,127,127,.3); padding: 4px 8px; }
      img { max-width: 100%; border-radius: 4px; }
      .wiki { color: -apple-system-purple; }
      .empty { color: -apple-system-tertiary-label; }
    </style></head><body><div id="out" class="empty">双击编辑</div>
    <script>\(markedJS)</script>
    <script>
      marked.use({ gfm: true, breaks: true });
      function render(md) {
        const el = document.getElementById('out');
        if (!md || !md.trim()) { el.className = 'empty'; el.textContent = '双击编辑'; return; }
        el.className = '';
        md = md.replace(/\\[\\[([^\\]|]+)(\\|([^\\]]+))?\\]\\]/g, (m, a, _, b) => '<span class="wiki">' + (b || a) + '</span>');
        let html = marked.parse(md);
        html = html.replace(/<li>\\s*\\[( |x|X)\\]\\s?/g, (m, c) => '<li class="task"><input type="checkbox" disabled' + (c === ' ' ? '' : ' checked') + '>');
        el.innerHTML = html;
      }
    </script></body></html>
    """
}
