import CoreGraphics
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// An icon like those in Settings: an SF Symbol on a colour.
///
///     IconView(SymbolIcon("wifi", on: .blue)).frame(width: 29, height: 29)
///
/// Not for an app's own icon or logo: the license of SF Symbols doesn't allow that.
public struct SymbolIcon: Hashable, Sendable {
    /// Its name as the SF Symbols app shows it.
    public var symbol: String
    public var background: IconColor, color: IconColor
    /// How thick its strokes are. The system uses `regular` for nearly all of its own icons, but draws some thin outlines, such as `lock`, a little thicker.
    public var weight = Weight.regular
    /// How much larger the symbol is than by itself, and where its middle is from there, in shares of the icon's side, y down.
    public var scale = 1.0, offset = CGPoint.zero

    /// In Dark the symbol takes the background's colour, but for a white or black background; in Clear and Tinted it is white.
    public init(_ symbol: String, on background: IconColor, color: IconColor = .white, weight: Weight = .regular, scale: Double = 1, offset: CGPoint = .zero) {
        self.symbol = symbol; self.background = background; self.color = color; self.weight = weight; self.scale = scale; self.offset = offset
    }

    /// The weights of SF Symbols.
    public enum Weight: String, CaseIterable, Hashable, Sendable { case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black }

    /// Whether this system has the symbol. Without it the icon is only its background.
    public var isAvailable: Bool { SymbolPicture.shape(symbol, weight) != nil }

    /// How large the symbol is (its point size) and where its visual centre is from the icon's middle, in shares of the icon's side, for an
    /// icon of `side` points.
    func place(_ side: Double) -> (points: Double, middle: CGPoint)? {
        guard let s = SymbolPicture.shape(symbol, weight) else { return nil }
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
        group.name = icon.symbol
        group.individual = false
        if generation == .ios26 { group.translucency = 0.1; group.shadowOpacity = 0.2 }   // (whatever its size)
        else if let points, points < Look.symbolSteps[2] { group.specular = .off; group.translucency = 0.1 }
        if let place = icon.place(points ?? .infinity) {
            var layer = Layer()
            layer.name = icon.symbol
            layer.symbol = Symbol(name: icon.symbol, points: place.points * Self.canvas, weight: icon.weight)
            layer.offset = CGPoint(x: place.middle.x * Self.canvas, y: place.middle.y * Self.canvas)
            layer.fill = .solid(color)
            group.layers = [layer]
        }
        self.init(appearance: appearance, background: appearance == .dark ? .systemDark : .automaticGradient(icon.background.light), groups: [group])
        self.generation = generation
        self.place = place
        isInSettings = true
        highDynamicRange = generation == .ios26
    }
}

/// An SF Symbol as the share of each pixel it covers, cut to what isn't empty.
final class SymbolPicture: @unchecked Sendable {   // (nothing in it changes)
    let cover: [UInt8], width: Int, height: Int
    /// Its visual centre from the picture's top left corner. The system goes by it wherever a symbol stands beside others: the middle of its
    /// width without a badge, and of the height of capital letters.
    let middle: CGPoint
    /// The point size it is drawn at, one pixel to a point.
    let points: Double

    private static let kept: NSCache<NSString, SymbolPicture> = { let c = NSCache<NSString, SymbolPicture>(); c.totalCostLimit = 16 << 20; return c }()
    private static let lock = NSLock()
    private struct Kind: Hashable { let name: String, weight: SymbolIcon.Weight }
    nonisolated(unsafe) private static var shapes: [Kind: CGRect?] = [:]

    /// The symbol's box about its visual centre at a point size of 1, y down.
    static func shape(_ name: String, _ weight: SymbolIcon.Weight) -> CGRect? {
        let kind = Kind(name: name, weight: weight)
        if let s = lock.withLock({ shapes[kind] }) { return s }
        let s = of(name, weight, 512)?.box
        lock.withLock { shapes[kind] = .some(s) }
        return s
    }

    /// One with at least two pixels for each it is drawn on, where `points` is its size there (but up to 2048).
    static func of(_ name: String, _ weight: SymbolIcon.Weight, for points: Double) -> SymbolPicture? {
        var size = 256.0
        while size < points * 2, size < 2048 { size *= 2 }
        return of(name, weight, size)
    }
    private static func of(_ name: String, _ weight: SymbolIcon.Weight, _ points: Double) -> SymbolPicture? {
        let key = "\(name) \(weight) \(points)" as NSString
        if let p = kept.object(forKey: key) { return p }
        guard let p = SymbolPicture(name, weight, points) else { return nil }
        kept.setObject(p, forKey: key, cost: p.cover.count)
        return p
    }

    private init?(_ name: String, _ weight: SymbolIcon.Weight, _ points: Double) {
        let room = 4.0
        #if os(macOS)
        guard let i = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: points, weight: weight.system, scale: .medium)) else { return nil }
        let size = i.size, at = CGPoint(x: i.alignmentRect.midX, y: size.height - i.alignmentRect.midY)
        #else
        let one = UITraitCollection(displayScale: 1)
        guard let i = UIImage(systemName: name, compatibleWith: one)?.applyingSymbolConfiguration(.init(pointSize: points, weight: weight.system, scale: .medium)) else { return nil }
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
