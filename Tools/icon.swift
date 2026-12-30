// Draws the icon: Resources/TakeIt.icns and the extension's PNGs. Usage: icon <icns> <folder for pngs>
import AppKit
func g(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func draw(_ px: Int, bleed: Bool = false) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let s = CGFloat(px) / (bleed ? 824 : 1024)
    c.scaleBy(x: s, y: s); if bleed { c.translateBy(x: -100, y: -100) }
    let box = CGRect(x: 100, y: 100, width: 824, height: 824)
    func round(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil) }
    c.saveGState(); c.addPath(round(box, 186)); c.clip()
    let grad = CGGradient(colorsSpace: nil, colors: [g(0xF6F7F8), g(0xCDCFD3), g(0x9FA1A7)] as CFArray, locations: [0, 0.5, 1])!
    c.drawLinearGradient(grad, start: CGPoint(x: 180, y: 924), end: CGPoint(x: 800, y: 100), options: [])
    c.restoreGState()
    // One plate stays, one is taken.
    let w: CGFloat = px <= 32 ? 44 : 22
    c.setStrokeColor(g(0x101112)); c.setLineWidth(w); c.addPath(round(CGRect(x: 272, y: 272, width: 330, height: 330), 84)); c.strokePath()
    c.setFillColor(g(0x101112)); c.addPath(round(CGRect(x: 410, y: 410, width: 352, height: 352), 92)); c.fillPath()
    c.setFillColor(g(0xDDF45B)); c.fillEllipse(in: px <= 32 ? CGRect(x: 610, y: 610, width: 96, height: 96) : CGRect(x: 636, y: 636, width: 60, height: 60))
    return rep.representation(using: .png, properties: [:])!
}
func be(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
var body = Data()
for (tag, px) in [("icp4", 16), ("icp5", 32), ("ic11", 32), ("ic12", 64), ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024)] { let p = draw(px); body += Data(tag.utf8) + be(p.count + 8) + p }
try (Data("icns".utf8) + be(body.count + 8) + body).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
for px in [16, 32, 48, 128] { try draw(px, bleed: true).write(to: URL(fileURLWithPath: CommandLine.arguments[2] + "/\(px).png")) }
