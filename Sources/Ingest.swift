// Turns anything dropped or pasted (files, browser pictures, links, text) into items.
import AppKit
import UniformTypeIdentifiers

enum Source {
    case file(URL), data(Data), link(URL), promise(NSFilePromiseReceiver), items([Item]), text(String)
}

extension NSPasteboard.PasteboardType { static let takeit = NSPasteboard.PasteboardType("local.takeit.items") }

enum Ingest {
    static let types: [NSPasteboard.PasteboardType] = [.takeit, .fileURL, .URL, .html, .png, .tiff, .string, NSPasteboard.PasteboardType("com.compuserve.gif")]
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func read(_ pb: NSPasteboard) -> [Source] {
        if let d = pb.data(forType: .takeit), let i = try? JSONDecoder().decode([Item].self, from: d), !i.isEmpty { return [.items(i)] }
        if let u = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { return u.map { .file($0) } }
        if let p = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !p.isEmpty { return p.map { .promise($0) } }
        var linked: URL?
        if let h = pb.string(forType: .html), let r = h.range(of: #"<img[^>]*?\ssrc\s*=\s*["']([^"']+)["']"#, options: [.regularExpression, .caseInsensitive]) {
            let tag = String(h[r]), q = tag.last!
            let src = tag.dropLast().split(separator: q).last.map(String.init) ?? ""
            linked = URL(string: src.replacingOccurrences(of: "&amp;", with: "&"))
        }
        let gif = pb.data(forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
        let raw = gif ?? pb.data(forType: .png) ?? pb.data(forType: .tiff)
        // "Copy image" only copies the first frame of a GIF, so the link is better there.
        if let l = linked, raw == nil || l.pathExtension.lowercased() == "gif" { return raw == nil ? [.link(l)] : [.link(l), .data(raw!)] }
        if let raw { return [.data(raw)] }
        if let s = pb.string(forType: .URL) ?? pb.string(forType: .string) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.contains(where: \.isWhitespace), let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased()) { return [.link(u)] }
            if !t.isEmpty { return [.text(t)] }
        }
        return []
    }

    static func items(_ sources: [Source]) async -> [Item] {
        var out: [Item] = []
        for s in sources {
            switch s {
            case .items(let i): out += i
            case .text(let t): out.append(Item(note: String(t.prefix(5000))))
            case .data(let d): if let s = await Files.store(d) { out.append(Item(s)) }
            case .file(let u): for f in list(u) { if let s = await load(f) { out.append(Item(s)) } }
            case .promise(let p):
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                for u in await receive(p, dir) { if let s = await load(u) { out.append(Item(s)) } }
                try? FileManager.default.removeItem(at: dir)
            case .link(let u):
                if let s = await fetch(u) { out.append(Item(s, page: u.scheme == "data" ? nil : u.absoluteString)); return out }
            }
        }
        return out
    }

    static func fetch(_ u: URL) async -> Stored? {
        var r = URLRequest(url: u, timeoutInterval: 30)
        r.setValue("image/avif,image/webp,image/png,image/*,video/mp4;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        guard ["http", "https", "data"].contains(u.scheme?.lowercased()), let (d, a) = try? await URLSession.shared.data(for: r) else { return nil }
        if let h = a as? HTTPURLResponse, h.statusCode >= 400 { return nil }
        return await Files.store(d)
    }
    private static func load(_ u: URL) async -> Stored? {
        guard let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }
        return await Files.store(d)
    }
    /// A dropped folder gives the pictures inside it.
    private static func list(_ u: URL) -> [URL] {
        guard (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return [u] }
        let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        let all = (e?.prefix(20000).compactMap { $0 as? URL } ?? []).filter { UTType(filenameExtension: $0.pathExtension).map { $0.conforms(to: .image) || $0.conforms(to: .movie) } ?? false }
        return Array(all.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.prefix(1000))
    }
    private static func receive(_ p: NSFilePromiseReceiver, _ dir: URL) async -> [URL] {
        await withCheckedContinuation { done in
            let q = OperationQueue(), want = max(1, p.fileTypes.count), box = Box()
            q.maxConcurrentOperationCount = 1
            p.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: q) { u, e in
                box.left = (box.left ?? want) - 1
                if e == nil { box.urls.append(u) }
                if box.left == 0 { done.resume(returning: box.urls) }
            }
        }
    }
    private final class Box: @unchecked Sendable { var urls: [URL] = []; var left: Int? }
}
