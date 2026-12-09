import Foundation
import Observation

@MainActor
@Observable
final class LogStore {
    static let port: UInt16 = 9876
    static let maxEntries = 5000

    var entries: [LogEntry] = []
    var serverError: String?
    var paused = false
    var sources: [Source] = []
    var projectList: [Project] = ProjectStorage.load() {
        didSet {
            ProjectStorage.save(projectList)
            reassignProjects()
        }
    }

    static let otherProject = "Other"
    private var discovery: Discovery?

    private var server: LogServer?
    private let fileQueue = DispatchQueue(label: "rlogs.file")
    let logDir: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Rlogs", isDirectory: true)

    /// User projects first, then any extra names seen (e.g. from POST /log), then "Other".
    var projects: [String] {
        let defined = projectList.map(\.name)
        let extra = Set(entries.map(\.project)).subtracting(defined).subtracting([Self.otherProject]).sorted()
        let hasOther = entries.contains { $0.project == Self.otherProject }
        return defined + extra + (hasOther ? [Self.otherProject] : [])
    }

    init() {
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        let server = LogServer { [weak self] entry in
            Task { @MainActor in self?.add(entry) }
        }
        do {
            try server.start(port: Self.port)
            self.server = server
        } catch {
            serverError = "Port \(Self.port): \(error.localizedDescription)"
        }
        let discovery = Discovery(
            onEntry: { [weak self] entry in Task { @MainActor in self?.add(entry) } },
            onSourcesChanged: { [weak self] in self?.sources = $0 })
        discovery.start()
        self.discovery = discovery
    }

    func connect(uri: String) { discovery?.connect(uri: uri) }

    private func projectName(for entry: LogEntry) -> String {
        if let p = projectList.first(where: { $0.matches(entry.url) }) { return p.name }
        return entry.project.isEmpty ? Self.otherProject : entry.project
    }

    private func reassignProjects() {
        for i in entries.indices {
            entries[i].project = projectList.first(where: { $0.matches(entries[i].url) })?.name
                ?? (entries[i].sentProject ?? Self.otherProject)
        }
    }

    func add(_ entry: LogEntry) {
        var entry = entry
        if entry.sentProject == nil && !entry.project.isEmpty { entry.sentProject = entry.project }
        entry.project = projectName(for: entry)
        // Completion of a request already shown as pending: replace that row in place
        // (even while paused, so it doesn't stay stuck at "…").
        if let i = entries.lastIndex(where: { $0.id == entry.id }) {
            entries[i] = entry
            if !entry.isPending { persist(entry) }
            return
        }
        guard !paused else { return }
        // Keep chronological order (history pulled on reconnect can arrive late).
        if let last = entries.last, last.receivedAt > entry.receivedAt {
            let idx = entries.lastIndex { $0.receivedAt <= entry.receivedAt }.map { $0 + 1 } ?? 0
            entries.insert(entry, at: idx)
        } else {
            entries.append(entry)
        }
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
        if !entry.isPending { persist(entry) }
    }

    func clear() { entries.removeAll() }

    /// Append to ~/Library/Logs/Rlogs/<project>.jsonl so Claude/CLI tools can read it too.
    private func persist(_ entry: LogEntry) {
        let dir = logDir
        fileQueue.async {
            var record = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(entry))) as? [String: Any] ?? [:]
            record["time"] = ISO8601DateFormatter().string(from: entry.receivedAt)
            guard var line = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
            line.append(0x0A)
            let safe = entry.project.replacingOccurrences(of: "/", with: "_")
            for name in ["\(safe).jsonl", "all.jsonl"] {
                let url = dir.appendingPathComponent(name)
                if let h = try? FileHandle(forWritingTo: url) {
                    h.seekToEndOfFile(); h.write(line); try? h.close()
                } else {
                    try? line.write(to: url)
                }
            }
        }
    }
}
