import Foundation

/// Connects to one Flutter app's Dart VM Service and streams its HTTP profile
/// (the same data DevTools' Network tab shows). No changes to the app's code needed.
actor VMServiceClient {
    nonisolated let wsURL: URL
    nonisolated let deviceLabel: String
    private let onEntry: @Sendable (LogEntry) -> Void
    private let onAppName: @Sendable (String) -> Void
    private let onClose: @Sendable () -> Void
    /// Returns false if another client is already attached to the same VM (e.g. app VM + its DDS proxy).
    private let claim: @Sendable (String) async -> Bool

    private var task: URLSessionWebSocketTask?
    private var nextId = 0
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var isolates: [String] = []
    private var lastTimestamp: [String: Int] = [:]
    private var seen = Set<String>()
    /// Requests already shown as pending, keyed like `seen` -> LogEntry id to replace on completion.
    private var inFlight: [String: UUID] = [:]
    private var running = false

    init(wsURL: URL, deviceLabel: String,
         onEntry: @escaping @Sendable (LogEntry) -> Void,
         onAppName: @escaping @Sendable (String) -> Void,
         onClose: @escaping @Sendable () -> Void,
         claim: @escaping @Sendable (String) async -> Bool) {
        self.wsURL = wsURL
        self.deviceLabel = deviceLabel
        self.onEntry = onEntry
        self.onAppName = onAppName
        self.onClose = onClose
        self.claim = claim
    }

    struct RPCError: Error { let message: String }

    func start() async {
        let session = URLSession(configuration: .ephemeral)
        let t = session.webSocketTask(with: wsURL)
        t.maximumMessageSize = 64 * 1024 * 1024
        task = t
        running = true
        t.resume()
        Task { await self.receiveLoop() }

        do {
            // Same VM can be reachable via several URLs (Flutter's DDS advertises itself over
            // Bonjour too) — attach only once per VM, or every request shows up twice.
            let vm = try await call("getVM")
            let identity = "\(vm["pid"] ?? "?")@\(vm["startTime"] ?? "?")"
            guard await claim(identity) else {
                NSLog("Rlogs: \(wsURL) is a duplicate of an attached VM (\(identity)) — skipping")
                stop(); return
            }
            try await refreshIsolates()
            guard !isolates.isEmpty else { throw RPCError(message: "no isolates") }
        } catch {
            NSLog("Rlogs: handshake failed \(wsURL): \(error)")
            stop(); return
        }
        NSLog("Rlogs: connected \(wsURL) isolates=\(isolates)")
        // socket.io traffic posted by the app via dart:developer postEvent("rlogs.socket", …)
        _ = try? await call("streamListen", ["streamId": "Extension"])

        var tick = 0
        while running {
            do {
                if tick % 5 == 4 { try await refreshIsolates() }
                for iso in isolates { try await poll(iso) }
            } catch {
                NSLog("Rlogs: poll failed \(wsURL): \(error)")
                stop(); return
            }
            tick += 1
            try? await Task.sleep(for: .milliseconds(1000))
        }
    }

    func stop() {
        guard running else { return }
        running = false
        task?.cancel(with: .goingAway, reason: nil)
        for (_, c) in pending { c.resume(throwing: RPCError(message: "closed")) }
        pending.removeAll()
        onClose()
    }

    // MARK: - RPC

    private func receiveLoop() async {
        while running, let task {
            do {
                let msg = try await task.receive()
                let data: Data
                switch msg {
                case .string(let s): data = Data(s.utf8)
                case .data(let d): data = d
                @unknown default: continue
                }
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if obj["method"] as? String == "streamNotify" {
                    handleStreamEvent(obj["params"] as? [String: Any]); continue
                }
                guard let id = obj["id"] as? String,
                      let cont = pending.removeValue(forKey: id) else { continue }
                if let result = obj["result"] as? [String: Any] {
                    cont.resume(returning: result)
                } else {
                    let err = (obj["error"] as? [String: Any])?["message"] as? String ?? "rpc error"
                    cont.resume(throwing: RPCError(message: err))
                }
            } catch {
                NSLog("Rlogs: receive failed \(wsURL): \(error)")
                stop(); return
            }
        }
    }

    private func call(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        guard running, let task else { throw RPCError(message: "not connected") }
        nextId += 1
        let id = String(nextId)
        let payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let text = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            task.send(.string(text)) { error in
                if let error {
                    Task { await self.fail(id: id, error: error) }
                }
            }
        }
    }

    private func fail(id: String, error: Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }

    // MARK: - HTTP profile

    private func refreshIsolates() async throws {
        let vm = try await call("getVM")
        let list = (vm["isolates"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        for iso in list where !isolates.contains(iso) {
            // Not every isolate has dart:io extensions — ignore failures.
            if (try? await call("ext.dart.io.httpEnableTimelineLogging", ["isolateId": iso, "enabled": true])) != nil {
                isolates.append(iso)
                if let info = try? await call("getIsolate", ["isolateId": iso]),
                   let uri = (info["rootLib"] as? [String: Any])?["uri"] as? String {
                    onAppName(Self.appName(fromRootLib: uri))
                }
            }
        }
        isolates.removeAll { !list.contains($0) }
    }

    private func poll(_ iso: String) async throws {
        var params: [String: Any] = ["isolateId": iso]
        if let ts = lastTimestamp[iso] { params["updatedSince"] = ts }
        let profile: [String: Any]
        do {
            profile = try await call("ext.dart.io.getHttpProfile", params)
        } catch let e as RPCError where e.message != "closed" && e.message != "not connected" {
            isolates.removeAll { $0 == iso }   // isolate gone (hot restart) — dropped, re-added on refresh
            return
        }
        if let ts = profile["timestamp"] as? Int { lastTimestamp[iso] = ts }

        for req in profile["requests"] as? [[String: Any]] ?? [] {
            guard let id = (req["id"] as? String) ?? (req["id"] as? Int).map(String.init) else { continue }
            let key = "\(iso)#\(id)"
            guard !seen.contains(key) else { continue }
            let request = req["request"] as? [String: Any]
            let response = req["response"] as? [String: Any]
            // Top-level `endTime` only means the request was sent; the response is done
            // when `isResponseComplete` / `response.endTime` is set (or on error).
            let failed = request?["error"] != nil || response?["error"] != nil
            let finished = failed || req["isResponseComplete"] as? Bool == true || response?["endTime"] != nil
            let entryId = inFlight[key] ?? UUID()

            guard finished else {
                // Show it as pending now; the same row is replaced once the response completes.
                if inFlight[key] == nil {
                    inFlight[key] = entryId
                    onEntry(makeEntry(summary: req, detail: [:], id: entryId, pending: true))
                }
                continue
            }
            seen.insert(key)
            inFlight[key] = nil

            let respHeaders = Self.headers(response?["headers"])
            var detail: [String: Any] = [:]
            if !Self.isMedia(respHeaders) {
                detail = (try? await call("ext.dart.io.getHttpProfileRequest", ["isolateId": iso, "id": id])) ?? [:]
            }
            onEntry(makeEntry(summary: req, detail: detail, id: entryId, pending: false))
        }
    }

    private func makeEntry(summary: [String: Any], detail: [String: Any], id: UUID, pending: Bool) -> LogEntry {
        let request = (detail["request"] ?? summary["request"]) as? [String: Any]
        let response = (detail["response"] ?? summary["response"]) as? [String: Any]
        let start = summary["startTime"] as? Int
        let end = summary["endTime"] as? Int ?? response?["endTime"] as? Int
        let respHeaders = Self.headers(response?["headers"])

        var entry = LogEntry(
            project: "",
            device: deviceLabel,
            method: summary["method"] as? String ?? "?",
            url: summary["uri"] as? String ?? "",
            statusCode: response?["statusCode"] as? Int,
            durationMs: (start != nil && end != nil) ? (end! - start!) / 1000 : nil,
            requestHeaders: Self.headers(request?["headers"]),
            requestBody: Self.body(detail["requestBody"], headers: Self.headers(request?["headers"])),
            responseHeaders: respHeaders,
            responseBody: Self.isMedia(respHeaders)
                ? "<\(Self.contentType(respHeaders) ?? "binary")>"
                : Self.body(detail["responseBody"], headers: respHeaders),
            error: (request?["error"] ?? response?["error"]) as? String
        )
        entry.id = id
        entry.isPending = pending
        if let start { entry.receivedAt = Date(timeIntervalSince1970: Double(start) / 1_000_000) }
        return entry
    }

    // MARK: - socket.io (Extension stream)

    /// Event from the app's RlogsSocketTap: extensionData = {dir: in|out|state|error, event, url, data}.
    private func handleStreamEvent(_ params: [String: Any]?) {
        guard let ev = params?["event"] as? [String: Any],
              ev["extensionKind"] as? String == "rlogs.socket",
              let d = ev["extensionData"] as? [String: Any] else { return }
        let dir = d["dir"] as? String ?? "in"
        let event = d["event"] as? String ?? "?"
        let base = (d["url"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let payload = d["data"] as? String
        let method: String
        switch dir {
        case "out": method = LogEntry.wsOut
        case "in": method = LogEntry.wsIn
        default: method = LogEntry.wsState
        }
        var entry = LogEntry(
            project: "",
            device: deviceLabel,
            method: method,
            url: "\(base)/socket.io/\(event)",
            statusCode: nil,
            durationMs: nil,
            requestBody: dir == "out" ? payload : nil,
            responseBody: dir == "out" ? nil : payload,
            error: dir == "error" ? (payload ?? event) : nil
        )
        if let ts = ev["timestamp"] as? Int { entry.receivedAt = Date(timeIntervalSince1970: Double(ts) / 1000) }
        onEntry(entry)
    }

    // MARK: - Helpers

    static func headers(_ raw: Any?) -> [String: String]? {
        guard let dict = raw as? [String: Any] else { return nil }
        var out: [String: String] = [:]
        for (k, v) in dict {
            if let arr = v as? [Any] { out[k] = arr.map { "\($0)" }.joined(separator: ", ") }
            else { out[k] = "\(v)" }
        }
        return out
    }

    static func contentType(_ h: [String: String]?) -> String? {
        h?.first { $0.key.lowercased() == "content-type" }?.value.lowercased()
    }

    static func isMedia(_ h: [String: String]?) -> Bool {
        guard let ct = contentType(h) else { return false }
        return ["image/", "video/", "audio/", "font/", "application/octet-stream", "application/pdf", "application/zip"]
            .contains { ct.hasPrefix($0) }
    }

    static func body(_ raw: Any?, headers: [String: String]?) -> String? {
        guard let ints = raw as? [Int], !ints.isEmpty else { return nil }
        let limit = 2 * 1024 * 1024
        let bytes = ints.prefix(limit).map { UInt8(truncatingIfNeeded: $0) }
        guard let s = String(bytes: bytes, encoding: .utf8) else { return "<\(ints.count) bytes binary>" }
        return ints.count > limit ? s + "\n… [truncated, \(ints.count) bytes total]" : s
    }

    /// "package:my_app/main.dart" -> "my_app"
    static func appName(fromRootLib uri: String) -> String {
        if uri.hasPrefix("package:") {
            return String(uri.dropFirst("package:".count).split(separator: "/").first ?? "")
        }
        return URL(string: uri)?.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent ?? uri
    }

    /// Accepts http://127.0.0.1:1234/TOKEN=/ or ws://.../ws and returns the ws URL.
    static func wsURL(from s: String) -> URL? {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.hasPrefix("http://") { v = "ws://" + v.dropFirst("http://".count) }
        if v.hasPrefix("https://") { v = "wss://" + v.dropFirst("https://".count) }
        if !v.hasSuffix("/ws") { v = (v.hasSuffix("/") ? v : v + "/") + "ws" }
        return URL(string: v)
    }
}
