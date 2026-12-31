// Listens for the browser extension, on this Mac only. Nothing runs between requests.
import AppKit
import Network

@MainActor
final class Server {
    /// The extension's fixed identity. Browsers fill in Origin themselves, so a web page cannot pretend to be it.
    static let origin = "chrome-extension://ohdgghchinnfhbmfbfijpigddeojnkgk"
    /// Firefox gives every installation its own address, so that one is approved once by the user.
    static func firefox(_ o: String) -> Bool { o.wholeMatch(of: #/moz-extension://[0-9a-f-]{36}/#) != nil }
    static let limit = 120 << 20
    static let ports: [UInt16] = ProcessInfo.processInfo.environment["TAKEIT_PORT"].flatMap(UInt16.init).map { [$0] } ?? [47615, 47616, 47617]
    private var listener: NWListener?
    private unowned let lib: Library
    init(_ lib: Library) { self.lib = lib; start(0) }

    /// Asks the user about a new Firefox. Replaced in the checks.
    var ask: () -> Bool = {
        let a = NSAlert(); a.messageText = "Connect Firefox to Take It?"
        a.informativeText = "An add-on in Firefox wants to see your folders and put pictures in them. Allow it only if you just installed the Take It add-on."
        a.addButton(withTitle: "Connect"); a.addButton(withTitle: "Not now"); NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }
    private var refused: Set<String> = [], asking = false
    private func allowed(_ o: String) -> Bool {
        if o == Server.origin { return true }
        guard Server.firefox(o) else { return false }
        if lib.firefox.contains(o) { return true }
        guard !refused.contains(o), !asking else { return false }
        // The question waits outside this request, which would give up first.
        asking = true
        DispatchQueue.main.async { MainActor.assumeIsolated { if self.ask() { self.lib.firefox.insert(o) } else { self.refused.insert(o) }; self.asking = false } }
        return false
    }

    private func start(_ n: Int) {
        guard n < Server.ports.count else { return }
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Server.ports[n])!)
        guard let l = try? NWListener(using: p) else { return start(n + 1) }
        l.stateUpdateHandler = { s in
            if case .failed = s { l.cancel(); MainActor.assumeIsolated { self.start(n + 1) } }
        }
        l.newConnectionHandler = { c in
            c.start(queue: .main)
            MainActor.assumeIsolated { self.read(c, Data(), nil) }
        }
        l.start(queue: .main)
        listener = l
    }

    struct Head { var method: String, path: String, query: [String: String], fields: [String: String], length: Int }

    private func read(_ c: NWConnection, _ got: Data, _ head: Head?) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, end, err in
            MainActor.assumeIsolated {
                var all = got, head = head
                if let d { all.append(d) }
                if head == nil, let r = all.range(of: Data("\r\n\r\n".utf8)) {
                    guard let h = self.parse(all[all.startIndex..<r.lowerBound]) else { return self.send(c, 400, ["error": "bad request"]) }
                    guard h.fields["host"]?.hasPrefix("127.0.0.1:") == true, let o = h.fields["origin"], self.allowed(o) else { return self.send(c, 403, ["error": "Say yes to Firefox in the Take It app, then try again"]) }
                    if h.length > Server.limit { return self.send(c, 413, ["error": "too big"]) }
                    if h.method == "OPTIONS" { return self.send(c, 200, [:]) }
                    head = h; all = Data(all[r.upperBound...])
                }
                if let h = head, all.count >= h.length { Task { await self.answer(c, h, all.prefix(h.length)) }; return }
                if end || err != nil || (head == nil && all.count > 64 << 10) { c.cancel(); return }
                self.read(c, all, head)
            }
        }
    }
    private func parse(_ d: Data) -> Head? {
        let lines = String(decoding: d, as: UTF8.self).components(separatedBy: "\r\n"), first = lines[0].split(separator: " ")
        guard first.count == 3, let u = URLComponents(string: String(first[1])) else { return nil }
        var f: [String: String] = [:]
        for l in lines.dropFirst() { if let k = l.firstIndex(of: ":") { f[l[..<k].lowercased()] = l[l.index(after: k)...].trimmingCharacters(in: .whitespaces) } }
        let len = Int(f["content-length"] ?? "0") ?? -1
        guard len >= 0 else { return nil }
        let q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        return Head(method: String(first[0]), path: u.path, query: q, fields: f, length: len)
    }
    private func send(_ c: NWConnection, _ code: Int, _ body: [String: Any]) {
        let d = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        let h = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(d.count)\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: \(Server.origin)\r\nAccess-Control-Allow-Methods: POST\r\nAccess-Control-Allow-Headers: content-type\r\nAccess-Control-Allow-Private-Network: true\r\nConnection: close\r\n\r\n"
        c.send(content: Data(h.utf8) + d, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }

    private func answer(_ c: NWConnection, _ h: Head, _ body: Data) async {
        guard h.method == "POST" else { return send(c, 405, ["error": "bad request"]) }
        lib.browserSeen = Date()
        func json(_ k: String) -> String? { ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?[k] as? String }
        switch h.path {
        case "/state": break
        case "/new":
            let p = json("parent")
            if let p, !lib.alive(p) { return send(c, 404, ["error": "That folder is gone"]) }
            let f = lib.create(json("name") ?? "", in: p)
            return send(c, 200, ["id": f.id, "folders": await state()])
        case "/delete": if let i = json("id") { lib.delete(i) }
        case "/restore": if let i = json("id") { lib.restore(i) }
        case "/add":
            guard let id = h.query["folder"], lib.alive(id) else { return send(c, 404, ["error": "That folder is gone"]) }
            guard let s = await Files.store(Data(body)) else { return send(c, 415, ["error": "Not a picture this app can open"]) }
            guard lib.alive(id) else { return send(c, 404, ["error": "That folder is gone"]) }
            let had = lib.has(s.file, in: id)
            if !had { lib.add([Item(s, page: h.query["page"])], to: id) }
            guard lib.flush() else { return send(c, 507, ["error": "The disk is full"]) }
            return send(c, 200, ["saved": true, "already": had, "folders": await state()])
        default: return send(c, 404, ["error": "unknown"])
        }
        send(c, 200, ["folders": await state(), "extension": Browser.version])
    }

    private var chips: [String: String] = [:]
    private func state() async -> [[String: Any]] {
        var out: [[String: Any]] = []
        for (f, depth) in lib.tree() {
            var o: [String: Any] = ["id": f.id, "name": f.name, "depth": depth, "count": f.count, "parent": f.parent ?? ""]
            if let k = lib.covers(f.id).first {
                if chips[k] == nil { chips[k] = await Files.chip(k) }
                o["cover"] = chips[k]
            }
            out.append(o)
        }
        return out
    }
}
