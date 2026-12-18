import SwiftUI
import AppKit

struct ContentView: View {
    @Environment(LogStore.self) private var store
    @State private var selection: LogEntry.ID?
    @AppStorage("selectedProject") private var project = "All"
    @State private var search = ""
    @State private var onlyErrors = false
    @AppStorage("hideMedia") private var hideMedia = true
    @State private var showProjects = false
    @State private var showConnect = false

    private var filtered: [LogEntry] {
        store.entries.filter { e in
            (project == "All" || e.project == project)
            && (!onlyErrors || e.isError)
            && (!hideMedia || !e.isMedia)
            && (search.isEmpty
                || e.url.localizedCaseInsensitiveContains(search)
                || e.method.localizedCaseInsensitiveContains(search)
                || (e.statusCode.map { String($0).hasPrefix(search) } ?? false))
        }
    }

    var body: some View {
        let rows = filtered
        VStack(spacing: 0) {
            toolbar(count: rows.count)
            Divider().overlay(DT.border)
            SplitPane(storageKey: "splitLeftWidth", minLeft: 300, minRight: 260, defaultLeft: 860) {
                Group {
                    if store.entries.isEmpty { EmptyState() }
                    else { RequestTable(rows: rows, selection: $selection) }
                }
            } right: {
                Group {
                    if let id = selection, let entry = store.entries.first(where: { $0.id == id }) {
                        DetailView(entry: entry)
                    } else {
                        SummaryView(rows: rows) { search = $0 }
                    }
                }
                .background(DT.bg)
            }
            Divider().overlay(DT.border)
            statusBar(count: rows.count)
        }
        .background(DT.bg)
        .sheet(isPresented: $showProjects) { ProjectsSheet() }
        .sheet(isPresented: $showConnect) { ConnectSheet() }
    }

    private func toolbar(count: Int) -> some View {
        @Bindable var store = store
        return HStack(spacing: 10) {
            ToolButton(icon: store.paused ? "play.fill" : "pause.fill",
                       label: store.paused ? "Resume" : "Pause") { store.paused.toggle() }
            ToolButton(icon: "nosign", label: "Clear") { store.clear(); selection = nil }
                .keyboardShortcut("k")
            Divider().frame(height: 18)
            Picker("", selection: $project) {
                Text("All projects").tag("All")
                ForEach(store.projects, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 150)
            ToolButton(icon: "folder.badge.gearshape", label: "Projects") { showProjects = true }
            Toggle("Errors only", isOn: $onlyErrors)
                .toggleStyle(.checkbox).font(DT.ui)
            Toggle("Hide media", isOn: $hideMedia)
                .toggleStyle(.checkbox).font(DT.ui)
                .help("Hide images, video, fonts and other binary responses")
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(DT.dim)
                TextField("Filter", text: $search)
                    .textFieldStyle(.plain).font(DT.ui)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(DT.dim)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 4).stroke(DT.border))
            .frame(width: 280)
            ToolButton(icon: "folder", label: "Logs") { NSWorkspace.shared.open(store.logDir) }
        }
        .padding(.leading, 84).padding(.trailing, 12).frame(height: 40)
        .background(DT.panel)
    }

    private func statusBar(count: Int) -> some View {
        HStack {
            Text("\(count) requests" + (count != store.entries.count ? " (of \(store.entries.count))" : ""))
            Spacer()
            if store.sources.isEmpty {
                Text("No Flutter apps found — run one in debug/profile")
            } else {
                ForEach(store.sources) { src in
                    HStack(spacing: 4) {
                        Image(systemName: src.device.hasPrefix("Android") ? "smartphone" : "iphone")
                        Text("\(src.app ?? "app") · \(src.device)")
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .frame(maxWidth: 260)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                    .help(src.id)
                }
            }
            Button("Connect…") { showConnect = true }
                .buttonStyle(.borderless).foregroundStyle(DT.accent)
            Divider().frame(height: 10)
            if let err = store.serverError {
                Text(err).foregroundStyle(DT.err)
            } else {
                Circle().fill(store.paused ? DT.warn : DT.ok).frame(width: 7, height: 7)
                Text(store.paused ? "Paused" : "Listening on :\(String(LogStore.port))")
            }
        }
        .font(.system(size: 11 * DT.scale)).foregroundStyle(DT.dim)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(DT.panel)
    }
}

struct ToolButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(label, systemImage: icon).font(DT.ui)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(DT.text)
    }
}

// MARK: - Table

/// Optional list columns. Order here = order on screen and in the menu.
enum Column: String, CaseIterable, Identifiable {
    case method = "Method", status = "Status", project = "Project", type = "Type"
    case device = "Device", time = "Time", at = "At"
    var id: String { rawValue }

    var width: CGFloat {
        let base: CGFloat
        switch self {
        case .method: base = 62
        case .status: base = 48
        case .project: base = 96
        case .type: base = 48
        case .device: base = 120
        case .time: base = 70
        case .at: base = 66
        }
        return base * DT.scale
    }

    var defaultOn: Bool { self != .type && self != .device }
    /// When the pane is too narrow, drop these first.
    /// Method and Status are never auto-hidden — only via the columns menu.
    static let dropOrder: [Column] = [.device, .type, .project, .at, .time]
}

/// Persisted column visibility (UserDefaults keys "col.<Name>").
@MainActor @Observable
final class ColumnSettings {
    static let shared = ColumnSettings()
    var enabled: Set<Column>
    var showHost: Bool { didSet { UserDefaults.standard.set(showHost, forKey: "col.Host") } }

    private init() {
        let d = UserDefaults.standard
        enabled = Set(Column.allCases.filter { (d.object(forKey: "col.\($0.rawValue)") as? Bool) ?? $0.defaultOn })
        showHost = (d.object(forKey: "col.Host") as? Bool) ?? true
    }

    func toggle(_ c: Column) {
        if enabled.contains(c) { enabled.remove(c) } else { enabled.insert(c) }
        UserDefaults.standard.set(enabled.contains(c), forKey: "col.\(c.rawValue)")
    }

    func reset() {
        for c in Column.allCases { UserDefaults.standard.removeObject(forKey: "col.\(c.rawValue)") }
        enabled = Set(Column.allCases.filter(\.defaultOn))
        showHost = true
    }

    /// Enabled columns that fit into `width`, leaving room for Name.
    func visible(for width: CGFloat) -> [Column] {
        var cols = Column.allCases.filter { enabled.contains($0) }
        let minName = 120 * DT.scale
        func used() -> CGFloat { cols.reduce(0) { $0 + $1.width + 8 } + RequestTable.arrowWidth + 24 }
        for c in Column.dropOrder where width - used() < minName {
            cols.removeAll { $0 == c }
        }
        return cols
    }
}

struct ColumnsMenu: View {
    @Bindable var settings = ColumnSettings.shared
    var body: some View {
        Section("Show columns") {
            ForEach(Column.allCases) { c in
                Toggle(c.rawValue, isOn: Binding(
                    get: { settings.enabled.contains(c) },
                    set: { _ in settings.toggle(c) }))
            }
        }
        Divider()
        Toggle("Host in URL", isOn: $settings.showHost)
        Divider()
        Button("Reset columns") { settings.reset() }
    }
}

struct RequestTable: View {
    let rows: [LogEntry]
    @Binding var selection: LogEntry.ID?
    @State private var expanded = Set<LogEntry.ID>()
    @State private var width: CGFloat = 1000
    @FocusState private var focused: Bool
    private var settings = ColumnSettings.shared

    init(rows: [LogEntry], selection: Binding<LogEntry.ID?>) {
        self.rows = rows
        self._selection = selection
    }

    static var arrowWidth: CGFloat { 22 * DT.scale }

    var body: some View {
        let cols = settings.visible(for: width)
        let showHost = settings.showHost
        VStack(spacing: 0) {
            header(cols)
            Divider().overlay(DT.border)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { idx, e in
                            RequestRow(entry: e,
                                       cols: cols,
                                       showHost: showHost,
                                       striped: idx % 2 == 1,
                                       selected: selection == e.id,
                                       expanded: expanded.contains(e.id),
                                       onSelect: { selection = e.id; focused = true },
                                       onToggle: { toggle(e.id) })
                            .id(e.id)
                        }
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(.downArrow) { move(1, proxy); return .handled }
                .onKeyPress(.upArrow) { move(-1, proxy); return .handled }
                .onKeyPress(.space) {
                    if let id = selection { toggle(id) }
                    return .handled
                }
            }
        }
        .background(DT.bg)
        .background(GeometryReader { g in
            Color.clear
                .onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w }
        })
    }

    private func header(_ cols: [Column]) -> some View {
        HStack(spacing: 8) {
            ForEach(cols.filter { $0 == .method || $0 == .status }) { c in
                label(c.rawValue).frame(width: c.width, alignment: .leading)
            }
            label("Name").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(cols.filter { $0 != .method && $0 != .status }) { c in
                label(c.rawValue).frame(width: c.width, alignment: .leading)
            }
            Menu {
                ColumnsMenu()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11 * DT.scale, weight: .semibold))
                    .foregroundStyle(DT.dim)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: Self.arrowWidth)
            .help("Choose columns")
        }
        .padding(.horizontal, 12).frame(height: 28 * DT.scale)
        .background(DT.panel)
        .contentShape(Rectangle())
        .contextMenu { ColumnsMenu() }
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 11 * DT.scale, weight: .semibold)).foregroundStyle(DT.dim).lineLimit(1)
    }

    private func toggle(_ id: LogEntry.ID) {
        withAnimation(.easeInOut(duration: 0.18)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    private func move(_ delta: Int, _ proxy: ScrollViewProxy) {
        guard !rows.isEmpty else { return }
        let cur = rows.firstIndex { $0.id == selection } ?? (delta > 0 ? -1 : rows.count)
        let next = min(max(cur + delta, 0), rows.count - 1)
        selection = rows[next].id
        proxy.scrollTo(rows[next].id)
    }
}

struct RequestRow: View {
    let entry: LogEntry
    let cols: [Column]
    let showHost: Bool
    let striped: Bool
    let selected: Bool
    let expanded: Bool
    let onSelect: () -> Void
    let onToggle: () -> Void
    @State private var hover = false
    @State private var fullWidth: CGFloat = 0
    @State private var availWidth: CGFloat = .infinity

    /// True when the URL doesn't fit on one line — only then the expand arrow is shown.
    private var truncated: Bool { fullWidth > availWidth + 0.5 }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(cols.filter { $0 == .method || $0 == .status }) { cell($0) }
            urlText
                .lineLimit(expanded ? nil : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { availWidth = g.size.width }
                        .onChange(of: g.size.width) { _, w in availWidth = w }
                })
                .background(alignment: .leading) {
                    // Invisible single-line copy at natural width, used to detect truncation.
                    urlText.lineLimit(1).fixedSize().hidden()
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { fullWidth = g.size.width }
                                .onChange(of: g.size.width) { _, w in fullWidth = w }
                        })
                }
            ForEach(cols.filter { $0 != .method && $0 != .status }) { cell($0) }
            if truncated || expanded {
                arrowButton
            } else {
                Color.clear.frame(width: RequestTable.arrowWidth, height: 1)
            }
        }
        .font(DT.ui)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(background)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
        .onHover { hover = $0 }
    }

    private var arrowButton: some View {
            Button(action: onToggle) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10 * DT.scale, weight: .bold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .foregroundStyle(expanded || hover ? DT.text : DT.dim)
                    .frame(width: RequestTable.arrowWidth, height: 18 * DT.scale)
                    .background(RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(hover ? 0.08 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Collapse" : "Show full URL (Space)")
    }

    private var urlText: Text {
        let path = uuidMasked(entry.pathAndQuery, color: entry.isError ? DT.err : DT.text)
        return showHost ? Text(entry.host).foregroundColor(DT.dim) + path : path
    }

    @ViewBuilder
    private func cell(_ c: Column) -> some View {
        let e = entry
        Group {
            switch c {
            case .method:
                Badge(text: e.method, color: DT.method(e.method))
            case .status:
                Badge(text: e.statusText, color: DT.status(e))
            case .project:
                Text(e.project).foregroundStyle(DT.dim).lineLimit(1)
            case .type:
                Text(e.contentType).foregroundStyle(DT.dim).lineLimit(1)
            case .device:
                Text(e.device ?? "-").foregroundStyle(DT.dim).lineLimit(1).truncationMode(.middle)
            case .time:
                Text(e.durationMs.map { "\($0) ms" } ?? "-")
                    .foregroundStyle((e.durationMs ?? 0) > 1000 ? DT.warn : DT.text)
            case .at:
                Text(e.receivedAt, format: .dateTime.hour().minute().second())
                    .foregroundStyle(DT.dim)
            }
        }
        .frame(width: c.width, alignment: .leading)
    }

    private var background: Color {
        if selected { return DT.selected }
        if hover { return Color.white.opacity(0.05) }
        return striped ? DT.rowAlt : .clear
    }
}

// MARK: - Detail

struct DetailView: View {
    let entry: LogEntry
    @State private var tab = Tab.overview

    enum Tab: String, CaseIterable { case overview = "Overview", headers = "Headers", request = "Request", response = "Response" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { t in
                    Button { tab = t } label: {
                        VStack(spacing: 4) {
                            Text(t.rawValue).font(DT.ui)
                                .lineLimit(1).fixedSize()
                                .foregroundStyle(tab == t ? DT.text : DT.dim)
                            Rectangle().fill(tab == t ? DT.accent : .clear).frame(height: 2)
                        }
                        .padding(.horizontal, 9).padding(.top, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Menu {
                    Button("Copy URL") { copy(entry.url) }
                    Button("Copy as cURL") { copy(entry.curl) }
                    Button("Copy request body") { copy(entry.requestBody ?? "") }
                    Button("Copy response body") { copy(entry.responseBody ?? "") }
                    Button("Copy everything") { copy(entry.fullText) }
                } label: { Image(systemName: "doc.on.doc") }
                .menuStyle(.borderlessButton).fixedSize()
                .padding(.trailing, 12)
            }
            .background(DT.panel)
            Divider().overlay(DT.border)

            ScrollView {
                Group {
                    switch tab {
                    case .overview: overview
                    case .headers: headers
                    case .request: BodyView(text: entry.requestBody)
                    case .response: BodyView(text: entry.responseBody)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Request uri:").foregroundStyle(DT.dim).frame(width: 100, alignment: .leading)
                URLView(url: entry.url).id(entry.id)
                    .contextMenu { Button("Copy URL") { copyToPasteboard(entry.url) } }
                CopyButton(value: entry.url, help: "Copy URL").id(entry.id)
            }
            .font(DT.ui)
            .textSelection(.disabled)
            Row("Method", entry.method)
            Row("Status", entry.error != nil ? "Error" : entry.statusCode.map(String.init) ?? (entry.isSocket ? "socket.io event" : "Pending"), color: DT.status(entry))
            Row("Duration", entry.durationMs.map { "\($0) ms" } ?? "-")
            Row("Timestamp", entry.receivedAt.formatted(date: .abbreviated, time: .standard))
            Row("Project", entry.project)
            if let d = entry.device { Row("Device", d) }
            if let err = entry.error { Row("Error", err, color: DT.err) }
        }
        .textSelection(.enabled)
    }

    private var headers: some View {
        VStack(alignment: .leading, spacing: 14) {
            HeaderSection(title: "General", items: [
                ("Request URL", entry.url), ("Request Method", entry.method),
                ("Status Code", entry.statusCode.map(String.init) ?? "-"),
            ])
            HeaderSection(title: "Response Headers", items: sorted(entry.responseHeaders))
            HeaderSection(title: "Request Headers", items: sorted(entry.requestHeaders))
        }
    }

    private func sorted(_ h: [String: String]?) -> [(String, String)] {
        (h ?? [:]).sorted { $0.key.lowercased() < $1.key.lowercased() }.map { ($0.key, $0.value) }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

private struct Row: View {
    let k: String, v: String
    var color: Color = DT.text
    init(_ k: String, _ v: String, color: Color = DT.text) { self.k = k; self.v = v; self.color = color }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k + ":").foregroundStyle(DT.dim).frame(width: 100, alignment: .leading)
            Text(v).foregroundStyle(color)
        }
        .font(DT.ui)
    }
}

/// Text with every UUID / hex id replaced by a purple `UUID` / `ID` placeholder.
func uuidMasked(_ s: String, color: Color) -> Text {
    let ns = s as NSString
    var out = Text(""), last = 0
    for m in uuidRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
        if m.range.location > last {
            out = out + Text(ns.substring(with: NSRange(location: last, length: m.range.location - last))).foregroundColor(color)
        }
        out = out + Text(idLabel(ns.substring(with: m.range))).foregroundColor(DT.jsonKey)
        last = m.range.location + m.range.length
    }
    if last < ns.length { out = out + Text(ns.substring(from: last)).foregroundColor(color) }
    return out
}

/// Matches UUIDs and bare hex ids (24+ hex chars, e.g. Mongo ObjectId or 32-char ids).
let uuidRegex = try! NSRegularExpression(
    pattern: "(?<![0-9A-Za-z])(?:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}|[0-9a-fA-F]{24,})(?![0-9A-Za-z])")

/// Placeholder shown for a collapsed id: `{uuid}` for dashed UUIDs, `{id}` for bare hex ids.
func idLabel(_ value: String) -> String { value.contains("-") ? "{uuid}" : "{id}" }

/// Request URL with dimmed origin and UUIDs / hex ids collapsed to a purple `UUID` / `ID` token.
/// Hover a token to see the full value; click it to expand/collapse in place.
private struct URLView: View {
    let url: String
    @State private var expanded: Set<Int> = []

    private enum Seg { case origin(String), text(String), uuid(String) }

    private var segments: [Seg] {
        var rest = Substring(url)
        var out: [Seg] = []
        if let comps = URLComponents(string: url), let scheme = comps.scheme, let host = comps.host,
           let r = url.range(of: "\(scheme)://\(host)\(comps.port.map { ":\($0)" } ?? "")") , r.lowerBound == url.startIndex {
            out.append(.origin(String(url[r])))
            rest = url[r.upperBound...]
        }
        let str = String(rest)
        let ns = str as NSString
        var last = 0
        for m in uuidRegex.matches(in: str, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last {
                out += Self.chunks(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            }
            out.append(.uuid(ns.substring(with: m.range)))
            last = m.range.location + m.range.length
        }
        if last < ns.length { out += Self.chunks(ns.substring(from: last)) }
        return out
    }

    /// Splits plain text after URL delimiters so the flow layout can wrap there.
    private static func chunks(_ s: String) -> [Seg] {
        var out: [Seg] = [], cur = ""
        for c in s {
            cur.append(c)
            if "/?&=".contains(c) { out.append(.text(cur)); cur = "" }
        }
        if !cur.isEmpty { out.append(.text(cur)) }
        return out
    }

    var body: some View {
        let segs = segments
        FlowLayout {
            ForEach(segs.indices, id: \.self) { i in
                switch segs[i] {
                case .origin(let s): Text(s).foregroundStyle(DT.dim)
                case .text(let s): Text(s).foregroundStyle(DT.text)
                case .uuid(let s): UUIDToken(value: s, open: expanded.contains(i)) {
                    if expanded.contains(i) { expanded.remove(i) } else { expanded.insert(i) }
                }
                .contextMenu {
                    Button(s.contains("-") ? "Copy UUID" : "Copy ID") { copyToPasteboard(s) }
                    Button("Copy URL") { copyToPasteboard(url) }
                }
                }
            }
        }
    }
}

func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

/// Small copy icon that flips to a checkmark for a moment after copying.
private struct CopyButton: View {
    let value: String
    let help: String
    @State private var copied = false
    var body: some View {
        Button {
            copyToPasteboard(value)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .foregroundStyle(copied ? DT.ok : DT.dim)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct UUIDToken: View {
    let value: String
    let open: Bool
    let toggle: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: toggle) {
            Text(open ? value : idLabel(value))
                .foregroundStyle(DT.jsonKey)
                .underline(hover)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(value)
        .onHover { h in
            hover = h
            if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
            .onDisappear { if hover { NSCursor.pop(); hover = false } }
    }
}

/// Left-to-right wrapping layout; children taller lines align to the line top.
private struct FlowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? r.width, height: r.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = arrange(width: bounds.width, subviews: subviews)
        for (i, f) in r.frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY),
                              proposal: ProposedViewSize(f.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, maxW: CGFloat = 0
        for sv in subviews {
            var size = sv.sizeThatFits(.unspecified)
            if size.width > width { size = sv.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0 && x + size.width > width { x = 0; y += lineH; lineH = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width; lineH = max(lineH, size.height); maxW = max(maxW, x)
        }
        return (frames, maxW, y + lineH)
    }
}

private struct HeaderSection: View {
    let title: String
    let items: [(String, String)]
    @State private var open = true
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { open.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9 * DT.scale, weight: .bold))
                    Text(title).font(.system(size: 12 * DT.scale, weight: .semibold))
                    Text("(\(items.count))").foregroundStyle(DT.dim).font(DT.ui)
                }
            }
            .buttonStyle(.plain).foregroundStyle(DT.text)
            if open {
                if items.isEmpty {
                    Text("—").foregroundStyle(DT.dim).padding(.leading, 14)
                }
                ForEach(items.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(items[i].0 + ":").foregroundStyle(DT.key)
                        Text(items[i].1).foregroundStyle(DT.text)
                    }
                    .font(DT.mono)
                    .padding(.leading, 14)
                }
            }
        }
        .textSelection(.enabled)
    }
}

private struct BodyView: View {
    let text: String?
    @State private var raw = false
    /// Open node paths; only the root is open by default, everything else starts collapsed.
    @State private var expanded: Set<String> = [""]

    var body: some View {
        if let text, !text.isEmpty {
            let json = JSONValue.parse(text)
            VStack(alignment: .leading, spacing: 8) {
                if json != nil {
                    HStack {
                        Picker("", selection: $raw) {
                            Text("Tree").tag(false)
                            Text("Raw").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                        Spacer()
                        if !raw {
                            Button {
                                expanded = [""]
                            } label: {
                                Label("Collapse all", systemImage: "arrow.down.right.and.arrow.up.left")
                                    .font(DT.ui)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(DT.dim)
                            .disabled(expanded.count <= 1)
                            .help("Collapse all nodes")
                        }
                    }
                }
                if let json, !raw {
                    JSONTreeView(root: json, source: text, expanded: $expanded)
                } else {
                    Text(LogEntry.pretty(text)).font(DT.mono).foregroundStyle(DT.text)
                        .textSelection(.enabled)
                }
            }
            .onChange(of: text) { expanded = [""] }
        } else {
            Text("No body").font(DT.ui).foregroundStyle(DT.dim)
        }
    }
}

struct Badge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 10 * DT.scale, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
    }
}

struct EmptyState: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "network").font(.system(size: 40 * DT.scale, weight: .light)).foregroundStyle(DT.dim)
            Text("Waiting for requests…").font(.system(size: 15 * DT.scale, weight: .medium)).foregroundStyle(DT.text)
            Text("Add RlogsInterceptor to your Dio client and run the app.\nPOST JSON to http://<mac>:\(String(LogStore.port))/log")
                .multilineTextAlignment(.center).font(DT.ui).foregroundStyle(DT.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DT.bg)
    }
}
