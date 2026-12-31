// The first screen: only folders.
import SwiftUI
import UniformTypeIdentifiers

struct Shelf: View {
    @Environment(Library.self) private var lib
    @Binding var connect: Bool
    @AppStorage("browser") private var browser = false
    var body: some View {
        let top = lib.children(nil)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Take it,").foregroundStyle(Look.quiet.opacity(0.8))
                    Text(top.isEmpty ? "keep it in a folder" : top.count == 1 ? "1 folder" : "\(top.count) folders").foregroundStyle(Look.ink)
                }.font(.thin(42)).tracking(-1.4).padding(.leading, 14)
                if top.isEmpty { empty } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(top) { Card(folder: $0) }
                    }
                }
            }.padding(.horizontal, 18).padding(.top, 64).padding(.bottom, 60)
        }
        .scrollIndicators(.never)
        .contentShape(Rectangle())
        .contextMenu {
            Button("New folder") { lib.renaming = lib.create().id }
            if !lib.trash.isEmpty { Menu("Recently deleted") { ForEach(lib.trash) { f in Button("Bring back \(f.name)") { lib.restore(f.id) } } } }
        }
        .overlay(alignment: .top) {
            HStack(spacing: 6) {
                Spacer()
                if let v = Shared.updater.ready { Pill(text: "Restart for \(v)", icon: "arrow.down") { Shared.updater.restart() } }
                if !browser { Pill(text: "Connect browser", icon: "puzzlepiece.extension") { connect = true } }
                Dot(icon: "plus", name: "New folder", on: true) { lib.renaming = lib.create().id }
            }.padding(.horizontal, 18).padding(.top, 14).background(alignment: .top) { Handle().frame(height: 50) }
        }
    }
    var empty: some View {
        VStack(spacing: 18) {
            Plates(count: 3).frame(width: 380, height: 300)
            Pill(text: "Make the first folder", icon: "plus", solid: true) { lib.renaming = lib.create().id }
        }.frame(maxWidth: .infinity)
    }
}

/// Empty space at the top that moves the window.
struct Handle: View { var body: some View { Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()) } }

struct Card: View {
    var folder: Folder
    @Environment(Library.self) private var lib
    @State private var over = false
    @State private var aim: Aim?
    @State private var width = 220.0
    enum Aim { case before, into, after }
    var body: some View {
        let covers = lib.covers(folder.id), kids = lib.children(folder.id).count, n = lib.total(folder.id)
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if covers.isEmpty { Plates(count: 1 + kids) } else { Mosaic(files: covers) }
            }
            .aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                if lib.renaming == folder.id { NameField(folder: folder) } else { Text(folder.name).font(.mid(16)).foregroundStyle(Look.ink).lineLimit(1) }
                Text(Card.line(n, kids)).font(.book(12.5)).foregroundStyle(Look.quiet)
            }.padding(.horizontal, 12).padding(.bottom, 11)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Look.plate))
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(aim == .into ? AnyShapeStyle(Look.ink) : AnyShapeStyle(Look.rim), lineWidth: aim == .into ? 2 : 1))
        .overlay(alignment: .topTrailing) {
            if over, lib.renaming != folder.id {
                Menu { FolderMenu(folder: folder) } label: { Image(systemName: "ellipsis").font(.system(size: 13)).foregroundStyle(.white).frame(width: 32, height: 32).background(Circle().fill(Look.ink)).contentShape(Circle()) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().padding(15).accessibilityLabel("Folder options")
            }
        }
        .overlay(alignment: aim == .after ? .trailing : .leading) { if aim == .before || aim == .after { Capsule().fill(Look.ink).frame(width: 3).padding(.vertical, 40).offset(x: aim == .after ? 4.5 : -4.5) } }
        .contentShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .onTapGesture { if lib.renaming != folder.id { lib.open = folder.id } }
        .onHover { over = $0 }
        .contextMenu { FolderMenu(folder: folder) }
        .onDrag { NSItemProvider(object: "takeit-folder:\(folder.id)" as NSString) }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .onDrop(of: [.text, .fileURL, .image, .url, .html, .data], delegate: Drop(id: folder.id, width: width, lib: lib, aim: $aim))
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { lib.open = folder.id }
    }
    static func line(_ n: Int, _ kids: Int) -> String {
        let p = n == 0 ? "Empty" : n == 1 ? "1 picture" : "\(n) pictures"
        return kids == 0 ? p : p + " · " + (kids == 1 ? "1 folder" : "\(kids) folders")
    }

    struct Drop: DropDelegate {
        var id: String, width: Double, lib: Library
        @Binding var aim: Aim?
        private var moving: String? {
            guard let s = NSPasteboard(name: .drag).string(forType: .string), s.hasPrefix("takeit-folder:") else { return nil }
            return String(s.dropFirst(14))
        }
        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard let m = moving else { aim = .into; return DropProposal(operation: .copy) }
            if m == id { aim = nil; return DropProposal(operation: .cancel) }
            aim = info.location.x < width * 0.22 ? .before : info.location.x > width * 0.78 ? .after : .into
            return DropProposal(operation: .move)
        }
        func dropExited(info: DropInfo) { aim = nil }
        func performDrop(info: DropInfo) -> Bool {
            let a = aim; aim = nil
            if let m = moving {
                switch a { case .into: lib.move(m, into: id); case .before: lib.move(m, next: id, after: false); case .after: lib.move(m, next: id, after: true); case nil: return false }
                return true
            }
            return drop(NSPasteboard(name: .drag), into: id, lib)
        }
    }
}

@MainActor func drop(_ pb: NSPasteboard, into id: String, _ lib: Library) -> Bool {
    let s = Ingest.read(pb)
    guard !s.isEmpty else { return false }
    Task {
        var new = await Ingest.items(s)
        for k in new.indices { new[k].id = UUID().uuidString; new[k].added = Date(); if new[k].kind == .note, new[k].w == 0 { Note.fit(&new[k]) } }
        let n = lib.add(new, to: id).count, name = lib.folder(id)?.name ?? ""
        lib.toast = .init(text: n == 0 ? "That is not a picture Take It can open" : "\(n == 1 ? "1 item" : "\(n) items") added to \(name)")
    }
    return true
}

struct FolderMenu: View {
    var folder: Folder
    @Environment(Library.self) private var lib
    var body: some View {
        Button("Open") { lib.open = folder.id }
        Button("Rename") { lib.renaming = folder.id }
        Button("New folder inside") { let f = lib.create(in: folder.id); lib.open = f.id; lib.renaming = f.id }
        Menu("Move to") {
            if folder.parent != nil { Button("All folders") { lib.move(folder.id, into: nil) } }
            ForEach(lib.tree().filter { $0.folder.id != folder.parent && lib.canMove(folder.id, into: $0.folder.id) }, id: \.folder.id) { t in
                Button(String(repeating: "    ", count: t.depth) + t.folder.name) { lib.move(folder.id, into: t.folder.id) }
            }
        }
        Divider()
        Button("Delete", role: .destructive) { lib.delete(folder.id) }
    }
}
