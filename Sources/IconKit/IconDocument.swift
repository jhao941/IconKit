import CoreGraphics
import Foundation

public enum Appearance: String, CaseIterable, Sendable {
    case light = "default", dark, clearLight = "clear-light", clearDark = "clear-dark", tintedLight = "tinted-light", tintedDark = "tinted-dark"

    /// Clear or Tinted: drawn in greys.
    public var isMono: Bool { self != .light && self != .dark }
    /// What icon.json calls it. (Default is "light" there.)
    var key: String { isMono ? "tinted" : self == .dark ? "dark" : "light" }
}

/// The look an icon is drawn in: Apple gave its icons a new one with iOS 27 and macOS 27.
public enum Generation: Int, CaseIterable, Sendable {
    /// As iOS 26 draws icons.
    case ios26 = 26
    case ios27 = 27

    /// Where the light comes from if nothing else is said, in radians clockwise from the top: in iOS 26 from a little left of it on the Home
    /// Screen, where it follows the iPhone (this is where it is at rest), and from the top left in Icon Composer; since then from the top.
    public func light(_ p: IconPlace = .homeScreen) -> Double { self != .ios26 ? 0 : p == .homeScreen ? -.pi / 10 : -.pi / 4 }
}

/// Where Apple shows an icon the way it is drawn here. In the look of iOS 26 two things differ: where the light comes from (`Generation.light`), and
/// IconKit's glass below Clear and Tinted. In that of iOS 27 it is only whether that glass has a thin dark line around it.
public enum IconPlace: String, CaseIterable, Sendable {
    /// The Home Screen. There the glass of iOS 26 is darker and blurs more, and that of iOS 27 has the line.
    case homeScreen
    /// Icon Composer's canvas.
    case iconComposer
}

public struct RGBA: Hashable, Sendable {
    public var r, g, b, a: Double   // extended sRGB, gamma encoded
    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
}

public enum BlendMode: Int, Sendable {
    case normal, darken, multiply, plusDarker, lighten, screen, plusLighter, overlay, hardLight, softLight
    static let names: [String: BlendMode] = [
        "normal": .normal, "darken": .darken, "multiply": .multiply, "plus-darker": .plusDarker, "lighten": .lighten, "screen": .screen,
        "plus-lighter": .plusLighter, "overlay": .overlay, "hard-light": .hardLight, "soft-light": .softLight,
    ]
}

/// What a layer or the background is painted with.
public enum Fill: Equatable, Sendable {
    case artwork                                                // the artwork's own colours (Automatic)
    case none                                                   // the same, but never replaced in Dark
    case solid(RGBA)
    case gradient(RGBA, RGBA, start: CGPoint, stop: CGPoint)    // unit coordinates, y down
    case automaticGradient(RGBA)                                // the second colour derived from the first
    case systemLight, systemDark

    /// The two colours, top to bottom where there is no axis.
    func colors(_ look: Generation) -> (RGBA, RGBA)? {
        let old = look == .ios26
        return switch self {
        case .artwork, .none: nil
        case .solid(let c): (c, c)
        case .gradient(let a, let b, _, _): (a, b)
        case .automaticGradient(let c): Self.derived(c, look)
        case .systemLight: old ? Self.greys(1, 0.9233) : Self.greys(1, 245 / 255)
        case .systemDark: old ? Self.greys(0.1921, 0.0779) : Self.greys(31 / 255, 15 / 255)
        }
    }

    /// How far down the first colour ends and the second begins, where there is no axis. In iOS 26 the colour in the file takes 0.3 of an
    /// automatic gradient for itself.
    func span(_ look: Generation) -> (Double, Double) {
        guard look == .ios26, case .automaticGradient(let c) = self else { return (0, 1) }
        return Self.derived(c, look).0 == c ? (0.3, 1) : (0, 0.7)
    }

    private static func greys(_ a: Double, _ b: Double) -> (RGBA, RGBA) { (RGBA(a, a, a), RGBA(b, b, b)) }

    /// The colours as written in the file, which Dark's rules go by.
    var written: [RGBA] { if case .automaticGradient(let c) = self { [c] } else { colors(.ios27).map { [$0.0, $0.1] } ?? [] } }

    /// In Display P3 the luma picks how much lighter (or darker) the other colour is, more so in iOS 26; saturation goes up a little.
    static func derived(_ c: RGBA, _ look: Generation) -> (RGBA, RGBA) {
        let k = Colors.convert(c, from: Colors.extendedSRGB, to: Colors.extendedP3)
        let y = 0.2126 * k.r + 0.7152 * k.g + 0.0722 * k.b, steps = look == .ios26 ? [0.2, 0.25, 0.3, -0.1] : [0.04, 0.08, 0.15, -0.05]
        let lighten = y <= 0.25 ? steps[0] : y <= 0.5 ? steps[1] : y <= 0.75 ? steps[2] : steps[3]
        func one(_ v: Double) -> Double {
            let s = v + 0.2 * (v - y)
            return min(max(lighten > 0 ? s + lighten * (1 - s) : s * (1 + lighten), 0), look == .ios26 ? 2 : 1)   // (there it may be brighter than white)
        }
        var made = Colors.convert(RGBA(one(k.r), one(k.g), one(k.b)), from: Colors.extendedP3, to: Colors.extendedSRGB)
        made.a = c.a
        return lighten > 0 ? (made, c) : (c, made)
    }
}

/// An Icon Composer document in one appearance, ready to draw.
public struct IconDocument: Sendable {
    /// A symbol as a layer's artwork, by its visual centre and a point size in canvas units. `bundle`: whose asset catalog it is in; nil: an
    /// SF Symbol of the system.
    public struct Symbol: Hashable, Sendable {
        public var name: String, points: Double, weight: SymbolIcon.Weight
        public var bundle: Bundle?
        public init(name: String, bundle: Bundle? = nil, points: Double, weight: SymbolIcon.Weight = .regular) { self.name = name; self.bundle = bundle; self.points = points; self.weight = weight }
    }
    public struct Layer: Sendable {
        public var name = "", image: URL?
        public var symbol: Symbol?                      // instead of an image
        public var visible = true, opacity = 1.0, blend = BlendMode.normal, fill = Fill.artwork, glass = true
        public var offset = CGPoint.zero, scale = 1.0   // from the canvas's middle, y down
        var fillsShapes = false                         // whether every shape in its SVG counts as filled
        var tone: SVG.Tone?                             // only that part of its SVG
        var keepsOpacity = false                        // whether that is as clear as in the file, whatever its fill
        var ownDark: Set<String> = []                   // the keys with a value for Dark
        var isVector: Bool { symbol != nil || image?.pathExtension.lowercased() == "svg" }
    }
    public enum Shadow: Sendable { case none, neutral, layerColor }
    public enum Specular: Sendable { case off, automatic, inside, outside }
    public struct Group: Sendable {
        public var name = "", layers: [Layer] = []      // bottom to top
        public var visible = true, opacity = 1.0, blend = BlendMode.normal, individual = true, specular = Specular.automatic
        public var shadow = Shadow.neutral, shadowOpacity = 0.5, translucency = 0.3
        public var blur = 0.0, refraction = 0.0, depth = 0.0
        public var offset = CGPoint.zero, scale = 1.0
        var ownDark: Set<String> = []
    }
    public static let canvas = 1024.0
    public let appearance: Appearance
    public var generation = Generation.ios27
    /// Which icons it looks like, where those on the Home Screen and in Icon Composer differ. `IconRenderer` never draws the line of iOS 27.
    public var place = IconPlace.homeScreen
    /// Whether it is drawn as in Settings and other lists, which show pictures iOS made of the icons. Those of iOS 26 have a thin line around
    /// pale and dark icons, and highlights on a pale background lie nearer to the edge. (In iOS 27 it makes no difference.)
    package var isInSettings = false
    /// Where the light comes from if nothing else is said.
    var light: Double { generation.light(isInSettings ? .iconComposer : place) }   // (in Settings it is the same as in Icon Composer)
    public var background: Fill
    public var groups: [Group]                          // bottom to top
    /// Whether highlights are brighter than white. If not, `IconRenderer` makes an ordinary 8-bit picture, as the system does of the icons in
    /// Settings: there white is a little darker, to leave room for them. (Not where nothing is behind Clear and Tinted.)
    public var highDynamicRange = true

    init(appearance: Appearance, background: Fill, groups: [Group]) { self.appearance = appearance; self.background = background; self.groups = groups }

    /// `fillsShapes`: only in generation 26. iOS 26 takes every shape in an SVG file for filled: a stroke without a fill, and also what can't be
    /// seen, such as the clear frame of an exported SF Symbol. If the layer has a fill in Icon Composer, all of that shows, so some icons look
    /// broken there. Else only the edges of the glass and the shadow go by it. false: the file is drawn as it is.
    public init(contentsOf icon: URL, appearance: Appearance, generation: Generation = .ios27, matching place: IconPlace = .homeScreen, fillsShapes: Bool = false) throws {
        self.appearance = appearance; self.generation = generation; self.place = place
        let data = try Data(contentsOf: icon.appendingPathComponent("icon.json"))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        let assets = icon.appendingPathComponent("Assets"), r = Values(root, appearance)
        let automatic: Bool
        switch r["fill"].map(Self.fill) {
        case nil: background = .solid(RGBA(1, 1, 1)); automatic = false
        case .artwork?, Fill.none?: background = .systemLight; automatic = true
        case let f?: background = f; automatic = false
        }
        groups = (root["groups"] as? [[String: Any]] ?? []).reversed().map { Self.group($0, appearance, assets) }
        if appearance == .dark { adaptToDark(own: r.ownDark.contains("fill"), automatic: automatic) }
        if fillsShapes, generation == .ios26 { for g in groups.indices { for l in groups[g].layers.indices { groups[g].layers[l].fillsShapes = true } } }
    }

    /// Dark without a background of its own: System Dark, and light layers take the icon's fill unless that is dark.
    private mutating func adaptToDark(own: Bool, automatic: Bool) {
        if own { if automatic { background = .systemDark }; return }
        let fill = background, colors = automatic ? [] : fill.written
        background = .systemDark
        guard !colors.isEmpty, colors.map(Colors.lightness).reduce(0, +) / Double(colors.count) >= 0.2 else { return }
        for g in groups.indices where groups[g].ownDark.isDisjoint(with: ["opacity", "blend-mode"]) {
            for i in groups[g].layers.indices where groups[g].layers[i].ownDark.isDisjoint(with: ["opacity", "blend-mode", "fill"]) {
                let l = groups[g].layers[i], light: Bool
                switch l.fill {
                case .artwork: light = l.image.map(Artwork.isLight) ?? false
                case .none, .systemDark: light = false
                default: light = l.fill.written.allSatisfy { Colors.lightness($0) >= 0.85 }
                }
                guard light else { continue }
                if generation == .ios26, case .solid(let own) = l.fill, own.a < 1, case .solid(var c) = fill { c.a *= own.a; groups[g].layers[i].fill = .solid(c); continue }
                if case .gradient(let a, let b, _, _) = fill { groups[g].layers[i].fill = .gradient(a, b, start: CGPoint(x: 0.5, y: 0), stop: CGPoint(x: 0.5, y: 1)) }
                else { groups[g].layers[i].fill = fill }
            }
        }
    }

    /// An object's values in one appearance: its own, else the one without an appearance, else the plain key.
    private struct Values {
        let o: [String: Any], appearance: String
        var ownDark: Set<String> = []
        init(_ o: [String: Any], _ a: Appearance) {
            self.o = o; appearance = a.key
            for (k, v) in o where k.hasSuffix("-specializations") && (v as? [[String: Any]])?.contains(where: { $0["appearance"] as? String == "dark" && Self.general($0) }) == true {
                ownDark.insert(String(k.dropLast("-specializations".count)))
            }
        }
        static func general(_ e: [String: Any]) -> Bool { ["idiom", "platform", "layout-direction"].allSatisfy { e[$0] == nil } }
        subscript(_ key: String) -> Any? {
            let list = (o[key + "-specializations"] as? [[String: Any]] ?? []).filter(Self.general)
            let e = list.last { $0["appearance"] as? String == appearance } ?? list.last { $0["appearance"] == nil }
            let v = e.map { $0["value"] } ?? o[key]
            return v is NSNull ? nil : v ?? nil
        }
        func number(_ k: String) -> Double? { IconDocument.number(self[k]) }
        func bool(_ k: String) -> Bool? { (self[k] as? NSNumber)?.boolValue }
        func object(_ k: String) -> [String: Any]? { self[k] as? [String: Any] }
        var blend: BlendMode { (self["blend-mode"] as? String).flatMap { BlendMode.names[$0] } ?? .normal }
        var place: (CGPoint, Double) {
            let p = object("position"), t = (p?["translation-in-points"] as? [Any] ?? []).map { IconDocument.number($0) ?? 0 }
            return (t.count > 1 ? CGPoint(x: t[0], y: t[1]) : .zero, IconDocument.number(p?["scale"]) ?? 1)
        }
    }

    private static func group(_ o: [String: Any], _ a: Appearance, _ assets: URL) -> Group {
        let v = Values(o, a)
        var g = Group()
        g.name = o["name"] as? String ?? "Group"
        g.visible = !(v.bool("hidden") ?? false)
        g.opacity = v.number("opacity") ?? 1
        g.blend = v.blend
        g.individual = v["lighting"] as? String != "combined"
        switch v["specular"] {
        case let s as String: g.specular = s == "inside" ? .inside : s == "outside" ? .outside : .automatic
        case let b as NSNumber: g.specular = b.boolValue ? .automatic : .off
        default: break
        }
        g.blur = v.number("blur-material") ?? 0
        if let r = v.object("refractivity"), (r["enabled"] as? NSNumber)?.boolValue == true {
            g.refraction = number(r["strength"]) ?? 0
            g.depth = number(r["depth"]) ?? 0
        }
        if let t = v.object("translucency") { g.translucency = (t["enabled"] as? NSNumber)?.boolValue == false ? 0 : number(t["value"]) ?? 0.3 }
        if let s = v.object("shadow") {
            g.shadow = ["layer-color": .layerColor, "none": Shadow.none][s["kind"] as? String ?? ""] ?? .neutral
            g.shadowOpacity = number(s["opacity"]) ?? 0.5
        }
        (g.offset, g.scale) = v.place
        g.ownDark = v.ownDark
        g.layers = (o["layers"] as? [[String: Any]] ?? []).reversed().map { o in
            let v = Values(o, a)
            var l = Layer()
            let file = v["image-name"] as? String
            l.name = o["name"] as? String ?? file ?? ""
            l.image = file.map(assets.appendingPathComponent)
            l.visible = !(v.bool("hidden") ?? false)
            l.opacity = v.number("opacity") ?? 1
            l.blend = v.blend
            l.fill = v["fill"].map(fill) ?? .artwork
            l.glass = v.bool("glass") ?? true
            (l.offset, l.scale) = v.place
            l.ownDark = v.ownDark
            return l
        }
        return g
    }

    fileprivate static func number(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }

    private static func fill(_ v: Any) -> Fill {
        if let s = v as? String { return ["system-light": .systemLight, "system-dark": .systemDark, "none": Fill.none][s] ?? .artwork }
        guard let o = v as? [String: Any] else { return .artwork }
        if let c = (o["solid"] as? String).flatMap(Colors.parse) { return .solid(c) }
        if let c = (o["automatic-gradient"] as? String).flatMap(Colors.parse) { return .automaticGradient(c) }
        if let stops = o["linear-gradient"] as? [String], stops.count > 1, let a = Colors.parse(stops[0]), let b = Colors.parse(stops[stops.count - 1]) {
            let axis = o["orientation"] as? [String: Any]
            func point(_ k: String, _ y: Double) -> CGPoint { let p = axis?[k] as? [String: Any]; return CGPoint(x: number(p?["x"]) ?? 0.5, y: number(p?["y"]) ?? y) }
            return .gradient(a, b, start: point("start", 0), stop: point("stop", 1))
        }
        return .artwork
    }
}

enum Colors {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static let P3 = CGColorSpace(name: CGColorSpace.displayP3)!
    static let extendedSRGB = CGColorSpace(name: CGColorSpace.extendedSRGB)!
    static let extendedP3 = CGColorSpace(name: CGColorSpace.extendedDisplayP3)!

    static func convert(_ c: RGBA, from: CGColorSpace, to: CGColorSpace) -> RGBA {
        guard let k = CGColor(colorSpace: from, components: [c.r, c.g, c.b, 1])?.converted(to: to, intent: .defaultIntent, options: nil)?.components, k.count >= 3 else { return c }
        return RGBA(k[0], k[1], k[2], c.a)
    }

    /// "display-p3:1.00000,0.50000,0.00000,1.00000", as icon.json writes colours.
    static func parse(_ s: String) -> RGBA? {
        let parts = s.split(separator: ":"), v = (parts.last ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "gray", "extended-gray": return v.count >= 1 ? RGBA(v[0], v[0], v[0], v.count > 1 ? v[1] : 1) : nil
        case "display-p3", "extended-display-p3": return v.count >= 3 ? convert(RGBA(v[0], v[1], v[2], v.count > 3 ? v[3] : 1), from: extendedP3, to: extendedSRGB) : nil
        default: return v.count >= 3 ? RGBA(v[0], v[1], v[2], v.count > 3 ? v[3] : 1) : nil
        }
    }

    /// Between a coded sRGB value and its light.
    static func light(_ v: Double) -> Double { abs(v) <= 0.04045 ? v / 12.92 : (v < 0 ? -1 : 1) * pow((abs(v) + 0.055) / 1.055, 2.4) }
    static func coded(_ v: Double) -> Double { abs(v) <= 0.0031308 ? v * 12.92 : (v < 0 ? -1 : 1) * (1.055 * pow(abs(v), 1 / 2.4) - 0.055) }

    /// The grey a fill has in Clear and Tinted: its luma in Display P3 (artwork's own colours take theirs in sRGB).
    static func grey(_ c: RGBA) -> RGBA { let k = convert(c, from: extendedSRGB, to: extendedP3), y = 0.2126 * k.r + 0.7152 * k.g + 0.0722 * k.b; return RGBA(y, y, y, c.a) }

    /// HSL lightness in Display P3.
    static func lightness(_ c: RGBA) -> Double { let k = convert(c, from: extendedSRGB, to: extendedP3); return (max(k.r, k.g, k.b) + min(k.r, k.g, k.b)) / 2 }
}
