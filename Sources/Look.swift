// Colours, type and the few controls. Silver everywhere, ink for what matters, one tiny lime light.
import SwiftUI

enum Look {
    static func rgb(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
    static let board = rgb(0xBDBFC4)
    static let ink = Color(nsColor: rgb(0x101112)), quiet = Color(nsColor: rgb(0x46484D)), lime = Color(nsColor: rgb(0xDDF45B))
    static let silver = LinearGradient(stops: [.init(color: Color(nsColor: rgb(0xE9EAEC)), location: 0), .init(color: Color(nsColor: rgb(0xD3D5D8)), location: 0.38), .init(color: Color(nsColor: rgb(0xB9BBC0)), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let plate = LinearGradient(colors: [Color.white.opacity(0.62), Color.white.opacity(0.26)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let rim = LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
}
extension Font {
    static func thin(_ s: CGFloat) -> Font { .custom("HelveticaNeue-Light", fixedSize: s) }
    static func book(_ s: CGFloat) -> Font { .custom("Avenir-Book", fixedSize: s) }
    static func mid(_ s: CGFloat) -> Font { .custom("Avenir-Medium", fixedSize: s) }
}

/// A round control. Ink when it is on.
struct Dot: View {
    var icon: String, name: String, on = false, dark = false, size = 36.0
    var act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: size * 0.37, weight: .regular))
                .foregroundStyle(dark ? (on ? Look.ink : .white) : (on ? .white : Look.ink))
                .frame(width: size, height: size)
                .background(Circle().fill(dark ? (on ? Color.white : .white.opacity(over ? 0.16 : 0)) : (on ? Look.ink : .white.opacity(over ? 0.95 : 0.6))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(name).accessibilityLabel(name)
    }
}

struct Pill: View {
    var text: String, icon: String? = nil, solid = false
    var act: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: act) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.system(size: 11.5)) }
                Text(text).font(.mid(13)).lineLimit(1)
            }
            .foregroundStyle(solid ? .white : Look.ink).padding(.horizontal, 15).frame(height: 36)
            .background(Capsule().fill(solid ? Look.ink.opacity(over ? 0.85 : 1) : .white.opacity(over ? 0.95 : 0.6)))
            .contentShape(Capsule())
        }.buttonStyle(.plain).onHover { over = $0 }
    }
}

/// A wire drawing of a stack of picture plates. The number of plates follows what is inside.
struct Plates: View {
    var count = 3
    var body: some View {
        Canvas2D { c, s in
            let r = min(s.width, s.height / 0.86) * 0.36, mid = CGPoint(x: s.width / 2, y: s.height * 0.56)
            func ring(_ k: Double) -> CGRect { CGRect(x: mid.x - r * k, y: mid.y - r * k * 0.5, width: r * k * 2, height: r * k) }
            c.stroke(Path(ellipseIn: ring(1.24)), with: .color(Look.ink.opacity(0.22)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
            for n in 0..<72 {
                let a = Double(n) / 72 * 2 * .pi, l = n % 9 == 0 ? 0.07 : 0.035
                var p = Path()
                p.move(to: CGPoint(x: mid.x + cos(a) * r * 1.33, y: mid.y + sin(a) * r * 0.665))
                p.addLine(to: CGPoint(x: mid.x + cos(a) * r * (1.33 + l), y: mid.y + sin(a) * r * 0.5 * (1.33 + l)))
                c.stroke(p, with: .color(Look.ink.opacity(0.35)), lineWidth: 0.8)
            }
            var arc = Path()
            for n in 0...30 {
                let a = (0.36 + 0.3 * Double(n) / 30) * .pi, q = CGPoint(x: mid.x + cos(a) * r * 1.24, y: mid.y + sin(a) * r * 0.62)
                if n == 0 { arc.move(to: q) } else { arc.addLine(to: q) }
            }
            c.stroke(arc, with: .color(Look.lime), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            let n = min(max(count, 1), 4), step = r * 0.2
            for k in 0..<n {
                let y = mid.y - Double(k) * step
                let t = CGAffineTransform(translationX: mid.x, y: y).scaledBy(x: 1, y: 0.5).rotated(by: .pi / 4)
                func plate(_ e: Double) -> Path { Path(roundedRect: CGRect(x: -e, y: -e, width: e * 2, height: e * 2), cornerRadius: e * 0.26, style: .continuous).applying(t) }
                let p = plate(r * 0.68), edge = p.applying(.init(translationX: 0, y: step * 0.36))
                c.fill(edge, with: .color(Color(nsColor: Look.rgb(0xB4B6BB)))); c.stroke(edge, with: .color(Look.ink.opacity(0.7)), lineWidth: 1)
                c.fill(p, with: .color(Color(nsColor: Look.rgb(k == n - 1 ? 0xEDEEF0 : 0xD8DADD)))); c.stroke(p, with: .color(Look.ink), lineWidth: 1.2)
                if k == n - 1 {
                    c.stroke(plate(r * 0.56), with: .color(Look.ink.opacity(0.3)), lineWidth: 0.8)
                    c.fill(Path(ellipseIn: CGRect(x: r * 0.18, y: -r * 0.36, width: r * 0.18, height: r * 0.18)).applying(t), with: .color(Look.ink))
                }
            }
        }.accessibilityHidden(true)
    }
}
typealias Canvas2D = SwiftUI.Canvas

/// A picture from disk at cover size.
struct Cover: View {
    var file: String
    @State private var image: CGImage?
    var body: some View {
        Color.black.opacity(0.06).overlay {
            if let i = image ?? Files.cached(file, 512) { Image(decorative: i, scale: 2).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
        }.clipped().task(id: file) { image = await Files.image(file, 512) }
    }
}
/// Up to four pictures in one square, like a playlist cover.
struct Mosaic: View {
    var files: [String]
    var body: some View {
        GeometryReader { g in
            let w = (g.size.width - 3) / 2
            switch files.count {
            case 0: Color.clear
            case 1: Cover(file: files[0])
            case 2: HStack(spacing: 3) { Cover(file: files[0]).frame(width: w); Cover(file: files[1]).frame(width: w) }
            case 3: HStack(spacing: 3) { Cover(file: files[0]).frame(width: w); VStack(spacing: 3) { Cover(file: files[1]); Cover(file: files[2]) }.frame(width: w) }
            default: VStack(spacing: 3) { HStack(spacing: 3) { Cover(file: files[0]).frame(width: w); Cover(file: files[1]).frame(width: w) }; HStack(spacing: 3) { Cover(file: files[2]).frame(width: w); Cover(file: files[3]).frame(width: w) } }
            }
        }
    }
}

struct NameField: View {
    var folder: Folder
    var size = 16.0
    @Environment(Library.self) private var lib
    @State private var text = ""
    @FocusState private var focus: Bool
    var body: some View {
        TextField("Name", text: $text).textFieldStyle(.plain).font(.mid(size)).foregroundStyle(Look.ink)
            .focused($focus)
            .onAppear { text = folder.name; DispatchQueue.main.async { focus = true; DispatchQueue.main.async { NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: nil) } } }
            .onSubmit { lib.rename(folder.id, text) }
            .onExitCommand { lib.renaming = nil }
            .onChange(of: focus) { _, f in if !f { lib.rename(folder.id, text); if lib.renaming == folder.id { lib.renaming = nil } } }
    }
}
