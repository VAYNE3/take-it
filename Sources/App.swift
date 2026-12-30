import SwiftUI

@MainActor enum Shared {
    static let lib = Library()
    static var server: Server?
}

#if !TOOL
@main
struct TakeItApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some Scene {
        Window("Take It", id: "main") { Root().environment(Shared.lib) }
            .windowStyle(.hiddenTitleBar)
            .defaultSize(width: 1120, height: 760)
            .commands { Menus() }
    }
}
#endif

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        Shared.server = Server(Shared.lib)
        Browser.install()
    }
    /// Closing the window keeps the app ready for the browser. It sleeps until something is sent.
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) { Shared.lib.canvas?.close(); Shared.lib.flush() }
}

struct Menus: Commands {
    @AppStorage("onTop") private var onTop = false
    private var lib: Library { Shared.lib }
    private func send(_ s: String) { NSApp.sendAction(Selector((s)), to: nil, from: nil) }
    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Folder") { let f = lib.create(in: lib.open); if lib.open == nil { lib.renaming = f.id } else { lib.open = f.id; lib.renaming = f.id } }.keyboardShortcut("n")
            Button("Add Pictures…") { lib.canvas?.choose() }.keyboardShortcut("o").disabled(lib.open == nil)
            Button("Save Pictures…") { lib.canvas?.saveOut() }.keyboardShortcut("s").disabled(lib.open == nil)
            Button("Save Board as One Picture…") { lib.canvas?.export() }.keyboardShortcut("e").disabled(lib.open == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { send("undo:") }.keyboardShortcut("z")
            Button("Redo") { send("redo:") }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) { Button("Duplicate") { send("duplicate:") }.keyboardShortcut("d").disabled(lib.open == nil) }
        CommandGroup(before: .sidebar) {
            Button("All Folders") { lib.open = nil }.keyboardShortcut("[").disabled(lib.open == nil)
            Button("See Everything") { lib.canvas?.fitAll() }.keyboardShortcut("0").disabled(lib.open == nil)
            Button("Zoom In") { zoom(1.25) }.keyboardShortcut("=").disabled(lib.open == nil)
            Button("Zoom Out") { zoom(0.8) }.keyboardShortcut("-").disabled(lib.open == nil)
            Toggle("Keep on Top", isOn: $onTop).keyboardShortcut("t")
            Divider()
        }
        CommandGroup(replacing: .help) { Button("Connect a Browser…") { NotificationCenter.default.post(name: .connect, object: nil) } }
    }
    private func zoom(_ k: Double) { if let c = lib.canvas { c.scale(k, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)) } }
}
extension Notification.Name { static let connect = Notification.Name("takeit.connect") }

struct Root: View {
    @Environment(Library.self) private var lib
    @AppStorage("onTop") private var onTop = false
    @State private var connect = false
    var body: some View {
        ZStack {
            Look.silver.ignoresSafeArea()
            if let id = lib.open, lib.folder(id) != nil { BoardScreen(id: id).id(id).ignoresSafeArea() }
            else { Shelf(connect: $connect).ignoresSafeArea() }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .frame(minWidth: 620, minHeight: 460)
        .background(Grab(onTop: onTop))
        .preferredColorScheme(.light)
        .sheet(isPresented: $connect) { ConnectSheet() }
        .onReceive(NotificationCenter.default.publisher(for: .connect)) { _ in connect = true }
    }
}

/// Reaches the real window for "Keep on top".
struct Grab: NSViewRepresentable {
    var onTop: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) {
        let t = onTop
        DispatchQueue.main.async { v.window?.level = t ? .floating : .normal; v.window?.backgroundColor = Look.board; v.window?.isMovableByWindowBackground = false }
    }
}

struct ToastView: View {
    @Environment(Library.self) private var lib
    var body: some View {
        ZStack {
            if let t = lib.toast {
                HStack(spacing: 14) {
                    Text(t.text).font(.mid(13)).foregroundStyle(.white).lineLimit(1)
                    if let u = t.undo { Button("Undo") { lib.restore(u) }.buttonStyle(.plain).font(.mid(13)).foregroundStyle(Look.lime) }
                    if let u = t.show { Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(.plain).font(.mid(13)).foregroundStyle(Look.lime) }
                }
                .padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(Look.ink))
                .padding(.bottom, lib.open == nil ? 24 : 78).transition(.opacity)
                .task(id: t.id) { try? await Task.sleep(for: .seconds(t.undo == nil && t.show == nil ? 2.6 : 7)); if !Task.isCancelled, lib.toast?.id == t.id { lib.toast = nil } }
            }
        }.animation(.easeOut(duration: 0.18), value: lib.toast)
    }
}

// The browser extension

enum Browser {
    static let folder = Files.root.appendingPathComponent("Browser Extension")
    /// Keeps a copy of the extension where the browser can load it, renewed with every version of the app.
    static func install() {
        guard let from = Bundle.main.resourceURL?.appendingPathComponent("Extension"), FileManager.default.fileExists(atPath: from.path) else { return }
        let fm = FileManager.default
        for case let u as URL in fm.enumerator(at: from, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
            guard (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let to = folder.appendingPathComponent(String(u.standardizedFileURL.path.dropFirst(from.standardizedFileURL.path.count + 1)))
            guard let d = try? Data(contentsOf: u), d != (try? Data(contentsOf: to)) else { continue }
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: to, options: .atomic)
        }
    }
    static func show(_ bundle: String, _ page: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(page, forType: .string)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }
}

struct ConnectSheet: View {
    @Environment(Library.self) private var lib
    @Environment(\.dismiss) private var dismiss
    @State private var opera = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.operasoftware.OperaAir") != nil
    var page: String { opera ? "opera://extensions" : "chrome://extensions" }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your browser,").foregroundStyle(Look.quiet)
                    Text(lib.browserSeen == nil ? "not connected yet" : "connected").foregroundStyle(Look.ink)
                }.font(.thin(30)).tracking(-0.8)
                Spacer()
                Dot(icon: "xmark", name: "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 6) {
                Pill(text: "Opera Air", solid: opera) { opera = true }
                Pill(text: "Chrome", solid: !opera) { opera = false }
            }
            VStack(alignment: .leading, spacing: 14) {
                step(1, "Press the button below. It opens \(opera ? "Opera Air" : "Chrome"), shows the extension folder, and copies the address \(page).")
                step(2, "Paste that address in a new tab and turn on Developer mode.")
                step(3, "Drag the folder “Browser Extension” onto that page.")
                if opera { step(4, "On the Take It card, open Details and allow access to search results, so Google Images works too.") }
            }
            HStack { Pill(text: "Start", icon: "arrow.up.right", solid: true) { Browser.show(opera ? "com.operasoftware.OperaAir" : "com.google.Chrome", page) }; Spacer() }
        }
        .padding(30).frame(width: 500).background(Look.silver).preferredColorScheme(.light)
    }
    func step(_ n: Int, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) { Text("\(n)").font(.thin(22)).foregroundStyle(Look.ink).frame(width: 16, alignment: .leading); Text(t).font(.book(14)).foregroundStyle(Look.ink).fixedSize(horizontal: false, vertical: true) }
    }
}
