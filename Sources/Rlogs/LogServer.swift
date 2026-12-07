import Foundation
import Network

/// Minimal HTTP server: accepts `POST /log` with a JSON LogEntry body.
final class LogServer {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "rlogs.server")
    private let onEntry: (LogEntry) -> Void
    private let maxSize = 20 * 1024 * 1024

    init(onEntry: @escaping (LogEntry) -> Void) {
        self.onEntry = onEntry
    }

    func start(port: UInt16) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Loopback only: accept logs from this Mac (simulators, emulators via 10.0.2.2,
        // devices via `adb reverse`), never from other machines on the same Wi-Fi.
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }

            if buffer.count > self.maxSize {
                self.respond(conn, status: "413 Payload Too Large"); return
            }

            if let (head, body) = Self.split(buffer) {
                let contentLength = Self.contentLength(head)
                if body.count >= contentLength {
                    self.process(head: head, body: body.prefix(contentLength), conn: conn)
                    return
                }
            }

            if isComplete || error != nil { conn.cancel(); return }
            self.receive(conn, buffer: buffer)
        }
    }

    private func process(head: String, body: Data, conn: NWConnection) {
        let requestLine = head.split(separator: "\r\n").first ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { respond(conn, status: "400 Bad Request"); return }

        if parts[0] == "GET" && parts[1] == "/ping" {
            respond(conn, status: "200 OK"); return
        }
        guard parts[0] == "POST", parts[1].hasPrefix("/log") else {
            respond(conn, status: "404 Not Found"); return
        }

        let decoder = JSONDecoder()
        if let entries = try? decoder.decode([LogEntry].self, from: body) {
            entries.forEach(onEntry)
            respond(conn, status: "200 OK")
        } else if let entry = try? decoder.decode(LogEntry.self, from: body) {
            onEntry(entry)
            respond(conn, status: "200 OK")
        } else {
            respond(conn, status: "400 Bad Request")
        }
    }

    private func respond(_ conn: NWConnection, status: String) {
        let resp = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
    }

    private static func split(_ data: Data) -> (String, Data)? {
        guard let range = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<range.lowerBound], as: UTF8.self)
        return (head, Data(data[range.upperBound...]))
    }

    private static func contentLength(_ head: String) -> Int {
        for line in head.split(separator: "\r\n") {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                return Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        return 0
    }
}
