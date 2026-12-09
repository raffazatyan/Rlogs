import Foundation

struct LogEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    var receivedAt = Date()
    var project: String
    var device: String?
    var method: String
    var url: String
    var statusCode: Int?
    var durationMs: Int?
    var requestHeaders: [String: String]?
    var requestBody: String?
    var responseHeaders: [String: String]?
    var responseBody: String?
    var error: String?
    /// Project name the app itself sent via POST /log (kept as fallback when no base URL matches).
    var sentProject: String?
    /// In-flight request (response not complete yet); replaced by the final entry with the same id.
    var isPending = false

    enum CodingKeys: String, CodingKey {
        case project, device, method, url, statusCode, durationMs
        case requestHeaders, requestBody, responseHeaders, responseBody, error
    }

    var path: String {
        guard let c = URLComponents(string: url) else { return url }
        return c.path.isEmpty ? url : c.path
    }

    /// Path + query, e.g. "/uploads/a.jpg?width=384"
    var pathAndQuery: String {
        guard let c = URLComponents(string: url), c.host != nil else { return url }
        let q = c.percentEncodedQuery.map { "?" + $0 } ?? ""
        return (c.percentEncodedPath.isEmpty ? "/" : c.percentEncodedPath) + q
    }

    var host: String { URLComponents(string: url)?.host ?? "" }

    var isError: Bool { error != nil || (statusCode ?? 0) >= 400 }

    // socket.io events (see flutter/rlogs_socket_tap.dart) reuse LogEntry with these methods.
    static let wsIn = "WS ↓", wsOut = "WS ↑", wsState = "WS"
    var isSocket: Bool { method.hasPrefix("WS") }

    /// Status badge text: HTTP code, ERR, "…" for pending HTTP, "—" for socket events.
    var statusText: String {
        if error != nil && statusCode == nil { return "ERR" }
        if let statusCode { return String(statusCode) }
        return isSocket ? "—" : "…"
    }

    var isMedia: Bool { VMServiceClient.isMedia(responseHeaders) }
}

extension LogEntry {
    var contentType: String {
        if isSocket { return "socket" }
        let ct = (responseHeaders ?? [:]).first { $0.key.lowercased() == "content-type" }?.value.lowercased() ?? ""
        if ct.contains("json") { return "json" }
        if ct.contains("html") { return "html" }
        if ct.contains("image") { return "image" }
        if ct.contains("text") { return "text" }
        return ct.isEmpty ? "-" : String(ct.split(separator: "/").last ?? "")
    }

    static func pretty(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "—" }
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]),
              let str = String(data: out, encoding: .utf8) else { return s }
        return str
    }

    var curl: String {
        var parts = ["curl -X \(method) '\(url)'"]
        for (k, v) in (requestHeaders ?? [:]).sorted(by: { $0.key < $1.key }) {
            parts.append("-H '\(k): \(v.replacingOccurrences(of: "'", with: "'\\''"))'")
        }
        if let b = requestBody, !b.isEmpty {
            parts.append("--data '\(b.replacingOccurrences(of: "'", with: "'\\''"))'")
        }
        return parts.joined(separator: " \\\n  ")
    }

    var fullText: String {
        func h(_ d: [String: String]?) -> String {
            guard let d, !d.isEmpty else { return "—" }
            return d.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        }
        return """
        \(method) \(url)
        Status: \(statusCode.map(String.init) ?? "-")  Duration: \(durationMs.map { "\($0)ms" } ?? "-")

        --- Request headers ---
        \(h(requestHeaders))

        --- Request body ---
        \(Self.pretty(requestBody))

        --- Response headers ---
        \(h(responseHeaders))

        --- Response body ---
        \(Self.pretty(responseBody))
        """
    }
}
