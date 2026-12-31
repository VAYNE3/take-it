// Checks for Take It. Run Tools/check.sh.
import SwiftUI
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

@main @MainActor enum Check {
    static var bad = 0
    static func ok(_ c: Bool, _ n: String) { print(c ? "  ok " : "FAIL ", n); if !c { bad += 1 } }
    static var win: NSWindow!
    static func main() {
        let a = NSApplication.shared; a.setActivationPolicy(.prohibited)
        Task { await run(); print(bad == 0 ? "ALL GOOD" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1) }
        a.run()
    }
    static func pic(_ n: Int, _ w: Int, _ h: Int) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let hue = Double(n % 11) / 11
        let g = CGGradient(colorsSpace: nil, colors: [NSColor(hue: hue, saturation: 0.35, brightness: 0.95, alpha: 1).cgColor, NSColor(hue: hue + 0.08, saturation: 0.6, brightness: 0.25, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: CGPoint(x: w / 2, y: 0), options: [.drawsAfterEndLocation])
        c.setFillColor(gray: 1, alpha: 0.9); c.fillEllipse(in: CGRect(x: w * 5 / 8, y: h * 5 / 8, width: h / 5, height: h / 5)) // sun, upper right
        return c.makeImage()!
    }
    static func enc(_ i: [CGImage], _ t: UTType) -> Data {
        let d = NSMutableData(), o = CGImageDestinationCreateWithData(d, t.identifier as CFString, i.count, nil)!
        for x in i { CGImageDestinationAddImage(o, x, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]] as CFDictionary) }
        CGImageDestinationFinalize(o); return d as Data
    }
    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    static func shot(_ n: String) async {
        await wait(0.9)
        let v = win.contentView!; v.layoutSubtreeIfNeeded()
        let k = CommandLine.arguments[1] == "demo" ? 2 : 1, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * k, pixelsHigh: Int(v.bounds.height) * k, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = v.bounds.size
        if k == 2 { func sharp(_ l: CALayer) { l.contentsScale = 2; if let c = l.contents, CFGetTypeID(c as CFTypeRef) != CGImage.typeID { l.setNeedsDisplay() }; l.sublayers?.forEach(sharp) }; v.subviews.forEach { $0.layer.map(sharp) } }
        v.cacheDisplay(in: v.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "build/shots/\(n).png"))
    }
    static func ask(_ path: String, _ body: Data = Data("{}".utf8), origin: String? = Server.origin, method: String = "POST") async -> (Int, [String: Any]) {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(Server.ports[0])" + path)!); r.httpMethod = method; r.httpBody = method == "GET" ? nil : body
        if let origin { r.setValue(origin, forHTTPHeaderField: "Origin") }
        guard let (d, a) = try? await URLSession.shared.data(for: r) else { return (0, [:]) }
        return ((a as! HTTPURLResponse).statusCode, (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])
    }
    static func mouse(_ t: NSEvent.EventType, _ p: CGPoint, _ c: Canvas, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: c.convert(p, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    static func drag(_ a: CGPoint, _ b: CGPoint, _ c: Canvas, flags: NSEvent.ModifierFlags = []) {
        c.mouseDown(with: mouse(.leftMouseDown, a, c, flags: flags))
        c.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), c, flags: flags))
        c.mouseDragged(with: mouse(.leftMouseDragged, b, c, flags: flags))
        c.mouseUp(with: mouse(.leftMouseUp, b, c, flags: flags))
    }
    static func click(_ p: CGPoint, _ c: Canvas) { c.mouseDown(with: mouse(.leftMouseDown, p, c)); c.mouseUp(with: mouse(.leftMouseUp, p, c)) }
    static func near(_ a: Double, _ b: Double, _ e: Double = 0.5) -> Bool { abs(a - b) < e }

    static func run() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let lib = Library(), server = Server(lib)
        win = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1120, height: 760), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua)
        win.contentView = NSHostingView(rootView: Root().environment(lib)); win.orderFrontRegardless()
        switch CommandLine.arguments[1] {
        case "files": await files(lib); await updates()
        case "demo": await demo(lib)
        case "browser": await browser(lib, server)
        default: await board(lib)
        }
    }

    /// The screens for the web page, filled from a folder of pictures: check demo <folder>
    static func demo(_ lib: Library) async {
        let u = ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: CommandLine.arguments[2]), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
        var all: [Item] = []
        for x in u { if let d = try? Data(contentsOf: x), let s = await Files.store(d) { all.append(Item(s)) } }
        func fill(_ n: String, _ pick: [Int], in p: String? = nil) -> String { let f = lib.create(n, in: p); lib.add(pick.map { var i = all[$0 % all.count]; i.id = UUID().uuidString; return i }, to: f.id); return f.id }
        let light = fill("Lighting", [2, 4, 5, 0, 8, 6, 1, 14, 12, 3, 7, 15, 10, 13]); _ = fill("Night", [8, 14, 4], in: light); _ = fill("Golden hour", [5, 2], in: light)
        for (n, p) in [("Architecture", [10, 5, 3, 14, 1]), ("Sculpture", [7, 13, 15, 6]), ("Colour", [15, 1, 4, 13]), ("Landscape", [2, 9]), ("Forms", [11, 6, 0, 8]), ("Posters", [12, 3, 13])] { _ = fill(n, p) }
        await wait(1); await shot("demo-shelf")
        lib.open = light; await wait(1); let c = lib.canvas!; c.arrange(); c.fitAll(); await wait(1); await shot("demo-board")
        c.selected = Set(c.items.prefix(2).map(\.id)); await shot("demo-selected")
    }

    static func files(_ lib: Library) async {
        print("Files")
        let png = enc([pic(1, 900, 600)], .png), jpg = enc([pic(2, 600, 900)], .jpeg), gif = enc((0..<6).map { pic($0, 300, 200) }, .gif)
        let sp = await Files.store(png), sj = await Files.store(jpg), sg = await Files.store(gif)
        ok(sp?.w == 900 && sp?.h == 600 && sp!.file.hasSuffix(".png"), "png"); ok(sj?.h == 900, "jpeg"); ok(sg?.frames == 6 && sg!.file.hasSuffix(".gif"), "gif keeps its frames")
        ok(await Files.store(Data("<!doctype html><html><body>Sign in to see this picture, thank you</body></html>".utf8)) == nil, "web page refused")
        ok(await Files.store(png.prefix(60)) == nil, "broken picture refused"); ok(await Files.store(Data()) == nil, "nothing refused")
        let svg = await Files.store(Data("<svg xmlns='http://www.w3.org/2000/svg' width='40' height='20'><rect width='40' height='20' fill='red'/></svg>".utf8))
        ok(svg?.w == 2048 && svg?.h == 1024, "svg")
        ok(await Files.store(png)?.file == sp?.file, "same picture kept once")

        print("Folders")
        let a = lib.create("Lighting"), b = lib.create("Characters"), s = lib.create("Night", in: a.id)
        ok(lib.tree().map(\.folder.name) == ["Lighting", "Night", "Characters"] && lib.tree()[1].depth == 1, "tree")
        ok(!lib.canMove(a.id, into: s.id) && !lib.canMove(a.id, into: a.id), "no folder inside itself")
        lib.move(b.id, next: a.id, after: false); ok(lib.children(nil).first?.id == b.id, "reorder")
        lib.move(b.id, into: a.id); ok(lib.children(a.id).count == 2, "move inside"); lib.move(b.id, into: nil)
        lib.delete(a.id); ok(!lib.alive(s.id) && lib.children(nil).count == 1, "delete hides what is inside"); lib.restore(a.id); ok(lib.alive(s.id), "bring back")

        lib.add([Item(sj!)], to: a.id)
        print("Disk")
        ok(lib.flush(), "saved"); let again = Library(); ok(again.folders == lib.folders && again.board(a.id).items == lib.board(a.id).items, "opens the same")
        lib.delete(b.id)
        try? Data("{oops".utf8).write(to: Files.boards.appendingPathComponent(s.id + ".json")); let hurt = Library(); ok(hurt.board(s.id).items.isEmpty && FileManager.default.fileExists(atPath: Files.url(sp!.file).path), "a broken board loses no pictures")
        // Pictures older than a day are the ones the cleaning looks at.
        let old = [FileAttributeKey.modificationDate: Date().addingTimeInterval(-3 * 86400)], fm = FileManager.default
        func kept(_ x: Stored) -> Bool { fm.fileExists(atPath: Files.url(x.file).path) }
        func age(_ x: Stored) { try? fm.setAttributes(old, ofItemAtPath: Files.url(x.file).path) }
        age(sg!); _ = Library(); ok(kept(sg!), "nor at the next start")
        let odd = Files.boards.appendingPathComponent(s.id + ".json"), aside = { (d: URL) in ((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.contains(".unreadable-") } }
        for u in aside(Files.boards) { try? fm.removeItem(at: u) }
        try? fm.removeItem(at: odd)
        _ = Library(); ok(!kept(sg!), "unused pictures are cleaned up")
        age(sj!); try? Data("{oops".utf8).write(to: Files.root.appendingPathComponent("library.json"))
        let lost = Library(); lost.create("After"); lost.flush(); _ = Library()
        ok(aside(Files.root).count == 1 && kept(sj!), "a broken library loses no pictures")
    }

    static func export(_ lib: Library, _ c: Canvas) async {
        let fm = FileManager.default, place = Files.root.appendingPathComponent("place"); try? fm.createDirectory(at: place, withIntermediateDirectories: true)
        let all = c.items.compactMap(\.file), r = await Files.export(all, "Light/ing", into: place)
        let got = (try? fm.contentsOfDirectory(atPath: r.folder.path))?.sorted() ?? []
        ok(r.folder.lastPathComponent == "Light-ing" && r.done == Set(all).count && got.count == r.done && got.first == "Light-ing 01.png", "save all makes the folder")
        ok((try? Data(contentsOf: r.folder.appendingPathComponent(got[0]))) == (try? Data(contentsOf: Files.url(all[0]))), "saved file is the original")
        let two = await Files.export(Array(all.prefix(2)), "Light/ing", into: place); ok(two.folder.lastPathComponent == "Light-ing 2" && two.done == 2 && (try? fm.contentsOfDirectory(atPath: r.folder.path))?.count == got.count, "saving again leaves the first folder alone")
        let no = await Files.export(all, "x", into: URL(fileURLWithPath: "/System")); ok(no.done == 0, "a place that refuses is reported")
        lib.toast = .init(text: "2 pictures saved in Lighting", show: two.folder)
    }

    static func updates() async {
        print("Updates")
        let k = Curve25519.Signing.PrivateKey(), pub = k.publicKey.rawRepresentation.base64EncodedString()
        let one = Release(version: "9.0", sha256: "00", system: "15.0"), d = try! JSONEncoder().encode(one)
        func pack(_ r: Data, _ s: Data) -> Data { try! JSONEncoder().encode(Release.Signed(release: r, signature: s)) }
        let sig = try! k.signature(for: d)
        ok(Release.read(pack(d, sig), key: pub) == one, "a signed release is read")
        ok(Release.read(pack(Data(String(decoding: d, as: UTF8.self).replacingOccurrences(of: "9.0", with: "9.1").utf8), sig), key: pub) == nil, "a changed one is refused")
        ok(Release.read(pack(d, sig)) == nil && Release.read(Data("<html>".utf8)) == nil, "another key or a web page is refused")
        ok(Release.newer("1.10.0", than: "1.9.9") && !Release.newer("1.2.0", than: "1.2.0") && !Release.newer("1.1.9", than: "1.2.0"), "newer means newer")
        ok(one.fits && !Release(version: "9", sha256: "", system: "99.0").fits, "a release for a later macOS waits")
        ok(await Updater.unpack(Data("not it".utf8), one) == nil, "a file with another sum is refused")
    }

    static func browser(_ lib: Library, _ server: Server) async {
        let png = enc([pic(1, 900, 600)], .png), jpg = enc([pic(2, 600, 900)], .jpeg), gif = enc((0..<6).map { pic($0, 300, 200) }, .gif)
        let sp = await Files.store(png), sj = await Files.store(jpg), sg = await Files.store(gif)
        let a = lib.create("Lighting"), b = lib.create("Characters"), s = lib.create("Night", in: a.id); lib.add([Item(sj!)], to: s.id); lib.take([lib.board(s.id).items[0].id], from: s.id)
        print("Browser")
        var r = await ask("/state", origin: nil); ok(r.0 == 403, "no origin refused")
        r = await ask("/state", origin: "https://example.com"); ok(r.0 == 403, "web page refused")
        let fox = "moz-extension://0f8fad5b-d9cb-469f-a165-70867728950e"; var asked = 0
        server.ask = { asked += 1; return false }
        r = await ask("/state", origin: fox); await wait(0.1); let r2 = await ask("/state", origin: fox); ok(r.0 == 403 && r2.0 == 403 && asked == 1, "Firefox waits for a yes, and a no is final")
        lib.firefox = [fox]; r = await ask("/state", origin: fox); ok(r.0 == 200, "Firefox after a yes")
        r = await ask("/state", origin: fox + ".example.com"); ok(r.0 == 403 && asked == 1, "an address that only looks like Firefox")
        r = await ask("/state", method: "GET"); ok(r.0 == 405, "only POST")
        r = await ask("/state"); ok(r.0 == 200 && (r.1["folders"] as? [Any])?.count == 3, "folder list")
        r = await ask("/add?folder=\(b.id)&page=https%3A%2F%2Fexample.com%2Fa", png); ok(r.0 == 200 && lib.folder(b.id)?.count == 1, "add")
        ok(lib.board(b.id).items.first?.page == "https://example.com/a", "remembers the page")
        r = await ask("/add?folder=\(b.id)", png); ok(r.1["already"] as? Bool == true && lib.folder(b.id)?.count == 1, "no doubles")
        r = await ask("/add?folder=\(b.id)", Data("<html>not a picture at all, sorry about that</html>".utf8)); ok(r.0 == 415, "wrong file refused")
        r = await ask("/add?folder=nope", png); ok(r.0 == 404, "missing folder")
        r = await ask("/new", Data(#"{"name":"از مرورگر","parent":"\#(a.id)"}"#.utf8)); ok(r.0 == 200 && lib.children(a.id).last?.name == "از مرورگر", "new folder inside, Persian name")
        r = await ask("/delete", Data(#"{"id":"\#(r.1["id"] as! String)"}"#.utf8)); ok(lib.children(a.id).count == 1, "delete")
        let big = enc([pic(5, 5000, 4000)], .tiff); r = await ask("/add?folder=\(s.id)", big); ok(r.0 == 200, "large file, \(big.count >> 20) MB")
        await withTaskGroup(of: Int.self) { g in
            for n in 0..<24 { let d = enc([pic(n, 500 + (n * 137) % 700, 400 + (n * 89) % 500)], .png), id = a.id; g.addTask { await ask("/add?folder=\(id)", d).0 } }
            var all = true; for await c in g { all = all && c == 200 }; ok(all && lib.folder(a.id)?.count == 24, "24 at the same time")
        }
        let its = lib.board(a.id).items; var clash = 0
        for i in its.indices { for j in its.indices where j > i { if its[i].box.insetBy(dx: 1, dy: 1).intersects(its[j].box.insetBy(dx: 1, dy: 1)) { clash += 1 } } }
        ok(clash == 0 && its.allSatisfy { near($0.h, 320) }, "browser pictures land in tidy rows")
    }

    static func board(_ lib: Library) async {
        let root = win.contentView; win.setContentSize(NSSize(width: 500, height: 480)); win.contentView = NSHostingView(rootView: ConnectSheet(list: Browser.kinds).environment(lib)); await shot("0-connect")
        win.contentView = root; win.setContentSize(NSSize(width: 1120, height: 760))
        await shot("1-empty-shelf")
        let png = enc([pic(1, 900, 600)], .png), jpg = enc([pic(2, 600, 900)], .jpeg), gif = enc((0..<6).map { pic($0, 300, 200) }, .gif)
        let sp = await Files.store(png), sj = await Files.store(jpg), sg = await Files.store(gif)
        let a = lib.create("Lighting"), b = lib.create("Characters"), s = lib.create("Night", in: a.id)
        var new: [Item] = []
        for n in 0..<24 { new.append(Item(await Files.store(enc([pic(n, 500 + (n * 137) % 700, 400 + (n * 89) % 500)], .png))!)) }
        lib.add(new, to: a.id); lib.add([Item(sp!)], to: s.id)
        lib.add([Item(sg!), Item(sj!)], to: b.id)
        await shot("2-shelf")

        print("Board")
        lib.open = a.id; await wait(0.8)
        let c = lib.canvas!; Canvas.clip = NSPasteboard(name: .init("local.takeit.check"))
        await shot("3-board")
        let first = c.items[0], p = c.toScreen(CGPoint(x: first.x, y: first.y))
        ok(c.hit(p)?.id == first.id, "hit")
        click(p, c); ok(c.selected == [first.id], "select")
        drag(p, CGPoint(x: p.x + 60, y: p.y + 40), c); ok(near(c.items[0].x, first.x + 60 / c.zoom) && near(c.items[0].y, first.y + 40 / c.zoom), "move")
        c.undo(nil); ok(c.items[0] == first, "undo"); c.redo(nil); ok(c.items[0].x > first.x + 1, "redo"); c.undo(nil)
        var o = c.toScreen(CGPoint(x: first.box.maxX, y: first.box.maxY)); drag(o, CGPoint(x: o.x + 30, y: o.y + 30 * first.h / first.w), c)
        ok(c.items[0].w > first.w + 10 && near(c.items[0].w / c.items[0].h, first.w / first.h, 0.01) && near(c.items[0].box.minX, first.box.minX), "resize keeps shape and far corner"); c.undo(nil)
        o = c.toScreen(CGPoint(x: first.x, y: first.box.minY)); o.y -= 26; let mid = c.toScreen(CGPoint(x: first.x, y: first.y))
        drag(o, CGPoint(x: mid.x + (mid.y - o.y), y: mid.y), c); ok(near(c.items[0].turn, .pi / 2, 0.02), "rotate"); c.undo(nil)
        c.cropping = true
        let tl = c.toScreen(CGPoint(x: first.box.minX, y: first.box.minY)), half = c.toScreen(CGPoint(x: first.x, y: first.y))
        drag(CGPoint(x: tl.x + 0.5, y: tl.y + 0.5), half, c)
        ok(near(c.items[0].crop.width, 0.5, 0.03) && near(c.items[0].w, first.w / 2, 6) && near(c.items[0].box.minX, first.box.minX, 3), "crop"); await shot("4-crop")
        c.uncrop(); ok(near(c.items[0].x, first.x) && near(c.items[0].w, first.w) && c.items[0].crop.width == 1, "uncrop puts it back"); c.undo(nil); c.undo(nil); ok(c.items[0] == first, "undo both")
        c.selectAll(nil); ok(c.selected.count == 24, "select all")
        c.flip(true); let ff = c.items[0]; c.flip(true); ok(ff.flipX && near(c.items[0].x, first.x), "flip twice")
        while c.undoManager!.canUndo { c.undo(nil) }; ok(c.items.count == 24 && c.items[0] == first, "undo all")
        let gg = NSBitmapImageRep(cgImage: await Files.image(first.file!, 256, gray: true)!).colorAt(x: 10, y: 10)!.usingColorSpace(.deviceRGB)!
        ok(near(gg.redComponent, gg.blueComponent, 0.02) && gg.redComponent > 0.2, "black and white")
        c.toggleGray(); await shot("5-gray"); c.undo(nil); c.selected = []
        c.arrange(); var clash = 0; let ar = c.items
        for i in ar.indices { for j in ar.indices where j > i { if ar[i].box.insetBy(dx: 1, dy: 1).intersects(ar[j].box.insetBy(dx: 1, dy: 1)) { clash += 1 } } }
        ok(clash == 0, "arrange without overlap"); await shot("6-arranged")
        drag(CGPoint(x: 30, y: 200), CGPoint(x: 600, y: 420), c); ok(c.selected.count > 1, "select by dragging")
        let two = Array(c.selected.prefix(2)); c.selected = Set(two); await export(lib, c); await shot("7-selected"); lib.toast = nil
        c.send(to: s.id); ok(c.items.count == 22 && lib.folder(s.id)?.count == 3, "move to a folder"); c.undo(nil); ok(c.items.count == 24 && lib.folder(s.id)?.count == 1, "undo the move")
        c.selected = Set(two); c.copy(nil); c.ingest(Ingest.read(Canvas.clip), at: nil); await wait(0.4); ok(c.items.count == 26, "copy and paste")
        c.remove(); ok(c.items.count == 24, "delete")
        let before = c.items.count; c.remove(); _ = await ask("/add?folder=\(a.id)", enc([pic(77, 640, 480)], .png)); ok(c.items.count == before + 1, "arrives on the open board")
        c.undo(nil); c.redo(nil); ok(c.items.count == before + 1, "redo keeps it")
        c.addNote(); (win.firstResponder as? NSTextView)?.insertText("نور از پشت سر، خیلی نرم\nSoft light from behind", replacementRange: NSRange(location: NSNotFound, length: 0)); c.endEdit()
        ok(c.items.last?.text?.contains("Soft") == true, "note"); let n = c.items.count; c.addNote(); c.endEdit(); ok(c.items.count == n, "empty note leaves nothing")
        c.focus(); await shot("8-note"); c.fitAll()
        c.selected = []; c.scale(2, at: CGPoint(x: 100, y: 100)); let w = c.toWorld(CGPoint(x: 100, y: 100)); c.scale(1.5, at: CGPoint(x: 100, y: 100)); let w2 = c.toWorld(CGPoint(x: 100, y: 100)); ok(near(w.x, w2.x, 0.01), "zoom stays under the pointer")
        if let i = await c.picture(1600) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "build/shots/9-export.png")); ok(true, "save as one picture") } else { ok(false, "save as one picture") }
        let z = c.zoom; lib.open = b.id; await wait(0.5)
        for f in ["a.webp", "a.mp4"] { if let d = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2] + "/" + f)), let s = await Files.store(d) { lib.add([Item(s)], to: b.id) } }
        let g = lib.canvas!; g.fitAll(); await wait(0.8)
        let moves = g.moving; ok(moves.count == 3, "GIF, WebP and clip move (\(moves.count))")
        var seen: [ObjectIdentifier: Set<String>] = [:]
        for _ in 0..<20 { await wait(0.05); for t in moves { seen[ObjectIdentifier(t), default: []].insert(t.player.map { "\($0.player!.currentTime().value)" } ?? "\(Unmanaged.passUnretained(t.contents as AnyObject).toOpaque())") } }
        ok(seen.values.allSatisfy { $0.count > 3 }, "each shows new frames \(seen.values.map(\.count))")
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        var c1 = cpu(); await wait(2); print("      three moving: \(Int((cpu() - c1) / 2 * 100))% of one core")
        await shot("10-gif-board"); lib.open = a.id; await wait(0.5); ok(moves.allSatisfy { !$0.playing && $0.player == nil }, "closing the board stops them")
        c1 = cpu(); await wait(2); let rest = (cpu() - c1) / 2 * 100; ok(rest < 1, "a still board costs nothing (\(String(format: "%.1f", rest))%)"); ok(near(lib.canvas!.zoom, z, 0.001), "remembers the view")
        lib.open = s.id; lib.create("Moon", in: s.id); await shot("11-subfolder")

        lib.open = nil; lib.delete(b.id); await shot("12-deleted")
    }
}
