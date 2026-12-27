import CoreGraphics
import Foundation
import Metal
import QuartzCore
import SwiftUI

/// Draws an Icon Composer document with Metal, from public API only.
public final class IconRenderer {
    public enum Failure: Error { case noMetal, noMemory }
    /// What Clear and Tinted lie on (Default and Dark have a background of their own).
    public enum Behind {
        /// The plate Icon Composer exports them on, one colour each.
        case plate
        /// Glass over this picture, which covers the icon's square.
        case picture(CGImage)
        /// Nothing: the artwork alone, to lay over the system's own Liquid Glass.
        case nothing
    }
    /// The parts of an icon that stay the same whatever the light, the tint and what is behind it. With them it is drawn again in a
    /// fraction of the time: for an icon that moves, not for one that stands still (at 512 px they take some 35 MB).
    public final class Prepared: @unchecked Sendable {   // (nothing in it changes)
        public let document: IconDocument, pixels: Int, scale: Double
        fileprivate let plate: MTLTexture, line: MTLTexture?, frame: Glasses, groups: [Parts?]
        /// What it takes, in bytes.
        var size: Int { ([plate] + [line].compactMap { $0 } + frame.all + groups.compactMap { $0 }.flatMap { [$0.fills, $0.shadow] + [$0.deep].compactMap { $0 } + $0.glass.flatMap(\.all) }).reduce(0) { $0 + $1.allocatedSize } }
        fileprivate init(_ d: IconDocument, _ n: Int, _ scale: Double, _ plate: MTLTexture, _ line: MTLTexture?, _ frame: Glasses, _ groups: [Parts?]) { document = d; pixels = n; self.scale = scale; self.plate = plate; self.line = line; self.frame = frame; self.groups = groups }
    }
    /// A shape, where each pixel's nearest outline point lies, and for glass that bends the way out of it at each pixel.
    struct Glasses { var shape: MTLTexture, field: MTLTexture, ways: MTLTexture? = nil; var all: [MTLTexture] { [shape, field] + [ways].compactMap { $0 } } }
    /// A group: its layers' fills and its shadow, its glass, and how it is laid on the picture below.
    /// `hides`: whether it covers generation 26's line around the icon.
    fileprivate struct Parts { var fills: MTLTexture, shadow: MTLTexture, glass: [Glasses], end: Whole, fade: [Float], deep: MTLTexture? = nil, hides = false }

    let device: MTLDevice, queue: MTLCommandQueue, kernels: Kernels
    /// Textures to use again: `written` ones the CPU fills, before the GPU has run anything of a picture; so they are kept apart.
    private var pool: [MTLTexture] = [], written: [MTLTexture] = []
    /// An empty one to start from.
    private var nothing: MTLTexture?
    /// The size of what is kept to use again.
    private(set) var n = 0

    public init() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw Failure.noMetal }
        device = d; queue = q
        kernels = Kernels(try Self.library(d))
        try kernels.ready(kernels.names.subtracting(IconStack.steps).subtracting(IconStack.oldSteps).subtracting(kernels.old))
    }

    /// One more like `other`, to draw at the same time: it takes only its own textures.
    init(like other: IconRenderer) { device = other.device; queue = other.queue; kernels = other.kernels }

    /// The steps on the GPU, each made for it when it is first needed: those of `IconStack` don't keep a flat icon waiting.
    final class Kernels: @unchecked Sendable {
        let names: Set<String>, old: Set<String>   // (old: what only generation 26 takes for a flat icon)
        private let library: MTLLibrary, lock = NSLock()
        private var made: [String: MTLComputePipelineState] = [:]
        init(_ l: MTLLibrary) { library = l; names = Set(l.functionNames); old = names.filter { $0.hasSuffix("Old") }.subtracting(IconStack.oldSteps) }
        subscript(name: String) -> MTLComputePipelineState? { lock.withLock { made[name] } }
        func ready(_ some: Set<String>) throws {
            let new = lock.withLock { some.filter { made[$0] == nil } }.sorted()
            DispatchQueue.concurrentPerform(iterations: new.count) { i in
                guard let k = library.makeFunction(name: new[i]).flatMap({ try? library.device.makeComputePipelineState(function: $0) }) else { return }
                lock.withLock { made[new[i]] = k }
            }
            guard lock.withLock({ some.allSatisfy { made[$0] != nil } }) else { throw Failure.noMetal }
        }
    }

    /// The shaders are compiled along with the app. A toolchain that only copies them leaves that to be done here: half a second.
    private static func library(_ d: MTLDevice) throws -> MTLLibrary {
        if let l = try? d.makeDefaultLibrary(bundle: .module) { return l }
        guard let text = Bundle.module.url(forResource: "Shaders", withExtension: "metal") else { throw Failure.noMetal }
        return try d.makeLibrary(source: String(contentsOf: text, encoding: .utf8), options: nil)
    }

    /// What of a document isn't drawn yet.
    public static func missing(in d: IconDocument) -> [String] {
        guard d.generation != .ios26 else { return [] }
        let g = d.groups.filter { g in g.visible && !g.individual && g.layers.filter { $0.visible && $0.glass }.count > 1 }
        return g.contains { $0.layers.allSatisfy { !$0.isVector } } ? ["combined pictures"] : []
    }

    /// The icon, `pixels` a side, cut to its shape. `light`: where the light comes from, in radians clockwise from the top; nil: as its
    /// `generation` has it in the place the document names (`place`), or in Settings for a `SymbolIcon`. `scale`: how many pixels a point has where
    /// it is shown. Small icons have other light on their edges; in generation 26 that goes by their size in points (in 27, so far, by their pixels
    /// alone), and so does the glass on the Home Screen.
    /// `tint`: Tinted's colour, its alpha how strong it is. `behind`: what Clear and Tinted lie on.
    public func render(_ doc: IconDocument, pixels: Int, scale: Double = 1, light: Double? = nil, tint: RGBA = Look.tint, behind: Behind = .plate) throws -> CGImage {
        try draw(doc, nil, try Steps(self, pixels, doc.generation, scale), light ?? doc.light, tint, behind)
    }

    /// Makes an icon ready to be drawn again and again, under a turning light or over a moving background.
    public func prepare(_ doc: IconDocument, pixels: Int, scale: Double = 1) throws -> Prepared {
        let s = try Steps(self, pixels, doc.generation, scale), plate = try plate(doc, s), line = try line(doc, s), groups = try doc.groups.map { try parts($0, of: doc, s) }, frame = try frame(doc, s)
        s.hold([plate, frame.shape, frame.field] + [line].compactMap { $0 } + groups.compactMap { $0 }.flatMap { p in [p.fills, p.shadow] + [p.deep].compactMap { $0 } + p.glass.flatMap(\.all) })
        try s.finish()
        return Prepared(doc, pixels, scale, plate, line, frame, groups)
    }

    public func render(_ icon: Prepared, light: Double? = nil, tint: RGBA = Look.tint, behind: Behind = .plate) throws -> CGImage {
        try draw(icon.document, icon, try Steps(self, icon.pixels, icon.document.generation, icon.scale), light ?? icon.document.light, tint, behind)
    }

    /// Gives back the memory kept for the next picture (some 40 MB after one of 512 px).
    public func clear() { pool = []; written = []; nothing = nil; n = 0 }

    /// What the groups lie on: the background; a clear canvas in Clear and Tinted.
    func plate(_ doc: IconDocument, _ s: Steps) throws -> MTLTexture {
        guard let c = Artwork.canvas(n) else { throw Failure.noMemory }
        let whole = CGRect(x: 0, y: 0, width: IconDocument.canvas, height: IconDocument.canvas).insetBy(dx: 0, dy: Look.backgroundInset)
        // (The canvas is a veil in Clear and Tinted Light; in Tinted Dark a grey, to be tinted, with a light from the top under it.)
        // Generation 26 has no veil: the canvas is always such a grey, for the plate's colour (0) to white (1).
        let old = doc.generation == .ios26, l = old ? Look.oldPlateLight(doc.appearance) : Look.tintedDarkLight
        let colors = doc.appearance.isMono ? (old || doc.appearance == .tintedDark ? (RGBA(l, l, l), RGBA(0, 0, 0)) : nil) : doc.background.colors(doc.generation)
        let (from, to) = doc.appearance.isMono ? (0, 1) : doc.background.span(doc.generation)
        if let (a, b) = colors { Artwork.paint(c, a, b, whole, CGPoint(x: 0.5, y: from), CGPoint(x: 0.5, y: to), Double(s.unit), eased: false) }
        return try s.upload(c)
    }
    /// The thin line around the icon in generation 26's Settings, black on a pale background and white on a dark one. nil: it has none.
    func line(_ doc: IconDocument, _ s: Steps) throws -> MTLTexture? {
        guard doc.generation == .ios26, doc.isInSettings, let light = Self.lightest(doc), light >= Look.oldPaleGround || light < Look.oldDarkGround else { return nil }
        guard let c = Artwork.canvas(n) else { throw Failure.noMemory }
        let pale = light >= Look.oldPaleGround, tone: CGFloat = pale ? 0 : 1
        c.addPath(outline(s))
        c.setStrokeColor(CGColor(srgbRed: tone, green: tone, blue: tone, alpha: pale ? Look.oldBlackLine : Look.oldWhiteLine))
        c.setLineWidth(2 * Look.oldEdges(s.points).line * s.scale)   // (half of it lies outside)
        c.strokePath()
        return try s.upload(c)
    }
    private func outline(_ s: Steps) -> CGPath { Path(roundedRect: CGRect(x: 0, y: 0, width: n, height: n), cornerRadius: Look.cornerRadius * Double(s.unit), style: .continuous).cgPath }

    /// The icon's own shape.
    func frame(_ doc: IconDocument, _ s: Steps) throws -> Glasses {
        guard let c = Artwork.canvas(n) else { throw Failure.noMemory }
        c.addPath(outline(s))
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fillPath()
        let shape = try s.upload(c)
        return Glasses(shape: shape, field: try s.field(shape, ends: .zero, within: doc.appearance.isMono ? max(Look.paneReach * IconDocument.canvas, Look.rimReach) : Look.rimReach))
    }

    /// nil: nothing to draw.
    private func parts(_ g: IconDocument.Group, of doc: IconDocument, _ s: Steps) throws -> Parts? {
        guard g.visible, g.opacity > 0 else { return nil }
        let look = doc.appearance, mono = look.isMono, unit = s.unit, old = doc.generation == .ios26
        let layers = Self.artwork(g, n, grey: mono, look: doc.generation)
        guard !layers.isEmpty else { return nil }
        var fills = s.nothing, pieces: [(shape: MTLTexture, art: MTLTexture, opacity: Double, ends: SIMD4<Float>, drawn: Bool)] = []
        for (l, art) in layers {
            let a = try s.upload(art.context)
            var piece = Piece(opacity: Float(l.opacity), mode: Int32(l.blend.rawValue), grey: mono ? 1 : 0, masked: !l.isVector && l.fill != .artwork ? 1 : 0)
            try s.redraw(&fills) { s.run("addLayer", [a, $0, $1], &piece) }
            if l.glass { pieces.append((try art.shape.map(s.upload) ?? a, try (old ? nil : art.caster).map(s.upload) ?? a, l.opacity, art.ends, l.isVector)) }
        }
        // Combined: all of the group's glass is one piece. (Of pictures alone the system takes the lowest. In generation 26 it makes no difference.)
        if !g.individual, !old, pieces.count > 1 {
            var one = pieces[0].shape, caster = s.nothing
            if g.layers.contains(where: { $0.visible && $0.glass && $0.isVector }) {
                for p in pieces.dropFirst() { try s.redraw(&one) { s.run("join", [p.shape, $0, $1]) } }
            }
            for p in pieces { var plain = Piece(opacity: 1, mode: 0, grey: 0, masked: 0); try s.redraw(&caster) { s.run("addLayer", [p.art, $0, $1], &plain) } }
            pieces = [(one, caster, pieces.map(\.opacity).max()!, pieces.dropFirst().reduce(pieces[0].ends) { pointwiseMax($0, $1.ends) }, pieces.allSatisfy(\.drawn))]
        }

        var glass: [Glasses] = [], deep = s.nothing, shadow = s.nothing
        for p in pieces {
            let made = try piece(p.shape, p.ends, p.drawn, g, s, old: old)
            if old ? g.translucency > 0 : g.shadow != .none { try s.redraw(&deep) { s.run("deepen", [made.field, p.shape, $0, $1]) } }
            glass.append(made)
        }
        let coloured = g.shadow == .layerColor && !mono
        if old {   // one shadow for all of it, glass or not, as clear as it is
            if g.shadow != .none, g.shadowOpacity > 0 { shadow = try castOld(by: fills, coloured, g.shadowOpacity, s) }
        } else { for p in pieces where g.shadow != .none && g.shadowOpacity > 0 && p.opacity > 0 {
            let ring = try cast(by: p.art, deep, coloured, g.shadowOpacity * p.opacity, s)
            try s.redraw(&shadow) { s.run("addShadow", [ring, $0, $1]) }
            s.drop(ring)
        } }
        let edge = old && g.translucency > 0 && !pieces.isEmpty
        if !edge { s.drop(deep) }
        for p in pieces where !glass.contains(where: { $0.shape === p.art }) { s.drop(p.art) }
        let (end, fade) = Self.whole(g, layers.filter { $0.0.glass }.map { $0.1.extent }, of: doc, unit)
        return Parts(fills: fills, shadow: shadow, glass: glass, end: end, fade: fade, deep: edge ? deep : nil, hides: old && Self.hidesLine(g))
    }
    /// Whether a group covers generation 26's line around the icon: not if any of it is a bitmap that doesn't reach beyond the canvas, whatever else
    /// there is.
    static func hidesLine(_ g: IconDocument.Group) -> Bool {
        !g.layers.contains { l in
            l.visible && l.opacity > 0 && !l.isVector && Artwork.extent(l, in: g).map { CGRect(x: 0, y: 0, width: IconDocument.canvas, height: IconDocument.canvas).insetBy(dx: -0.01, dy: -0.01).contains($0) } ?? false
        }
    }

    /// What of a group is drawn. (A layer at opacity 0 still bends and blurs what is behind it.)
    static func artwork(_ g: IconDocument.Group, _ n: Int, grey: Bool, look: Generation = .ios27) -> [(IconDocument.Layer, Artwork)] {
        g.layers.compactMap { l in l.visible && (l.opacity > 0 || l.glass) ? Artwork(l, in: g, pixels: n, grey: grey, look: look).map { (l, $0) } : nil }
    }

    /// A piece of glass: how far each pixel lies inside it.
    func piece(_ shape: MTLTexture, _ ends: SIMD4<Float>, _ drawn: Bool, _ g: IconDocument.Group, _ s: Steps, old: Bool = false) throws -> Glasses {
        let refracts = g.refraction != 0 && !old   // (generation 26 doesn't bend anything)
        let within = old ? (g.specular == .off ? Look.oldClearEdge : Look.oldGlow) : max(Look.shadowRing, Look.edges(n).soft, 4 / Double(s.unit), refracts ? Look.bendReach(g.depth) : 0)
        let f = try s.field(shape, ends: ends, drawn: drawn, within: within); var ways: MTLTexture?
        if refracts { ways = try s.texture(.rgba32Float); s.run("ways", [f, shape, ways!]) }
        return Glasses(shape: shape, field: f, ways: ways)
    }

    /// The shadow of `art`, by how deep each pixel lies in the glass (`deep`).
    func cast(by art: MTLTexture, _ deep: MTLTexture, _ coloured: Bool, _ opacity: Double, _ s: Steps) throws -> MTLTexture {
        var cast = Cast(unit: s.unit, opacity: Float((coloured ? Look.colorShadow : Look.neutralShadow) * opacity), colour: coloured ? 1 : 0, bright: Float(Look.colorShadowBrightness), ring: Float(Look.shadowRing))
        var ring = try s.texture()
        s.run("ring", [art, deep, ring], &cast)
        try s.blur(&ring, Look.shadowSigma * Double(s.unit), reach: Look.blurReach, down: max(Look.shadowOffset * Double(s.unit) - Look.shadowLift, 0))
        return ring
    }

    /// Generation 26's: of all that a group's fills cover, to the lower right. `before`: only what they cast more than these.
    func castOld(by art: MTLTexture, more before: MTLTexture? = nil, _ coloured: Bool, _ opacity: Double, _ s: Steps) throws -> MTLTexture {
        var cast = Cast(unit: s.unit, opacity: Float((coloured ? Look.oldColorShadow : Look.oldNeutralShadow) * opacity), colour: coloured ? 1 : 0, bright: 1, ring: 0)
        var whole = try s.texture()
        s.run("castOld", [art, whole], &cast)
        if let before {
            let less = try s.texture()
            s.run("castOld", [before, less], &cast)
            try s.redraw(&whole) { s.run("moreOld", [$0, less, $1]) }
            s.drop(less)
        }
        let off = Look.oldShadowOffset * Double(s.unit)
        try s.blur(&whole, Look.oldShadowSigma * Double(s.unit), reach: Look.oldShadowReach, down: off, right: off)
        return whole
    }

    /// How a group is laid on the picture below, and how much it lets through from its glass's top to its bottom. `glass`: the extents of its glass.
    static func whole(_ g: IconDocument.Group, _ glass: [CGRect], of doc: IconDocument, _ unit: Float) -> (Whole, [Float]) {
        let look = doc.appearance, coloured = g.shadow == .layerColor && !look.isMono, old = doc.generation == .ios26
        let extent = glass.reduce(CGRect.null) { $0.union($1) }.intersection(CGRect(x: 0, y: 0, width: IconDocument.canvas, height: IconDocument.canvas))
        return (Whole(opacity: Float(g.opacity), mode: Int32(g.blend.rawValue), fadeTop: extent.isNull ? 0 : Float(extent.minY) * unit, fadeHeight: extent.isNull ? 1 : Float(max(extent.height, 1)) * unit,
                      over: g.blend != .normal || old ? 0 : Float((coloured ? Look.colorOver : Look.neutralOver) * min(g.translucency / Look.overFull, 1)),
                      veil: look.isMono && look != .tintedDark && !old ? Float(Look.veil) : 0, multiplies: doc.background.colors(doc.generation).map { min(Colors.lightness($0.0), Colors.lightness($0.1)) > Look.darkGround } ?? true ? 1 : 0),
                old ? [extent.isNull ? 0 : Float(g.translucency), Float(Look.oldClearEdge) * unit] : Look.fade(extent.isNull ? 0 : g.translucency))
    }

    /// The light on a group's glass. nil: it has none.
    static func light(_ g: IconDocument.Group, of doc: IconDocument, pixels n: Int, _ toward: SIMD2<Float>) -> Glass? {
        guard g.specular != .off else { return nil }
        // Automatic highlights are Inside (with dark edges) on a background that has a colour as light as white.
        let unit = Float(Double(n) / IconDocument.canvas), edges = Look.edges(n), pale = !doc.appearance.isMono && doc.background.colors(doc.generation).map { max(Colors.lightness($0.0), Colors.lightness($0.1)) >= 0.99 } ?? false
        return Glass(darkEdges: g.specular == .inside || (g.specular == .automatic && pale) ? 1 : 0, unit: unit, light: toward, sharp: max(Float(edges.sharp), 1 / unit), soft: max(Float(edges.soft), 4 / unit),
                     bright: Float(edges.bright), dark: Float(edges.dark), band: Float(edges.band), spread: Float(edges.spread))
    }

    /// How light the lightest colour of the background is. nil: it has none (as in Clear and Tinted).
    private static func lightest(_ doc: IconDocument) -> Double? {
        doc.appearance.isMono ? nil : doc.background.colors(doc.generation).map { max(Colors.lightness($0.0), Colors.lightness($0.1)) }
    }
    /// The same in generation 26, which has one kind of highlight. It is another on such a background.
    static func lightOld(_ g: IconDocument.Group, of doc: IconDocument, unit: Float, points: Double, _ toward: SIMD2<Float>) -> GlassOld? {
        guard g.specular != .off else { return nil }
        let e = Look.oldEdges(points), pale = lightest(doc).map { $0 >= Look.oldPaleGround } ?? false, band = pale && !doc.isInSettings ? e.onPale : e.band
        return GlassOld(unit: unit, bright: pale && doc.isInSettings ? Float(Look.oldPale) : 1, light: toward, from: Float(band.from), to: Float(band.to), glow: Float(band.glow), facing: Float(band.facing), fall: Float(band.fall))
    }

    /// The groups laid over each other, from parts at hand (`kept`) or made on the way, one group's at a time; and what is to be seen of the
    /// line around the icon in generation 26.
    private func compose(_ doc: IconDocument, _ kept: Prepared?, _ s: Steps, _ toward: SIMD2<Float>) throws -> (picture: MTLTexture, line: MTLTexture?) {
        let unit = s.unit, old = doc.generation == .ios26
        var line = try kept.map(\.line) ?? line(doc, s)
        let under = try kept?.plate ?? plate(doc, s); var picture = under, dark = s.nothing   // (dark: how much of it is from dark edges; Clear keeps that in the picture)
        for (i, g) in doc.groups.enumerated() {
            guard var p = try kept.map({ $0.groups[i] }) ?? parts(g, of: doc, s) else { continue }
            var marks = s.nothing, seen = picture, soft: MTLTexture?
            for piece in p.glass {
                if old { if var glass = Self.lightOld(g, of: doc, unit: unit, points: s.points, toward) { try s.redraw(&marks) { s.run("addGlassOld", [piece.shape, piece.field, $0, $1], &glass) } } }
                else if var glass = Self.light(g, of: doc, pixels: n, toward) { try s.redraw(&marks) { s.run("addGlass", [piece.shape, piece.field, $0, $1], &glass) } }
                guard g.blur > 0 || g.refraction != 0 else { continue }
                if soft == nil || piece.ways != nil {
                    soft.map(s.drop)
                    var next = picture
                    if let ways = piece.ways {
                        var lens = Lens(strength: Float(Look.bend * g.refraction) * unit, reach: Float(Look.bendReach(g.depth)) * unit, inset: g.blur > 0 ? Float(Look.blurInset) * unit : 0)
                        next = try s.texture()
                        s.run("look", [picture, ways, next], &lens)
                    }
                    if g.blur > 0 { try s.blur(&next, Look.blur * g.blur * Double(unit), reach: Look.blurReach, over: piece.ways == nil ? under : nil, keeping: next === picture) }
                    soft = next
                }
                let below = seen, next = try s.texture()
                s.run("addLook", [soft!, piece.shape, below, next])
                if below !== picture { s.drop(below) }
                seen = next
            }
            if p.hides, let left = line {   // (`kept`'s own stays as it is)
                let next = try s.texture()
                s.run("coverOld", [left, p.fills, next], &p.end); s.drop(left); line = next
            }
            let next = try s.texture(), darker = p.end.veil > 0 || old ? s.nothing : try s.texture(.r16Float)
            if old { s.run("addGroupOld", [seen, p.fills, marks, p.shadow, p.deep ?? s.nothing, next], &p.end, p.fade) } else { s.run("addGroup", [seen, p.fills, marks, p.shadow, dark, next, darker], &p.end, p.fade) }
            ([picture, seen, marks, dark, p.fills, p.shadow] + [soft, p.deep].compactMap { $0 } + p.glass.flatMap(\.all)).filter { $0 !== under }.forEach(s.drop)
            picture = next; dark = darker
        }
        return (picture, line)
    }

    private static func toward(_ light: Double) -> SIMD2<Float> { SIMD2(Float(sin(light)), Float(-cos(light))) }

    /// Clear and Tinted: that picture on its plate, which is of one colour, or glass over `behind`.
    private func lay(_ picture: MTLTexture, _ frame: Glasses, _ doc: IconDocument, _ toward: SIMD2<Float>, _ tint: RGBA, over behind: MTLTexture?, to done: MTLTexture, _ s: Steps) throws {
        let look = doc.appearance, made = doc.generation, home = made == .ios26 && doc.place == .homeScreen, (plate, grey) = Look.plate(look, tint: tint), rim = Look.rim(look, n)
        var on = Plate(unit: s.unit, screened: look == .tintedDark ? 1 : 0, light: toward, plate: plate, tint: grey, glass: 0,
                       sharp: Float(rim.sharp), soft: Float(rim.soft), dark: Float(rim.dark), darkReach: Float(rim.darkReach)), glass = picture
        if var soft = behind {
            if home {   // (all in sRGB, though the artwork's tint has the numbers it has in Display P3, as there)
                let k = s.scale * max(1, s.points / Look.oldLargest)
                var pane = PaneOld(strength: Float(Look.oldPaneBend * k), reach: Float(Look.oldPaneReach * k), corner: Float(Look.oldPaneCorner * Look.cornerRadius) * s.unit,
                                   kind: look == .clearLight ? 0 : look == .clearDark ? 1 : look == .tintedLight ? 2 : 3, tint: Look.oldPaneTint(tint))
                try s.blur(&soft, Look.oldPaneBlur * k, reach: 3, narrow: (Look.oldPaneSharp, Look.oldPaneCore * k))
                try s.redraw(&soft) { s.run("paneOld", [$0, frame.shape, frame.field, $1], &pane) }
            } else {
                let t = Colors.convert(tint, from: Colors.extendedSRGB, to: Colors.extendedP3), size = Double(n)
                var pane = Pane(strength: Float(Look.paneBend * size), reach: Float(Look.paneReach * size), kind: look == .tintedLight ? 2 : look == .clearLight ? 0 : 1, tinted: look == .tintedLight ? Float(tint.a) : 0, tint: SIMD3(Float(t.r), Float(t.g), Float(t.b)))
                try s.blur(&soft, Look.paneBlur * size, reach: 3)
                try s.redraw(&soft) { s.run("pane", [$0, frame.shape, frame.field, $1], &pane) }
                try s.blur(&soft, Look.paneSoftness, reach: 3)
            }
            glass = soft
            on.glass = home ? 2 : 1
            if look == .tintedDark, !home {   // the picture is in Display P3 here, and so is its tint
                let t = Colors.convert(RGBA(Double(grey.x), Double(grey.y), Double(grey.z)), from: Colors.extendedSRGB, to: Colors.extendedP3)
                on.tint = SIMD3(Float(t.r), Float(t.g), Float(t.b))
            }
        }
        if made == .ios26 { s.run("finishMonoOld", [picture, frame.shape, frame.field, glass, done], &on, Self.rimOld(doc, s.points)) } else { s.run("finishMono", [picture, frame.shape, frame.field, glass, done], &on) }
    }
    /// The icon's rim in generation 26: how far it reaches in, how strong it is all around, facing the light and facing away.
    static func rimOld(_ doc: IconDocument, _ points: Double) -> [Float] {
        let e = Look.oldEdges(points), dim = [.dark, .clearDark, .tintedDark].contains(doc.appearance)
        return (dim ? [e.reach, e.inDark.all, e.inDark.toward, e.inDark.away] : [e.reach, e.all, e.toward, e.away]).map { Float($0) }
    }

    private func draw(_ doc: IconDocument, _ kept: Prepared?, _ s: Steps, _ light: Double, _ tint: RGBA, _ behind: Behind) throws -> CGImage {
        let old = doc.generation == .ios26
        let look = doc.appearance, mono = look.isMono, unit = s.unit, edges = Look.edges(n), toward = Self.toward(light), (picture, line) = try compose(doc, kept, s, toward)
        let frame = try kept?.frame ?? frame(doc, s), shape = frame.shape, edge = frame.field, done = try s.texture()
        // On a plate of one colour everything is laid over each other in sRGB. (Tinted Dark's tint has Display P3's numbers all the same.)
        var space = Colors.extendedSRGB
        if mono {
            switch behind {
            case .plate: try lay(picture, frame, doc, toward, tint, over: nil, to: done, s)
            case .picture(let image):
                guard let c = Artwork.canvas(n) else { throw Failure.noMemory }
                c.interpolationQuality = .high
                c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
                try lay(picture, frame, doc, toward, tint, over: s.upload(c), to: done, s)
            case .nothing:
                let (plate, grey) = Look.plate(look, tint: tint)
                var on = Plate(unit: unit, screened: look == .tintedDark ? 1 : 0, light: toward, plate: plate, tint: grey, glass: 0, sharp: 0, soft: 0, dark: 0, darkReach: 0)
                s.run(old ? "finishBareOld" : "finishBare", [picture, shape, done], &on)
            }
            if case .plate = behind {} else { space = Colors.extendedP3 }
        } else {
            var rim = Rim(unit: unit, light: toward, line: Float(edges.line))
            if old { s.run("finishOld", [picture, shape, edge, line ?? s.nothing, done], &rim, Self.rimOld(doc, s.points)) } else { s.run("finish", [picture, shape, edge, done], &rim) }
        }
        try s.finish(reading: done)
        let bright = try image(done, space, old ? 1 : 1.2)
        if case .nothing = behind { return bright }
        return doc.highDynamicRange ? bright : try Self.standard(bright)
    }

    /// `brightest`: what the picture says of how bright it gets, as the system's own icon pictures do; it decides how macOS turns it into an
    /// ordinary (SDR) one. Those of iOS 26 say 1, white, though they get brighter: what is above that is only cut there, the rest stays as it is.
    private func image(_ done: MTLTexture, _ space: CGColorSpace, _ brightest: Float = 1.2) throws -> CGImage {
        guard let out = Artwork.canvas(n, space), let bytes = out.data else { throw Failure.noMemory }
        done.getBytes(bytes, bytesPerRow: out.bytesPerRow, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
        guard let image = out.makeImage() else { throw Failure.noMemory }
        if #available(macOS 15, iOS 18, *), image.contentHeadroom != brightest { return CGImageCreateCopyWithContentHeadroom(brightest, image) ?? image }
        return image
    }

    /// An ordinary 8-bit picture of a brighter one: Core Graphics makes room for what is brighter than white. (Before macOS 15 and iOS 18 it is cut.)
    private static func standard(_ i: CGImage) throws -> CGImage {
        let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: Colors.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        c?.interpolationQuality = .none
        c?.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        guard let made = c?.makeImage() else { throw Failure.noMemory }
        return made
    }

    // ---- An icon that changes its appearance on the system's glass (`IconView`)

    /// A picture drawn over `.nothing`, to mix with another.
    func texture(_ picture: CGImage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: picture.width, height: picture.height, mipmapped: false)
        d.storageMode = device.storage
        guard let t = device.makeTexture(descriptor: d), let data = picture.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, picture.width, picture.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: picture.bytesPerRow)
        return t
    }
    /// Such pictures from the oldest on: each takes the place of those before it by its share.
    func crossfade(_ first: MTLTexture, _ others: [(picture: MTLTexture, share: Double)], pixels: Int) throws -> CGImage {
        let s = try Steps(self, pixels); var done = first
        for o in others { var share = Float(o.share); try s.redraw(&done) { s.run("crossfade", [$0, o.picture, $1], &share) } }
        try s.finish(reading: done)
        return try image(done, Colors.extendedP3)
    }

    // ---- An icon that moves over a photo (`IconView`, on a picture)

    /// A Clear or Tinted icon under one light, still without glass, tint and rim. That is all it takes to draw it at another place.
    final class Flat: @unchecked Sendable {   // (nothing in it changes)
        let document: IconDocument, pixels: Int, scale: Double, light: Double
        fileprivate let picture: MTLTexture, frame: Glasses
        var size: Int { picture.allocatedSize + frame.all.reduce(0) { $0 + $1.allocatedSize } }
        fileprivate init(_ d: IconDocument, _ s: Steps, _ light: Double, _ picture: MTLTexture, _ frame: Glasses) { document = d; pixels = picture.width; scale = s.scale; self.light = light; self.picture = picture; self.frame = frame }
    }
    /// Where on a photo the icon lies, in the photo's pixels: its top left, and how far it is from one of its pixels to the next.
    struct Window { var from: SIMD2<Float>, step: SIMD2<Float> }

    func flat(_ doc: IconDocument, _ parts: Prepared? = nil, pixels: Int, scale: Double = 1, light: Double) throws -> Flat {
        let s = try Steps(self, pixels, doc.generation, scale), picture = try compose(doc, parts, s, Self.toward(light)).picture, frame = try parts?.frame ?? frame(doc, s)
        s.hold([picture, frame.shape, frame.field])
        try s.finish()
        return Flat(doc, s, light, picture, frame)
    }

    /// The dark line around an icon on a photo: how many pixels wide it is, and how strong from 0 to 1.
    struct Outline {
        var width: Double, strength: Double
        /// The pixels it takes on each side of the icon.
        var reach: Int { strength > 0 ? Int((width + 0.5).rounded(.up)) : 0 }
    }

    /// Shows the icon on glass over `photo` along with whatever else changes on the screen now. `flat`: it, or its parts, to light it anew.
    /// `screen` is larger than the icon by the line's `reach` on each side.
    func show(_ flat: Flat, _ parts: Prepared?, light: Double, tint: RGBA, over photo: MTLTexture, _ window: Window, line: Outline, on screen: CAMetalDrawable) throws {
        let s = try Steps(self, flat.pixels, flat.document.generation, flat.scale), toward = Self.toward(light), picture = try parts.map { try compose($0.document, $0, s, toward).picture } ?? flat.picture
        var window = window
        let behind = try s.texture()
        s.run("window", [photo, behind], &window)
        let done = line.reach > 0 ? try s.texture() : screen.texture
        try lay(picture, flat.frame, flat.document, toward, tint, over: behind, to: done, s)
        if line.reach > 0 {
            let k = Look.lineColor(flat.document.appearance), side = flat.pixels + 2 * line.reach
            var around = Line(window: window, light: toward, wide: Float(line.width), strength: Float(line.strength), pad: Int32(line.reach), k: (k[0], k[1], k[2], k[3], k[4], k[5], k[6]))
            s.run("lineAround", [done, flat.frame.field, photo, screen.texture], &around, over: (side, side))
        }
        s.show(screen)
    }

    /// A photo to look through, `width` by `height` pixels.
    static func photo(_ image: CGImage, width: Int, height: Int, on device: MTLDevice) -> MTLTexture? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: Colors.P3, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = device.storage
        guard let t = device.makeTexture(descriptor: d), let bytes = c.data else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return t
    }

    /// The steps of one picture, which run in order: what a step no longer needs, the next may write over.
    final class Steps {
        let unit: Float, scale: Double, nothing: MTLTexture
        /// The icon's side in points.
        var points: Double { Double(r.n) / scale }
        private let r: IconRenderer, commands: MTLCommandBuffer, e: MTLComputeCommandEncoder
        private var live: [MTLTexture] = [], uploads: [MTLTexture] = [], ended = false

        init(_ r: IconRenderer, _ n: Int, _ look: Generation = .ios27, _ scale: Double = 1) throws {
            if look == .ios26 { try r.kernels.ready(r.kernels.old) }
            if n != r.n { r.pool = []; r.written = []; r.nothing = nil; r.n = n }
            guard let c = r.queue.makeCommandBuffer(), let e = c.makeComputeCommandEncoder() else { throw Failure.noMemory }
            self.r = r; self.scale = max(scale, 0.01); commands = c; self.e = e; unit = Float(Double(n) / IconDocument.canvas)
            do { nothing = try r.empty() } catch { e.endEncoding(); throw error }
        }
        deinit { if !ended { e.endEncoding() } }   // (Metal stops the app over one left open)

        func texture(_ format: MTLPixelFormat = .rgba16Float) throws -> MTLTexture { let t = try r.take(format, from: &r.pool); live.append(t); return t }
        func upload(_ c: CGContext) throws -> MTLTexture {
            let t = try r.take(.rgba16Float, from: &r.written), n = r.n
            uploads.append(t)
            t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: c.bytesPerRow)
            return t
        }
        /// `t` may be written over from here on. (Uploads and what was kept may not: they aren't in `live`.)
        func drop(_ t: MTLTexture) { if let i = live.firstIndex(where: { $0 === t }) { r.pool.append(live.remove(at: i)) } }
        /// These stay beyond this picture.
        func hold(_ kept: [MTLTexture]) { live.removeAll { t in kept.contains { $0 === t } }; uploads.removeAll { t in kept.contains { $0 === t } } }

        func run(_ name: String, _ textures: [MTLTexture]) { set(name, textures); go(nil) }
        /// `over`: so many pixels, if not all.
        func run<T: BitwiseCopyable>(_ name: String, _ textures: [MTLTexture], _ values: inout T, _ more: [Float] = [], over size: (Int, Int)? = nil) {
            set(name, textures)
            e.setBytes(&values, length: MemoryLayout<T>.stride, index: 0)
            if more.count > 1024 { e.setBuffer(r.device.makeBuffer(bytes: more, length: more.count * 4), offset: 0, index: 1) } else if !more.isEmpty { e.setBytes(more, length: more.count * 4, index: 1) }
            go(size)
        }
        private func set(_ name: String, _ textures: [MTLTexture]) {
            e.setComputePipelineState(r.kernels[name]!)
            for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
        }
        private func go(_ size: (Int, Int)?) { e.dispatchThreads(MTLSize(width: size?.0 ?? r.n, height: size?.1 ?? r.n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)) }

        /// A new version of `t`: `draw` gets the old one and where to draw.
        func redraw(_ t: inout MTLTexture, _ draw: (MTLTexture, MTLTexture) -> Void) throws { let next = try texture(); draw(t, next); drop(t); t = next }

        /// By a bell of this `sigma`, which ends at `reach` sigmas; `down`, `right`: and moves it by so many pixels; `narrow`: with a share of
        /// a narrower bell in it.
        func blur(_ t: inout MTLTexture, _ sigma: Double, reach: Double, down: Double = 0, right: Double = 0, narrow: (share: Double, sigma: Double)? = nil, over plate: MTLTexture? = nil, keeping: Bool = false) throws {
            let across = try texture(), done = try texture()
            let whole = down.rounded(.down), aside = right.rounded(.down), bell = IconRenderer.bell(sigma, reach, right - aside, narrow)
            var blur = Blur(way: SIMD2(1, 0), reach: Int32(bell.count / 2), shift: Int32(aside), onPlate: plate == nil ? 0 : 1)
            run("blur", [t, plate ?? nothing, across], &blur, bell)
            blur.way = SIMD2(0, 1); blur.shift = Int32(whole)
            run("blur", [across, plate ?? nothing, done], &blur, IconRenderer.bell(sigma, reach, down - whole, narrow))
            drop(across)
            if !keeping { drop(t) }
            t = done
        }

        /// Where each pixel's nearest outline point lies, for pixels `within` so many canvas units of it. A shape `drawn` from outlines is
        /// mended along them first (`mended`), in icons from 160 px: smaller ones are closer to the system's without.
        func field(_ shape: MTLTexture, ends: SIMD4<Float>, drawn: Bool = false, within: Double) throws -> MTLTexture {
            var a = try texture(.rgba32Float), b = try texture(.rgba32Float), edge = Edge(ends: ends, drawn: drawn ? 1 : 0, mend: drawn && r.n >= 160 ? 1 : 0)
            run("seed", [shape, a], &edge)
            var steps: [Int32] = [1], s = Int32(1); let far = min(Int32((within * Double(unit)).rounded(.up)) + 6, Int32(r.n))
            while s < far { steps.append(s); s *= 2 }
            for var step in steps.reversed() { run("jump", [a, b], &step); swap(&a, &b) }
            drop(b)
            return a
        }

        /// `reading`: the picture the CPU reads afterwards; `then`: more to do for the GPU after that.
        func finish(reading picture: MTLTexture? = nil, then: (MTLCommandBuffer) -> Void = { _ in }) throws {
            e.endEncoding(); ended = true
            if let picture { try commands.bring(picture) }
            then(commands)
            commands.commit()
            commands.waitUntilCompleted()
            if let error = commands.error { throw error }
            r.pool += live; r.written += uploads
        }

        /// Without waiting for the GPU to be done, only for the picture to be on its way. (Nothing may have been uploaded.)
        func show(_ screen: CAMetalDrawable) {
            e.endEncoding(); ended = true
            commands.commit()
            commands.waitUntilScheduled()
            screen.present()
            r.pool += live
        }
    }

    /// A Gaussian (sigma in pixels) cut at `reach` sigmas, its middle `off` pixels before the pixel. `narrow`: with a share of a narrower one in it.
    static func bell(_ sigma: Double, _ reach: Double, _ off: Double = 0, _ narrow: (share: Double, sigma: Double)? = nil) -> [Float] {
        if let narrow {
            let wide = bell(sigma, reach, off), r = wide.count / 2, w = (-r...r).map { exp(-0.5 * pow((Double($0) + off) / max(narrow.sigma, 0.01), 2)) }, sum = w.reduce(0, +)
            return zip(wide, w).map { $0 + Float(narrow.share) * (Float($1 / sum) - $0) }
        }
        let r = max(Int((sigma * reach).rounded(.up)), 1), w = (-r...r).map { exp(-0.5 * pow((Double($0) + off) / max(sigma, 0.01), 2)) }, sum = w.reduce(0, +)
        return w.map { Float($0 / sum) }
    }

    // As the shaders lay them out.
    struct Piece { var opacity: Float, mode: Int32, grey: Int32, masked: Int32 }
    struct Glass { var darkEdges: Int32, unit: Float, light: SIMD2<Float>, sharp: Float, soft: Float, bright: Float, dark: Float, band: Float, spread: Float }
    struct GlassOld { var unit: Float, bright: Float, light: SIMD2<Float>, from: Float, to: Float, glow: Float, facing: Float, fall: Float }
    private struct Edge { var ends: SIMD4<Float>, drawn: Int32, mend: Int32 }
    private struct Blur { var way: SIMD2<Int32>, reach: Int32, shift: Int32, onPlate: Int32 }
    private struct Lens { var strength: Float, reach: Float, inset: Float }
    private struct Cast { var unit: Float, opacity: Float, colour: Int32, bright: Float, ring: Float }
    struct Whole { var opacity: Float, mode: Int32, fadeTop: Float, fadeHeight: Float, over: Float, veil: Float, multiplies: Int32 }
    struct Rim { var unit: Float, light: SIMD2<Float>, line: Float }
    struct Plate { var unit: Float, screened: Int32, light: SIMD2<Float>, plate: SIMD3<Float>, tint: SIMD3<Float>, glass: Int32, sharp: Float, soft: Float, dark: Float, darkReach: Float }
    private struct Line { var window: Window, light: SIMD2<Float>, wide: Float, strength: Float, pad: Int32, k: (Float, Float, Float, Float, Float, Float, Float) }
    private struct Pane { var strength: Float, reach: Float, kind: Int32, tinted: Float, tint: SIMD3<Float> }
    private struct PaneOld { var strength: Float, reach: Float, corner: Float, kind: Int32, tint: SIMD3<Float> }

    private func empty() throws -> MTLTexture {
        if let nothing { return nothing }
        var none: [MTLTexture] = []; let t = try take(.rgba16Float, from: &none)
        t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: n * n * 8), bytesPerRow: n * 8)
        nothing = t
        return t
    }
    private func take(_ format: MTLPixelFormat, from pool: inout [MTLTexture]) throws -> MTLTexture {
        if let i = pool.lastIndex(where: { $0.pixelFormat == format }) { return pool.remove(at: i) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: n, height: n, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = device.storage
        guard let t = device.makeTexture(descriptor: d) else { throw Failure.noMemory }
        return t
    }
}

// ---- Textures the CPU fills or reads

extension MTLDevice {
    /// Where they are kept. Only Apple's graphics share them with the CPU; with Intel's and AMD's each has a copy of its own.
    var storage: MTLStorageMode {
        #if os(macOS) || targetEnvironment(macCatalyst)
        if !supportsFamily(.apple1) { return .managed }
        #endif
        return .shared
    }
}
extension MTLCommandBuffer {
    /// What the GPU has drawn into this one so far is there for the CPU, too, once all is done.
    func bring(_ t: MTLTexture) throws {
        #if os(macOS) || targetEnvironment(macCatalyst)
        guard t.storageMode == .managed else { return }
        guard let b = makeBlitCommandEncoder() else { throw IconRenderer.Failure.noMemory }
        b.synchronize(resource: t)
        b.endEncoding()
        #endif
    }
}
