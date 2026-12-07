import SwiftUI

// MARK: - Ordered JSON model

/// JSON value that keeps object keys in their original order (JSONSerialization does not).
indirect enum JSONValue {
    case object([(String, JSONValue)])
    case array([JSONValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    static func parse(_ text: String) -> JSONValue? {
        var p = JSONParser(Array(text.utf8))
        guard let v = try? p.parseValue() else { return nil }
        p.skipWS()
        return p.atEnd ? v : nil
    }
}

private struct JSONParser {
    struct Fail: Error {}
    let b: [UInt8]
    var i = 0
    init(_ b: [UInt8]) { self.b = b }

    var atEnd: Bool { i >= b.count }

    mutating func skipWS() {
        while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 }
    }

    mutating func expect(_ c: UInt8) throws {
        guard i < b.count, b[i] == c else { throw Fail() }
        i += 1
    }

    mutating func literal(_ s: String) throws {
        for c in s.utf8 { try expect(c) }
    }

    mutating func parseValue() throws -> JSONValue {
        skipWS()
        guard i < b.count else { throw Fail() }
        switch b[i] {
        case UInt8(ascii: "{"):
            i += 1
            var pairs: [(String, JSONValue)] = []
            skipWS()
            if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(pairs) }
            while true {
                skipWS()
                let k = try parseString()
                skipWS()
                try expect(UInt8(ascii: ":"))
                pairs.append((k, try parseValue()))
                skipWS()
                guard i < b.count else { throw Fail() }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                try expect(UInt8(ascii: "}"))
                return .object(pairs)
            }
        case UInt8(ascii: "["):
            i += 1
            var items: [JSONValue] = []
            skipWS()
            if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .array(items) }
            while true {
                items.append(try parseValue())
                skipWS()
                guard i < b.count else { throw Fail() }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                try expect(UInt8(ascii: "]"))
                return .array(items)
            }
        case UInt8(ascii: "\""):
            return .string(try parseString())
        case UInt8(ascii: "t"): try literal("true"); return .bool(true)
        case UInt8(ascii: "f"): try literal("false"); return .bool(false)
        case UInt8(ascii: "n"): try literal("null"); return .null
        default:
            let start = i
            while i < b.count, "+-0123456789.eE".utf8.contains(b[i]) { i += 1 }
            guard i > start, let s = String(bytes: b[start..<i], encoding: .utf8),
                  Double(s) != nil else { throw Fail() }
            return .number(s)
        }
    }

    mutating func parseString() throws -> String {
        try expect(UInt8(ascii: "\""))
        var out: [UInt8] = []
        while i < b.count {
            let c = b[i]; i += 1
            if c == UInt8(ascii: "\"") { return String(decoding: out, as: UTF8.self) }
            guard c == UInt8(ascii: "\\") else { out.append(c); continue }
            guard i < b.count else { throw Fail() }
            let e = b[i]; i += 1
            switch e {
            case UInt8(ascii: "n"): out.append(0x0A)
            case UInt8(ascii: "t"): out.append(0x09)
            case UInt8(ascii: "r"): out.append(0x0D)
            case UInt8(ascii: "b"): out.append(0x08)
            case UInt8(ascii: "f"): out.append(0x0C)
            case UInt8(ascii: "u"):
                var u = try hex4()
                if (0xD800...0xDBFF).contains(u), i + 1 < b.count,
                   b[i] == UInt8(ascii: "\\"), b[i + 1] == UInt8(ascii: "u") {
                    i += 2
                    let lo = try hex4()
                    u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
                }
                out.append(contentsOf: String(UnicodeScalar(u).map(Character.init) ?? "\u{FFFD}").utf8)
            default: out.append(e) // \" \\ \/
            }
        }
        throw Fail()
    }

    mutating func hex4() throws -> UInt32 {
        guard i + 4 <= b.count,
              let s = String(bytes: b[i..<i + 4], encoding: .ascii),
              let v = UInt32(s, radix: 16) else { throw Fail() }
        i += 4
        return v
    }
}

// MARK: - Tree view

/// Collapsible JSON tree in the style of Chrome DevTools.
/// Rendered as one NSTextView so text can be drag-selected across rows.
/// Clicking anywhere on an Object/Array row toggles it. `expanded` holds open
/// node paths; the root path is "".
struct JSONTreeView: NSViewRepresentable {
    let root: JSONValue
    /// Identity of `root` (the raw body); used to skip needless rebuilds.
    let source: String
    @Binding var expanded: Set<String>

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextView {
        let tv = NSTextView(usingTextLayoutManager: false)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        // Keep our own colors on toggle rows; no underline / link blue.
        tv.linkTextAttributes = [.cursor: NSCursor.arrow]
        tv.delegate = context.coordinator
        return tv
    }

    func updateNSView(_ tv: NSTextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard c.renderedSource != source || c.renderedExpanded != expanded || c.renderedScale != DT.scale
        else { return }
        c.renderedSource = source
        c.renderedExpanded = expanded
        c.renderedScale = DT.scale
        tv.textStorage?.setAttributedString(JSONRenderer(expanded: expanded).render(root))
        tv.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 600
        guard let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        tc.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        return CGSize(width: width, height: ceil(lm.usedRect(for: tc).height))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: JSONTreeView
        var renderedSource: String?
        var renderedExpanded: Set<String>?
        var renderedScale: CGFloat?

        init(_ parent: JSONTreeView) { self.parent = parent }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let path = link as? String else { return false }
            if parent.expanded.contains(path) { parent.expanded.remove(path) } else { parent.expanded.insert(path) }
            return true
        }
    }
}

/// Builds the attributed text for the tree. Toggle rows carry a `.link` whose value is the node path.
private struct JSONRenderer {
    let expanded: Set<String>
    private let font = NSFont.monospacedSystemFont(ofSize: 12 * DT.scale, weight: .regular)
    private let arrowFont = NSFont.systemFont(ofSize: 8 * DT.scale)
    private var step: CGFloat { 18 * DT.scale }
    private var arrowW: CGFloat { 16 * DT.scale }

    init(expanded: Set<String>) { self.expanded = expanded }

    func render(_ root: JSONValue) -> NSAttributedString {
        let out = NSMutableAttributedString()
        node(key: nil, value: root, path: "", depth: 0, into: out)
        if out.length > 0 { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        return out
    }

    private func node(key: String?, value: JSONValue, path: String, depth: Int, into out: NSMutableAttributedString) {
        let indent = CGFloat(depth) * step
        switch value {
        case .object(let pairs):
            let summary = run("Object", DT.text)
            toggleRow(key: key, summary: summary, path: path, empty: pairs.isEmpty, indent: indent, into: out)
            if !pairs.isEmpty, expanded.contains(path) {
                for (k, v) in pairs { node(key: k, value: v, path: path + "/" + k, depth: depth + 1, into: out) }
            }
        case .array(let items):
            let summary = NSMutableAttributedString(attributedString: run("Array", DT.text))
            summary.append(run("[\(items.count)]", DT.jsonBool))
            toggleRow(key: key, summary: summary, path: path, empty: items.isEmpty, indent: indent, into: out)
            if !items.isEmpty, expanded.contains(path) {
                for (i, v) in items.enumerated() {
                    node(key: String(i), value: v, path: path + "/" + String(i), depth: depth + 1, into: out)
                }
            }
        default:
            let line = NSMutableAttributedString()
            if let key { line.append(keyRun(key)) }
            line.append(leaf(value))
            line.append(run("\n", DT.text))
            line.addAttribute(.paragraphStyle, value: para(first: indent + arrowW, head: indent + arrowW),
                              range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
    }

    private func toggleRow(key: String?, summary: NSAttributedString, path: String, empty: Bool,
                           indent: CGFloat, into out: NSMutableAttributedString) {
        let line = NSMutableAttributedString()
        let arrow = empty ? " " : (expanded.contains(path) ? "▼" : "▶")
        line.append(NSAttributedString(string: arrow, attributes: [
            .font: arrowFont, .foregroundColor: NSColor(DT.dim), .baselineOffset: 1.5 * DT.scale,
        ]))
        line.append(run("\t", DT.text))
        if let key { line.append(keyRun(key)) }
        line.append(summary)
        let body = NSRange(location: 0, length: line.length)
        if !empty { line.addAttribute(.link, value: path, range: body) }
        line.append(run("\n", DT.text))
        let p = para(first: indent, head: indent + arrowW)
        p.tabStops = [NSTextTab(textAlignment: .left, location: indent + arrowW)]
        line.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: line.length))
        out.append(line)
    }

    private func para(first: CGFloat, head: CGFloat) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.firstLineHeadIndent = first
        p.headIndent = head
        p.paragraphSpacing = 3 * DT.scale
        p.lineBreakMode = .byCharWrapping
        return p
    }

    private func run(_ s: String, _ color: Color) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(color)])
    }

    private func keyRun(_ k: String) -> NSAttributedString { run(k + ": ", DT.jsonKey) }

    private func leaf(_ v: JSONValue) -> NSAttributedString {
        switch v {
        case .string(let s): return run("\"\(s)\"", DT.jsonString)
        case .number(let n): return run(n, DT.jsonNumber)
        case .bool(let b): return run(b ? "true" : "false", DT.jsonBool)
        case .null: return run("null", DT.jsonNull)
        default: return run("", DT.text)
        }
    }
}
