import AppKit
import Foundation

/// Self-updater backed by GitHub Releases.
/// Checks `releases/latest`, compares the tag (e.g. `v1.2`) with CFBundleShortVersionString,
/// downloads the `.zip` asset, swaps the .app bundle after quit and relaunches.
@MainActor
final class Updater {
    static let shared = Updater()
    static let repo = "raffazatyan/Rlogs"

    private var busy = false

    private struct Release: Decodable {
        let tag_name: String
        let body: String?
        let assets: [Asset]
    }
    private struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
    }

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// `silent`: launch-time check — show nothing unless an update exists.
    func check(silent: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let release = try await fetchLatest()
                let latest = String(release.tag_name.trimmingPrefix("v"))
                guard Self.isNewer(latest, than: currentVersion),
                      let asset = release.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
                    if !silent { alert("You're up to date", "Rlogs \(currentVersion) is the latest version.") }
                    return
                }
                let a = NSAlert()
                a.messageText = "Rlogs \(latest) is available"
                let notes = (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                a.informativeText = "You have \(currentVersion)." + (notes.isEmpty ? "" : "\n\n\(notes.prefix(1500))")
                a.addButton(withTitle: "Update & Restart")
                a.addButton(withTitle: "Later")
                NSApp.activate(ignoringOtherApps: true)
                guard a.runModal() == .alertFirstButtonReturn else { return }
                try await install(from: asset.browser_download_url)
            } catch {
                if !silent { alert("Update failed", error.localizedDescription) }
            }
        }
    }

    private func fetchLatest() async throws -> Release {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Rlogs-Updater", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("No releases found") }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    private func install(from url: URL) async throws {
        let dest = Bundle.main.bundleURL
        guard dest.pathExtension == "app" else { throw UpdateError("Not running from an .app bundle") }
        guard FileManager.default.isWritableFile(atPath: dest.deletingLastPathComponent().path) else {
            throw UpdateError("No write access to \(dest.deletingLastPathComponent().path)")
        }

        let (zip, _) = try await URLSession.shared.download(from: url)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("rlogs-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        try? FileManager.default.removeItem(at: zip)

        guard let newApp = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else { throw UpdateError("Archive has no .app") }

        // Swap after this process exits, then relaunch.
        let script = """
        while /bin/kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do /bin/sleep 0.2; done
        /bin/rm -rf "\(dest.path)"
        /bin/mv "\(newApp.path)" "\(dest.path)"
        /usr/bin/xattr -dr com.apple.quarantine "\(dest.path)" 2>/dev/null
        /bin/rm -rf "\(work.path)"
        /usr/bin/open "\(dest.path)"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        try p.run()
        NSApp.terminate(nil)
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError("\(tool) failed (\(p.terminationStatus))") }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

struct UpdateError: LocalizedError {
    let errorDescription: String?
    init(_ msg: String) { errorDescription = msg }
}
