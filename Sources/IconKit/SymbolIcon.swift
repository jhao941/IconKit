import CoreGraphics
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// An icon like those in Settings: a symbol on a colour, from SF Symbols, an asset catalog or an SVG file.
///
///     IconView(SymbolIcon("wifi", on: .blue)).frame(width: 29, height: 29)
///     IconView(SymbolIcon("my.symbol", bundle: .main, on: .orange))
///     IconView(SymbolIcon(svg: url, on: .cyan, glass: .layered))
///
/// Not for an app's own icon or logo: the license of SF Symbols doesn't allow that.
public struct SymbolIcon: Hashable, Sendable {
    /// Its name as the SF Symbols app shows it, or in the asset catalog. Empty for an SVG file.
    public var symbol: String
    /// Whose asset catalog the symbol is in (a Symbol Image Set). nil: it is one of the system's.
    public var bundle: Bundle?
    /// A file in place of a symbol. Only its shapes count, not their colours: what is opaque has the symbol's colour, what is partly clear is
    /// the second tone, below it. Its page takes 73% of the icon and lies in the middle, so the margins and the balance are the file's own.
    public var svg: URL?
    public var background: IconColor, color: IconColor
    /// Which parts of it are glass.
    public var glass = Glass.combined
    /// How opaque the second tone of an SVG file is. nil: as in the file.
    public var secondaryOpacity: Double?
    /// How thick a symbol's strokes are; an SVG file has its own. The system uses `regular` for nearly all of its own icons, but draws some thin outlines, such as `lock`, a little thicker.
    public var weight = Weight.regular
    /// How much larger the symbol is than by itself, and where its middle is from there, in shares of the icon's side, y down.
    public var scale = 1.0, offset = CGPoint.zero

    /// The parts of an icon that are glass. A symbol has only one part, and so does an SVG file of one tone: there the first three look the same.
    public enum Glass: String, CaseIterable, Hashable, Sendable {
        /// Both tones are one piece, with light along its outer edges. In the look of iOS 26 every layer has its own light, so it is close to `layered`.
        case combined
        /// Each tone is a piece of its own.
        case layered
        /// The opaque tone is glass, the partly clear one below it is flat.
        case primaryOnly
        /// All of it is flat.
        case none
    }

    /// `bundle`: whose asset catalog the symbol is in; nil: it is one of the system's.
    /// In Dark the symbol takes the background's colour, but for a white or black background; in Clear and Tinted it is white.
    public init(_ symbol: String, bundle: Bundle? = nil, on background: IconColor, color: IconColor = .white, weight: Weight = .regular, scale: Double = 1, offset: CGPoint = .zero, glass: Glass = .combined) {
        self.symbol = symbol; self.bundle = bundle; self.glass = glass; self.background = background; self.color = color; self.weight = weight; self.scale = scale; self.offset = offset
    }

    /// An SVG file, such as one of an icon set. The colours are as for a symbol.
    public init(svg: URL, on background: IconColor, color: IconColor = .white, glass: Glass = .combined, secondaryOpacity: Double? = nil, scale: Double = 1, offset: CGPoint = .zero) {
        self.init("", on: background, color: color, scale: scale, offset: offset, glass: glass)
        self.svg = svg; self.secondaryOpacity = secondaryOpacity
    }

    /// The weights of SF Symbols.
    public enum Weight: String, CaseIterable, Hashable, Sendable { case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black }

    /// Whether there is such a symbol, or anything in the file. Without it the icon is only its background.
    public var isAvailable: Bool { svg.map { !Self.tones($0).isEmpty } ?? (SymbolPicture.shape(symbol, bundle, weight) != nil) }

    /// The tones a file has, bottom to top. (With nothing opaque in it all of it is the first.)
    static func tones(_ svg: URL) -> [SVG.Tone] {
        guard let s = Artwork.Source.of(svg), s.vector != nil else { return [] }
        return [.secondary, .primary].filter { s.drawn($0) != nil }
    }

    /// How large the symbol is (its point size) and where its visual centre is from the icon's middle, in shares of the icon's side, for an
    /// icon of `side` points.
    func place(_ side: Double) -> (points: Double, middle: CGPoint)? {
        guard let s = SymbolPicture.shape(symbol, bundle, weight) else { return nil }
        let points = Look.symbolSize(s.width, s.height) * Look.symbolGrowth(side)
        // (A symbol lies by its visual centre, which leaves out a badge; one that then lies far to a side is moved back part of the way.)
        return (points * scale, CGPoint(x: Look.symbolShift(s.midX * points, 0) + offset.x, y: Look.symbolShift(s.midY * points, 1) + offset.y))
    }
}

private extension SymbolIcon.Weight {
    #if os(macOS)
    typealias System = NSFont.Weight
    #else
    typealias System = UIImage.SymbolWeight
    #endif
    var system: System {
        switch self {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
    }
}

/// A colour for `SymbolIcon`, with another one for Dark.
public struct IconColor: Hashable, Sendable {
    public var light, dark: RGBA
    public init(light: RGBA, dark: RGBA? = nil) { self.light = light; self.dark = dark ?? light }
    private init(_ light: UInt32, _ dark: UInt32) {
        func color(_ v: UInt32) -> RGBA { RGBA(Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255) }
        self.init(light: color(light), dark: color(dark))
    }

    // The system's colours in iOS 27 and macOS 27.
    public static let red = IconColor(0xFF383C, 0xFF4245), orange = IconColor(0xFF8D28, 0xFF9230), yellow = IconColor(0xFFCC00, 0xFFD600)
    public static let green = IconColor(0x34C759, 0x30D158), mint = IconColor(0x00C8B3, 0x00DAC3), teal = IconColor(0x00C3D0, 0x00D2E0)
    public static let cyan = IconColor(0x00C0E8, 0x3CD3FE), blue = IconColor(0x0088FF, 0x0091FF), indigo = IconColor(0x6155F5, 0x6D7CFF)
    public static let purple = IconColor(0xCB30E0, 0xDB34F2), pink = IconColor(0xFF2D55, 0xFF375F), brown = IconColor(0xAC7F5E, 0xB78A66)
    public static let gray = IconColor(0x8E8E93, 0x98989D), black = IconColor(0x000000, 0x000000), white = IconColor(0xFFFFFF, 0xFFFFFF)

    /// All of them with their names, for a picker.
    public static let presets: [(name: String, color: IconColor)] = [
        ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green), ("mint", .mint), ("teal", .teal), ("cyan", .cyan), ("blue", .blue),
        ("indigo", .indigo), ("purple", .purple), ("pink", .pink), ("brown", .brown), ("gray", .gray), ("black", .black), ("white", .white),
    ]
}

extension IconDocument {
    /// `points`: the side the icon is shown at. Small ones have a larger symbol, in the look of iOS 27 without highlights and less translucent
    /// (`Look.symbolSteps`); nil: as in a large one.
    public init(_ icon: SymbolIcon, appearance: Appearance, generation: Generation = .ios27, matching place: IconPlace = .homeScreen, points: Double? = nil) {
        let plain = icon.background == .white || icon.background == .black, color: RGBA
        switch appearance {
        case .light: color = icon.color.light
        case .dark: color = plain ? icon.color.dark : icon.background.dark
        default: color = RGBA(1, 1, 1)
        }
        var group = Group()
        group.name = icon.svg?.deletingPathExtension().lastPathComponent ?? icon.symbol
        group.individual = false
        if generation == .ios26 { group.translucency = 0.1; group.shadowOpacity = 0.2 }   // (whatever its size)
        else if let points, points < Look.symbolSteps[2] { group.specular = .off; group.translucency = 0.1 }
        var groups = [group]
        if let svg = icon.svg { groups = Self.groups(icon, svg, group, color, points) }
        else if let place = icon.place(points ?? .infinity) {
            var layer = Layer()
            layer.name = icon.symbol
            layer.symbol = Symbol(name: icon.symbol, bundle: icon.bundle, points: place.points * Self.canvas, weight: icon.weight)
            layer.offset = CGPoint(x: place.middle.x * Self.canvas, y: place.middle.y * Self.canvas)
            layer.fill = .solid(color)
            layer.glass = icon.glass != .none
            groups[0].layers = [layer]
        }
        self.init(appearance: appearance, background: appearance == .dark ? .systemDark : .automaticGradient(icon.background.light), groups: groups)
        self.generation = generation
        self.place = place
        isInSettings = true
        highDynamicRange = generation == .ios26
    }

    /// The tones of an SVG file as layers, in one group like `group` or, for `layered`, in one each: glass hides other glass in its group, but
    /// through that of another group the tone below shows, which makes the upper one brighter.
    private static func groups(_ icon: SymbolIcon, _ svg: URL, _ group: Group, _ color: RGBA, _ points: Double?) -> [Group] {
        let all = SymbolIcon.tones(svg), tones = all.filter { $0 == .primary || all.count == 1 || icon.secondaryOpacity.map { $0 > 0 } ?? true }, size = Artwork.Source.of(svg)?.size ?? .zero, side = max(size.width, size.height)
        let layers = tones.map { tone in
            var layer = Layer(), fill = color
            layer.name = tone == .primary ? "primary" : "secondary"
            layer.image = svg
            layer.scale = Look.page * Look.symbolGrowth(points ?? .infinity) * icon.scale * canvas / side
            layer.offset = CGPoint(x: icon.offset.x * canvas, y: icon.offset.y * canvas)
            if all.count > 1 {
                layer.tone = tone
                if tone == .secondary { if let o = icon.secondaryOpacity { fill.a *= min(max(o, 0), 1) } else { layer.keepsOpacity = true } }
            }
            layer.fill = .solid(fill)
            layer.glass = icon.glass != .none && (icon.glass != .primaryOnly || tone == .primary || all.count == 1)
            return layer
        }
        return (icon.glass == .layered ? layers.map { [$0] } : [layers]).map { var g = group; g.layers = $0; return g }
    }
}

/// A symbol as the share of each pixel it covers, cut to what isn't empty.
final class SymbolPicture: @unchecked Sendable {   // (nothing in it changes)
    let cover: [UInt8], width: Int, height: Int
    /// Its visual centre from the picture's top left corner. The system goes by it wherever a symbol stands beside others: the middle of its
    /// width without a badge, and of the height of capital letters.
    let middle: CGPoint
    /// The point size it is drawn at, one pixel to a point.
    let points: Double

    private static let kept: NSCache<NSString, SymbolPicture> = { let c = NSCache<NSString, SymbolPicture>(); c.totalCostLimit = 16 << 20; return c }()
    private static let lock = NSLock()
    private struct Kind: Hashable { let name: String, bundle: Bundle?, weight: SymbolIcon.Weight }
    nonisolated(unsafe) private static var shapes: [Kind: CGRect?] = [:]

    /// The symbol's box about its visual centre at a point size of 1, y down.
    static func shape(_ name: String, _ bundle: Bundle?, _ weight: SymbolIcon.Weight) -> CGRect? {
        let kind = Kind(name: name, bundle: bundle, weight: weight)
        if let s = lock.withLock({ shapes[kind] }) { return s }
        let s = of(name, bundle, weight, 512)?.box
        lock.withLock { shapes[kind] = .some(s) }
        return s
    }

    /// One with at least two pixels for each it is drawn on, where `points` is its size there (but up to 2048).
    static func of(_ name: String, _ bundle: Bundle?, _ weight: SymbolIcon.Weight, for points: Double) -> SymbolPicture? {
        var size = 256.0
        while size < points * 2, size < 2048 { size *= 2 }
        return of(name, bundle, weight, size)
    }
    private static func of(_ name: String, _ bundle: Bundle?, _ weight: SymbolIcon.Weight, _ points: Double) -> SymbolPicture? {
        let key = "\(name) \(weight) \(points) \(bundle?.bundlePath ?? "")" as NSString
        if let p = kept.object(forKey: key) { return p }
        guard let p = SymbolPicture(name, bundle, weight, points) else { return nil }
        kept.setObject(p, forKey: key, cost: p.cover.count)
        return p
    }

    private init?(_ name: String, _ bundle: Bundle?, _ weight: SymbolIcon.Weight, _ points: Double) {
        let room = 4.0
        #if os(macOS)
        guard let found = bundle.map({ $0.image(forResource: name) }) ?? NSImage(systemSymbolName: name, accessibilityDescription: nil), let i = found.withSymbolConfiguration(.init(pointSize: points, weight: weight.system, scale: .medium)),
              i.size != found.size else { return nil }   // (another picture than a symbol has one size)
        let size = i.size, at = CGPoint(x: i.alignmentRect.midX, y: size.height - i.alignmentRect.midY)
        #else
        let one = UITraitCollection(displayScale: 1)
        guard let found = bundle.map({ UIImage(named: name, in: $0, compatibleWith: one) }) ?? UIImage(systemName: name, compatibleWith: one), found.isSymbolImage, let i = found.applyingSymbolConfiguration(.init(pointSize: points, weight: weight.system, scale: .medium)) else { return nil }
        let size = i.size, at = CGPoint(x: (i.alignmentRectInsets.left + size.width - i.alignmentRectInsets.right) / 2, y: size.height - (i.baselineOffsetFromBottom ?? 0) - UIFont.systemFont(ofSize: points).capHeight / 2)
        #endif
        let w = Int(size.width.rounded(.up) + 2 * room), h = Int(size.height.rounded(.up) + 2 * room), page = CGRect(x: room, y: room, width: size.width, height: size.height)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: Colors.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        #if os(macOS)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        i.draw(in: CGRect(x: page.minX, y: Double(h) - page.maxY, width: page.width, height: page.height))
        NSGraphicsContext.restoreGraphicsState()
        #else
        c.translateBy(x: 0, y: Double(h)); c.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(c)
        i.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: page)
        UIGraphicsPopContext()
        #endif
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where p[(y * w + x) * 4 + 3] > 0 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        guard x1 >= 0 else { return nil }
        width = x1 - x0 + 1; height = y1 - y0 + 1; self.points = points
        middle = CGPoint(x: room + at.x - Double(x0), y: room + at.y - Double(y0))
        let wide = x1 - x0 + 1
        cover = [UInt8](unsafeUninitializedCapacity: wide * (y1 - y0 + 1)) { out, count in
            for y in y0...y1 { for x in x0...x1 { out[(y - y0) * wide + x - x0] = p[(y * w + x) * 4 + 3] } }
            count = wide * (y1 - y0 + 1)
        }
    }

    /// (An edge that covers part of a pixel lies that far into it.)
    private var box: CGRect {
        func most(_ i: Int, _ step: Int, _ n: Int) -> Double { var m: UInt8 = 0; for k in 0..<n { m = max(m, cover[i + k * step]) }; return Double(m) / 255 }
        let left = 1 - most(0, width, height), right = Double(width) - 1 + most(width - 1, width, height), top = 1 - most(0, 1, width), bottom = Double(height) - 1 + most((height - 1) * width, 1, width)
        return CGRect(x: (left - middle.x) / points, y: (top - middle.y) / points, width: (right - left) / points, height: (bottom - top) / points)
    }

    /// In white on an empty canvas, `page` large (y up): each pixel takes the mean of what lies in it.
    func draw(in c: CGContext, _ page: CGRect) {
        guard page.width > 0, page.height > 0, let to = c.data?.assumingMemoryBound(to: Half4.self) else { return }
        // For each column (row) of the canvas from the first with anything: which of the picture's lie in it, and how much of the first and the last.
        func spans(_ n: Int, _ start: Double, _ length: Double, _ count: Int) -> (first: Int, [(from: Int, to: Int, head: Float, tail: Float)]) {
            let a = max(Int(start.rounded(.down)), 0), b = min(Int((start + length).rounded(.up)), n), k = Double(count) / length
            guard a < b else { return (0, []) }
            return (a, (a..<b).map { q in
                let from = max((Double(q) - start) * k, 0), end = min((Double(q) + 1 - start) * k, Double(count)), i = min(Int(from), count - 1), j = min(Int(end), count - 1)
                return i == j ? (i, i, Float((end - from) / k), 0) : (i, j, Float((Double(i) + 1 - from) / k), Float((end - Double(j)) / k))
            })
        }
        let (left, across) = spans(c.width, page.minX, page.width, width), (top, down) = spans(c.height, Double(c.height) - page.maxY, page.height, height)
        guard !across.isEmpty, !down.isEmpty else { return }
        let kx = Float(page.width / Double(width)), ky = Float(page.height / Double(height)), n = across.count, row = c.bytesPerRow / 8
        cover.withUnsafeBufferPointer { cover in
            var line = [Float](repeating: 0, count: n), sum = line, done = -1
            func read(_ y: Int) {
                guard y != done else { return }
                done = y
                let from = y * width
                for (x, s) in across.enumerated() {
                    var v = Float(cover[from + s.from]) * s.head + Float(cover[from + s.to]) * s.tail
                    if s.to - s.from > 1 { var m = 0; for i in s.from + 1..<s.to { m += Int(cover[from + i]) }; v += Float(m) * kx }
                    line[x] = v / 255
                }
            }
            for (y, s) in down.enumerated() {
                for x in 0..<n { sum[x] = 0 }
                for i in s.from...s.to {
                    let k = i == s.from ? s.head : i == s.to ? s.tail : ky
                    guard k > 0 else { continue }
                    read(i)
                    for x in 0..<n { sum[x] += line[x] * k }
                }
                let out = to + (top + y) * row + left
                for x in 0..<n { out[x] = Half4(repeating: Half(min(sum[x], 1))) }
            }
        }
    }
}
