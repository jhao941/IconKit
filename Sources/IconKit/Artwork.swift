import CoreGraphics
import Foundation
import ImageIO

/// A layer's artwork as pixels of the whole canvas: half floats, premultiplied, extended sRGB.
struct Artwork {
    let context: CGContext
    /// The artwork's shape where that isn't `context`: glass goes by the shape, however clear its colours or its fill are.
    let shape: CGContext?
    /// What casts a layer-colour shadow where that isn't `context`: a fill's colours however clear they are.
    let caster: CGContext?
    /// The glass's extent for the translucency fade (canvas units, y down): an SVG's drawn part, a bitmap's whole frame.
    let extent: CGRect
    /// Whether the glass ends at the canvas's top, right, bottom and left, and how many pixels beyond it; -1: it goes on there. (An SVG's
    /// page counts as an edge in icons under 256 px, half a pixel out where it ends with the canvas, up to a third of a pixel beyond. A
    /// bitmap's doesn't.)
    let ends: SIMD4<Float>

    static let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder16Little.rawValue

    static func canvas(_ n: Int, _ space: CGColorSpace = Colors.extendedSRGB) -> CGContext? {
        CGContext(data: nil, width: n, height: n, bitsPerComponent: 16, bytesPerRow: n * 8, space: space, bitmapInfo: info)
    }

    /// Where a layer's file lies on the canvas, and its `extent`.
    private static func frame(_ source: Source, _ l: IconDocument.Layer, in g: IconDocument.Group) -> CGRect {
        let scale = l.scale * g.scale, middle = IconDocument.canvas / 2, x = middle + l.offset.x * g.scale + g.offset.x, y = middle + l.offset.y * g.scale + g.offset.y
        return CGRect(x: x - source.size.width * scale / 2, y: y - source.size.height * scale / 2, width: source.size.width * scale, height: source.size.height * scale)
    }
    /// A layer's symbol for an icon of `n` pixels, and where that lies on the canvas.
    private static func symbol(_ l: IconDocument.Layer, in g: IconDocument.Group, _ n: Int) -> (SymbolPicture, CGRect)? {
        guard let s = l.symbol, let p = SymbolPicture.of(s.name, s.bundle, s.weight, for: s.points * l.scale * g.scale * Double(n) / IconDocument.canvas) else { return nil }
        let k = s.points * l.scale * g.scale / p.points, middle = IconDocument.canvas / 2
        return (p, CGRect(x: middle + l.offset.x * g.scale + g.offset.x - p.middle.x * k, y: middle + l.offset.y * g.scale + g.offset.y - p.middle.y * k, width: Double(p.width) * k, height: Double(p.height) * k))
    }
    private static func extent(_ source: Source, _ frame: CGRect, _ l: IconDocument.Layer) -> CGRect {
        guard source.vector != nil, let d = l.fillsShapes ? source.drawnFilled : l.tone.map({ source.drawn($0) }) ?? source.drawn else { return frame }
        return CGRect(x: frame.minX + d.minX * frame.width, y: frame.minY + d.minY * frame.height, width: d.width * frame.width, height: d.height * frame.height)
    }
    /// The part of the canvas a layer has anything on. (A bitmap's extent is its whole frame, however much of that is empty.)
    static func filled(_ l: IconDocument.Layer, in g: IconDocument.Group) -> CGRect? {
        if let (_, frame) = symbol(l, in: g, 512) { return frame }
        guard let source = l.image.flatMap(Source.of) else { return nil }
        let f = frame(source, l, in: g)
        guard source.vector == nil else { return extent(source, f, l) }
        return source.filled.map { CGRect(x: f.minX + $0.minX * f.width, y: f.minY + $0.minY * f.height, width: $0.width * f.width, height: $0.height * f.height) }
    }
    static func extent(_ l: IconDocument.Layer, in g: IconDocument.Group) -> CGRect? { symbol(l, in: g, 512)?.1 ?? l.image.flatMap(Source.of).map { extent($0, frame($0, l, in: g), l) } }

    init?(_ l: IconDocument.Layer, in g: IconDocument.Group, pixels n: Int, grey: Bool, look: Generation = .ios27) {
        let symbol = Self.symbol(l, in: g, n), source = l.symbol == nil ? l.image.flatMap(Source.of) : nil
        guard let frame = symbol?.1 ?? source.map({ Self.frame($0, l, in: g) }), let c = Self.canvas(n) else { return nil }
        let unit = Double(n) / IconDocument.canvas
        let page = CGRect(x: frame.minX * unit, y: Double(n) - frame.maxY * unit, width: frame.width * unit, height: frame.height * unit)
        c.interpolationQuality = .high
        // (To a layer with a fill of its own an SVG is only a shape: its opacities don't count.)
        let colors = l.fill.colors(look), own = colors == nil, filled = l.fillsShapes && source?.vector != nil, partlyClear = own && (filled || source?.vector?.partlyClear == true)
        let reach = SVG.Reach(unit: unit), solid = filled ? SVG.Reading.filled(reach) : l.tone.map { .tone($0, clear: false) } ?? .shape
        // (A layer of one tone can stay as clear as it is in the file.)
        let asInFile = l.keepsOpacity ? l.tone.map { SVG.Reading.tone($0, clear: true) } : nil
        func draw(_ c: CGContext, _ reading: SVG.Reading) {
            symbol?.0.draw(in: c, page)
            source?.draw(in: c, page, reading)
            if reading.fills { Self.cut(c, reach) }
            if source?.vector != nil { Self.crop(c, frame, unit) }   // An SVG ends where its page does.
        }
        draw(c, own ? (grey && look != .ios26 ? .grey : .own) : asInFile ?? solid)   // (generation 26 makes an SVG grey only once it is drawn)
        let beyond = [-frame.minY * unit, frame.maxX * unit - Double(n), frame.maxY * unit - Double(n), -frame.minX * unit]
        ends = SIMD4(beyond.map { $0 < -0.01 ? 0 : n < 256 && source?.vector != nil && $0 < 0.37 ? Float(0.5 + max($0 - 0.2, 0) * 1.5) : -1 })
        let extent = source.map { Self.extent($0, frame, l) } ?? frame
        var shape: CGContext?, caster: CGContext?
        if partlyClear, l.glass, let whole = Self.canvas(n) { draw(whole, solid); shape = whole }
        if var (a, b) = colors {
            if grey { a = Colors.grey(a); b = Colors.grey(b) }
            let (from, to) = l.fill.span(look); var start = CGPoint(x: 0.5, y: from), stop = CGPoint(x: 0.5, y: to)
            if case .gradient(_, _, let s, let e) = l.fill { start = s; stop = e }
            if asInFile != nil || min(a.a, b.a) < 1, let k = Self.canvas(n), let i = c.makeImage() {
                if asInFile != nil { draw(k, solid) } else { k.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n)) }
                k.setBlendMode(.sourceIn)
                Self.paint(k, RGBA(a.r, a.g, a.b), RGBA(b.r, b.g, b.b), extent, start, stop, unit, eased: true)
                shape = k; caster = k
            }
            c.setBlendMode(.sourceIn)
            Self.paint(c, a, b, extent, start, stop, unit, eased: true)
            if source?.vector != nil { Self.crop(c, extent, unit); if let shape { Self.crop(shape, extent, unit) } }
        } else if l.glass {   // (its colours aren't cut, but the glass is)
            if let shape { Self.crop(shape, extent, unit) } else if Self.cuts(extent, unit, n), let whole = Self.canvas(n), let to = whole.data, let from = c.data {
                memcpy(to, from, n * c.bytesPerRow); Self.crop(whole, extent, unit); shape = whole
            }
        }
        context = c
        self.shape = shape
        self.caster = caster
        self.extent = extent
    }

    /// A bitmap, as the system places it: made as large as it shows, in whole pixels, then moved (and fitted) by the rest with a cubic
    /// filter. (Core Graphics alone moves it by about a quarter of a pixel at a time.) In its own colours, which it doesn't leave.
    static func place(_ i: CGImage, in c: CGContext, _ page: CGRect) {
        let space = i.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput && !CGColorSpaceUsesExtendedRange($0) ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let w = max(Int(page.width.rounded()), 1), h = max(Int(page.height.rounded()), 1), all = CGRect(x: 0, y: 0, width: c.width, height: c.height)
        guard page.intersects(all), w <= 4096, h <= 4096, let k = CGContext(data: nil, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 8, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue) else { c.draw(i, in: page); return }
        k.interpolationQuality = .high
        k.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.saveGState(); defer { c.restoreGState() }
        c.interpolationQuality = .none
        let off = max(abs(page.minX - page.minX.rounded()), abs(page.minY - page.minY.rounded()), abs(page.width - Double(w)), abs(page.height - Double(h)))
        guard off > 0.002 else { lay(k, in: c, CGPoint(x: page.minX.rounded(), y: page.minY.rounded())); return }
        guard let from = k.data?.bindMemory(to: SIMD4<UInt16>.self, capacity: w * h),
              let m = CGContext(data: nil, width: c.width, height: c.height, bitsPerComponent: 16, bytesPerRow: c.width * 8, space: space, bitmapInfo: k.bitmapInfo.rawValue),
              let to = m.data?.bindMemory(to: SIMD4<UInt16>.self, capacity: c.width * c.height) else { return }
        // For each column (row) of the canvas: the first of the four of the picture that count, and how much they do.
        func taps(_ n: Int, _ start: Double, _ length: Double, _ count: Int) -> [(Int, SIMD4<Float>)] {
            (0..<n).map { q in
                let at = (Double(q) + 0.5 - start) / length * Double(count) - 0.5, base = at.rounded(.down), t = Float(at - base)
                return (Int(base) - 1, SIMD4(((-0.5 * t + 1) * t - 0.5) * t, (1.5 * t - 2.5) * t * t + 1, ((-1.5 * t + 2) * t + 0.5) * t, (0.5 * t - 0.5) * t * t))
            }
        }
        let across = taps(c.width, page.minX, page.width, w), down = taps(c.height, all.height - page.maxY, page.height, h), wide = c.width
        let rows = UnsafeMutablePointer<SIMD4<Float>>.allocate(capacity: wide * h); defer { rows.deallocate() }
        // (In strips side by side: a large icon of many bitmaps would take twice as long otherwise.)
        func strips(_ count: Int, _ work: (Range<Int>) -> Void) {
            let n = count * wide < 20_000 ? 1 : 8
            DispatchQueue.concurrentPerform(iterations: n) { work(count * $0 / n ..< count * ($0 + 1) / n) }
        }
        across.withUnsafeBufferPointer { across in
            strips(h) { for y in $0 {
                let line = from + y * w, out = rows + y * wide
                for x in 0..<wide {
                    let (b, t) = across[x]
                    var v = SIMD4<Float>.zero
                    if b >= 0, b + 3 < w {
                        v = SIMD4<Float>(line[b]) * t.x + SIMD4<Float>(line[b + 1]) * t.y + SIMD4<Float>(line[b + 2]) * t.z + SIMD4<Float>(line[b + 3]) * t.w
                    } else if b > -4, b < w {
                        for q in 0..<4 where b + q >= 0 && b + q < w { v += SIMD4<Float>(line[b + q]) * t[q] }
                    }
                    out[x] = v
                }
            } }
        }
        strips(c.height) { for y in $0 where down[y].0 > -4 && down[y].0 < h {
            let (b, t) = down[y], out = to + y * wide
            for x in 0..<wide {
                var v = SIMD4<Float>.zero
                for q in 0..<4 where b + q >= 0 && b + q < h { v += rows[(b + q) * wide + x] * t[q] }
                let a = min(max(v.w, 0), 65535)
                out[x] = SIMD4<UInt16>(v.clamped(lowerBound: .zero, upperBound: SIMD4(repeating: a)), rounding: .toNearestOrEven)
            }
        } }
        lay(m, in: c, .zero)
    }

    /// Puts a 16-bit picture on an empty canvas, only the part that isn't empty: converting its colours takes long.
    private static func lay(_ from: CGContext, in c: CGContext, _ at: CGPoint) {
        guard let p = from.data?.assumingMemoryBound(to: UInt64.self) else { return }
        let w = from.width, h = from.height
        func empty(_ y: Int, _ x: Range<Int>) -> Bool { var all: UInt64 = 0; for q in x { all |= p[y * w + q] }; return all == 0 }
        guard let top = (0..<h).first(where: { !empty($0, 0..<w) }), let bottom = (0..<h).last(where: { !empty($0, 0..<w) }) else { return }
        var left = w, right = 0
        for y in top...bottom {
            if let x = (0..<left).first(where: { p[y * w + $0] != 0 }) { left = x }
            if let x = (right..<w).last(where: { p[y * w + $0] != 0 }) { right = x + 1 }
        }
        if from.colorSpace?.name == CGColorSpace.sRGB, let to = c.data?.assumingMemoryBound(to: Half4.self) {   // the same numbers
            let x0 = Int(at.x), y0 = c.height - Int(at.y) - h, wide = c.bytesPerRow / 8, pixels = UnsafeRawPointer(p).assumingMemoryBound(to: SIMD4<UInt16>.self)
            for y in max(top, -y0)..<max(min(bottom + 1, c.height - y0), max(top, -y0)) {
                for x in max(left, -x0)..<max(min(right, c.width - x0), max(left, -x0)) { to[(y + y0) * wide + x + x0] = Half4(SIMD4<Float>(pixels[y * w + x]) / 65535) }
            }
            return
        }
        let part = CGRect(x: left, y: top, width: right - left, height: bottom + 1 - top)
        if let i = from.makeImage()?.cropping(to: part) { c.draw(i, in: CGRect(x: at.x + part.minX, y: at.y + Double(h) - part.maxY, width: part.width, height: part.height)) }
    }

    /// How the system covers a pixel a rectangle's edge runs through.
    static func curve(_ a: Double) -> Double { let a = min(max(a, 0), 1); return a * a * (3 - 2 * a) }

    /// Whether a rectangle's edges run through pixels.
    static func cuts(_ r: CGRect, _ unit: Double, _ n: Int) -> Bool {
        [r.minX, r.maxX, r.minY, r.maxY].contains { let v = $0 * unit; return v > 0 && v < Double(n) && abs(v - v.rounded()) > 0.004 }
    }

    /// A layer's glass and its own fill are a rectangle around its artwork, cut out by the artwork: edges on that rectangle are cut twice, and
    /// so are fainter.
    static func crop(_ c: CGContext, _ r: CGRect, _ unit: Double) {
        guard let p = c.data?.assumingMemoryBound(to: Half.self) else { return }
        let row = c.bytesPerRow / 2, w = c.width, h = c.height
        func cover(_ i: Int, _ a: Double, _ b: Double) -> Half { Half(curve(min(Double(i) + 1, b * unit) - max(Double(i), a * unit))) }
        for x in Set([Int(r.minX * unit), Int(r.maxX * unit)]) where x >= 0 && x < w { let k = cover(x, r.minX, r.maxX); if k < 0.9999 { for y in 0..<h { for q in 0..<4 { p[y * row + x * 4 + q] *= k } } } }
        for y in Set([Int(r.minY * unit), Int(r.maxY * unit)]) where y >= 0 && y < h { let k = cover(y, r.minY, r.maxY); if k < 0.9999 { for x in 0..<w * 4 { p[y * row + x] *= k } } }
    }

    /// Empties what lies beyond the box, on the sides where there is anything.
    static func cut(_ c: CGContext, _ reach: SVG.Reach) {
        let whole = reach.whole, b = reach.box
        guard !b.isNull, !b.insetBy(dx: -0.01, dy: -0.01).contains(whole) else { return }
        func side(_ to: Double, _ all: Double, _ out: Double) -> Double { (all - to) * out > 0.01 ? to : all + out * 2 }
        let x = side(b.minX, whole.minX, -1), y = side(b.minY, whole.minY, -1), r = CGRect(x: x, y: y, width: side(b.maxX, whole.maxX, 1) - x, height: side(b.maxY, whole.maxY, 1) - y)
        c.saveGState(); defer { c.restoreGState() }
        c.setBlendMode(.clear)
        c.addRect(CGRect(x: 0, y: 0, width: c.width, height: c.height).insetBy(dx: -1, dy: -1)); c.addRect(r)
        c.fillPath(using: .evenOdd)
    }

    /// A gradient over `extent` (canvas units), mixed premultiplied, in gamma-encoded values. A layer's is eased, the background's straight.
    static func paint(_ c: CGContext, _ a: RGBA, _ b: RGBA, _ extent: CGRect, _ start: CGPoint, _ stop: CGPoint, _ unit: Double, eased: Bool) {
        var parts: [CGFloat] = [], places: [CGFloat] = []
        let steps = eased || a.a != b.a ? 32 : 1
        for i in 0...steps {
            let t = Double(i) / Double(steps), k = eased ? t * t * (3 - 2 * t) : t
            let alpha = a.a + (b.a - a.a) * k, w = alpha > 1e-6 ? b.a * k / alpha : a.a > 0 ? 0 : b.a > 0 ? 1 : k   // how much of b's colour
            parts += [a.r + (b.r - a.r) * w, a.g + (b.g - a.g) * w, a.b + (b.b - a.b) * w, alpha]
            places.append(t)
        }
        guard let g = CGGradient(colorSpace: Colors.extendedSRGB, colorComponents: parts, locations: places, count: places.count) else { return }
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: (extent.minX + p.x * extent.width) * unit, y: Double(c.height) - (extent.minY + p.y * extent.height) * unit) }
        c.drawLinearGradient(g, start: point(start), end: point(stop), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Whether an SVG paints in light colours only (bitmaps never count): such a layer takes the icon's fill in Dark.
    static func isLight(_ url: URL) -> Bool {
        guard let s = Source.of(url), s.vector != nil, let c = canvas(128) else { return false }
        s.draw(in: c, CGRect(x: 0, y: 0, width: 128, height: 128))
        guard let p = c.data?.assumingMemoryBound(to: Half.self) else { return false }
        var any = false
        for q in 0..<128 * 128 where p[q * 4 + 3] > 0.05 {   // (light, however clear)
            let a = Double(p[q * 4 + 3]); any = true
            if Colors.lightness(RGBA(Double(p[q * 4]) / a, Double(p[q * 4 + 1]) / a, Double(p[q * 4 + 2]) / a)) < 0.85 { return false }
        }
        return any
    }

    /// An image file, kept once read, until it changes.
    final class Source: @unchecked Sendable {
        let size: CGSize, vector: SVG?
        private let bitmap: CGImage?
        /// The part of an SVG's page that isn't empty, as shares of it, y down.
        var drawn: CGRect? { lock.lock(); defer { lock.unlock() }; if found == nil { found = .some(bounds()) }; return found! }
        private var found: CGRect??
        /// The same with the shapes that have no fill.
        var drawnFilled: CGRect? { lock.lock(); defer { lock.unlock() }; if foundFilled == nil { foundFilled = .some(bounds(fills: true)) }; return foundFilled! }
        private var foundFilled: CGRect??
        /// The part of an SVG's page with anything of one tone, a little more rather than less. nil: it has nothing of it.
        func drawn(_ tone: SVG.Tone) -> CGRect? {
            lock.lock(); defer { lock.unlock() }
            if let b = tones[tone] { return b }
            let b = vector == nil ? nil : bounds(.tone(tone, clear: false))
            tones[tone] = .some(b)
            return b
        }
        private var tones: [SVG.Tone: CGRect?] = [:]
        /// The part of a bitmap that isn't empty, in shares of it, y down, a little more rather than less. nil: it is empty.
        var filled: CGRect? { lock.lock(); defer { lock.unlock() }; if part == nil { part = .some(solid()) }; return part! }
        private var part: CGRect??
        private func solid() -> CGRect? {
            let n = 128, whole = CGRect(x: 0, y: 0, width: 1, height: 1)
            guard let bitmap, let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 32, bytesPerRow: n * 16, space: Colors.extendedSRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return whole }
            c.interpolationQuality = .medium
            c.draw(bitmap, in: CGRect(x: 0, y: 0, width: n, height: n))
            guard let p = c.data?.assumingMemoryBound(to: Float.self) else { return whole }
            var x0 = n, y0 = n, x1 = -1, y1 = -1
            for y in 0..<n { for x in 0..<n where p[(y * n + x) * 4 + 3] > 1e-6 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
            return x1 < 0 ? nil : CGRect(x: Double(x0 - 2) / Double(n), y: Double(y0 - 2) / Double(n), width: Double(x1 - x0 + 5) / Double(n), height: Double(y1 - y0 + 5) / Double(n)).intersection(whole)
        }
        private let lock = NSLock()

        private static let keeping = NSLock()
        nonisolated(unsafe) private static let known: NSCache<NSString, Source> = { let c = NSCache<NSString, Source>(); c.countLimit = 400; return c }()
        static func of(_ url: URL) -> Source? {
            let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date, key = "\(url.path) \(changed?.timeIntervalSinceReferenceDate ?? 0)" as NSString
            if let s = keeping.withLock({ known.object(forKey: key) }) { return s }
            guard let s = Source(url) else { return nil }   // (not under the lock: other icons are read meanwhile)
            keeping.withLock { known.setObject(s, forKey: key) }
            return s
        }

        private init?(_ url: URL) {
            if url.pathExtension.lowercased() == "svg" {
                guard let v = SVG(contentsOf: url) else { return nil }
                vector = v; size = v.size; bitmap = nil
            } else {
                guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
                vector = nil; bitmap = i; size = CGSize(width: i.width, height: i.height)
            }
        }

        func draw(in c: CGContext, _ page: CGRect, _ reading: SVG.Reading = .own) {
            if let bitmap { Artwork.place(bitmap, in: c, page) }
            vector?.draw(in: c, page, reading)
        }

        private func bounds(fills: Bool = false, _ reading: SVG.Reading? = nil) -> CGRect? {
            let n = 512
            guard let c = Artwork.canvas(n) else { return nil }
            // Shapes that can't be seen (opacity 0, as SF Symbols have for their page) count as well.
            let reach = SVG.Reach(fills: fills), side = Double(n)
            draw(in: c, CGRect(x: 0, y: 0, width: n, height: n), reading ?? .everything(reach))
            guard let p = c.data?.assumingMemoryBound(to: Half.self) else { return nil }
            var x0 = n, y0 = n, x1 = -1, y1 = -1
            for y in 0..<n { for x in 0..<n where p[(y * n + x) * 4 + 3] > 0.02 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
            guard x1 >= 0 else { return nil }
            // As exact as its outlines, unless something (a mask) hides their ends.
            func exact(_ seen: Int, _ known: Double) -> Double { (abs(Double(seen) - known) < 1.6 ? known : Double(seen)) / side }
            let r = reach.box.isNull ? CGRect(x: -9, y: -9, width: 0, height: 0) : reach.box
            let left = exact(x0, r.minX), top = exact(y0, side - r.maxY), right = exact(x1 + 1, r.maxX), bottom = exact(y1 + 1, side - r.minY)
            return CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }
}
