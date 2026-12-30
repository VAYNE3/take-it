// One folder, open: the canvas and a few quiet controls over it.
import SwiftUI

@MainActor @Observable final class Bars {
    var zoom = 1.0
    var picked = 0
    var crop = false
    var hidden = false
    var aim: String?
    @ObservationIgnored var frames: [String: CGRect] = [:]
}

struct CanvasHost: NSViewRepresentable {
    var id: String, lib: Library, bars: Bars
    func makeNSView(context: Context) -> Canvas {
        let c = Canvas(lib, id)
        c.changed = { [weak c] in
            guard let c else { return }
            let z = c.zoom, n = Set(c.chosen.compactMap(\.file)).count, k = c.cropping
            DispatchQueue.main.async {
                if bars.zoom != z { bars.zoom = z }; if bars.picked != n { bars.picked = n }; if bars.crop != k { bars.crop = k }
            }
        }
        c.hideBars = { bars.hidden.toggle() }
        c.pill = { [weak c] p in
            let h = c?.window?.contentView?.bounds.height ?? 0
            let hit = p.flatMap { p in bars.frames.first { $0.value.insetBy(dx: -4, dy: -6).contains(CGPoint(x: p.x, y: h - p.y)) }?.key }
            if bars.aim != hit { bars.aim = hit }
            return hit
        }
        return c
    }
    func updateNSView(_ v: Canvas, context: Context) {}
    static func dismantleNSView(_ v: Canvas, coordinator: ()) { v.close() }
}

struct BoardScreen: View {
    var id: String
    @Environment(Library.self) private var lib
    @AppStorage("onTop") private var onTop = false
    @State private var bars = Bars()
    var body: some View {
        ZStack {
            Color(nsColor: Look.board)
            CanvasHost(id: id, lib: lib, bars: bars)
            if (lib.folder(id)?.count ?? 0) == 0, lib.board(id).items.isEmpty { empty.allowsHitTesting(false) }
        }
        .overlay(alignment: .top) { if !bars.hidden { top.transition(.opacity) } }
        .overlay(alignment: .bottom) { if !bars.hidden { dock.transition(.opacity) } }
        .animation(.easeOut(duration: 0.15), value: bars.hidden)
    }
    var empty: some View {
        VStack(spacing: 6) {
            Plates(count: 2).frame(width: 320, height: 250)
            Text("Drop pictures here").font(.thin(26)).tracking(-0.6).foregroundStyle(Look.ink)
            Text("Paste them, or right-click any picture in your browser and choose Take it.").font(.book(13.5)).foregroundStyle(Look.quiet)
        }
    }
    var top: some View {
        let path = lib.path(id)
        return HStack(spacing: 6) {
            Dot(icon: "chevron.left", name: "Back") { lib.open = path.dropLast().last?.id }
            if path.count > 1, let up = path.dropLast().last { aimed(up) { lib.open = up.id } label: { Text(up.name).foregroundStyle(Look.quiet) } }
            if let f = path.last {
                if lib.renaming == id { NameField(folder: f, size: 14).frame(width: 180).padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(.white)) }
                else {
                    Text(f.name).font(.mid(14)).foregroundStyle(.white).lineLimit(1).padding(.horizontal, 16).frame(height: 36).background(Capsule().fill(Look.ink))
                        .onTapGesture(count: 2) { lib.renaming = id }
                        .contextMenu { Button("Rename") { lib.renaming = id }; Button("Delete", role: .destructive) { lib.delete(id) } }.help("Double-click to rename")
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(lib.children(id)) { k in
                        aimed(k) { lib.open = k.id } label: { HStack(spacing: 7) { Text(k.name); let n = lib.total(k.id); if n > 0 { Text("\(n)").foregroundStyle(bars.aim == k.id ? .white : Look.quiet).font(.book(12)) } } }
                            .contextMenu { FolderMenu(folder: k) }
                    }
                    Dot(icon: "folder.badge.plus", name: "New folder inside this one") { let f = lib.create(in: id); lib.open = f.id; lib.renaming = f.id }
                }
            }.scrollIndicators(.never).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 84).padding(.trailing, 18).padding(.top, 10)
        .background(alignment: .top) { Handle().frame(height: 26) }
    }
    /// A folder pill that also takes pictures dropped on it.
    func aimed(_ f: Folder, _ act: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: act) {
            label().font(.mid(13)).lineLimit(1).foregroundStyle(bars.aim == f.id ? .white : Look.ink)
                .padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(bars.aim == f.id ? AnyShapeStyle(Look.ink) : AnyShapeStyle(.white.opacity(0.6)))).contentShape(Capsule())
        }.buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bars.frames[f.id] = $0 }
            .onDisappear { bars.frames[f.id] = nil }
            .onDrop(of: [.fileURL, .image, .url, .html], isTargeted: nil) { _ in drop(NSPasteboard(name: .drag), into: f.id, lib) }
    }
    var dock: some View {
        HStack(spacing: 2) {
            if bars.crop {
                Text("Drag over the part to keep").font(.mid(13)).foregroundStyle(.white).padding(.leading, 14).padding(.trailing, 8)
                Dot(icon: "xmark", name: "Leave crop", dark: true) { lib.canvas?.cropping = false }
            } else {
                Dot(icon: "plus", name: "Add pictures", dark: true) { lib.canvas?.choose() }
                Dot(icon: "character.cursor.ibeam", name: "New note (N)", dark: true) { lib.canvas?.addNote() }
                Dot(icon: "square.grid.2x2", name: "Arrange in rows (P)", dark: true) { lib.canvas?.arrange() }
                Dot(icon: "eyedropper", name: "Pick a color (S)", dark: true) { lib.canvas?.pickColor() }
                Dot(icon: "pin", name: "Keep on top of other apps", on: onTop, dark: true) { onTop.toggle() }
                Button { lib.canvas?.fitAll() } label: { Text("\(Int((bars.zoom * 100).rounded()))%").font(.mid(12.5)).monospacedDigit().foregroundStyle(.white).frame(width: 54, height: 36).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("See everything (F)").accessibilityLabel("See everything")
                if (lib.folder(id)?.count ?? 0) > 0 {
                    Button { lib.canvas?.saveOut() } label: {
                        HStack(spacing: 7) { Image(systemName: "arrow.down.to.line").font(.system(size: 12)); Text(bars.picked == 0 ? "Save all" : "Save \(bars.picked)").font(.mid(13)).monospacedDigit() }
                            .foregroundStyle(Look.ink).padding(.horizontal, 15).frame(height: 36).background(Capsule().fill(.white)).contentShape(Capsule())
                    }.buttonStyle(.plain).help(bars.picked == 0 ? "Save every picture here to a folder on this Mac" : "Save the selected pictures to a folder on this Mac")
                }
            }
        }.padding(5).background(Capsule().fill(Look.ink)).padding(.bottom, 18)
    }
}
