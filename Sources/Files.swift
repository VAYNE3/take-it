// Picture files: saving them once by content, and reading them back at the size the screen needs.
import AppKit
import AVFoundation
import CoreImage
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// A picture that is safely on disk.
struct Stored: Sendable {
    var file: String, w: Double, h: Double, kind: Item.Kind, frames: Int
}

enum Files {
    static let root: URL = {
        if let p = ProcessInfo.processInfo.environment["TAKEIT_DATA"] { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Take It")
    }()
    static let media = root.appendingPathComponent("Pictures")
    static let boards = root.appendingPathComponent("Boards")
    static func url(_ file: String) -> URL { media.appendingPathComponent(file) }

    static func prepare() {
        for d in [media, boards] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    /// Saves the bytes if they really are a picture, a GIF or a short video. Anything else (a web page, a broken file) gives nil.
    static func store(_ raw: Data) async -> Stored? {
        guard raw.count > 24 else { return nil }
        var data = raw, ext = "", kind = Item.Kind.image, frames = 1
        var size = CGSize.zero
        if let s = CGImageSourceCreateWithData(raw as CFData, nil), let type = CGImageSourceGetType(s) as String?, CGImageSourceGetCount(s) > 0,
           let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, w >= 1, h >= 1,
           thumb(s, 32) != nil {
            let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            size = turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
            ext = UTType(type)?.preferredFilenameExtension ?? "img"
            let moving = ["com.compuserve.gif", "public.png", "org.webmproject.webp", "public.heics", "public.avis", "public.avif"].contains(type)
            frames = moving ? CGImageSourceGetCount(s) : 1
        } else if String(decoding: raw.prefix(2048), as: UTF8.self).range(of: "<svg", options: .caseInsensitive) != nil,
                  !String(decoding: raw.prefix(512), as: UTF8.self).lowercased().contains("<html"),
                  let i = NSImage(data: raw), i.size.width >= 1, i.size.height >= 1 {
            // Drawings without pixels are kept as a sharp PNG.
            let k = 2048 / max(i.size.width, i.size.height)
            size = CGSize(width: (i.size.width * k).rounded(), height: (i.size.height * k).rounded())
            guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: max(1, Int(size.width)), pixelsHigh: max(1, Int(size.height)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let c = NSGraphicsContext(bitmapImageRep: r) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = c
            i.draw(in: CGRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = r.representation(using: .png, properties: [:]) else { return nil }
            data = png; ext = "png"
        } else if raw[raw.startIndex + 4 ..< raw.startIndex + 8] == Data("ftyp".utf8) {
            ext = "mp4"; kind = .video
        } else { return nil }

        let name = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined() + "." + ext
        let to = url(name), had = FileManager.default.fileExists(atPath: to.path)
        if !had { do { try data.write(to: to, options: .atomic) } catch { return nil } }
        if kind == .video {
            let a = AVURLAsset(url: to)
            guard let t = try? await a.loadTracks(withMediaType: .video).first, let (s, m) = try? await t.load(.naturalSize, .preferredTransform),
                  s.width >= 1, s.height >= 1, poster(name, 64) != nil else {
                if !had { try? FileManager.default.removeItem(at: to) }
                return nil
            }
            let r = CGRect(origin: .zero, size: s).applying(m)
            size = CGSize(width: abs(r.width), height: abs(r.height))
        }
        return Stored(file: name, w: size.width, h: size.height, kind: kind, frames: frames)
    }

    static func thumb(_ s: CGImageSource, _ px: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(s, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: px
        ] as CFDictionary)
    }
    static func poster(_ file: String, _ px: Int) -> CGImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url(file)))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: px, height: px)
        return try? g.copyCGImage(at: CMTime(seconds: 0.1, preferredTimescale: 600), actualTime: nil)
    }

    /// Copies the real files into a new folder called `name`. A folder that is already there is never touched.
    static func export(_ files: [String], _ name: String, into place: URL) async -> (folder: URL, done: Int, of: Int) {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            while clean.hasPrefix(".") { clean.removeFirst() }
            if clean.isEmpty { clean = "Pictures" }
            var to = place.appendingPathComponent(clean), n = 1
            while fm.fileExists(atPath: to.path) { n += 1; to = place.appendingPathComponent("\(clean) \(n)") }
            var seen = Set<String>()
            let list = files.filter { seen.insert($0).inserted }, wide = max(2, String(list.count).count)
            guard (try? fm.createDirectory(at: to, withIntermediateDirectories: false)) != nil else { return (to, 0, list.count) }
            var done = 0
            for (k, f) in list.enumerated() {
                let number = String(repeating: "0", count: wide - String(k + 1).count) + String(k + 1)
                if (try? fm.copyItem(at: url(f), to: to.appendingPathComponent("\(clean) \(number).\((f as NSString).pathExtension)"))) != nil { done += 1 }
            }
            if done == 0 { try? fm.removeItem(at: to) }
            return (to, done, list.count)
        }.value
    }

    // Reading

    /// Sizes pictures are decoded at. The board asks for the smallest one that still looks sharp.
    static let steps = [256, 512, 1024, 2048, 4096, 16384]
    static func step(_ px: Double) -> Int { steps.first { Double($0) >= px } ?? steps.last! }

    private static let cache: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.totalCostLimit = 160 << 20; return c }()
    private static let queue: OperationQueue = {
        let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInitiated; return q
    }()

    static func cached(_ file: String, _ px: Int, gray: Bool = false) -> CGImage? { cache.object(forKey: "\(file)|\(px)|\(gray)" as NSString) }

    static func image(_ file: String, _ px: Int, gray: Bool = false) async -> CGImage? {
        if let c = cached(file, px, gray: gray) { return c }
        return await withCheckedContinuation { done in
            queue.addOperation {
                autoreleasepool {
                    var i: CGImage?
                    if file.hasSuffix(".mp4") { i = poster(file, px) }
                    else if let s = CGImageSourceCreateWithURL(url(file) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) { i = thumb(s, px) }
                    if gray, let c = i { i = Files.gray(c) }
                    if let i { cache.setObject(i, forKey: "\(file)|\(px)|\(gray)" as NSString, cost: i.bytesPerRow * i.height) }
                    done.resume(returning: i)
                }
            }
        }
    }

    private static let ci = CIContext(options: [.cacheIntermediates: false])
    static func gray(_ i: CGImage) -> CGImage? {
        let c = CIImage(cgImage: i)
        return ci.createCGImage(c.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0]), from: c.extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    }

    /// A tiny cover for the browser extension.
    static func chip(_ file: String) async -> String? {
        guard let i = await image(file, 256), let c = CGContext(data: nil, width: 72, height: 72, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = 72 / Double(min(i.width, i.height)), w = Double(i.width) * k, h = Double(i.height) * k
        c.setFillColor(gray: 0.86, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 72, height: 72))
        c.interpolationQuality = .high
        c.draw(i, in: CGRect(x: (72 - w) / 2, y: (72 - h) / 2, width: w, height: h))
        guard let o = c.makeImage(), let d = NSBitmapImageRep(cgImage: o).representation(using: .jpeg, properties: [.compressionFactor: 0.75]) else { return nil }
        return "data:image/jpeg;base64," + d.base64EncodedString()
    }
}
