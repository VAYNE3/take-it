// The board itself. Plain layers, redrawn only when something changes, so it costs nothing while it sits still.
import AppKit
import AVFoundation
import Carbon.HIToolbox
import ImageIO

/// One item on screen.
final class Tile: CALayer {
    var step = 0, gray = false, asked = 0, askedGray = false
    var stop: UnsafeMutablePointer<Bool>?
    var playing = false
    var player: AVPlayerLayer?, loop: Any?
    var note: Item?
    override func draw(in c: CGContext) {
        guard let n = note else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        if !contentsAreFlipped() { c.translateBy(x: 0, y: bounds.height); c.scaleBy(x: 1, y: -1) }
        Note.text(n).draw(with: bounds.insetBy(dx: Note.pad(n), dy: Note.pad(n)), options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
    }
    override func action(forKey event: String) -> CAAction? { nil }
}

enum Note {
    static func font(_ s: Double) -> NSFont { NSFont(name: "HelveticaNeue-Light", size: s) ?? .systemFont(ofSize: s, weight: .light) }
    static func pad(_ i: Item) -> Double { i.font * 0.7 }
    static func text(_ i: Item) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.alignment = .natural; p.lineSpacing = i.font * 0.12
        return NSAttributedString(string: i.text ?? "", attributes: [.font: font(i.font), .foregroundColor: NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1), .paragraphStyle: p])
    }
    static func fit(_ i: inout Item) {
        let r = text(i).boundingRect(with: CGSize(width: i.font * 22, height: 1e6), options: [.usesLineFragmentOrigin, .usesFontLeading])
        i.w = ceil(max(r.width, i.font)) + pad(i) * 2 + 2; i.h = ceil(max(r.height, i.font * 1.2)) + pad(i) * 2
    }
}

@MainActor
final class Canvas: NSView, NSUserInterfaceValidations {
    static var clip = NSPasteboard.general
    let lib: Library, folder: String
    private(set) var items: [Item] = []
    var selected: Set<String> = [] { didSet { drawMarks(); changed?() } }
    var cam = CGPoint.zero, zoom = 1.0
    /// Tells the screen around the canvas that the zoom or selection changed.
    var changed: (() -> Void)?
    /// Asks which folder pill is under a point, while pictures are dragged over the bar.
    var pill: ((CGPoint?) -> String?)?
    var hideBars: (() -> Void)?
    var cropping = false { didSet { drawMarks(); changed?(); window?.invalidateCursorRects(for: self) } }

    private let world = CALayer(), marks = CAShapeLayer(), knobs = CAShapeLayer(), band = CAShapeLayer()
    private var tiles: [String: Tile] = [:]
    private let undoer = UndoManager()
    private var editor: NSTextView?, editing: String?
    private var watch: [NSObjectProtocol] = []

    init(_ lib: Library, _ folder: String) {
        self.lib = lib; self.folder = folder
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        let b = lib.board(folder)
        items = b.items
        let none: [String: CAAction] = ["position": NSNull(), "transform": NSNull(), "path": NSNull(), "sublayers": NSNull(), "bounds": NSNull()]
        for l in [world, marks, knobs, band] { l.anchorPoint = .zero; l.actions = none; layer?.addSublayer(l) }
        marks.fillColor = nil; marks.strokeColor = NSColor(white: 0.06, alpha: 1).cgColor; marks.lineWidth = 1.5
        knobs.fillColor = NSColor.white.cgColor; knobs.strokeColor = NSColor(white: 0.06, alpha: 1).cgColor; knobs.lineWidth = 1.5
        band.fillColor = NSColor(white: 1, alpha: 0.25).cgColor; band.strokeColor = NSColor(white: 0.06, alpha: 0.7).cgColor; band.lineWidth = 1
        registerForDraggedTypes(Ingest.types)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Board")
        fresh = b.zoom == nil
        if let z = b.zoom, let x = b.camX, let y = b.camY { zoom = min(max(z, 0.01), 32); cam = CGPoint(x: x, y: y) }
        lib.canvas = self
        sync()
    }
    required init?(coder: NSCoder) { fatalError() }
    private var fresh = true

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var undoManager: UndoManager? { undoer }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch.forEach { NotificationCenter.default.removeObserver($0) }; watch = []
        guard let w = window else { return halt() }
        for n in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didChangeBackingPropertiesNotification] {
            watch.append(NotificationCenter.default.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } })
        }
        watch.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } })
        DispatchQueue.main.async { w.makeFirstResponder(self) }
    }
    /// Stops everything that moves and remembers the view. Called when the board closes.
    func close() {
        endEdit(); stash(); halt()
        watch.forEach { NotificationCenter.default.removeObserver($0) }; watch = []
        if lib.canvas === self { lib.canvas = nil }
    }
    /// Kept for the checks: what each moving item shows right now.
    var moving: [Tile] { tiles.values.filter(\.playing) }
    private func halt() { for t in tiles.values { still(t) } }

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        if fresh, s.width > 50, s.height > 50 { fresh = false; if !items.isEmpty { fit(items.bounds, animate: false) } }
        view()
    }

    // View

    var sight: CGRect { CGRect(origin: toWorld(.zero), size: CGSize(width: bounds.width / zoom, height: bounds.height / zoom)) }
    func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - bounds.midX) / zoom + cam.x, y: (p.y - bounds.midY) / zoom + cam.y) }
    func toScreen(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - cam.x) * zoom + bounds.midX, y: (p.y - cam.y) * zoom + bounds.midY) }

    private func view(animate: Bool = false) {
        let t = CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: bounds.midX - cam.x * zoom, ty: bounds.midY - cam.y * zoom)
        if animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let a = CABasicAnimation(keyPath: "transform")
            a.fromValue = world.presentation()?.transform ?? world.transform
            a.duration = 0.28; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            world.add(a, forKey: "view")
        } else { world.removeAnimation(forKey: "view") }
        world.setAffineTransform(t)
        drawMarks(); placeEditor(); soon(); changed?()
    }
    func scale(_ k: Double, at p: CGPoint) {
        let w = toWorld(p)
        zoom = min(max(zoom * k, 0.01), 32)
        cam = CGPoint(x: w.x - (p.x - bounds.midX) / zoom, y: w.y - (p.y - bounds.midY) / zoom)
        view()
    }
    func fit(_ r: CGRect, animate: Bool = true) {
        guard !r.isNull, r.width > 0, r.height > 0, bounds.width > 200 else { return }
        zoom = min(max(min((bounds.width - 80) / r.width, (bounds.height - 190) / r.height), 0.01), 4)
        cam = CGPoint(x: r.midX, y: r.midY)
        view(animate: animate)
    }
    func fitAll() { fit(items.bounds) }
    func focus() { fit(selected.isEmpty ? items.bounds : chosen.bounds) }
    private func stash() { lib.update(folder) { $0.camX = cam.x; $0.camY = cam.y; $0.zoom = zoom } }

    // Layers

    private func tile(_ i: Item) -> Tile {
        if let t = tiles[i.id] { return t }
        let t = Tile()
        t.contentsGravity = .resize; t.minificationFilter = .trilinear
        if i.kind != .note { t.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor }
        tiles[i.id] = t; world.addSublayer(t)
        return t
    }
    /// Brings the layers in line with the items.
    private func sync(animate: Bool = false) {
        let ids = Set(items.map(\.id))
        for (k, t) in tiles where !ids.contains(k) { still(t); t.removeFromSuperlayer(); tiles[k] = nil }
        for (n, i) in items.enumerated() { let t = tile(i); if t.zPosition != CGFloat(n) { t.zPosition = CGFloat(n) }; place(i, t, animate) }
        soon()
    }
    private func place(_ i: Item, _ t: Tile, _ animate: Bool = false) {
        if animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for (key, from) in [("position", NSValue(point: t.position)), ("bounds", NSValue(rect: t.bounds))] as [(String, NSValue)] {
                let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.duration = 0.32
                a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1); t.add(a, forKey: key)
            }
        }
        t.bounds = CGRect(x: 0, y: 0, width: i.w, height: i.h)
        t.position = CGPoint(x: i.x, y: i.y)
        t.setAffineTransform(CGAffineTransform(rotationAngle: i.turn).scaledBy(x: i.flipX ? -1 : 1, y: i.flipY ? -1 : 1))
        t.opacity = Float(i.opacity)
        t.isHidden = editing == i.id
        if i.kind == .note {
            t.backgroundColor = NSColor(srgbRed: 0.93, green: 0.935, blue: 0.945, alpha: 1).cgColor
            t.cornerRadius = i.font * 0.55
            if t.note != i { t.note = i; t.setNeedsDisplay() }
        } else {
            t.contentsRect = i.crop
            if let p = t.player { frame(p, i) }
            t.masksToBounds = t.player != nil
        }
    }
    private func frame(_ p: AVPlayerLayer, _ i: Item) {
        p.frame = CGRect(x: -i.crop.minX / i.crop.width * i.w, y: -i.crop.minY / i.crop.height * i.h, width: i.w / i.crop.width, height: i.h / i.crop.height)
    }

    private var waiting = false
    /// Loads sharpness for what is in sight, once the view has settled for a moment.
    private func soon() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in MainActor.assumeIsolated { self?.waiting = false; self?.look() } }
    }
    private func look() {
        guard let win = window else { return halt() }
        #if TOOL
        let shown = true
        #else
        let shown = win.occlusionState.contains(.visible)
        #endif
        let s = sight, near = s.insetBy(dx: -s.width / 2, dy: -s.height / 2)
        let dots = win.backingScaleFactor, calm = ProcessInfo.processInfo.isLowPowerModeEnabled
        for i in items {
            guard let t = tiles[i.id] else { continue }
            let seen = i.box.intersects(s)
            if i.kind == .note {
                let k = min(max(zoom * dots, 1), 2400 / max(i.w, i.h, 1))
                if seen, abs(t.contentsScale - k) > 0.01 { t.contentsScale = k; t.setNeedsDisplay() }
                continue
            }
            let big = max(i.w / i.crop.width, i.h / i.crop.height) * zoom * dots
            if shown, seen, !calm, i.frames > 1 || i.kind == .video, big > 48 { move(i, t) } else { still(t) }
            guard shown || t.step == 0 else { continue }
            let far = !i.box.intersects(near)
            if far, t.step == 0 { continue }
            var want = far ? 256 : Files.step(big)
            // A picture never needs more than its own pixels.
            let own = Files.step(max(i.px, i.py)); if want > own { want = own }
            let good = t.step >= want && t.step <= want * 2 && t.gray == i.gray
            if good || (t.asked == want && t.askedGray == i.gray) { continue }
            t.asked = want; t.askedGray = i.gray
            let id = i.id, file = i.file ?? "", gray = i.gray
            if let c = Files.cached(file, want, gray: gray) { show(c, t, want, gray); continue }
            Task { [weak self] in
                if t.step == 0, want > 512, let q = await Files.image(file, 256, gray: gray), t.step == 0 { self?.show(q, t, 256, gray, done: false) }
                let c = await Files.image(file, want, gray: gray)
                guard let self, self.tiles[id] === t, t.asked == want, t.askedGray == gray else { return }
                if let c { self.show(c, t, want, gray) } else { t.asked = 0; t.step = 1; t.backgroundColor = NSColor(white: 0, alpha: 0.12).cgColor }
            }
        }
    }
    private func show(_ c: CGImage, _ t: Tile, _ step: Int, _ gray: Bool, done: Bool = true) {
        if !t.playing || t.contents == nil { t.contents = c }
        t.step = step; t.gray = gray; t.backgroundColor = nil
        if done { t.asked = 0 }
    }

    // GIFs and clips

    private func move(_ i: Item, _ t: Tile) {
        guard !t.playing, let f = i.file else { return }
        t.playing = true
        if i.kind == .video {
            let p = AVPlayer(url: Files.url(f)); p.isMuted = true; p.preventsDisplaySleepDuringVideoPlayback = false; p.actionAtItemEnd = .none
            let l = AVPlayerLayer(player: p); l.videoGravity = .resize; l.actions = ["position": NSNull(), "bounds": NSNull()]
            t.player = l; t.addSublayer(l); t.masksToBounds = true; frame(l, i)
            t.loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: p.currentItem, queue: .main) { [weak p] _ in p?.seek(to: .zero); p?.play() }
            p.play()
            return
        }
        let flag = UnsafeMutablePointer<Bool>.allocate(capacity: 1); flag.initialize(to: false)
        t.stop = flag
        let gray = i.gray
        let r = CGAnimateImageAtURLWithBlock(Files.url(f) as CFURL, [kCGImageAnimationLoopCount: Double.infinity] as CFDictionary) { [weak t] _, image, stop in
            // The flag is freed here, after its last use.
            if flag.pointee || t == nil { stop.pointee = true; flag.deallocate(); return }
            t?.contents = gray ? Files.gray(image) ?? image : image
            t?.backgroundColor = nil
        }
        if r != noErr { t.stop = nil; flag.deallocate() }
    }
    private func still(_ t: Tile) {
        guard t.playing else { return }
        t.playing = false
        t.stop?.pointee = true; t.stop = nil
        if let p = t.player { p.player?.pause(); p.removeFromSuperlayer(); t.player = nil }
        if let l = t.loop { NotificationCenter.default.removeObserver(l); t.loop = nil }
    }

    // Changing things

    var chosen: [Item] { items.filter { selected.contains($0.id) } }
    private var free: [Item] { chosen.filter { !$0.locked } }

    /// Every change goes through here, so every change can be undone.
    func edit(_ name: String, animate: Bool = false, _ change: (inout [Item]) -> Void) {
        let before = items
        change(&items)
        guard items != before else { return }
        record(name, before)
        commit(animate)
    }
    private func record(_ name: String, _ before: [Item]) {
        let after = items
        undoer.registerUndo(withTarget: self) { c in MainActor.assumeIsolated { c.go(before, after, name) } }
        undoer.setActionName(name)
    }
    /// Going back never drops a picture that arrived from the browser in the meantime.
    private func go(_ to: [Item], _ from: [Item], _ name: String) {
        endEdit()
        let known = Set(to.map(\.id)).union(from.map(\.id)), extra = items.filter { !known.contains($0.id) }
        items = to + extra
        undoer.registerUndo(withTarget: self) { c in MainActor.assumeIsolated { c.go(from, to, name) } }
        undoer.setActionName(name)
        commit(true)
    }
    private func commit(_ animate: Bool = false) {
        let ids = Set(items.map(\.id))
        if !selected.isSubset(of: ids) { selected.formIntersection(ids) }
        sync(animate: animate); drawMarks(); changed?()
        lib.update(folder) { $0.items = items }
    }
    private func each(_ name: String, animate: Bool = false, _ f: (inout Item) -> Void) {
        let ids = Set(free.map(\.id))
        edit(name, animate: animate) { for k in $0.indices where ids.contains($0[k].id) { f(&$0[k]) } }
    }

    /// Something arrived: from the browser, a drop or another folder.
    func receive(_ new: [Item]) {
        let empty = items.isEmpty, before = items
        items += new
        record("Add", before); commit()
        if empty { fitAll() } else if !sight.contains(new.bounds) { fit(empty ? items.bounds : sight.union(new.bounds)) }
        for i in new { tiles[i.id].map { t in
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.duration = 0.35; t.add(a, forKey: "in")
        } }
    }
    func ingest(_ s: [Source], at p: CGPoint?) {
        guard !s.isEmpty else { return }
        Task {
            var new = await Ingest.items(s)
            guard !new.isEmpty else { lib.toast = .init(text: "That is not a picture Take It can open"); return }
            for k in new.indices { new[k].id = UUID().uuidString; new[k].added = Date(); if new[k].kind == .note, new[k].w == 0 { Note.fit(&new[k]) } }
            if case .items = s[0] {
                let m = new.bounds, c = p ?? CGPoint(x: sight.midX, y: sight.midY)
                for k in new.indices { new[k].x += c.x - m.midX; new[k].y += c.y - m.midY }
                if lib.canvas === self { receive(new) } else { lib.send(new, to: folder) }
            } else { new = lib.add(new, to: folder, at: p) }
            if lib.canvas === self { selected = Set(new.map(\.id)) }
        }
    }

    func remove() {
        let ids = Set(free.map(\.id))
        edit("Delete") { $0.removeAll { ids.contains($0.id) } }
    }
    func copyDown() {
        var made: [Item] = []
        for var i in chosen { i.id = UUID().uuidString; i.x += 30; i.y += 30; i.added = Date(); i.locked = false; made.append(i) }
        edit("Duplicate") { $0 += made }
        selected = Set(made.map(\.id))
    }
    func order(front: Bool) {
        let ids = selected
        edit(front ? "Bring to front" : "Send to back") { a in
            let s = a.filter { ids.contains($0.id) }, r = a.filter { !ids.contains($0.id) }
            a = front ? r + s : s + r
        }
    }
    func flip(_ across: Bool) {
        let m = free.bounds
        each("Flip") { i in
            // Mirrors the group as a whole, so a turned picture turns the other way too.
            if across { i.flipX.toggle(); i.x = 2 * m.midX - i.x } else { i.flipY.toggle(); i.y = 2 * m.midY - i.y }
            i.turn = -i.turn
        }
    }
    func toggleGray() { let on = !chosen.allSatisfy(\.gray); each("Black and white") { $0.gray = on } }
    func toggleLock() {
        let ids = selected, on = !chosen.allSatisfy(\.locked)
        edit(on ? "Lock" : "Unlock") { for k in $0.indices where ids.contains($0[k].id) { $0[k].locked = on } }
    }
    func fade(_ v: Double) { each("Opacity") { $0.opacity = v } }
    func straighten() { each("Straighten", animate: true) { $0.turn = 0 } }
    func uncrop() {
        each("Reset crop", animate: true) { i in
            let c = i.crop
            guard i.kind != .note, c != CGRect(x: 0, y: 0, width: 1, height: 1) else { return }
            let fw = i.w / c.width, fh = i.h / c.height
            Canvas.shift(&i, (0.5 - c.midX) * fw, (0.5 - c.midY) * fh)
            i.w = fw; i.h = fh; i.crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        }
    }
    /// Moves an item by an amount measured along its own turned, flipped sides.
    private static func shift(_ i: inout Item, _ dx: Double, _ dy: Double) {
        let p = CGPoint(x: dx, y: dy).applying(CGAffineTransform(rotationAngle: i.turn).scaledBy(x: i.flipX ? -1 : 1, y: i.flipY ? -1 : 1))
        i.x += p.x; i.y += p.y
    }

    enum Line { case left, right, top, bottom, middle, center }
    func align(_ l: Line) {
        let m = free.bounds
        each("Align", animate: true) { i in
            let b = i.box
            switch l {
            case .left: i.x += m.minX - b.minX
            case .right: i.x += m.maxX - b.maxX
            case .top: i.y += m.minY - b.minY
            case .bottom: i.y += m.maxY - b.maxY
            case .middle: i.x += m.midX - b.midX
            case .center: i.y += m.midY - b.midY
            }
        }
    }
    func level(height: Bool) {
        let f = free.filter { $0.kind != .note }
        guard !f.isEmpty else { return }
        let to = f.reduce(0) { $0 + (height ? $1.box.height : $1.box.width) } / Double(f.count)
        each("Same size", animate: true) { i in guard i.kind != .note else { return }; let k = to / (height ? i.box.height : i.box.width); i.w *= k; i.h *= k }
    }
    /// Lays everything out in even rows that all end at the same edge.
    func arrange() {
        let set = selected.count > 1 ? free : items.filter { !$0.locked }
        guard set.count > 0 else { return }
        let start = set.bounds, notes = set.filter { $0.kind == .note }
        // Reads the board the way a person does: row by row, then left to right.
        let band = (set.map { $0.box.height }.reduce(0, +) / Double(set.count)) * 0.6
        let pics = set.filter { $0.kind != .note }.sorted { a, b in abs(a.y - b.y) > band ? a.y < b.y : a.x < b.x }
        let gap = Library.gap, H = Library.rowHeight
        let ratio = pics.map { $0.box.width / $0.box.height }
        let wide = max(ratio.reduce(0) { $0 + $1 * H * H }.squareRoot() * 1.25, (ratio.max() ?? 1) * H)
        var at: [String: (Double, Double, Double)] = [:], y = start.minY, k = 0
        while k < pics.count {
            var n = k, sum = 0.0
            while n < pics.count, sum * H + Double(n - k) * gap < wide { sum += ratio[n]; n += 1 }
            // One picture less may land closer to the wanted height.
            if n - k > 1 {
                let h1 = (wide - Double(n - k - 1) * gap) / sum, h2 = (wide - Double(n - k - 2) * gap) / (sum - ratio[n - 1])
                if abs(h2 - H) < abs(h1 - H) { n -= 1; sum -= ratio[n] }
            }
            let full = (wide - Double(n - k - 1) * gap) / sum, h = n == pics.count ? min(full, H * 1.15) : full
            var x = start.minX
            for j in k..<n { at[pics[j].id] = (x + ratio[j] * h / 2, y + h / 2, h); x += ratio[j] * h + gap }
            y += h + gap; k = n
        }
        var x = start.minX
        var tall = 0.0
        var where2: [String: CGPoint] = [:]
        for n in notes { if x > start.minX, x + n.box.width > start.minX + wide { x = start.minX; y += tall + gap; tall = 0 }; where2[n.id] = CGPoint(x: x + n.box.width / 2, y: y + n.box.height / 2); x += n.box.width + gap; tall = max(tall, n.box.height) }
        edit("Arrange", animate: true) { a in
            for j in a.indices {
                if let p = at[a[j].id] { let s = p.2 / a[j].box.height; a[j].w *= s; a[j].h *= s; a[j].x = p.0; a[j].y = p.1 }
                if let p = where2[a[j].id] { a[j].x = p.x; a[j].y = p.y }
            }
        }
        if selected.count < 2 { fitAll() }
    }

    func send(to id: String) {
        let g = free
        guard !g.isEmpty, id != folder, lib.alive(id) else { return }
        let ids = Set(g.map(\.id)), name = lib.folder(id)?.name ?? "", before = items
        lib.send(g, to: id)
        items.removeAll { ids.contains($0.id) }
        undoer.registerUndo(withTarget: self) { c in MainActor.assumeIsolated {
            c.lib.take(ids, from: id)
            let extra = c.items.filter { i in !before.contains { $0.id == i.id } }
            c.items = before + extra; c.commit(true)
        } }
        undoer.setActionName("Move to \(name)")
        commit()
        lib.toast = .init(text: "\(g.count == 1 ? "1 item" : "\(g.count) items") moved to \(name)")
    }
    func pickColor() {
        NSColorSampler().show { c in
            guard let c = c?.usingColorSpace(.sRGB) else { return }
            let h = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
            MainActor.assumeIsolated { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(h, forType: .string); self.lib.toast = .init(text: "\(h) copied") }
        }
    }
    func choose() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = true; p.allowedContentTypes = [.image, .movie, .folder]
        p.prompt = "Add"
        if p.runModal() == .OK { ingest(p.urls.map { .file($0) }, at: nil) }
    }

    // Notes

    func addNote(at p: CGPoint? = nil) {
        var i = Item(note: ""); i.font = max(6, 22 / zoom); Note.fit(&i)
        let c = p ?? CGPoint(x: sight.midX, y: sight.midY); i.x = c.x; i.y = c.y
        items.append(i); sync(); selected = [i.id]; startEdit(i.id, new: true)
    }
    private var newNote = false
    func startEdit(_ id: String, new: Bool = false) {
        endEdit()
        guard let i = items.first(where: { $0.id == id }), i.kind == .note, !i.locked else { return }
        let t = NSTextView(frame: .zero)
        t.isRichText = false; t.allowsUndo = true; t.drawsBackground = true
        t.backgroundColor = NSColor(srgbRed: 0.93, green: 0.935, blue: 0.945, alpha: 1)
        t.textColor = NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1); t.insertionPointColor = .black
        t.isVerticallyResizable = true; t.textContainer?.lineFragmentPadding = 0
        t.string = i.text ?? ""; t.wantsLayer = true; t.layer?.masksToBounds = true
        t.delegate = self
        editor = t; editing = id; newNote = new
        addSubview(t); place(i, tile(i)); placeEditor(); drawMarks()
        window?.makeFirstResponder(t); t.selectAll(nil)
    }
    private func placeEditor() {
        guard let t = editor, var i = items.first(where: { $0.id == editing }) else { return }
        i.text = t.string; let old = i; Note.fit(&i)
        let o = toScreen(CGPoint(x: old.x - old.w / 2, y: old.y - old.h / 2)), pad = Note.pad(i) * zoom
        t.font = Note.font(i.font * zoom); t.textContainerInset = NSSize(width: pad, height: pad)
        t.layer?.cornerRadius = i.font * 0.55 * zoom
        t.frame = CGRect(x: o.x, y: o.y, width: max(i.w * zoom, 60) + 6, height: i.h * zoom)
    }
    func endEdit() {
        guard let t = editor, let id = editing else { return }
        editor = nil; editing = nil
        let text = t.string.trimmingCharacters(in: .whitespacesAndNewlines), was = newNote
        t.delegate = nil; t.removeFromSuperview()
        if was, let k = items.firstIndex(where: { $0.id == id }) {
            // A new note becomes one step to undo, and an empty one never existed.
            var n = items.remove(at: k)
            if text.isEmpty { sync(); selected.remove(id) } else {
                let x = n.x - n.w / 2, y = n.y - n.h / 2
                n.text = text; Note.fit(&n); n.x = x + n.w / 2; n.y = y + n.h / 2
                edit("Note") { $0.append(n) }; selected = [id]
            }
        } else {
            edit("Edit note") { a in
                guard let k = a.firstIndex(where: { $0.id == id }) else { return }
                if text.isEmpty { a.remove(at: k); return }
                let x = a[k].x - a[k].w / 2, y = a[k].y - a[k].h / 2
                a[k].text = text; Note.fit(&a[k]); a[k].x = x + a[k].w / 2; a[k].y = y + a[k].h / 2
            }
            sync()
        }
        drawMarks()
        window?.makeFirstResponder(self)
    }

    // Selection marks

    private struct Grip { var corners: [CGPoint], spin: CGPoint, mid: CGPoint }
    /// Corner and turning handles around the selection, in window points.
    private var grip: Grip? {
        let c = chosen
        guard !c.isEmpty, editing == nil, !cropping, c.contains(where: { !$0.locked }) else { return nil }
        let r: CGRect, turn: Double, mid: CGPoint
        if c.count == 1 { r = CGRect(x: -c[0].w / 2, y: -c[0].h / 2, width: c[0].w, height: c[0].h); turn = c[0].turn; mid = CGPoint(x: c[0].x, y: c[0].y) }
        else { let b = c.bounds; r = CGRect(x: -b.width / 2, y: -b.height / 2, width: b.width, height: b.height); turn = 0; mid = CGPoint(x: b.midX, y: b.midY) }
        let t = CGAffineTransform(translationX: mid.x, y: mid.y).rotated(by: turn)
        let k = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map { toScreen($0.applying(t)) }
        return Grip(corners: k, spin: toScreen(CGPoint(x: 0, y: r.minY - 26 / zoom).applying(t)), mid: toScreen(mid))
    }
    private func outline(_ i: Item) -> [CGPoint] {
        let t = CGAffineTransform(translationX: i.x, y: i.y).rotated(by: i.turn)
        return [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { toScreen(CGPoint(x: $0.0 * i.w / 2, y: $0.1 * i.h / 2).applying(t)) }
    }
    private func drawMarks() {
        let p = CGMutablePath(), k = CGMutablePath()
        for i in chosen where i.id != editing { p.addLines(between: outline(i)); p.closeSubpath() }
        if let g = grip {
            if chosen.count > 1 { p.addLines(between: g.corners); p.closeSubpath() }
            for c in g.corners { k.addEllipse(in: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)) }
            k.addEllipse(in: CGRect(x: g.spin.x - 4.5, y: g.spin.y - 4.5, width: 9, height: 9))
        }
        marks.path = p; knobs.path = k
        for l in [marks, knobs, band] { l.zPosition = 1; l.contentsScale = window?.backingScaleFactor ?? 2 }
        marks.lineDashPattern = !chosen.isEmpty && chosen.allSatisfy(\.locked) ? [4, 4] : nil
    }

    // Mouse

    private enum Grab { case none, pan, move, size(CGPoint, CGPoint), turn(CGPoint, Double), band(CGPoint, Set<String>), crop(CGPoint, String) }
    private var grab = Grab.none, from = CGPoint.zero, before: [Item] = [], moved = false, space = false, spun = false, narrow: String?

    func hit(_ p: CGPoint) -> Item? {
        let w = toWorld(p)
        return items.last { i in
            let q = CGPoint(x: w.x - i.x, y: w.y - i.y).applying(CGAffineTransform(rotationAngle: -i.turn))
            return abs(q.x) <= i.w / 2 && abs(q.y) <= i.h / 2
        }
    }
    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseDown(with e: NSEvent) {
        let p = at(e)
        window?.makeFirstResponder(self)
        endEdit()
        from = p; before = items; moved = false; narrow = nil
        if space { grab = .pan; NSCursor.closedHand.set(); return }
        if cropping {
            if let i = hit(p), i.kind != .note, !i.locked { selected = [i.id]; grab = .crop(toWorld(p), i.id) } else { cropping = false; grab = .none }
            return
        }
        if let g = grip {
            if hypot(p.x - g.spin.x, p.y - g.spin.y) < 11 { grab = .turn(toWorld(g.mid), atan2(p.y - g.mid.y, p.x - g.mid.x)); return }
            if let k = g.corners.firstIndex(where: { hypot(p.x - $0.x, p.y - $0.y) < 11 }) { grab = .size(toWorld(g.corners[(k + 2) % 4]), toWorld(g.corners[k])); return }
        }
        if let i = hit(p) {
            if e.clickCount == 2 { if i.kind == .note { startEdit(i.id) } else { zoomTo(i) }; grab = .none; return }
            if e.modifierFlags.contains(.shift) || e.modifierFlags.contains(.command) { selected.formSymmetricDifference([i.id]) }
            else if !selected.contains(i.id) { selected = [i.id] } else if selected.count > 1 { narrow = i.id }
            grab = selected.contains(i.id) ? .move : .none
        } else {
            if e.clickCount == 2 { fitAll(); grab = .none; return }
            let keep = e.modifierFlags.contains(.shift) ? selected : []
            if keep != selected { selected = keep }
            grab = .band(toWorld(p), keep)
        }
    }
    private var back: (CGPoint, Double)?
    /// Double-click fills the view with one picture, and again goes back to where you were.
    private func zoomTo(_ i: Item) {
        let c = CGPoint(x: i.box.midX, y: i.box.midY)
        if let b = back, abs(cam.x - c.x) < 1, abs(cam.y - c.y) < 1 { cam = b.0; zoom = b.1; back = nil; view(animate: true) }
        else { back = (cam, zoom); fit(i.box) }
    }

    override func mouseDragged(with e: NSEvent) {
        let p = at(e)
        if !moved, hypot(p.x - from.x, p.y - from.y) < 3 { return }
        switch grab {
        case .none: return
        case .pan: moved = true; cam.x -= (p.x - from.x) / zoom; cam.y -= (p.y - from.y) / zoom; from = p; spun = true; view(); return
        case .move:
            let ids = Set(before.filter { selected.contains($0.id) && !$0.locked }.map(\.id))
            guard !ids.isEmpty else { return }
            if !moved, e.modifierFlags.contains(.option) {
                // Option-drag leaves the original and moves a copy.
                var copies: [Item] = []
                for var i in before where ids.contains(i.id) { i.id = UUID().uuidString; i.added = Date(); copies.append(i) }
                items += copies; base = items; selected = Set(copies.map(\.id)); moved = true
                return mouseDragged(with: e)
            }
            if !moved { base = before }
            moved = true
            if !bounds.insetBy(dx: -24, dy: -24).contains(p), out(e) { return }
            var dx = (p.x - from.x) / zoom, dy = (p.y - from.y) / zoom
            if e.modifierFlags.contains(.shift) { if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 } }
            live { i, o in i.x = o.x + dx; i.y = o.y + dy }
            _ = pill?(convert(p, to: nil))
        case .size(let anchor, let corner):
            moved = true
            let w = toWorld(p), vx = corner.x - anchor.x, vy = corner.y - anchor.y
            let k = max(((w.x - anchor.x) * vx + (w.y - anchor.y) * vy) / (vx * vx + vy * vy), 0.02)
            base = before
            live { i, o in
                i.w = max(o.w * k, 4); i.h = max(o.h * k, 4 * o.h / o.w); i.font = o.font * k
                i.x = anchor.x + (o.x - anchor.x) * k; i.y = anchor.y + (o.y - anchor.y) * k
            }
        case .turn(let m, let a):
            moved = true
            let s = toScreen(m)
            var d = atan2(p.y - s.y, p.x - s.x) - a
            let one = chosen.count == 1 ? before.first { selected.contains($0.id) }?.turn ?? 0 : 0
            if e.modifierFlags.contains(.shift) { let q = Double.pi / 12; d = ((one + d) / q).rounded() * q - one }
            base = before
            live { i, o in
                let q = CGPoint(x: o.x - m.x, y: o.y - m.y).applying(CGAffineTransform(rotationAngle: d))
                i.x = m.x + q.x; i.y = m.y + q.y; i.turn = remainder(o.turn + d, 2 * .pi)
            }
        case .band(let a, let keep):
            moved = true
            let w = toWorld(p), r = CGRect(x: min(a.x, w.x), y: min(a.y, w.y), width: abs(a.x - w.x), height: abs(a.y - w.y))
            let o = toScreen(r.origin)
            band.path = CGPath(rect: CGRect(x: o.x, y: o.y, width: r.width * zoom, height: r.height * zoom), transform: nil)
            let s = keep.union(items.filter { $0.box.intersects(r) }.map(\.id))
            if s != selected { selected = s }
        case .crop(let a, let id):
            moved = true
            guard let i = items.first(where: { $0.id == id }) else { return }
            let r = local(i, a, toWorld(p)), t = side(i)
            let c = [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY)].map { toScreen(CGPoint(x: $0.0, y: $0.1).applying(t)) }
            let path = CGMutablePath(); path.addLines(between: c); path.closeSubpath(); band.path = path
        }
    }
    private var base: [Item] = []
    private func live(_ f: (inout Item, Item) -> Void) {
        let old = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for k in items.indices where selected.contains(items[k].id) && !items[k].locked {
            guard let o = old[items[k].id] else { continue }
            f(&items[k], o)
            if let t = tiles[o.id] { place(items[k], t) } else { sync() }
        }
        drawMarks(); soon()
    }
    private func side(_ i: Item) -> CGAffineTransform { CGAffineTransform(translationX: i.x, y: i.y).rotated(by: i.turn).scaledBy(x: i.flipX ? -1 : 1, y: i.flipY ? -1 : 1) }
    private func local(_ i: Item, _ a: CGPoint, _ b: CGPoint) -> CGRect {
        let t = side(i).inverted(), p = a.applying(t), q = b.applying(t)
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y)).intersection(CGRect(x: -i.w / 2, y: -i.h / 2, width: i.w, height: i.h))
    }

    override func mouseUp(with e: NSEvent) {
        let g = grab, p = at(e)
        grab = .none; band.path = nil
        switch g {
        case .pan: window?.invalidateCursorRects(for: self)
        case .move:
            let to = pill?(convert(p, to: nil)); _ = pill?(nil)
            if !moved { if let n = narrow { selected = [n] }; return }
            if let to, to != folder {
                items = before; sync(); selected.formIntersection(before.map(\.id)); send(to: to); return
            }
            finish("Move")
        case .size: if moved { finish("Resize") }
        case .turn: if moved { finish("Rotate") }
        case .crop(let a, let id):
            cropping = false
            guard moved, let i = items.first(where: { $0.id == id }) else { return }
            let r = local(i, a, toWorld(p))
            guard !r.isNull, r.width * zoom > 6, r.height * zoom > 6 else { return }
            edit("Crop") { l in
                guard let k = l.firstIndex(where: { $0.id == id }) else { return }
                let c = i.crop
                l[k].crop = CGRect(x: c.minX + (r.minX / i.w + 0.5) * c.width, y: c.minY + (r.minY / i.h + 0.5) * c.height, width: r.width / i.w * c.width, height: r.height / i.h * c.height)
                Canvas.shift(&l[k], r.midX, r.midY); l[k].w = r.width; l[k].h = r.height
            }
        default: break
        }
    }
    private func finish(_ name: String) {
        // Pictures that arrived during the drag are not part of the step.
        let known = Set(before.map(\.id)).union(selected), extra = items.filter { !known.contains($0.id) }
        if items != before { record(name, before + extra) }
        commit()
    }
    /// Dragging past the edge of the window hands the real files to other apps.
    private func out(_ e: NSEvent) -> Bool {
        let g = before.filter { selected.contains($0.id) && $0.file != nil }
        guard !g.isEmpty else { return false }
        items = before; sync(); drawMarks(); grab = .none; _ = pill?(nil)
        let drags = g.enumerated().map { n, i in
            let d = NSDraggingItem(pasteboardWriter: Files.url(i.file!) as NSURL), k = 120 / max(i.w, i.h), q = at(e)
            d.setDraggingFrame(CGRect(x: q.x - i.w * k / 2 + Double(n % 6) * 6, y: q.y - i.h * k / 2 + Double(n % 6) * 6, width: i.w * k, height: i.h * k),
                               contents: Files.cached(i.file!, 256).map { NSImage(cgImage: $0, size: .zero) })
            return d
        }
        beginDraggingSession(with: drags, event: e, source: self)
        return true
    }

    override func otherMouseDown(with e: NSEvent) { from = at(e) }
    override func otherMouseDragged(with e: NSEvent) { let p = at(e); cam.x -= (p.x - from.x) / zoom; cam.y -= (p.y - from.y) / zoom; from = p; view() }
    override func magnify(with e: NSEvent) { scale(1 + e.magnification, at: at(e)) }
    override func smartMagnify(with e: NSEvent) { if let i = hit(at(e)) { zoomTo(i) } else { fitAll() } }
    override func scrollWheel(with e: NSEvent) {
        // Two fingers move the board. A mouse wheel, or Command, zooms like PureRef.
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
            let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * 0.01 : e.scrollingDeltaY * 0.08
            scale(exp(min(max(d, -0.5), 0.5)), at: at(e))
        } else { cam.x -= e.scrollingDeltaX / zoom; cam.y -= e.scrollingDeltaY / zoom; view() }
    }
    override func resetCursorRects() { if cropping { addCursorRect(bounds, cursor: .crosshair) } else if space { addCursorRect(bounds, cursor: .openHand) } }

    // Keys. Key codes, not letters, so they work with a Persian keyboard too.

    override func keyDown(with e: NSEvent) {
        let shift = e.modifierFlags.contains(.shift)
        if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control) { return super.keyDown(with: e) }
        let k = Int(e.keyCode)
        switch k {
        case kVK_Space: if !space { space = true; spun = false; window?.invalidateCursorRects(for: self) }; return
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            let d = (shift ? 10 : 1) / min(zoom, 1)
            return each("Move") { i in
                if k == kVK_LeftArrow { i.x -= d }; if k == kVK_RightArrow { i.x += d }
                if k == kVK_UpArrow { i.y -= d }; if k == kVK_DownArrow { i.y += d }
            }
        default: break
        }
        if e.isARepeat { return }
        switch k {
        case kVK_Delete, kVK_ForwardDelete: remove()
        case kVK_Escape: if cropping { cropping = false } else if !selected.isEmpty { selected = [] } else { lib.open = nil }
        case kVK_Tab: hideBars?()
        case kVK_Return: if chosen.count == 1, chosen[0].kind == .note { startEdit(chosen[0].id) }
        case kVK_ANSI_P: arrange()
        case kVK_ANSI_F: fitAll()
        case kVK_ANSI_N: addNote()
        case kVK_ANSI_C: cropping.toggle()
        case kVK_ANSI_G: toggleGray()
        case kVK_ANSI_H: flip(true)
        case kVK_ANSI_V: flip(false)
        case kVK_ANSI_L: toggleLock()
        case kVK_ANSI_S: pickColor()
        case kVK_ANSI_0: straighten()
        case kVK_ANSI_RightBracket: order(front: true)
        case kVK_ANSI_LeftBracket: order(front: false)
        default: super.keyDown(with: e)
        }
    }
    override func keyUp(with e: NSEvent) {
        if Int(e.keyCode) == kVK_Space, space { space = false; window?.invalidateCursorRects(for: self); if !spun { focus() } } else { super.keyUp(with: e) }
    }
    override func resignFirstResponder() -> Bool { space = false; return super.resignFirstResponder() }

    @objc func undo(_ s: Any?) { undoer.undo() }
    @objc func redo(_ s: Any?) { undoer.redo() }
    @objc func delete(_ s: Any?) { remove() }
    @objc override func selectAll(_ s: Any?) { selected = Set(items.map(\.id)) }
    @objc func duplicate(_ s: Any?) { copyDown() }
    @objc func cut(_ s: Any?) { copy(s); remove() }
    @objc func copy(_ s: Any?) {
        let c = chosen; guard !c.isEmpty else { return }
        let pb = Canvas.clip; pb.clearContents()
        var out: [NSPasteboardWriting] = []
        for (n, i) in c.enumerated() {
            let p = NSPasteboardItem()
            if n == 0, let d = try? JSONEncoder().encode(c) { p.setData(d, forType: .takeit) }
            if let f = i.file {
                p.setString(Files.url(f).absoluteString, forType: .fileURL)
                if c.count == 1, i.kind == .image, let im = NSImage(contentsOf: Files.url(f)), let t = im.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { p.setData(png, forType: .png) }
            } else { p.setString(i.text ?? "", forType: .string) }
            out.append(p)
        }
        pb.writeObjects(out)
    }
    @objc func paste(_ s: Any?) {
        let r = Ingest.read(Canvas.clip)
        r.isEmpty ? NSSound.beep() : ingest(r, at: nil)
    }
    func validateUserInterfaceItem(_ i: NSValidatedUserInterfaceItem) -> Bool {
        switch i.action {
        case #selector(undo(_:)): undoer.canUndo
        case #selector(redo(_:)): undoer.canRedo
        case #selector(cut(_:)), #selector(copy(_:)), #selector(delete(_:)), #selector(duplicate(_:)): !selected.isEmpty
        default: true
        }
    }

    // Right-click

    override func menu(for e: NSEvent) -> NSMenu? {
        endEdit()
        let p = at(e), spot = toWorld(p), i = hit(p)
        if let i { if !selected.contains(i.id) { selected = [i.id] } } else { selected = [] }
        let m = NSMenu(); m.autoenablesItems = false
        guard let i else {
            m.add("Add pictures…") { self.choose() }
            m.add("Paste") { self.ingest(Ingest.read(Canvas.clip), at: spot) }
            m.add("New note", "N") { self.addNote(at: spot) }
            m.addItem(.separator())
            m.add("Arrange everything", "P", on: !items.isEmpty) { self.arrange() }
            m.add("See everything", "F", on: !items.isEmpty) { self.fitAll() }
            m.add("Pick a color from the screen", "S") { self.pickColor() }
            m.addItem(.separator())
            m.add("Save board as one picture…", on: !items.isEmpty) { self.export() }
            m.add("Save all pictures…", on: items.contains { $0.file != nil }) { self.exportFiles(self.items) }
            return m
        }
        let c = chosen, pics = c.contains { $0.kind != .note }, loose = c.contains { !$0.locked }
        let to = NSMenu(); to.autoenablesItems = false
        for (f, d) in lib.tree() { to.add(String(repeating: "    ", count: d) + f.name, on: f.id != folder) { self.send(to: f.id) } }
        m.sub("Move to", to, on: loose)
        m.addItem(.separator())
        if i.kind == .note, c.count == 1 { m.add("Edit note", on: loose) { self.startEdit(i.id) } }
        if pics {
            m.add("Crop", "C", on: loose) { self.cropping = true }
            if c.contains(where: { $0.crop.width < 1 || $0.crop.height < 1 }) { m.add("Show the whole picture again", on: loose) { self.uncrop() } }
            m.add("Black and white", "G", tick: c.allSatisfy(\.gray), on: loose) { self.toggleGray() }
        }
        m.add("Flip left to right", "H", on: loose) { self.flip(true) }
        m.add("Flip upside down", "V", on: loose) { self.flip(false) }
        if c.contains(where: { $0.turn != 0 }) { m.add("Straighten", "0", on: loose) { self.straighten() } }
        let o = NSMenu(); o.autoenablesItems = false
        for v in [100, 75, 50, 25] { o.add("\(v)%", tick: c.allSatisfy { abs($0.opacity * 100 - Double(v)) < 1 }) { self.fade(Double(v) / 100) } }
        m.sub("Opacity", o, on: loose)
        if c.count > 1 {
            let a = NSMenu(); a.autoenablesItems = false
            a.add("Arrange in rows", "P") { self.arrange() }
            a.add("Same height") { self.level(height: true) }
            a.add("Same width") { self.level(height: false) }
            a.addItem(.separator())
            for (n, l) in [("Left edges", Line.left), ("Right edges", .right), ("Top edges", .top), ("Bottom edges", .bottom), ("Centers, in a column", .middle), ("Centers, in a row", .center)] { a.add(n) { self.align(l) } }
            m.sub("Line up", a, on: loose)
        }
        m.addItem(.separator())
        m.add("Bring to front", "]") { self.order(front: true) }
        m.add("Send to back", "[") { self.order(front: false) }
        m.add(c.allSatisfy(\.locked) ? "Unlock" : "Lock", "L") { self.toggleLock() }
        m.addItem(.separator())
        m.add("Copy") { self.copy(nil) }
        m.add("Duplicate") { self.copyDown() }
        if pics { m.add("Save pictures…") { self.exportFiles(c) } }
        if c.count == 1, let u = i.page.flatMap(URL.init(string:)), ["http", "https"].contains(u.scheme) { m.add("Open the page it came from") { NSWorkspace.shared.open(u) } }
        m.addItem(.separator())
        m.add("Delete", on: loose) { self.remove() }
        return m
    }

    // Saving out

    func picture(_ longest: Double = 6000) async -> CGImage? {
        let r = items.bounds.insetBy(dx: -24, dy: -24)
        guard !r.isNull else { return nil }
        let k = min(longest / max(r.width, r.height), 3)
        guard let c = CGContext(data: nil, width: max(1, Int(r.width * k)), height: max(1, Int(r.height * k)), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(Look.board.cgColor); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        c.translateBy(x: 0, y: Double(c.height)); c.scaleBy(x: k, y: -k); c.translateBy(x: -r.minX, y: -r.minY)
        c.interpolationQuality = .high
        for i in items {
            c.saveGState(); c.concatenate(side(i)); c.setAlpha(i.opacity)
            let q = CGRect(x: -i.w / 2, y: -i.h / 2, width: i.w, height: i.h)
            if i.kind == .note {
                c.setFillColor(CGColor(srgbRed: 0.93, green: 0.935, blue: 0.945, alpha: 1))
                c.addPath(CGPath(roundedRect: q, cornerWidth: i.font * 0.55, cornerHeight: i.font * 0.55, transform: nil)); c.fillPath()
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
                Note.text(i).draw(with: q.insetBy(dx: Note.pad(i), dy: Note.pad(i)), options: [.usesLineFragmentOrigin, .usesFontLeading])
                NSGraphicsContext.restoreGraphicsState()
            } else if let im = await Files.image(i.file ?? "", Files.step(max(i.w / i.crop.width, i.h / i.crop.height) * k), gray: i.gray) {
                c.clip(to: q)
                let fw = i.w / i.crop.width, fh = i.h / i.crop.height, x = q.minX - i.crop.minX * fw, y = q.minY - i.crop.minY * fh
                c.translateBy(x: x, y: y + fh); c.scaleBy(x: 1, y: -1)
                c.draw(im, in: CGRect(x: 0, y: 0, width: fw, height: fh))
            }
            c.restoreGState()
        }
        return c.makeImage()
    }
    func export() {
        let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = (lib.folder(folder)?.name ?? "Board").replacingOccurrences(of: "/", with: "-") + ".png"
        guard p.runModal() == .OK, let u = p.url else { return }
        Task {
            let ok = await picture().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }.map { (try? $0.write(to: u)) != nil } ?? false
            lib.toast = .init(text: ok ? "Saved \(u.lastPathComponent)" : "Could not save there")
        }
    }
    /// Asks where, then makes a folder there with this board's name and puts the pictures in it.
    func exportFiles(_ list: [Item]) {
        let files = list.compactMap(\.file)
        guard !files.isEmpty else { return }
        let name = lib.folder(folder)?.name ?? "Pictures"
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Save here"; p.message = "Take It makes a folder called “\(name)” in the place you choose."
        guard p.runModal() == .OK, let u = p.url else { return }
        Task {
            let r = await Files.export(files, name, into: u)
            lib.toast = r.done == 0 ? .init(text: "Could not save there") : .init(text: r.done == r.of ? "\(r.done == 1 ? "1 picture" : "\(r.done) pictures") saved in \(r.folder.lastPathComponent)" : "Saved \(r.done) of \(r.of)", show: r.folder)
        }
    }
    /// What is selected, or everything when nothing is.
    func saveOut() { let c = chosen.filter { $0.file != nil }; exportFiles(c.isEmpty ? items : c) }

    // Dropping in

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { (s.draggingSource as? Canvas) === self ? [] : .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { draggingEntered(s) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let r = Ingest.read(s.draggingPasteboard)
        guard !r.isEmpty else { return false }
        ingest(r, at: toWorld(convert(s.draggingLocation, from: nil)))
        window?.makeFirstResponder(self)
        return true
    }
}

extension Canvas: NSTextViewDelegate {
    func textDidChange(_ n: Notification) { placeEditor() }
    func textView(_ t: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { endEdit(); return true }
        return false
    }
}
extension Canvas: NSDraggingSource {
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
}

private final class Act: NSMenuItem {
    var run: () -> Void = {}
    @objc func go() { run() }
}
extension NSMenu {
    func add(_ title: String, _ key: String = "", tick: Bool = false, on: Bool = true, _ run: @escaping () -> Void) {
        let i = Act(title: title, action: #selector(Act.go), keyEquivalent: key.lowercased())
        i.keyEquivalentModifierMask = []; i.target = i; i.run = run; i.isEnabled = on; i.state = tick ? .on : .off
        addItem(i)
    }
    func sub(_ title: String, _ m: NSMenu, on: Bool = true) {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.submenu = m; i.isEnabled = on; addItem(i)
    }
}
