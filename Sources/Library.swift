// Folders and boards: what they hold, and how they are kept on disk.
import AppKit
import SwiftUI

struct Item: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case image, video, note }
    var id = UUID().uuidString
    var kind = Kind.image
    var file: String?
    /// The middle of the item, and its size on the board after cropping.
    var x = 0.0, y = 0.0, w = 0.0, h = 0.0
    var turn = 0.0, flipX = false, flipY = false
    /// The visible part, as fractions of the whole picture.
    var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
    var opacity = 1.0, gray = false, locked = false
    var px = 0.0, py = 0.0, frames = 1
    var text: String?, font = 24.0
    var page: String?, added = Date()

    init(_ s: Stored, page: String? = nil) {
        kind = s.kind; file = s.file; px = s.w; py = s.h; w = s.w; h = s.h; frames = s.frames; self.page = page
    }
    init(note: String) { kind = .note; text = note }

    /// The straight box around the item, turned or not.
    var box: CGRect {
        let c = abs(cos(turn)), s = abs(sin(turn)), bw = w * c + h * s, bh = w * s + h * c
        return CGRect(x: x - bw / 2, y: y - bh / 2, width: bw, height: bh)
    }
}

struct Board: Codable {
    var items: [Item] = []
    var camX: Double?, camY: Double?, zoom: Double?
}

struct Folder: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var parent: String?
    var order = 0.0
    var deleted: Date?
    var count = 0
    var covers: [String] = []
}

extension Array where Element == Item {
    var bounds: CGRect { reduce(CGRect.null) { $0.union($1.box) } }
}

@MainActor @Observable
final class Library {
    private(set) var folders: [Folder] = []
    var open: String? { didSet { if open != oldValue { renaming = nil } } }
    var renaming: String?
    var toast: Toast?
    var browserSeen: Date? { didSet { if oldValue == nil, ProcessInfo.processInfo.environment["TAKEIT_DATA"] == nil { UserDefaults.standard.set(true, forKey: "browser") } } }
    struct Toast: Equatable { var id = UUID(); var text: String; var undo: String?; var show: URL?; var restart = false }
    /// The Firefox installations the user said yes to.
    var firefox = Set(UserDefaults.standard.stringArray(forKey: "firefox") ?? []) { didSet { if ProcessInfo.processInfo.environment["TAKEIT_DATA"] == nil { UserDefaults.standard.set(Array(firefox), forKey: "firefox") } } }

    @ObservationIgnored private var boards: [String: Board] = [:]
    @ObservationIgnored private var dirty: Set<String> = []
    @ObservationIgnored private var saving = false
    /// The open canvas, told when something arrives from outside.
    @ObservationIgnored weak var canvas: Canvas?

    private var index: URL { Files.root.appendingPathComponent("library.json") }

    init() {
        Files.prepare()
        if let d = try? Data(contentsOf: index) {
            if let f = try? JSONDecoder().decode([Folder].self, from: d) { folders = f } else { aside(index) }
        }
        tidy()
    }

    /// A file that cannot be read is kept next to the new one, never overwritten.
    private func aside(_ u: URL) {
        let to = u.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: u, to: to)
    }

    /// Folders deleted over 30 days ago go for good, then pictures that no board uses any more.
    private func tidy() {
        let old = Date().addingTimeInterval(-30 * 86400)
        for f in folders where (f.deleted ?? .distantFuture) < old {
            try? FileManager.default.removeItem(at: file(f.id))
            folders.removeAll { $0.id == f.id }
        }
        guard FileManager.default.fileExists(atPath: index.path) else { return }
        // A file that was set aside, now or at an earlier start, may still name pictures: then nothing is cleaned.
        for d in [Files.root, Files.boards] {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: d.path), !names.contains(where: { $0.contains(".unreadable-") }) else { return }
        }
        var used = Set<String>()
        for f in folders {
            guard FileManager.default.fileExists(atPath: file(f.id).path) else { continue }
            guard let d = try? Data(contentsOf: file(f.id)), let b = try? JSONDecoder().decode(Board.self, from: d) else { return }
            used.formUnion(b.items.compactMap(\.file))
        }
        let day = Date().addingTimeInterval(-86400)
        for u in (try? FileManager.default.contentsOfDirectory(at: Files.media, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where !used.contains(u.lastPathComponent) {
            if let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m < day { try? FileManager.default.removeItem(at: u) }
        }
    }

    // Folders

    func folder(_ id: String?) -> Folder? { id.flatMap { i in folders.first { $0.id == i } } }
    func children(_ id: String?) -> [Folder] { folders.filter { $0.parent == id && $0.deleted == nil }.sorted { $0.order < $1.order } }
    /// From the top folder down to this one.
    func path(_ id: String) -> [Folder] {
        var out: [Folder] = [], at = folder(id)
        while let f = at, out.count < 50 { out.insert(f, at: 0); at = folder(f.parent) }
        return out
    }
    func alive(_ id: String) -> Bool { let p = path(id); return !p.isEmpty && p.allSatisfy { $0.deleted == nil } }
    /// Every folder with its depth, in the order shown on screen.
    func tree(_ from: String? = nil, _ depth: Int = 0) -> [(folder: Folder, depth: Int)] {
        children(from).flatMap { [($0, depth)] + tree($0.id, depth + 1) }
    }
    var trash: [Folder] { folders.filter { $0.deleted != nil }.sorted { $0.deleted! > $1.deleted! } }
    /// Pictures here and in every folder inside.
    func total(_ id: String) -> Int { (folder(id)?.count ?? 0) + children(id).reduce(0) { $0 + total($1.id) } }
    func covers(_ id: String) -> [String] {
        var c = folder(id)?.covers ?? []
        for k in children(id) where c.count < 4 { for f in covers(k.id) where c.count < 4 && !c.contains(f) { c.append(f) } }
        return c
    }

    static func clean(_ s: String) -> String {
        String(s.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
    }

    @discardableResult func create(_ name: String = "New folder", in parent: String? = nil) -> Folder {
        let n = Library.clean(name)
        let f = Folder(name: n.isEmpty ? "New folder" : n, parent: parent, order: (children(parent).last?.order ?? 0) + 1)
        folders.append(f); save()
        return f
    }
    func rename(_ id: String, _ name: String) {
        let n = Library.clean(name)
        if !n.isEmpty, let i = at(id), folders[i].name != n { folders[i].name = n; save() }
        if renaming == id { renaming = nil }
    }
    func delete(_ id: String) {
        guard let i = at(id), folders[i].deleted == nil else { return }
        folders[i].deleted = Date()
        if let o = open, !alive(o) { open = folders[i].parent.flatMap { alive($0) ? $0 : nil } }
        toast = Toast(text: "\(folders[i].name) deleted", undo: id)
        save()
    }
    func restore(_ id: String) {
        guard let i = at(id) else { return }
        folders[i].deleted = nil
        if let p = folders[i].parent, !alive(p) { folders[i].parent = nil; folders[i].order = (children(nil).last?.order ?? 0) + 1 }
        toast = nil; save()
    }
    func canMove(_ id: String, into: String?) -> Bool { into == nil || (alive(into!) && !path(into!).contains { $0.id == id }) }
    func move(_ id: String, into: String?) {
        guard let i = at(id), folders[i].parent != into, canMove(id, into: into) else { return }
        folders[i].order = (children(into).last?.order ?? 0) + 1
        folders[i].parent = into; save()
    }
    func move(_ id: String, next to: String, after: Bool) {
        guard id != to, let t = folder(to), canMove(id, into: t.parent), at(id) != nil else { return }
        var row = children(t.parent).filter { $0.id != id }.map(\.id)
        guard let k = row.firstIndex(of: to) else { return }
        row.insert(id, at: after ? k + 1 : k)
        folders[at(id)!].parent = t.parent
        for (n, r) in row.enumerated() { folders[at(r)!].order = Double(n + 1) }
        save()
    }
    private func at(_ id: String) -> Int? { folders.firstIndex { $0.id == id } }

    // Boards

    func board(_ id: String) -> Board {
        if let b = boards[id] { return b }
        var b = Board()
        if let d = try? Data(contentsOf: file(id)) {
            if let x = try? JSONDecoder().decode(Board.self, from: d) { b = x } else { aside(file(id)) }
        }
        boards[id] = b
        return b
    }
    func update(_ id: String, _ change: (inout Board) -> Void) {
        var b = board(id)
        change(&b)
        boards[id] = b; dirty.insert(id)
        if let i = at(id) {
            let pics = b.items.filter { $0.file != nil }
            let covers = Array(pics.sorted { $0.added > $1.added }.compactMap(\.file).prefix(4))
            // Only a real change may touch the folders, or the shelf would redraw for nothing.
            if folders[i].count != pics.count { folders[i].count = pics.count }
            if folders[i].covers != covers { folders[i].covers = covers }
        }
        save()
    }

    static let rowHeight = 320.0, gap = 16.0, rowWidth = 2000.0

    /// The next tidy spot: in line with the last row, or a new row below everything.
    static func spot(_ w: Double, _ h: Double, in items: [Item]) -> CGPoint {
        let all = items.bounds
        guard !all.isNull else { return CGPoint(x: w / 2, y: h / 2) }
        if let last = items.last(where: { $0.kind != .note })?.box {
            let r = CGRect(x: last.maxX + gap, y: last.minY, width: w, height: h)
            if r.maxX - all.minX <= max(rowWidth, all.width), !items.contains(where: { $0.box.insetBy(dx: 1, dy: 1).intersects(r) }) { return CGPoint(x: r.midX, y: r.midY) }
        }
        return CGPoint(x: all.minX + w / 2, y: all.maxY + gap + h / 2)
    }

    /// Adds pictures in tidy rows, or around a point when they were dropped somewhere.
    @discardableResult func add(_ new: [Item], to id: String, at point: CGPoint? = nil) -> [Item] {
        guard alive(id), !new.isEmpty else { return [] }
        var b = board(id).items, placed: [Item] = []
        for var i in new {
            if i.kind != .note { let k = Library.rowHeight / i.h; i.w *= k; i.h = Library.rowHeight }
            let p = Library.spot(i.w, i.h, in: point == nil ? b : placed)
            i.x = p.x; i.y = p.y
            placed.append(i); b.append(i)
        }
        if let point {
            let m = placed.bounds
            for k in placed.indices { placed[k].x += point.x - m.midX; placed[k].y += point.y - m.midY }
        }
        put(placed, in: id)
        return placed
    }
    /// Moves a group as it is, below or beside what is already there.
    func send(_ group: [Item], to id: String) {
        guard alive(id), !group.isEmpty else { return }
        let m = group.bounds, there = board(id).items.bounds
        let to = there.isNull ? CGPoint(x: m.width / 2, y: m.height / 2) : CGPoint(x: there.minX + m.width / 2, y: there.maxY + Library.gap + m.height / 2)
        put(group.map { var i = $0; i.x += to.x - m.midX; i.y += to.y - m.midY; i.locked = false; return i }, in: id)
    }
    private func put(_ items: [Item], in id: String) {
        if let c = canvas, c.folder == id { c.receive(items) } else { update(id) { $0.items += items } }
    }
    func take(_ ids: Set<String>, from id: String) { update(id) { $0.items.removeAll { ids.contains($0.id) } } }
    func has(_ file: String, in id: String) -> Bool { board(id).items.contains { $0.file == file } }

    // Disk

    private func file(_ id: String) -> URL { Files.boards.appendingPathComponent(id + ".json") }
    private func save() {
        guard !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { _ = self.flush() } }
    }
    /// Writes everything that changed. Returns false if the disk refused.
    @discardableResult func flush() -> Bool {
        saving = false
        var ok = true
        let e = JSONEncoder()
        for id in dirty {
            guard let b = boards[id] else { continue }
            do { try e.encode(b).write(to: file(id), options: .atomic); dirty.remove(id) } catch { ok = false }
        }
        do { try e.encode(folders).write(to: index, options: .atomic) } catch { ok = false }
        if !ok { toast = Toast(text: "Could not save. Is the disk full?") }
        return ok
    }
}
