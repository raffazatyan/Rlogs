import SwiftUI

/// Shown in the detail pane when no request is selected: quick stats for the current filter.
struct SummaryView: View {
    let rows: [LogEntry]
    let onPick: (String) -> Void

    struct Endpoint: Identifiable {
        let id: String
        let method: String
        let path: String
        var count = 0
        var totalMs = 0
        var timed = 0
        var errors = 0
        var avgMs: Int? { timed == 0 ? nil : totalMs / timed }
    }

    private var endpoints: [Endpoint] {
        var map: [String: Endpoint] = [:]
        for e in rows where !e.isMedia {
            let path = Self.normalize(e.path)
            let key = e.method + " " + e.host + path
            var ep = map[key] ?? Endpoint(id: key, method: e.method, path: path)
            ep.count += 1
            if let d = e.durationMs { ep.totalMs += d; ep.timed += 1 }
            if e.isError { ep.errors += 1 }
            map[key] = ep
        }
        return Array(map.values)
    }

    var body: some View {
        let eps = endpoints
        let api = rows.filter { !$0.isMedia }
        let durations = api.compactMap(\.durationMs)
        let avg = durations.isEmpty ? 0 : durations.reduce(0, +) / durations.count
        let errors = rows.filter(\.isError).count

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    StatCard(title: "Requests", value: "\(rows.count)", color: DT.accent)
                    StatCard(title: "Errors", value: "\(errors)", color: errors > 0 ? DT.err : DT.ok)
                    StatCard(title: "Avg time", value: "\(avg) ms", color: avg > 1000 ? DT.warn : DT.text)
                    StatCard(title: "Endpoints", value: "\(eps.count)", color: DT.text)
                }

                section("Methods") {
                    chips(Dictionary(grouping: rows, by: \.method)
                        .map { ($0.key, $0.value.count) }
                        .sorted { $0.1 > $1.1 }
                        .map { (m, c) in (m, c, DT.method(m)) })
                }

                section("Status") {
                    chips(Dictionary(grouping: rows, by: { Self.statusBucket($0) })
                        .map { ($0.key, $0.value.count) }
                        .sorted { $0.0 < $1.0 }
                        .map { (k, c) in (k, c, Self.bucketColor(k)) })
                }

                section("Most called") {
                    list(eps.sorted { $0.count > $1.count }.prefix(8)) { ep in
                        Text("\(ep.count)×").foregroundStyle(DT.text).bold()
                    }
                }

                section("Slowest (avg)") {
                    list(eps.filter { $0.avgMs != nil }.sorted { $0.avgMs! > $1.avgMs! }.prefix(5)) { ep in
                        Text("\(ep.avgMs!) ms").foregroundStyle(ep.avgMs! > 1000 ? DT.warn : DT.text)
                    }
                }

                let failing = eps.filter { $0.errors > 0 }.sorted { $0.errors > $1.errors }
                if !failing.isEmpty {
                    section("Failing") {
                        list(failing.prefix(5)) { ep in
                            Text("\(ep.errors) err").foregroundStyle(DT.err)
                        }
                    }
                }

                Text("Select a request to see headers and body · click an endpoint to filter")
                    .font(.system(size: 11 * DT.scale)).foregroundStyle(DT.dim)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(DT.ui)
        .monospacedDigit()
    }

    // MARK: - Pieces

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10 * DT.scale, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(DT.dim)
            content()
        }
    }

    private func chips(_ items: [(String, Int, Color)]) -> some View {
        FlowRow(items: items.map { ChipItem(label: $0.0, count: $0.1, color: $0.2) }) { item in
            HStack(spacing: 6) {
                Text(item.label).font(.system(size: 11 * DT.scale, weight: .semibold, design: .monospaced))
                    .foregroundStyle(item.color)
                Text("\(item.count)").foregroundStyle(DT.text)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(item.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func list<S: Sequence, V: View>(_ items: S, @ViewBuilder trailing: @escaping (Endpoint) -> V) -> some View
    where S.Element == Endpoint {
        VStack(spacing: 2) {
            ForEach(Array(items)) { ep in
                EndpointRow(ep: ep, trailing: trailing(ep)) { onPick(ep.path) }
            }
        }
    }

    // MARK: - Helpers

    /// Collapse ids so "/posts/01a2…/view" and "/posts/01b3…/view" count as one endpoint.
    static func normalize(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false).map { seg -> String in
            let s = String(seg)
            if s.isEmpty { return s }
            if s.allSatisfy(\.isNumber) { return ":id" }
            let hex = s.filter { $0.isHexDigit }.count
            if s.count >= 16 && Double(hex) / Double(s.count) > 0.8 { return ":id" }
            return s
        }.joined(separator: "/")
    }

    static func statusBucket(_ e: LogEntry) -> String {
        if e.error != nil && e.statusCode == nil { return "ERR" }
        guard let s = e.statusCode else { return e.isSocket ? "WS" : "…" }
        return "\(s / 100)xx"
    }

    static func bucketColor(_ k: String) -> Color {
        switch k {
        case "2xx": return DT.ok
        case "3xx": return DT.warn
        case "…": return DT.dim
        default: return DT.err
        }
    }
}

private struct ChipItem: Hashable {
    let label: String
    let count: Int
    let color: Color
}

private struct StatCard: View {
    let title: String
    let value: String
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10 * DT.scale)).foregroundStyle(DT.dim)
            Text(value).font(.system(size: 20 * DT.scale, weight: .semibold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct EndpointRow<V: View>: View {
    let ep: SummaryView.Endpoint
    let trailing: V
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Badge(text: ep.method, color: DT.method(ep.method))
                Text(ep.path).foregroundStyle(DT.text).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(Color.white.opacity(hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Filter by \(ep.path)")
    }
}
