import Foundation
import dnssd

/// A Flutter app Rlogs is attached to.
struct Source: Identifiable, Hashable {
    let id: String          // ws URL
    var device: String
    var app: String?
}

/// Finds running Flutter apps (debug/profile) on Android devices/emulators (adb logcat)
/// and iOS simulators on this Mac (Bonjour `_dartVmService._tcp`), then attaches a VMServiceClient.
@MainActor
final class Discovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let onEntry: @Sendable (LogEntry) -> Void
    private let onSourcesChanged: ([Source]) -> Void

    private var clients: [String: VMServiceClient] = [:]
    private var sources: [String: Source] = [:]
    /// URIs that failed or closed — don't hammer them again.
    private var dead = Set<String>()
    private var androidNames: [String: String] = [:]
    /// VM identity (pid@startTime) -> client key that owns it.
    private var vmOwners: [String: String] = [:]

    private let browser = NetServiceBrowser()
    private var resolving: [NetService] = []
    /// Live TXT queries, keyed by service full name.
    private var txtQueries: [String: TXTQuery] = [:]
    private var timer: Timer?

    init(onEntry: @escaping @Sendable (LogEntry) -> Void, onSourcesChanged: @escaping ([Source]) -> Void) {
        self.onEntry = onEntry
        self.onSourcesChanged = onSourcesChanged
        super.init()
    }

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_dartVmService._tcp.", inDomain: "local.")
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scanAndroid() }
        }
        scanAndroid()
    }

    /// Manual attach — paste the "Dart VM service is listening on …" URL.
    func connect(uri: String, device: String = "Manual") {
        guard let url = VMServiceClient.wsURL(from: uri) else { return }
        dead.remove(url.absoluteString)
        attach(url, device: device)
    }

    private func attach(_ url: URL, device: String) {
        let key = url.absoluteString
        guard clients[key] == nil, !dead.contains(key) else { return }
        NSLog("Rlogs: attach \(key) [\(device)]")
        let client = VMServiceClient(
            wsURL: url, deviceLabel: device,
            onEntry: onEntry,
            onAppName: { [weak self] name in
                Task { @MainActor in
                    self?.sources[key]?.app = name
                    self?.publish()
                }
            },
            onClose: { [weak self] in
                Task { @MainActor in self?.detach(key) }
            },
            claim: { [weak self] identity in
                await self?.claimVM(identity, key: key) ?? false
            })
        clients[key] = client
        sources[key] = Source(id: key, device: device)
        publish()
        Task { await client.start() }
    }

    private func claimVM(_ identity: String, key: String) -> Bool {
        if let owner = vmOwners[identity], owner != key, clients[owner] != nil { return false }
        vmOwners[identity] = key
        return true
    }

    private func detach(_ key: String) {
        clients[key] = nil
        sources[key] = nil
        vmOwners = vmOwners.filter { $0.value != key }
        dead.insert(key)
        publish()
    }

    private func publish() {
        // Only show sources that actually produced an app name (i.e. handshake succeeded).
        onSourcesChanged(sources.values.filter { $0.app != nil }.sorted { $0.device < $1.device })
    }

    // MARK: - Android

    nonisolated static let adbPath: String? = {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            env["ANDROID_HOME"].map { "\($0)/platform-tools/adb" },
            env["ANDROID_SDK_ROOT"].map { "\($0)/platform-tools/adb" },
            "\(home)/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb", "/usr/local/bin/adb",
        ].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    private var scanning = false

    private func scanAndroid() {
        guard let adb = Self.adbPath, !scanning else { return }
        scanning = true
        let known = Set(clients.keys).union(dead)
        let names = androidNames
        Task.detached {
            var found: [(URL, String, String, String?)] = []  // url, device, serial, name
            let devices = Shell.run(adb, ["devices"])
                .split(separator: "\n").dropFirst()
                .compactMap { line -> String? in
                    let parts = line.split(separator: "\t")
                    return parts.count == 2 && parts[1] == "device" ? String(parts[0]) : nil
                }
            for serial in devices {
                let log = Shell.run(adb, ["-s", serial, "logcat", "-d", "-v", "raw", "-s", "flutter:I"])
                guard let line = log.split(separator: "\n").last(where: { $0.contains("Dart VM service is listening on") }),
                      let range = line.range(of: "http://"),
                      let devURL = URL(string: String(line[range.lowerBound...]).trimmingCharacters(in: .whitespaces)),
                      let devPort = devURL.port else { continue }
                let token = devURL.path   // "/TOKEN=/"
                let marker = "android:\(serial):\(devPort)\(token)"
                if known.contains(where: { $0.hasSuffix("#" + marker) }) { continue }

                let fwd = Shell.run(adb, ["-s", serial, "forward", "tcp:0", "tcp:\(devPort)"])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let hostPort = Int(fwd),
                      var url = VMServiceClient.wsURL(from: "http://127.0.0.1:\(hostPort)\(token)") else { continue }
                url = URL(string: url.absoluteString + "#" + marker)!
                var name = names[serial]
                if name == nil {
                    let avd = Shell.run(adb, ["-s", serial, "emu", "avd", "name"])
                        .components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let model = Shell.run(adb, ["-s", serial, "shell", "getprop", "ro.product.model"])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    name = serial.hasPrefix("emulator") ? (avd ?? model) : (model.isEmpty ? serial : model)
                }
                found.append((url, "Android · \(name ?? serial)", serial, name))
            }
            let result = found
            await MainActor.run {
                for (url, device, serial, name) in result {
                    if let name { self.androidNames[serial] = name }
                    // De-dupe on the marker (host port differs per forward).
                    let marker = url.fragment ?? ""
                    if self.clients.keys.contains(where: { $0.hasSuffix("#" + marker) })
                        || self.dead.contains(where: { $0.hasSuffix("#" + marker) }) { continue }
                    self.attach(url, device: device)
                }
                self.scanning = false
            }
        }
    }

    // MARK: - iOS (Bonjour)

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            service.delegate = self
            resolving.append(service)
            service.resolve(withTimeout: 5)
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            resolving.removeAll { $0 === sender }
            // Only apps running on this Mac (iOS simulators). Flutter apps on other people's
            // iPhones in the same Wi-Fi also advertise _dartVmService — ignore them.
            guard Self.isLocal(sender.hostName) else { return }
            let port = sender.port, service = sender.name, regtype = sender.type, domain = sender.domain
            let resolved = sender.txtRecordData()
                .flatMap { NetService.dictionary(fromTXTRecord: $0)["authCode"] }
                .flatMap { String(data: $0, encoding: .utf8) } ?? ""

            Task.detached {
                let name = Self.simulatorName(listeningOn: port) ?? service
                await MainActor.run {
                    let device = "iOS Simulator · \(name)"
                    self.attach(port: port, auth: resolved, device: device)
                    // NetService hands back just one TXT record. After an app restart mDNS can
                    // still cache the previous run's record (same name, often the same port,
                    // stale authCode → 403), so the live one is never tried. Ask for every TXT
                    // record of this service and try each authCode; stale ones die on handshake.
                    self.queryAllAuthCodes(service: service, regtype: regtype, domain: domain) { auth in
                        self.attach(port: port, auth: auth, device: device)
                    }
                }
            }
        }
    }

    private func attach(port: Int, auth: String, device: String) {
        let path = auth.isEmpty ? "/" : "/\(auth)/"
        guard let url = VMServiceClient.wsURL(from: "http://127.0.0.1:\(port)\(path)") else { return }
        attach(url, device: device)
    }

    private func queryAllAuthCodes(service: String, regtype: String, domain: String,
                                   onAuth: @escaping @MainActor (String) -> Void) {
        guard let query = TXTQuery(service: service, regtype: regtype, domain: domain, onAuth: onAuth) else { return }
        let key = query.fullName
        txtQueries[key] = query
        // Cached records answer immediately; a few seconds is plenty.
        Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            Task { @MainActor in
                if self?.txtQueries[key] === query { self?.txtQueries[key] = nil }
            }
        }
    }

    /// Maps a VM service port on this Mac to the simulator running it, e.g. "iPhone Air (iOS 26.4)".
    /// The app process lives under ~/Library/Developer/CoreSimulator/Devices/<UDID>/…
    nonisolated static func simulatorName(listeningOn port: Int) -> String? {
        let pid = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"])
            .split(separator: "\n").first.map(String.init)
        guard let pid else { return nil }
        // Flutter's DDS proxy: `dart development-service --vm-service-uri=http://127.0.0.1:PORT/…`
        let args = Shell.run("/bin/ps", ["-ww", "-o", "args=", "-p", pid])
        if args.contains("development-service"),
           let r = args.range(of: #"--vm-service-uri=http://[^:\s]+:(\d+)"#, options: .regularExpression),
           let vmPort = Int(args[r].split(separator: ":").last ?? ""), vmPort != port {
            return simulatorName(listeningOn: vmPort)
        }
        let path = Shell.run("/bin/ps", ["-o", "comm=", "-p", pid])
        guard let r = path.range(of: #"CoreSimulator/Devices/([0-9A-Fa-f-]{36})/"#, options: .regularExpression)
        else { return nil }
        let udid = String(path[r].dropFirst("CoreSimulator/Devices/".count).dropLast())
        let json = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j"], timeout: 8)
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let byRuntime = obj["devices"] as? [String: [[String: Any]]] else { return nil }
        for (runtime, devices) in byRuntime {
            guard let d = devices.first(where: { ($0["udid"] as? String) == udid }),
                  let name = d["name"] as? String else { continue }
            // "com.apple.CoreSimulator.SimRuntime.iOS-26-4" -> "iOS 26.4"
            let os = runtime.split(separator: ".").last.map {
                let parts = $0.split(separator: "-")
                return parts.first.map { String($0) + " " + parts.dropFirst().joined(separator: ".") } ?? String($0)
            }
            return os.map { "\(name) (\($0))" } ?? name
        }
        return nil
    }

    nonisolated func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        MainActor.assumeIsolated { resolving.removeAll { $0 === sender } }
    }

    private static func isLocal(_ hostName: String?) -> Bool {
        guard let h = hostName?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return true }
        let me = (Host.current().localizedName ?? "").lowercased().replacingOccurrences(of: " ", with: "-")
        let mine = ProcessInfo.processInfo.hostName.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return h == mine || h.hasPrefix(me) || h == "localhost"
    }
}

enum Shell {
    /// Runs a command, killing it after `timeout` seconds (adb can hang on unauthorized/asleep devices).
    static func run(_ path: String, _ args: [String], timeout: TimeInterval = 4) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return String(decoding: data, as: UTF8.self)
    }
}

/// Streams every TXT record for one Bonjour service and reports each distinct `authCode`.
@MainActor
final class TXTQuery {
    let fullName: String
    private var ref: DNSServiceRef?
    private let onAuth: @MainActor (String) -> Void
    private var reported = Set<String>()

    init?(service: String, regtype: String, domain: String, onAuth: @escaping @MainActor (String) -> Void) {
        var buf = [CChar](repeating: 0, count: Int(kDNSServiceMaxDomainName))
        guard DNSServiceConstructFullName(&buf, service, regtype, domain) == kDNSServiceErr_NoError else { return nil }
        fullName = String(cString: buf)
        self.onAuth = onAuth

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let err = DNSServiceQueryRecord(
            &ref, 0, 0, fullName, UInt16(kDNSServiceType_TXT), UInt16(kDNSServiceClass_IN),
            { _, flags, _, error, _, _, _, rdlen, rdata, _, ctx in
                guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
                      let rdata, let ctx else { return }
                var len: UInt8 = 0
                guard let ptr = TXTRecordGetValuePtr(rdlen, rdata, "authCode", &len) else { return }
                let auth = String(decoding: UnsafeRawBufferPointer(start: ptr, count: Int(len)), as: UTF8.self)
                MainActor.assumeIsolated {
                    Unmanaged<TXTQuery>.fromOpaque(ctx).takeUnretainedValue().report(auth)
                }
            }, ctx)
        guard err == kDNSServiceErr_NoError, let ref else { return nil }
        DNSServiceSetDispatchQueue(ref, .main)
    }

    private func report(_ auth: String) {
        guard reported.insert(auth).inserted else { return }
        onAuth(auth)
    }

    deinit {
        if let ref { DNSServiceRefDeallocate(ref) }
    }
}
