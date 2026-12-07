import Foundation

/// User-defined project: requests whose URL starts with one of `baseURLs` belong to it.
struct Project: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Comma/space/newline separated base URLs, e.g. "https://api.example.com, https://media.example.com"
    var baseURLs: String

    var prefixes: [String] {
        baseURLs
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { Self.normalize(String($0)) }
            .filter { !$0.isEmpty }
    }

    func matches(_ url: String) -> Bool {
        let u = Self.normalize(url)
        return prefixes.contains { u.hasPrefix($0) }
    }

    /// Lowercased, scheme-less, no trailing slash — so "api.x.com" matches "https://api.x.com/v1".
    static func normalize(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://", "wss://", "ws://"] where v.hasPrefix(scheme) {
            v.removeFirst(scheme.count)
        }
        while v.hasSuffix("/") { v.removeLast() }
        return v
    }
}

enum ProjectStorage {
    private static let key = "rlogs.projects"

    static func load() -> [Project] {
        migrateFromNetLog()
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Project].self, from: data) else { return [] }
        return list
    }

    /// One-time import of settings from the app's previous name (NetLog, bundle id local.netlog).
    private static func migrateFromNetLog() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "rlogs.migrated") else { return }
        d.set(true, forKey: "rlogs.migrated")
        guard let old = UserDefaults(suiteName: "local.net" + "log") else { return }
        if d.data(forKey: key) == nil, let data = old.data(forKey: "net" + "log.projects") {
            d.set(data, forKey: key)
        }
        for k in ["selectedProject", "hideMedia", "zoom"] where d.object(forKey: k) == nil {
            if let v = old.object(forKey: k) { d.set(v, forKey: k) }
        }
    }

    static func save(_ projects: [Project]) {
        if let data = try? JSONEncoder().encode(projects) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
