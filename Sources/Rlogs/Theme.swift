import SwiftUI

/// Colors approximating Flutter DevTools dark theme.
enum DT {
    static let bg = Color(red: 0.12, green: 0.12, blue: 0.13)
    static let panel = Color(red: 0.16, green: 0.16, blue: 0.17)
    static let border = Color.white.opacity(0.08)
    static let rowAlt = Color.white.opacity(0.025)
    static let selected = Color(red: 0.16, green: 0.33, blue: 0.55)
    static let accent = Color(red: 0.33, green: 0.62, blue: 0.95)
    static let text = Color(white: 0.88)
    static let dim = Color(white: 0.55)
    static let ok = Color(red: 0.42, green: 0.80, blue: 0.47)
    static let warn = Color(red: 0.95, green: 0.70, blue: 0.30)
    static let err = Color(red: 0.95, green: 0.40, blue: 0.40)
    static let key = Color(red: 0.62, green: 0.80, blue: 0.98)
    static let string = Color(red: 0.80, green: 0.57, blue: 0.47)
    static let number = Color(red: 0.71, green: 0.81, blue: 0.66)
    static let bool = Color(red: 0.34, green: 0.61, blue: 0.84)
    // JSON tree (Chrome DevTools dark palette)
    static let jsonKey = Color(red: 0.62, green: 0.42, blue: 0.85)
    static let jsonString = Color(red: 0.89, green: 0.38, blue: 0.33)
    static let jsonNumber = Color(red: 0.52, green: 0.66, blue: 0.52)
    static let jsonBool = Color(red: 0.42, green: 0.55, blue: 1.0)
    static let jsonNull = Color(red: 0.66, green: 0.32, blue: 0.66)
    /// UI zoom (Cmd+ / Cmd- / Cmd0). Root view is re-identified on change so everything re-renders.
    nonisolated(unsafe) static var scale: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "zoom")
        return v == 0 ? 1 : CGFloat(v)
    }()
    static var mono: Font { .system(size: 12 * scale, design: .monospaced) }
    static var ui: Font { .system(size: 12 * scale) }

    static func method(_ m: String) -> Color {
        switch m.uppercased() {
        case "GET": return accent
        case "POST": return ok
        case "PUT", "PATCH": return warn
        case "DELETE": return err
        case LogEntry.wsIn.uppercased(): return Color(red: 0.36, green: 0.78, blue: 0.80)
        case LogEntry.wsOut.uppercased(): return Color(red: 0.78, green: 0.55, blue: 0.95)
        case LogEntry.wsState.uppercased(): return Color(white: 0.70)
        default: return dim
        }
    }

    static func status(_ e: LogEntry) -> Color {
        if e.error != nil { return err }
        guard let s = e.statusCode else { return e.isSocket ? DT.method(e.method) : dim }
        switch s {
        case 200..<300: return ok
        case 300..<400: return warn
        default: return err
        }
    }
}
