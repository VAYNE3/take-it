// Keeps the app current by itself: looks once a day, checks the signature, and swaps the app when nobody is using it.
import AppKit
import CryptoKit
import SwiftUI

/// What the release says about itself. `Tools/release.sh` writes and signs it.
struct Release: Codable, Equatable {
    var version: String, sha256: String, system: String

    /// The other half of this key is only with the developer. A file that it did not sign is never opened.
    static let key = "EqTQUm0zqNFIrJAY021YmcMcIYumD/p53Rduo+I/wX8="
    struct Signed: Codable { var release: Data, signature: Data }
    static func read(_ d: Data, key: String = Release.key) -> Release? {
        guard let s = try? JSONDecoder().decode(Signed.self, from: d), let k = Data(base64Encoded: key), let p = try? Curve25519.Signing.PublicKey(rawRepresentation: k),
              p.isValidSignature(s.signature, for: s.release) else { return nil }
        return try? JSONDecoder().decode(Release.self, from: s.release)
    }
    static func newer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
    var fits: Bool { !Release.newer(system, than: { "\($0.majorVersion).\($0.minorVersion).\($0.patchVersion)" }(ProcessInfo.processInfo.operatingSystemVersion)) }
}

@MainActor @Observable
final class Updater {
    static let page = URL(string: "https://github.com/VAYNE3/take-it/releases/latest")!
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    /// Where releases are. The checks point this at a folder on this Mac; the signature is needed there too.
    private static let base = ProcessInfo.processInfo.environment["TAKEIT_UPDATES"] ?? "https://github.com/VAYNE3/take-it/releases"
    static var auto: Bool { UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true }

    /// The version that is downloaded, checked, and waiting to be put in place.
    private(set) var ready: String?
    private(set) var busy = false
    @ObservationIgnored private var fresh: URL?
    @ObservationIgnored private var again = false
    @ObservationIgnored private let daily = NSBackgroundActivityScheduler(identifier: "local.takeit.app.updates")
    @ObservationIgnored private unowned let lib: Library
    init(_ lib: Library) { self.lib = lib }

    private var app: URL { Bundle.main.bundleURL }
    /// macOS runs an app that was never moved out of Downloads from a read-only place.
    private var stuck: Bool { app.path.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) }

    func start() {
        if Updater.auto { Task { await look() } }
        daily.repeats = true; daily.interval = 24 * 3600; daily.tolerance = 4 * 3600; daily.qualityOfService = .utility
        daily.schedule { done in
            Task { @MainActor in if Updater.auto { await self.look() }; done(.finished) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.quietly() } }
        }
    }

    /// Looks for a newer version and downloads it. Says how it went only when the user asked.
    func look(asked: Bool = false) async {
        func say(_ t: String, show: URL? = nil) { if asked { lib.toast = .init(text: t, show: show) } }
        if ready != nil { if asked { lib.toast = .init(text: "Take It \(ready!) is ready", restart: true) }; return }
        guard !busy else { return say("Already looking") }
        busy = true; defer { busy = false }
        guard let u = URL(string: Updater.base + "/latest/download/update.json"), let d = await get(u) else { return say("Could not reach the update page") }
        guard let r = Release.read(d) else { return say("The update did not pass the check, so nothing changed") }
        guard Release.newer(r.version, than: Updater.version) else { return say("Take It \(Updater.version) is the newest") }
        guard r.fits else { return say("Take It \(r.version) needs macOS \(r.system)") }
        if stuck { return say("Move Take It to Applications, then it can update") }
        say("Getting Take It \(r.version)")
        guard let z = URL(string: Updater.base + "/download/v\(r.version)/Take-It-\(r.version).zip"), let zip = await get(z) else { return say("The download stopped, try again later") }
        guard let new = await Updater.unpack(zip, r) else { return say("The update did not pass the check, so nothing changed") }
        fresh = new; ready = r.version
        if asked { lib.toast = .init(text: "Take It \(r.version) is ready", restart: true) } else { quietly() }
    }

    private func get(_ u: URL) async -> Data? {
        var q = URLRequest(url: u); q.cachePolicy = .reloadIgnoringLocalCacheData; q.timeoutInterval = 60
        guard let (d, a) = try? await URLSession.shared.data(for: q), (a as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? u.isFileURL else { return nil }
        return d
    }

    nonisolated static func unpack(_ zip: Data, _ r: Release) async -> URL? {
        guard SHA256.hash(data: zip).map({ String(format: "%02x", $0) }).joined() == r.sha256 else { return nil }
        let fm = FileManager.default, place = Files.root.appendingPathComponent("Update"), z = place.appendingPathComponent("app.zip"), app = place.appendingPathComponent("Take It.app")
        try? fm.removeItem(at: place)
        guard (try? fm.createDirectory(at: place, withIntermediateDirectories: true)) != nil, (try? zip.write(to: z)) != nil,
              run("/usr/bin/ditto", "-x", "-k", z.path, place.path), run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path),
              let i = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              i["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, i["CFBundleShortVersionString"] as? String == r.version else { try? fm.removeItem(at: place); return nil }
        try? fm.removeItem(at: z)
        return app
    }
    nonisolated private static func run(_ tool: String, _ args: String...) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }

    /// With no window open, the new version takes over at once and stays in the background. One try per version.
    private func quietly() {
        guard Updater.auto, let v = ready, !NSApp.windows.contains(where: { $0.isVisible || $0.isMiniaturized }), UserDefaults.standard.string(forKey: "triedUpdate") != v else { return }
        UserDefaults.standard.set(v, forKey: "triedUpdate")
        restart(hidden: true)
    }
    func restart(hidden: Bool = false) { again = true; self.hidden = hidden; NSApp.terminate(nil) }
    @ObservationIgnored private var hidden = false

    /// Called when the app closes, after everything is saved. A plain quit puts the new version in place too.
    func finish() {
        if let fresh {
            let fm = FileManager.default, next = app.deletingLastPathComponent().appendingPathComponent(".Take It \(UUID().uuidString).app")
            do { try fm.copyItem(at: fresh, to: next); _ = try fm.replaceItemAt(app, withItemAt: next) } catch { try? fm.removeItem(at: next); NSLog("Take It could not be replaced: \(error)") }
            try? fm.removeItem(at: fresh.deletingLastPathComponent())
        }
        guard again else { return }
        let p = Process(), env = ProcessInfo.processInfo.environment
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The test folders go along, so a check never opens the real library.
        let keep = ["TAKEIT_DATA", "TAKEIT_PORT", "TAKEIT_UPDATES"].compactMap { k in env[k].map { ["--env", "\(k)=\($0)"] } }.flatMap { $0 }
        p.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$@\"", "sh"] + (hidden ? ["-g", "-j"] : []) + keep + [app.path] + (hidden ? ["--args", "--quiet"] : [])
        try? p.run()
    }

    /// True once after a new version took over.
    static func changed() -> Bool {
        let d = UserDefaults.standard, old = d.string(forKey: "version"); d.set(version, forKey: "version")
        return old != nil && old != version
    }
}
