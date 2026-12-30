import Foundation

/// The numbers the drawing goes by. Those that change with the icon's size are in `edges` and `rim`. Lengths are in canvas units (1024 a side). They were
/// measured on finished pictures; a port to another platform takes them from here.
public enum Look {
    /// How much a glass group lets through, from its top to its bottom (33 places), for translucency 0, 0.1 … 1.
    static let translucency: [[Float]] = [
        [0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000, 0.0000],
        [0.0000, 0.0000, 0.0000, 0.0000, 0.0005, 0.0005, 0.0010, 0.0015, 0.0020, 0.0024, 0.0029, 0.0034, 0.0039, 0.0044, 0.0054, 0.0063, 0.0073, 0.0083, 0.0093, 0.0103, 0.0112, 0.0122, 0.0137, 0.0149, 0.0161, 0.0171, 0.0186, 0.0200, 0.0215, 0.0234, 0.0249, 0.0269, 0.0278],
        [0.0000, 0.0000, 0.0005, 0.0010, 0.0020, 0.0029, 0.0039, 0.0054, 0.0073, 0.0093, 0.0112, 0.0137, 0.0161, 0.0186, 0.0215, 0.0244, 0.0278, 0.0312, 0.0352, 0.0391, 0.0430, 0.0474, 0.0518, 0.0562, 0.0605, 0.0654, 0.0708, 0.0759, 0.0811, 0.0879, 0.0923, 0.0996, 0.1040],
        [0.0000, 0.0002, 0.0010, 0.0020, 0.0039, 0.0063, 0.0093, 0.0125, 0.0161, 0.0203, 0.0249, 0.0298, 0.0352, 0.0410, 0.0474, 0.0537, 0.0605, 0.0679, 0.0757, 0.0837, 0.0923, 0.1008, 0.1099, 0.1191, 0.1289, 0.1389, 0.1494, 0.1599, 0.1704, 0.1843, 0.1929, 0.2073, 0.2158],
        [0.0000, 0.0005, 0.0020, 0.0044, 0.0073, 0.0112, 0.0161, 0.0215, 0.0278, 0.0352, 0.0430, 0.0515, 0.0605, 0.0706, 0.0811, 0.0923, 0.1040, 0.1162, 0.1289, 0.1423, 0.1562, 0.1707, 0.1851, 0.2004, 0.2161, 0.2317, 0.2480, 0.2649, 0.2817, 0.3035, 0.3167, 0.3386, 0.3521],
        [0.0000, 0.0010, 0.0029, 0.0063, 0.0112, 0.0176, 0.0249, 0.0334, 0.0430, 0.0537, 0.0654, 0.0784, 0.0923, 0.1072, 0.1226, 0.1389, 0.1562, 0.1741, 0.1929, 0.2122, 0.2319, 0.2524, 0.2734, 0.2947, 0.3164, 0.3384, 0.3608, 0.3835, 0.4067, 0.4355, 0.4534, 0.4824, 0.5000],
        [0.0000, 0.0010, 0.0039, 0.0090, 0.0161, 0.0249, 0.0352, 0.0471, 0.0605, 0.0759, 0.0923, 0.1101, 0.1289, 0.1492, 0.1704, 0.1926, 0.2158, 0.2397, 0.2646, 0.2903, 0.3164, 0.3430, 0.3701, 0.3975, 0.4253, 0.4534, 0.4814, 0.5094, 0.5374, 0.5723, 0.5935, 0.6274, 0.6479],
        [0.0000, 0.0015, 0.0054, 0.0122, 0.0215, 0.0334, 0.0474, 0.0632, 0.0811, 0.1008, 0.1226, 0.1458, 0.1704, 0.1968, 0.2241, 0.2524, 0.2817, 0.3120, 0.3433, 0.3750, 0.4067, 0.4390, 0.4717, 0.5045, 0.5374, 0.5701, 0.6025, 0.6345, 0.6660, 0.7042, 0.7271, 0.7628, 0.7841],
        [0.0000, 0.0020, 0.0073, 0.0159, 0.0278, 0.0427, 0.0605, 0.0811, 0.1040, 0.1292, 0.1562, 0.1851, 0.2158, 0.2480, 0.2817, 0.3164, 0.3521, 0.3884, 0.4253, 0.4626, 0.5000, 0.5375, 0.5747, 0.6116, 0.6479, 0.6836, 0.7183, 0.7518, 0.7841, 0.8218, 0.8440, 0.8769, 0.8960],
        [0.0000, 0.0024, 0.0093, 0.0203, 0.0352, 0.0537, 0.0757, 0.1008, 0.1289, 0.1597, 0.1929, 0.2278, 0.2646, 0.3032, 0.3433, 0.3840, 0.4253, 0.4670, 0.5093, 0.5514, 0.5933, 0.6344, 0.6748, 0.7140, 0.7518, 0.7879, 0.8221, 0.8541, 0.8837, 0.9161, 0.9346, 0.9587, 0.9720],
        [0.0000, 0.0029, 0.0112, 0.0247, 0.0430, 0.0657, 0.0923, 0.1226, 0.1562, 0.1929, 0.2319, 0.2732, 0.3164, 0.3611, 0.4067, 0.4534, 0.5001, 0.5469, 0.5933, 0.6389, 0.6836, 0.7268, 0.7681, 0.8072, 0.8438, 0.8774, 0.9077, 0.9344, 0.9570, 0.9780, 0.9888, 0.9971, 1.0000],
    ]

    /// The row for a translucency in between.
    static func fade(_ t: Double) -> [Float] {
        let x = min(max(t, 0), 1) * 10, i = min(Int(x), 9), f = Float(x - Double(i))
        return zip(translucency[i], translucency[i + 1]).map { $0 + ($1 - $0) * f }
    }

    static let cornerRadius = 266.24
    /// The background's gradient runs between these distances from the top and the bottom.
    static let backgroundInset = 102.4
    static let shadowOffset = 32.0, shadowSigma = 0.3 * blur, shadowRing = 16.0
    /// Shadows lie this many pixels higher than that, at every size.
    static let shadowLift = 0.4
    /// How far light reaches inwards from the icon's own edge.
    static let rimReach = 44.0
    /// The light on the edges of a layer's glass, which goes by the icon's size in pixels: the sharp light and the dark edge reach in by
    /// `sharp` (at least a pixel), the soft light by `soft` (at least four). `bright`, `dark` and `band`: how strong the sharp light, the
    /// dark edge and the dark band around the glass are; `spread`: the cosine of the angle the dark ones end at. `line`: the width in
    /// pixels of the thin line around the icon.
    struct Edges { var sharp = 4.0, soft = 16.0, bright = 1.0, dark = 1.0, band = 0.9, spread = 0.0, line = 4.0 / 3 }
    static func edges(_ pixels: Int) -> Edges {
        switch pixels {
        case 256...: Edges()
        case 60...: Edges(sharp: 6, soft: 24, line: 1)
        case 25...: Edges(sharp: 6, soft: 24, dark: 0.2, band: 0.2, spread: -1, line: 2.0 / 3)
        default: Edges(sharp: 6, soft: 24, bright: 0.3, dark: 0.2, band: 0.2, spread: -1, line: 2.0 / 3)
        }
    }
    /// The same on the icon's own edge in Clear and Tinted: the sharp light, the soft one, and the dark one with how far it reaches in.
    static func rim(_ look: Appearance, _ pixels: Int) -> (sharp: Double, soft: Double, dark: Double, darkReach: Double) {
        let large = pixels >= 256, reach = (25..<256).contains(pixels) ? 8.0 : 9
        return look == .tintedDark ? (large ? 0.6 : 0.7, large ? 0.25 : 0.3, large ? 0.25 : 0, reach) : (1.25, 0.5, large ? 0.25 : pixels < 25 ? 0 : 0.1, reach)
    }
    /// Blur at strength 1 (sigma), and the sigmas it ends at. With refraction it leaves out this much along the glass's edge.
    static let blur = 61.4, blurReach = 2.35, blurInset = 6.0
    /// Refraction at strength 1 bends by this at the edge: less inwards as a quarter circle falls, down to 0 at `bendReach`.
    static let bend = 640.0
    static func bendReach(_ depth: Double) -> Double { 12.8 + 243.2 * depth }
    /// How much of its shadow a glass that blends normally takes on itself, from this translucency on (less below it).
    static let neutralOver = 0.2, colorOver = 0.5, overFull = 0.3
    /// Shadows in a layer's colour are multiplied onto what they fall on, but laid over it where the icon's background is this dark (its lightness).
    static let darkGround = 0.2005
    static let neutralShadow = 0.375, colorShadow = 0.75, colorShadowBrightness = 0.75

    // ---- Generation 26 (all else above is 27's; what the two share is only there).

    /// Its shadows are whole, not rings, and lie to the lower right whatever the light, as far down as to the right. They take away from what
    /// they fall on: at full strength this much of what their colour isn't.
    static let oldShadowOffset = 16.0, oldShadowSigma = 21.2, oldShadowReach = 2.48, oldNeutralShadow = 0.1, oldColorShadow = 0.5
    /// How far the light in a layer's glass reaches in from its edge, and how far its glass lets through something else there than further in.
    static let oldGlow = 130.0, oldClearEdge = 27.5
    /// Its light on edges goes by the size the icon is shown at, in points. `reach`: how far the icon's rim reaches in; `all`, `toward` and
    /// `away`: how strong it is all around, and how much more where it faces the light and where it faces away; `inDark`: these three in Dark,
    /// Clear Dark and Tinted Dark. `band`, `onPale`: the highlights in glass, and on a pale background.
    /// In Settings (`IconDocument.isInSettings`) highlights lie in the same place on every background, `oldPale` as strong on a pale one, and
    /// there is a thin line around the icon, `line` points wide.
    struct OldEdges {
        var reach = 22.0, all = 0.079, toward = 0.584, away = 0.388, inDark = (all: 0.049, toward: 0.408, away: 0.251), line = 4.0 / 3
        var band = OldBand(from: 6, to: 18, glow: 0.081, facing: 0.3, fall: 0.79), onPale = OldBand(from: 6, to: 18, glow: 0.05, facing: 0.186, fall: 0.79)
    }
    /// Highlights in glass: where they begin and end, how strong they are all around, how much more facing the light, and how much of that is
    /// gone at their end.
    struct OldBand { var from, to, glow, facing, fall: Double }
    static func oldEdges(_ points: Double) -> OldEdges {
        switch points {
        case 128...: OldEdges()
        case 60...: OldEdges(line: 1, band: OldBand(from: 0, to: 12, glow: 0.0517, facing: 0.18, fall: 0), onPale: OldBand(from: 8.2, to: 17.5, glow: 0.06, facing: 0.232, fall: 0.7))
        case 25...: OldEdges(reach: 30, all: 0.0595, toward: 0.492, away: 0.295, inDark: (0.04, 0.309, 0.202), line: 2.0 / 3,
                             band: OldBand(from: 2, to: 12, glow: 0.0517, facing: 0.2, fall: 0), onPale: OldBand(from: 9.7, to: 23.4, glow: 0.0326, facing: 0.164, fall: 0.74))
        default: OldEdges(reach: 39, all: 0.0395, toward: 0.4, away: 0.256, inDark: (0.03, 0.207, 0.154), line: 2.0 / 3,
                          band: OldBand(from: 3.2, to: 13.1, glow: 0.0316, facing: 0.2, fall: 0), onPale: OldBand(from: 9.8, to: 20.5, glow: 0.023, facing: 0.13, fall: 0.68))
        }
    }
    /// A background is pale if it has a colour this light.
    static let oldPale = 0.62, oldPaleGround = 0.99
    /// The thin line around the icon: so much black on a pale background, so much white on one whose colours are all darker than that, else none.
    static let oldBlackLine = 0.12, oldWhiteLine = 0.15, oldDarkGround = 0.196
    /// The brightest highlights, where white is 1. (1.896 in the system's pictures of 17 icons.)
    static let oldHeadroom = 1.9
    /// A light on what Clear and Tinted lie on, which fades from this at the top to 0.
    static func oldPlateLight(_ a: Appearance) -> Double { a == .clearLight ? 0.1 : a == .clearDark ? 0.12 : 0.15 }

    // ---- Clear and Tinted

    /// How white a white layer's veil is. Tinted Dark has none, but a light on its plate that fades from this at the top to 0.
    static let veil = 0.8506, tintedDarkLight = 0.15
    /// Their plate over a background picture, in shares of the icon's side: how far it bends at the edge and how far in, and its blur. The
    /// result is softened once more, by as many pixels at every size.
    static let paneBend = 0.28, paneReach = 0.11, paneBlur = 0.0058, paneSoftness = 2.1
    /// The glass below them on the Home Screen of generation 26, in points: there it is as thick on icons of every size. Its blur is two in one: a
    /// share of it (`oldPaneSharp`) is narrow (`oldPaneCore`). `oldPaneCorner`: how round its corners are for the way it bends, in radii of the icon's.
    static let oldPaneBend = 41.5, oldPaneReach = 10.0, oldPaneCorner = 1.529, oldPaneBlur = 3.1, oldPaneSharp = 0.35, oldPaneCore = 1.1
    /// About the largest an icon is there, in points. Larger ones have the glass of one of this size, enlarged: else it would hardly bend anything.
    static let oldLargest = 84.0
    /// The dark line around their glass where it lies over a picture: how many points wide it is, for icons of every size.
    static let line = 0.5
    /// What the line makes of the picture behind it, coded in Display P3 (`c`; `y`: its luma): (k0 c + k1 y + k2)(k3 c + k4 y + k5), neither
    /// factor below 0, the second at most k6.
    static func lineColor(_ a: Appearance) -> [Float] {
        switch a {
        case .clearDark, .tintedDark: [1.001, -0.667, 0.048, 0.380, -0.275, 0.115, 0.700]
        case .tintedLight: [0.683, 0.309, 0, 0.883, -0.287, 0.105, 1.075]
        default: [0.725, 0.387, -0.081, 0.957, -0.779, 0.274, 0.919]
        }
    }
    /// Icon Composer's own tint: halfway from blue to purple, five eighths strong.
    public static let tint = RGBA(0.38998, 0.12162, 0.97555, 0.625)

    /// The plate Icon Composer shows Clear and Tinted on, in sRGB, and the tint for grey 1 (Tinted Dark), in Display P3.
    static func plate(_ a: Appearance, tint: RGBA) -> (SIMD3<Float>, SIMD3<Float>) {
        let t = Colors.convert(tint, from: Colors.extendedSRGB, to: Colors.extendedP3), c = SIMD3(t.r, t.g, t.b)
        let y = 0.2126 * t.r + 0.7152 * t.g + 0.0722 * t.b, weak = SIMD3(repeating: y) + (c - y) * tint.a
        func grey(_ v: Double) -> SIMD3<Float> { SIMD3(repeating: Float(v)) }
        switch a {
        case .tintedLight:   // nine tenths of the tint's strength, mixed as light
            let k = 0.9 * tint.a, g = Colors.light(0.5)
            func mix(_ v: Double) -> Double { Colors.coded(g + (Colors.light(v) - g) * k) }
            let p = Colors.convert(RGBA(mix(c.x), mix(c.y), mix(c.z)), from: Colors.extendedP3, to: Colors.extendedSRGB)
            return (SIMD3(Float(p.r), Float(p.g), Float(p.b)), grey(1))
        case .tintedDark: return (grey(0.1), SIMD3(Float(weak.x), Float(weak.y), Float(weak.z)))
        case .clearDark: return (grey(0.17), grey(1))
        default: return (grey(0.5), grey(1))
        }
    }

    /// The tint of that glass, weakened by its alpha, in sRGB.
    static func oldPaneTint(_ t: RGBA) -> SIMD3<Float> {
        let c = SIMD3(t.r, t.g, t.b), y = 0.2126 * t.r + 0.7152 * t.g + 0.0722 * t.b
        return SIMD3<Float>(SIMD3(repeating: y) + (c - y) * t.a)
    }

    // ---- For ports

    private struct Step: Encodable { var from: Int, sharp, soft, bright, dark, band, spread, line: Double }
    private struct RimStep: Encodable { var from: Int, sharp, soft, dark, darkReach: Double }
    /// The point size of a symbol on an icon of side 1, by the width and the height it has at a point size of 1. (Apple's designers set it by hand
    /// for some 650 symbols. This is close to that and to how the system sizes the others.)
    static func symbolSize(_ w: Double, _ h: Double) -> Double { min(0.66, 0.64 * pow(max(w, h, 0.01), -0.52)) }
    /// How much of an icon the page of an SVG takes in place of a symbol: with it, what is on the usual pages of icon sets, their margins
    /// left out, is about as large as Apple's symbols are.
    static let page = 0.73
    /// An icon changes with its side in points: up to the first and the second its symbol is larger, below the third it has no highlights and is
    /// less translucent.
    static let symbolSteps = [20.0, 26, 48]
    static func symbolGrowth(_ side: Double) -> Double { side <= symbolSteps[0] ? 1.15 : side <= symbolSteps[1] ? 1.05 : 1 }
    /// How far a symbol is moved back, whose middle lies this far from its visual centre (0: across, 1: down).
    static func symbolShift(_ off: Double, _ way: Int) -> Double { off == 0 ? 0 : -(way == 0 ? 0.65 : 0.85) * max(abs(off) - 0.032, 0) * (off < 0 ? -1 : 1) }
    private struct Plate: Encodable { var plate, tint: [Float] }
    /// Generation 26's. Its edges go by points; `band` and `onPale`: from, to, glow, facing and fall, in this order.
    private struct Old: Encodable { var numbers: [String: Double], edges: [OldStep], plateLight: [String: Double] }
    /// Icons in Settings: `numbers` has the light on them in generation 26, too; `growth`: how much larger the symbol is up to these sides in points.
    private struct Symbols: Encodable { var numbers: [String: Double], growth: [[Double]], colors: [String: [[Double]]] }
    private struct OldStep: Encodable {
        var from: Int, line: Double, reach: Double, rim, rimInDark, band, onPale: [Double]   // (the rims: all around, toward the light and away from it)
        init(_ from: Int) {
            func row(_ b: OldBand) -> [Double] { [b.from, b.to, b.glow, b.facing, b.fall] }
            let e = Look.oldEdges(Double(from)); self.from = from
            line = e.line; reach = e.reach; rim = [e.all, e.toward, e.away]; rimInDark = [e.inDark.all, e.inDark.toward, e.inDark.away]; band = row(e.band); onPale = row(e.onPale)
        }
    }
    private struct Table: Encodable {
        var translucency: [[Float]], numbers: [String: Double], edges: [Step], rim: [String: [RimStep]], plate: [String: Plate], lineColor: [String: [Float]], tint: [Double], old: Old, symbols: Symbols
    }
    /// All of this as JSON (`look.json` in the repository). What goes by the icon's size has a row for each step, from this many pixels on (`old`: points).
    public static func json() throws -> Data {
        let steps = [256, 60, 25, 0], mono = Appearance.allCases.filter(\.isMono)
        let table = Table(
            translucency: translucency,
            numbers: ["cornerRadius": cornerRadius, "backgroundInset": backgroundInset, "shadowOffset": shadowOffset, "shadowSigma": shadowSigma, "shadowRing": shadowRing, "shadowLift": shadowLift,
                      "rimReach": rimReach, "blur": blur, "blurReach": blurReach, "blurInset": blurInset, "bend": bend, "bendReachAtDepth0": bendReach(0), "bendReachAtDepth1": bendReach(1),
                      "neutralOver": neutralOver, "colorOver": colorOver, "overFull": overFull, "darkGround": darkGround,
                      "neutralShadow": neutralShadow, "colorShadow": colorShadow, "colorShadowBrightness": colorShadowBrightness,
                      "veil": veil, "tintedDarkLight": tintedDarkLight, "paneBend": paneBend, "paneReach": paneReach, "paneBlur": paneBlur, "paneSoftness": paneSoftness, "line": line],
            edges: steps.map { let e = edges($0); return Step(from: $0, sharp: e.sharp, soft: e.soft, bright: e.bright, dark: e.dark, band: e.band, spread: e.spread, line: e.line) },
            rim: Dictionary(uniqueKeysWithValues: mono.map { a in (a.rawValue, steps.map { let r = rim(a, $0); return RimStep(from: $0, sharp: r.sharp, soft: r.soft, dark: r.dark, darkReach: r.darkReach) }) }),
            plate: Dictionary(uniqueKeysWithValues: mono.map { a in let p = plate(a, tint: tint); return (a.rawValue, Plate(plate: [p.0.x, p.0.y, p.0.z], tint: [p.1.x, p.1.y, p.1.z])) }),
            lineColor: Dictionary(uniqueKeysWithValues: mono.map { ($0.rawValue, lineColor($0)) }),
            tint: [tint.r, tint.g, tint.b, tint.a],
            old: Old(
                numbers: ["shadowOffset": oldShadowOffset, "shadowSigma": oldShadowSigma, "shadowReach": oldShadowReach, "neutralShadow": oldNeutralShadow, "colorShadow": oldColorShadow,
                          "glow": oldGlow, "clearEdge": oldClearEdge, "paleGround": oldPaleGround, "paneBend": oldPaneBend, "paneReach": oldPaneReach, "paneCorner": oldPaneCorner,
                          "paneBlur": oldPaneBlur, "paneSharp": oldPaneSharp, "paneCore": oldPaneCore, "largest": oldLargest],
                edges: [128, 60, 25, 0].map(OldStep.init),
                plateLight: Dictionary(uniqueKeysWithValues: mono.map { ($0.rawValue, oldPlateLight($0)) })),
            symbols: Symbols(
                numbers: ["page": page, "plainBelow": symbolSteps[2], "oldPale": oldPale, "oldBlackLine": oldBlackLine, "oldWhiteLine": oldWhiteLine, "oldDarkGround": oldDarkGround],
                growth: symbolSteps.prefix(2).map { [$0, symbolGrowth($0)] },
                colors: Dictionary(uniqueKeysWithValues: IconColor.presets.map { ($0.name, [$0.color.light, $0.color.dark].map { c in [c.r, c.g, c.b].map { ($0 * 255).rounded() } }) })))
        let coder = JSONEncoder()
        coder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // (Rows of numbers on one line.)
        let rows = String(decoding: try coder.encode(table), as: UTF8.self).replacing(#/\[\s+(-?[0-9][-0-9.,e\s]*?)\s+\]/#) { "[" + $0.1.split(whereSeparator: \.isWhitespace).joined(separator: " ") + "]" }
        return Data((rows + "\n").utf8)
    }
}
