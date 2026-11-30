import Foundation

/// Zotero 7 本地 API（设置 → 高级 → 允许本机其它应用通信 + 本地 API）
enum ZoteroAPI {
    struct Hit: Identifiable { let id: String; let title: String; let creators: String; let attachmentKey: String? }
    static let base = "http://localhost:23119/api/users/0"

    static func search(_ q: String) async throws -> [Hit] {
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        let items = try await get("\(base)/items/top?q=\(enc)&limit=15")
        var hits: [Hit] = []
        for it in items {
            guard let d = it["data"] as? [String: Any], let key = d["key"] as? String else { continue }
            let title = d["title"] as? String ?? "(无标题)"
            let creators = (d["creators"] as? [[String: Any]] ?? []).prefix(2)
                .compactMap { $0["lastName"] as? String ?? $0["name"] as? String }.joined(separator: ", ")
            let children = (try? await get("\(base)/items/\(key)/children")) ?? []
            let pdf = children.first { (($0["data"] as? [String: Any])?["contentType"] as? String) == "application/pdf" }
            let att = (pdf?["data"] as? [String: Any])?["key"] as? String
            hits.append(Hit(id: key, title: title, creators: creators, attachmentKey: att))
        }
        return hits
    }

    private static func get(_ url: String) async throws -> [[String: Any]] {
        guard let u = URL(string: url) else { return [] }
        var req = URLRequest(url: u); req.timeoutInterval = 5
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }
}
