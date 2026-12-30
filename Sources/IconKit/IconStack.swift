import CoreGraphics
import Foundation
import Metal
import simd

/// An icon with its layers apart, to be seen from any side.
///
/// Every layer is made once, with its glass and its shadow; a view only puts them together again: what lies behind glass is bent and
/// blurred as it is seen from there. This has nothing to do with drawing a flat icon (`IconRenderer`), which is faster for that.
public final class IconStack: @unchecked Sendable {   // (one thread at a time)
    /// Where it is seen from. Angles in radians, lengths in shares of the canvas's side.
    public struct Camera: Hashable, Sendable {
        /// Turned about the vertical axis and about the horizontal one.
        public var yaw = -28 * Double.pi / 180, pitch = 16 * Double.pi / 180
        /// 0: the layers lie on each other, as in the flat icon … 1: apart, each `spacing` in front of the last.
        public var open = 1.0, spacing = 1 / 6.0
        /// How far away the eye is, how large the canvas is in the view (as a share of its shorter side) and where its middle is, from the view's own.
        public var distance = 3.2, zoom = 0.55, offset = CGPoint.zero
        public init() {}
        public init(yaw: Double, pitch: Double, open: Double = 1, zoom: Double = 0.55) { self.yaw = yaw; self.pitch = pitch; self.open = open; self.zoom = zoom }
        /// The flat icon, as large as the view.
        public static let flat: Camera = { var c = Camera(yaw: 0, pitch: 0, open: 0, zoom: 1); c.distance = 1e6; return c }()

        /// From a place on the canvas (0…1 each way) of the plane this many steps above the lowest to a pixel of the view, homogeneous.
        func plane(_ depth: Double, of top: Double, _ size: SIMD2<Double>) -> simd_double3x3 {
            let k = zoom * min(size.x, size.y), z = (depth - top / 2) * spacing * open
            let sy = sin(yaw), cy = cos(yaw), sp = sin(pitch), cp = cos(pitch), middle = size / 2 + SIMD2(offset.x, offset.y) * k
            func turned(_ p: SIMD3<Double>) -> SIMD3<Double> {
                let x = p.x * cy + p.z * sy, z = p.z * cy - p.x * sy
                return SIMD3(x, p.y * cp - z * sp, p.y * sp + z * cp)
            }
            func seen(_ p: SIMD3<Double>, _ w: Double) -> SIMD3<Double> { let t = turned(p), h = w - t.z / distance; return SIMD3(t.x * k + middle.x * h, t.y * k + middle.y * h, h) }
            return simd_double3x3(seen(SIMD3(1, 0, 0), 0), seen(SIMD3(0, 1, 0), 0), seen(SIMD3(-0.5, -0.5, z), 1))
        }
    }

    public let document: IconDocument, pixels: Int
    private let r: IconRenderer
    private let base: MTLTexture, rim: MTLTexture, frame: IconRenderer.Glasses
    private let fills: MTLTexture, shades: MTLTexture, glass: MTLTexture, marks: MTLTexture, edges: MTLTexture, bends: MTLTexture?
    /// The shadows as they are in the flat icon, where a glass casts one along the edge of another that lies on it in its group, too.
    private let joint: MTLTexture?
    private let none: MTLTexture, many: MTLTexture
    private var sheets: [Sheet], groups: [IconRenderer.Whole] = [], fades: [Float] = []
    /// For each sheet: which group of the document it is of, and where it lies in the atlases.
    private var homes: [(group: Int, place: Place, size: (Int, Int))]
    /// And which plane it is on, from the lowest (0) up.
    private var planes: [Int] = [0]
    /// Glass that may show others of its group behind it, and the first sheet of that group.
    private var over: [Int: Int] = [:]
    private var blurs: [Double] = []        // each group's, in shares of the canvas (0: none)
    private var lit: Double?
    // For a view of one size, to use again.
    private var views: [MTLTexture] = [], soft: MTLTexture?, loose: [MTLTexture] = []   // (loose: two, and two more for what is behind a glass in its group)

    /// What it takes, in bytes, without what a view needs.
    public var size: Int { ([base, rim, frame.shape, frame.field, fills, shades, glass, marks, edges] + [bends, joint].compactMap { $0 }).reduce(0) { $0 + $1.allocatedSize } }

    /// `pixels`: the canvas's side in the layers' pictures, about as large as it is in the view.
    public init(_ doc: IconDocument, pixels n: Int = 1024, _ r: IconRenderer) throws {   // (`r` isn't needed any more once this is done, but for its shaders)
        document = doc; pixels = n; self.r = r
        let mono = doc.appearance.isMono, side = Double(n), old = doc.generation == .ios26
        try r.kernels.ready(old ? Self.oldSteps.subtracting(Self.deepSteps).union(Self.sharedSteps) : Self.steps.subtracting(Self.deepSteps))
        // Which layers there are, and the part of the canvas each takes with its shadow.
        var parts: [(group: Int, layer: Int, from: SIMD2<Int32>, size: (Int, Int))] = []
        for (gi, g) in doc.groups.enumerated() where g.visible && g.opacity > 0 {
            for (li, l) in g.layers.enumerated() where l.visible && (l.opacity > 0 || l.glass) {
                guard var e = Artwork.filled(l, in: g) else { continue }
                if old {
                    let reach = g.shadow != .none ? Look.oldShadowSigma * Look.oldShadowReach + 4 : 8, off = g.shadow != .none ? Look.oldShadowOffset : 0
                    e = e.insetBy(dx: -8, dy: -8).union(e.insetBy(dx: -reach, dy: -reach).offsetBy(dx: off, dy: off))
                } else {
                    let shaded = l.glass && g.shadow != .none, out = shaded ? 46.0 : 8
                    e = CGRect(x: e.minX - out, y: e.minY - out, width: e.width + 2 * out, height: e.height + 2 * out + (shaded ? Look.shadowOffset : 0))
                }
                e = CGRect(x: e.minX * side / IconDocument.canvas, y: e.minY * side / IconDocument.canvas, width: e.width * side / IconDocument.canvas, height: e.height * side / IconDocument.canvas).integral.intersection(CGRect(x: 0, y: 0, width: n, height: n))
                guard !e.isEmpty else { continue }
                parts.append((gi, li, SIMD2(Int32(e.minX), Int32(e.minY)), (Int(e.width), Int(e.height))))
            }
        }
        let (places, wide, high) = Self.pack(parts.map(\.size))
        func atlas(_ f: MTLPixelFormat, _ k: Int = 1, small: Bool = true) throws -> MTLTexture { try Self.texture(r.device, f, wide / k, high / k, small: small) }
        fills = try atlas(.rgba16Float); shades = try atlas(.rgba16Float, 2); glass = try atlas(old ? .rgba8Unorm : .rg8Unorm); marks = try atlas(old ? .r16Float : .rgba8Unorm)
        edges = try atlas(.rg16Float, small: false)
        bends = try !old && parts.contains { doc.groups[$0.group].refraction != 0 && doc.groups[$0.group].layers[$0.layer].glass } ? atlas(.rgba16Float, small: false) : nil
        // Those under another glass of their group; in generation 26 those over any other of its layers.
        let under = Set(parts.indices.filter { i in
            let p = parts[i], g = doc.groups[p.group]
            if old {
                guard g.shadow != .none, let e = Artwork.filled(g.layers[p.layer], in: g) else { return false }
                return parts.contains { $0.group == p.group && $0.layer < p.layer && Artwork.filled(g.layers[$0.layer], in: g)?.intersects(e) == true }
            }
            guard g.shadow != .none, g.individual, g.layers[p.layer].glass, let e = Artwork.extent(g.layers[p.layer], in: g) else { return false }
            return parts.contains { $0.group == p.group && $0.layer > p.layer && g.layers[$0.layer].glass && Artwork.extent(g.layers[$0.layer], in: g)?.intersects(e) == true }
        })
        joint = try under.isEmpty ? nil : atlas(.rgba16Float, 2)
        base = try Self.texture(r.device, .rgba16Float, n, n); rim = try Self.texture(r.device, .rgba16Float, n, n)
        none = try Self.texture(r.device, .rgba16Float, 1, 1, small: false); many = try Self.texture(r.device, .rgba16Float, 1, 1, small: false, slices: 1)
        sheets = [Sheet()]; homes = [(-1, Place(from: .zero, at: .zero), (0, 0))]

        // The background and the icon's shape.
        let first = try Steps(r, n, doc.generation), ground = try r.plate(doc, first)
        frame = try r.frame(doc, first)
        if old { var mono: Int32 = mono ? 1 : 0; first.run("placeBaseOld", [ground, try r.line(doc, first) ?? first.nothing, base], &mono) } else { first.run("copy", [ground, base]) }
        first.hold([frame.shape, frame.field])
        let bottom = base
        try first.finish { Self.shrink([bottom], $0) }

        var next = 0, of: [SIMD2<Int>: Int] = [:]
        for p in parts where Self.cover(of: p.layer, in: doc.groups[p.group], doc.generation) == nil { next += 1; of[SIMD2(p.group, p.layer)] = next }
        // Each group's layers. (A few at a time where none lies on another: every one needs some textures as large as the canvas until it is done.)
        for gi in doc.groups.indices {
            let own = parts.indices.filter { parts[$0].group == gi }, g = doc.groups[gi]
            guard !own.isEmpty else { continue }
            let joined = !old && !g.individual && own.count(where: { g.layers[parts[$0].layer].glass }) > 1
            let number = groups.count, vector = g.layers.contains { $0.visible && $0.glass && $0.isVector }
            let (end, fade) = IconRenderer.whole(g, g.layers.filter { $0.visible && $0.glass }.compactMap { Artwork.extent($0, in: g) }, of: doc, Float(side / IconDocument.canvas))
            groups.append(end)
            fades += old ? fade + [IconRenderer.hidesLine(g) ? 1 : 0] + [Float](repeating: 0, count: 30) : fade   // (33 for each group)
            blurs.append(g.blur > 0 ? Look.blur * g.blur / IconDocument.canvas : 0)
            let coloured = g.shadow == .layerColor && !mono
            let count = joined || own.contains(where: under.contains) ? own.count : 4
            for some in stride(from: 0, to: own.count, by: count).map({ Array(own[$0..<min($0 + count, own.count)]) }) {
                let layers = some.map { g.layers[parts[$0].layer] }, s = try Steps(r, n, doc.generation)
                nonisolated(unsafe) var made = [Artwork?](repeating: nil, count: some.count); let lock = NSLock()
                DispatchQueue.concurrentPerform(iterations: some.count) { i in let a = Artwork(layers[i], in: g, pixels: n, grey: mono, look: doc.generation); lock.withLock { made[i] = a } }
                var pictures: [(art: MTLTexture, shape: MTLTexture, caster: MTLTexture)?] = []
                for a in made {
                    guard let a else { pictures.append(nil); continue }
                    let t = try s.upload(a.context)
                    pictures.append((t, try a.shape.map(s.upload) ?? t, try (old ? nil : a.caster).map(s.upload) ?? t))
                }
                // Combined: the group's glass is one piece, and each layer has its part of the light on that.
                var whole: IconRenderer.Glasses?
                let glassy = some.indices.filter { layers[$0].glass && made[$0] != nil }
                if joined, let start = glassy.first {
                    var one = pictures[start]!.shape
                    if vector { for i in glassy.dropFirst() { try s.redraw(&one) { s.run("join", [pictures[i]!.shape, $0, $1]) } } }
                    whole = try r.piece(one, glassy.dropFirst().reduce(made[start]!.ends) { pointwiseMax($0, made[$1]!.ends) }, layers.allSatisfy { !$0.glass || $0.isVector }, g, s)
                }
                var deepest = s.nothing, casts: [() throws -> Void] = [], all = s.nothing   // (all: the fills so far, for the shadow they cast in generation 26)
                for (i, l) in layers.enumerated() {
                    guard let a = made[i], let p = pictures[i] else { continue }
                    let part = parts[some[i]], at = places[some[i]], home = Place(from: part.from, at: at), room = (part.size.0 + 2 * Self.pad, part.size.1 + 2 * Self.pad)
                    var sheet = Sheet(), place = home
                    sheet.part = SIMD4(Float(part.from.x), Float(part.from.y), Float(part.size.0), Float(part.size.1)) / Float(n)
                    sheet.place = SIMD4(Float(at.x) / Float(wide), Float(at.y) / Float(high), Float(part.size.0) / Float(wide), Float(part.size.1) / Float(high))
                    sheet.piece = IconRenderer.Piece(opacity: Float(l.opacity), mode: Int32(l.blend.rawValue), grey: mono ? 1 : 0, masked: !l.isVector && l.fill != .artwork ? 1 : 0)
                    sheet.group = Int32(number); sheet.n = Float(n)
                    s.run("placeFills", [p.art, fills], &place, over: room)
                    if old {
                        if l.glass {
                            let piece = try r.piece(p.shape, a.ends, l.isVector, g, s, old: true)
                            var depth = DepthOld(place: home, unit: s.unit, reach: Float(Look.oldClearEdge))
                            s.run("placeGlassOld", [piece.shape, piece.field, edges, glass], &depth, over: room)
                            s.drop(piece.field)
                            sheet.has = g.specular == .off ? 1 : 5
                            if g.blur > 0 { sheet.looks = 2 }
                        }
                        if g.shadow != .none, g.shadowOpacity > 0, l.opacity > 0 {
                            // The group casts one shadow, all its layers together. Each has what it adds to that, and one of its own for when they are apart.
                            let half = (part.size.0 / 2 + 1 + Self.pad, part.size.1 / 2 + 1 + Self.pad), before = all; var alone = try s.texture()
                            s.run("addLayer", [p.art, s.nothing, alone], &sheet.piece)
                            let shade = try r.castOld(by: alone, coloured, g.shadowOpacity, s)
                            s.run("placeShadow", [shade, shades], &place, over: half); s.drop(shade)
                            sheet.has |= 2
                            if own.contains(where: under.contains) {
                                all = try s.texture(); s.run("addLayer", [p.art, before, all], &sheet.piece)
                                if let joint, under.contains(some[i]) {
                                    let more = try r.castOld(by: all, more: before, coloured, g.shadowOpacity, s)
                                    s.run("placeShadow", [more, joint], &place, over: half); s.drop(more)
                                    sheet.has |= 8
                                }
                                s.drop(before)
                            }
                            s.drop(alone); alone = s.nothing
                        }
                    } else if l.glass {
                        let piece = try whole ?? r.piece(p.shape, a.ends, l.isVector, g, s)
                        var depth = Depth(place: home, unit: s.unit, joined: whole == nil ? 0 : 1)
                        s.run("placeGlass", [p.shape, piece.shape, piece.field, edges, glass], &depth, over: room)
                        sheet.has = g.specular == .off ? 1 : 5
                        if let ways = piece.ways, let bends {
                            s.run("placeWays", [ways, bends], &place, over: room)
                            sheet.looks |= 1
                            sheet.strength = Float(Look.bend * g.refraction / IconDocument.canvas); sheet.reach = Float(Look.bendReach(g.depth) / IconDocument.canvas)
                            sheet.inset = g.blur > 0 ? Float(Look.blurInset / IconDocument.canvas) : 0
                        }
                        if g.blur > 0 { sheet.looks |= 2 }
                        if g.shadow != .none, g.shadowOpacity > 0, l.opacity > 0 {
                            var deep = s.nothing
                            try s.redraw(&deep) { s.run("deepen", [piece.field, piece.shape, $0, $1]) }
                            let ring = try r.cast(by: p.caster, deep, coloured, g.shadowOpacity * l.opacity, s)
                            s.run("placeShadow", [ring, shades], &place, over: (part.size.0 / 2 + 1 + Self.pad, part.size.1 / 2 + 1 + Self.pad))
                            sheet.has |= 2
                            s.drop(ring); s.drop(deep)
                            if let joint, under.contains(some[i]) {
                                sheet.has |= 8
                                casts.append { [r] in
                                    let ring = try r.cast(by: p.caster, deepest, coloured, g.shadowOpacity * l.opacity, s); var place = home
                                    s.run("placeShadow", [ring, joint], &place, over: (part.size.0 / 2 + 1 + Self.pad, part.size.1 / 2 + 1 + Self.pad))
                                    s.drop(ring)
                                }
                            }
                        }
                        if some.contains(where: under.contains) { try s.redraw(&deepest) { s.run("deepen", [piece.field, piece.shape, $0, $1]) } }
                        if whole == nil { ([piece.field] + [piece.ways].compactMap { $0 }).forEach(s.drop) }
                    }
                    if sheet.looks != 0, let first = sheets.firstIndex(where: { $0.group == sheet.group }), sheets[first...].contains(where: { $0.has & 1 != 0 }), !Self.solid(l, in: g, doc.generation) { over[sheets.count] = first }
                    sheets.append(sheet); homes.append((gi, home, part.size))
                    planes.append(of[SIMD2(gi, Self.cover(of: part.layer, in: g, doc.generation) ?? part.layer)] ?? 0)
                }
                try casts.forEach { try $0() }
                try s.finish()
            }
        }
        guard let c = r.queue.makeCommandBuffer() else { throw IconRenderer.Failure.noMemory }
        Self.shrink([fills, shades, glass] + [joint].compactMap { $0 }, c)
        c.commit(); c.waitUntilCompleted()
        r.clear()
        if !over.isEmpty { try r.kernels.ready(old ? ["stackGatherAllOld"] : Self.deepSteps.subtracting(Self.oldSteps)) }
    }

    /// The steps on the GPU only this takes, the last two only where glass lies over glass in a group.
    static let steps = sharedSteps.union(["placeGlass", "placeWays", "lightLayer", "lightRim", "copy", "stack", "stackGatherAll", "stackThrough"])
    /// The same in generation 26, without what it shares.
    static let oldSteps: Set = ["placeBaseOld", "moreOld", "placeGlassOld", "lightLayerOld", "lightRimOld", "stackOld", "stackGatherAllOld"]
    private static let sharedSteps: Set = ["placeFills", "placeShadow", "stackGather", "stackBlur"], deepSteps: Set = ["stackGatherAll", "stackThrough", "stackGatherAllOld"]

    /// The opaque copy of itself a layer lies under in its group: it stays with that, as it shows nothing but its shadow. (Some icons have such a
    /// pair for Tinted, where one of them is clear.)
    private static func cover(of i: Int, in g: IconDocument.Group, _ look: Generation) -> Int? {
        let l = g.layers[i]
        return !l.isVector ? nil : g.layers.indices.dropFirst(i + 1).last { k in
            let o = g.layers[k]
            guard o.visible, o.opacity >= 1, o.blend == .normal, o.image == l.image, o.tone == l.tone, o.symbol == l.symbol, o.offset == l.offset, o.scale == l.scale, let c = o.fill.colors(look) else { return false }
            return min(c.0.a, c.1.a) >= 1
        }
    }

    /// Whether nothing shows through a layer, whatever it is drawn over.
    private static func solid(_ l: IconDocument.Layer, in g: IconDocument.Group, _ look: Generation) -> Bool {
        guard l.isVector, l.opacity >= 1, l.blend == .normal, !l.keepsOpacity, g.translucency == 0, let c = l.fill.colors(look) else { return false }
        return min(c.0.a, c.1.a) >= 1
    }

    /// The view from there, over a stage of one colour. `size` in pixels. `rims`: how much of its share of the light on the icon's edge each
    /// layer has while they are apart; with 0 only the lowest plane has any, and over the others it comes when they lie on each other again.
    /// `through`: how much a glass shows of another behind it in its group while they are apart, its edges, its light and what it bends; with
    /// 0 it hides them, as in the flat icon.
    public func render(_ camera: Camera, size: (width: Int, height: Int), light: Double? = nil, tint: RGBA = Look.tint, stage: RGBA = RGBA(0.36, 0.36, 0.36), rims: Double = 1, through: Double = 1) throws -> CGImage {
        let out = try Self.texture(r.device, .rgba16Float, size.width, size.height, small: false, shared: true)
        guard let c = r.queue.makeCommandBuffer() else { throw IconRenderer.Failure.noMemory }
        try draw(camera, to: out, c, light: light, tint: tint, stage: stage, rims: rims, through: through)
        try c.bring(out)
        c.commit(); c.waitUntilCompleted()
        if let e = c.error { throw e }
        time = (c.gpuEndTime - c.gpuStartTime) * 1000
        guard let k = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 16, bytesPerRow: size.width * 8, space: Colors.extendedSRGB, bitmapInfo: Artwork.info), let bytes = k.data else { throw IconRenderer.Failure.noMemory }
        out.getBytes(bytes, bytesPerRow: k.bytesPerRow, from: MTLRegionMake2D(0, 0, size.width, size.height), mipmapLevel: 0)
        guard let i = k.makeImage() else { throw IconRenderer.Failure.noMemory }
        if #available(macOS 15, iOS 18, *) { return CGImageCreateCopyWithContentHeadroom(document.generation == .ios26 ? 1 : 1.2, i) ?? i }   // (as `IconRenderer`)
        return i
    }
    func commands() -> MTLCommandBuffer? { r.queue.makeCommandBuffer() }
    /// How long the last picture took the GPU, in ms.
    public private(set) var time = 0.0

    /// Draws the view into a texture the GPU may write to, in extended sRGB, brighter than white in places (some 1.2; 1.9 in generation 26).
    public func draw(_ camera: Camera, to out: MTLTexture, _ commands: MTLCommandBuffer, light: Double? = nil, tint: RGBA = Look.tint, stage: RGBA = RGBA(0.36, 0.36, 0.36), rims: Double = 1, through: Double = 1) throws {
        let light = light ?? document.light, old = document.generation == .ios26
        if lit != light { try shine(light, commands); lit = light }
        let look = document.appearance, size = SIMD2(Double(out.width), Double(out.height)), top = Double(planes.max() ?? 0), side = camera.zoom * min(size.x, size.y)
        for i in sheets.indices {
            let to = camera.plane(Double(planes[i]), of: top, size)
            sheets[i].to = Self.single(to); sheets[i].from = Self.single(to.inverse)
        }
        let (plate, grey) = Look.plate(look, tint: tint)
        let shut = min(max(camera.open / 0.35, 0), 1), flat = 1 - shut * shut * (3 - 2 * shut)
        // Glass shows other glass of its group behind it, too: for a blur that takes three pictures instead of one.
        let deep = flat < 1 && through > 0
        for i in over.keys { sheets[i].looks = sheets[i].looks & 3 | (deep ? 4 : 0) }
        let blurred = sheets.indices.filter { sheets[$0].looks & 2 != 0 }
        var slices = 0
        for i in blurred { sheets[i].soft = Int32(slices); slices += sheets[i].looks & 4 != 0 ? 3 : 1 }
        // What a glass blurs is made in its own plane, no finer than it takes or than it shows.
        for i in blurred { sheets[i].fine = Float(min(max(Int(min(3 / blurs[Int(sheets[i].group)], side) / 16) * 16, 64), pixels)) }
        let fine = blurred.map { Int(sheets[$0].fine) }.max() ?? 0
        if !blurred.isEmpty, soft == nil || soft!.width < fine || soft!.width > fine * 2 || soft!.arrayLength < slices {
            soft = try Self.texture(r.device, .rgba16Float, fine, fine, small: false, slices: slices)
            loose = try (0..<(slices > blurred.count ? 4 : 2)).map { _ in try Self.texture(r.device, .rgba16Float, fine, fine, small: false) }
        }
        // The groups whose glass needs a picture of what is below end a part of the drawing.
        var ends: [Int] = []
        for i in sheets.indices.dropFirst() where sheets[i].looks != 0 {
            let start = sheets.firstIndex { $0.group == sheets[i].group && $0.n > 0 }!
            if ends.last != start { ends.append(start) }
        }
        if !ends.isEmpty, views.first.map({ $0.width != out.width || $0.height != out.height }) ?? true || views.count < min(ends.count, 2) {
            views = try (0..<min(ends.count, 2)).map { _ in try Self.texture(r.device, .rgba16Float, out.width, out.height, small: false) }
        }
        var view = View(mono: look.isMono ? 1 : 0, screened: look == .tintedDark ? 1 : 0, size: SIMD2(Float(size.x), Float(size.y)), stage: SIMD3(Float(stage.r), Float(stage.g), Float(stage.b)), plate: plate, tint: grey, flat: Float(flat), rims: Float(rims), through: Float(through))
        guard let about = r.device.makeBuffer(bytes: sheets, length: MemoryLayout<Sheet>.stride * sheets.count), let e = commands.makeComputeCommandEncoder() else { throw IconRenderer.Failure.noMemory }
        defer { e.endEncoding() }
        let whole = groups.isEmpty ? [IconRenderer.whole(.init(), [], of: document, 1).0] : groups, clear = fades.isEmpty ? [Float](repeating: 0, count: 33) : fades
        func go(_ name: String, _ textures: [MTLTexture?], _ w: Int, _ h: Int) {
            e.setComputePipelineState(r.kernels[name]!)
            for (i, t) in textures.enumerated() { e.setTexture(t, index: i) }
            e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        }
        /// Where glass is that bends others of its group, from there to there.
        func bending(_ some: Range<Int>) -> (SIMD2<Int32>, SIMD2<Int32>)? {
            var low = SIMD2<Double>(repeating: .infinity), high = -low
            for i in some where deep && sheets[i].looks & 7 == 5 {
                let p = SIMD4<Double>(sheets[i].part), to = camera.plane(Double(planes[i]), of: top, size)
                for c in [SIMD2(p.x, p.y), SIMD2(p.x + p.z, p.y), SIMD2(p.x, p.y + p.w), SIMD2(p.x + p.z, p.y + p.w)] {
                    let h = to * SIMD3(c, 1)
                    guard h.z > 1e-6 else { return (.zero, SIMD2(Int32(out.width), Int32(out.height))) }
                    low = pointwiseMin(low, SIMD2(h.x, h.y) / h.z); high = pointwiseMax(high, SIMD2(h.x, h.y) / h.z)
                }
            }
            low = pointwiseMax(low - 2, .zero); high = pointwiseMin(high + 2, size)
            return low.x < high.x && low.y < high.y ? (SIMD2<Int32>(low), SIMD2<Int32>(high)) : nil
        }
        var below = none
        for (part, stop) in (ends + [sheets.count]).enumerated() {
            let last = stop == sheets.count, to = last ? out : views[part % 2]
            view.first = Int32(part == 0 ? 0 : ends[part - 1]); view.last = Int32(stop); view.begins = part == 0 ? 1 : 0; view.ends = last ? 1 : 0
            let bent = bending(max(Int(view.first), 1)..<stop)
            (view.low, view.high) = bent ?? (.zero, .zero)
            e.setBytes(&view, length: MemoryLayout<View>.stride, index: 0); e.setBuffer(about, offset: 0, index: 1)
            e.setBytes(whole, length: MemoryLayout<IconRenderer.Whole>.stride * whole.count, index: 2); e.setBytes(clear, length: clear.count * 4, index: 3)
            let all = [fills, shades, glass, marks, bends ?? none, base, rim, below, soft ?? many, joint ?? none, to]
            go(old ? "stackOld" : "stack", all, out.width, out.height)
            if let (low, high) = bent { go("stackThrough", all, Int(high.x - low.x), Int(high.y - low.y)) }
            below = to
            guard !last else { break }
            for i in blurred where sheets[i].group == sheets[stop].group {
                // Only where the glass is, and as far around as the blur reaches.
                let fine = sheets[i].fine, bell = IconRenderer.bell(blurs[Int(sheets[i].group)] * Double(fine), Look.blurReach), reach = Int32(bell.count / 2), part = sheets[i].part * fine
                let low = SIMD2(Int32(part.x), Int32(part.y)) &- 2, high = SIMD2(Int32((part.x + part.z).rounded(.up)), Int32((part.y + part.w).rounded(.up))) &+ 2
                func room(_ x: Int32, _ y: Int32) -> (start: SIMD2<Int32>, w: Int, h: Int) {
                    let a = pointwiseMax(low &- SIMD2(x, y), .zero), b = pointwiseMin(high &+ SIMD2(x, y), SIMD2(repeating: Int32(fine))); return (a, Int(b.x - a.x), Int(b.y - a.y))
                }
                let all = room(reach, reach), across = room(0, reach), done = room(0, 0)
                var sheet = sheets[i]; sheet.startX = Float(all.start.x); sheet.startY = Float(all.start.y)
                e.setBytes(&sheet, length: MemoryLayout<Sheet>.stride, index: 0); e.setBytes(&view, length: MemoryLayout<View>.stride, index: 1)
                let pictures = sheet.looks & 4 != 0 ? [loose[0], loose[2], loose[3]] : [loose[0]]
                if pictures.count > 1 {
                    var which = SIMD2(Int32(over[i]!), Int32(i)), end = whole[Int(sheet.group)]
                    e.setBuffer(about, offset: 0, index: 2); e.setBytes(&end, length: MemoryLayout<IconRenderer.Whole>.stride, index: 3)
                    e.setBytes(clear, length: clear.count * 4, index: 4); e.setBytes(&which, length: MemoryLayout<SIMD2<Int32>>.stride, index: 5)
                    go(old ? "stackGatherAllOld" : "stackGatherAll", [fills, shades, glass, marks, bends ?? none, rim, below, soft, joint ?? none] + pictures, all.w, all.h)
                } else { go("stackGather", [below, bends ?? none, loose[0]], all.w, all.h) }
                e.setBytes(bell, length: bell.count * 4, index: 1)
                for (k, picture) in pictures.enumerated() {
                    var soften = Soften(way: SIMD2(1, 0), start: across.start, size: Int32(fine), reach: reach, slice: -1, onPlate: k == 0 && sheet.looks & 1 == 0 ? 1 : 0)
                    e.setBytes(&soften, length: MemoryLayout<Soften>.stride, index: 0)
                    go("stackBlur", [picture, base, loose[1], soft], across.w, across.h)
                    soften.way = SIMD2(0, 1); soften.start = done.start; soften.slice = sheet.soft + Int32(k); e.setBytes(&soften, length: MemoryLayout<Soften>.stride, index: 0)
                    go("stackBlur", [loose[1], base, loose[0], soft], done.w, done.h)
                }
            }
        }
    }

    /// The light on all glass and on the icon's edge.
    private func shine(_ light: Double, _ commands: MTLCommandBuffer) throws {
        guard let e = commands.makeComputeCommandEncoder() else { throw IconRenderer.Failure.noMemory }
        let toward = SIMD2<Float>(Float(sin(light)), Float(-cos(light))), threads = MTLSize(width: 16, height: 16, depth: 1), unit = Float(Double(pixels) / IconDocument.canvas)
        let old = document.generation == .ios26, points = Double(pixels)   // (as if it was shown at 1x: always one of the large ones, which look alike)
        e.setComputePipelineState(r.kernels[old ? "lightLayerOld" : "lightLayer"]!); e.setTexture(edges, index: 0); e.setTexture(glass, index: 1); e.setTexture(marks, index: 2)
        for i in sheets.indices where sheets[i].has & 4 != 0 {
            let group = document.groups[homes[i].group], place = homes[i].place
            if old {
                guard let g = IconRenderer.lightOld(group, of: document, unit: unit, points: points, toward) else { continue }
                var shine = ShineOld(glass: g, place: place)
                e.setBytes(&shine, length: MemoryLayout<ShineOld>.stride, index: 0)
            } else {
                guard let g = IconRenderer.light(group, of: document, pixels: pixels, toward) else { continue }
                var shine = Shine(glass: g, place: place)
                e.setBytes(&shine, length: MemoryLayout<Shine>.stride, index: 0)
            }
            e.dispatchThreads(MTLSize(width: homes[i].size.0 + 2 * Self.pad, height: homes[i].size.1 + 2 * Self.pad, depth: 1), threadsPerThreadgroup: threads)
        }
        if old {
            var on = IconRenderer.Rim(unit: unit, light: toward, line: 0), rim4 = IconRenderer.rimOld(document, points)
            e.setComputePipelineState(r.kernels["lightRimOld"]!)
            e.setBytes(&on, length: MemoryLayout<IconRenderer.Rim>.stride, index: 0); e.setBytes(&rim4, length: rim4.count * 4, index: 1)
            for (i, t) in [frame.shape, frame.field, base, rim].enumerated() { e.setTexture(t, index: i) }
            e.dispatchThreads(MTLSize(width: pixels, height: pixels, depth: 1), threadsPerThreadgroup: threads)
            e.endEncoding()
            Self.shrink([marks, rim], commands)
            return
        }
        let edge = Look.rim(document.appearance, pixels)
        var on = IconRenderer.Plate(unit: unit, screened: 0, light: toward, plate: .zero, tint: .zero, glass: 0, sharp: Float(edge.sharp), soft: Float(edge.soft), dark: Float(edge.dark), darkReach: Float(edge.darkReach))
        var line = document.appearance.isMono ? 0 : Float(Look.edges(pixels).line)
        e.setComputePipelineState(r.kernels["lightRim"]!)
        e.setBytes(&on, length: MemoryLayout<IconRenderer.Plate>.stride, index: 0); e.setBytes(&line, length: 4, index: 1)
        for (i, t) in [frame.shape, frame.field, rim].enumerated() { e.setTexture(t, index: i) }
        e.dispatchThreads(MTLSize(width: pixels, height: pixels, depth: 1), threadsPerThreadgroup: threads)
        e.endEncoding()
        Self.shrink([marks, rim], commands)
    }

    private typealias Steps = IconRenderer.Steps

    /// Around every layer's place in the atlases (`stackPad`).
    static let pad = 16
    /// Places for parts of these sizes, in rows, and how large the whole gets.
    static func pack(_ sizes: [(Int, Int)]) -> ([SIMD2<Int32>], Int, Int) {
        let room = sizes.map { (($0.0 + 2 * pad + 3) / 4 * 4, ($0.1 + 2 * pad + 3) / 4 * 4) }, order = room.indices.sorted { room[$0].1 > room[$1].1 }
        var places = [SIMD2<Int32>](repeating: .zero, count: sizes.count), best = (Int.max, 4, 4)
        let widest = room.map(\.0).max() ?? 4, all = room.reduce(0) { $0 + $1.0 * $1.1 }
        for wide in Set([1.0, 1.15, 1.3, 1.5, 1.75, 2, 2.5].map { min(max(widest, Int(Double(all).squareRoot() * $0) / 4 * 4), 16384) }).sorted() {
            var at = [SIMD2<Int32>](repeating: .zero, count: sizes.count), x = 0, y = 0, row = 0, used = 4
            for i in order {
                if x + room[i].0 > wide { y += row; x = 0; row = 0 }
                at[i] = SIMD2(Int32(x + pad), Int32(y + pad)); x += room[i].0; row = max(row, room[i].1); used = max(used, x)
            }
            if used * (y + row) < best.0, y + row <= 16384 { best = (used * (y + row), used, max(y + row, 4)); places = at }
        }
        return (places, best.1, best.2)
    }

    private static func texture(_ d: MTLDevice, _ f: MTLPixelFormat, _ w: Int, _ h: Int, small: Bool = true, slices: Int = 0, shared: Bool = false) throws -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: small)
        if small { t.mipmapLevelCount = min(t.mipmapLevelCount, 5) }   // (as far as the room around the parts goes)
        if slices > 0 { t.textureType = .type2DArray; t.arrayLength = slices }
        t.usage = [.shaderRead, .shaderWrite]; t.storageMode = shared ? d.storage : .private
        guard let t = d.makeTexture(descriptor: t) else { throw IconRenderer.Failure.noMemory }
        return t
    }
    private static func single(_ m: simd_double3x3) -> simd_float3x3 { simd_float3x3(SIMD3<Float>(m.columns.0), SIMD3<Float>(m.columns.1), SIMD3<Float>(m.columns.2)) }
    /// The smaller versions of these.
    private static func shrink(_ all: [MTLTexture], _ c: MTLCommandBuffer) {
        guard let b = c.makeBlitCommandEncoder() else { return }
        for t in all where t.mipmapLevelCount > 1 { b.generateMipmaps(for: t) }
        b.endEncoding()
    }

    // As the shaders lay them out.
    struct Place { var from: SIMD2<Int32>, at: SIMD2<Int32> }
    private struct Depth { var place: Place, unit: Float, joined: Int32 }
    private struct DepthOld { var place: Place, unit: Float, reach: Float }
    private struct Shine { var glass: IconRenderer.Glass, place: Place }
    private struct ShineOld { var glass: IconRenderer.GlassOld, place: Place }
    private struct Soften { var way: SIMD2<Int32>, start: SIMD2<Int32>, size: Int32, reach: Int32, slice: Int32, onPlate: Int32 }
    private struct View { var first: Int32 = 0, last: Int32 = 0, begins: Int32 = 0, ends: Int32 = 0, mono: Int32, screened: Int32, size: SIMD2<Float>, stage: SIMD3<Float>, plate: SIMD3<Float>, tint: SIMD3<Float>, flat: Float, rims: Float, through: Float, low = SIMD2<Int32>.zero, high = SIMD2<Int32>.zero }
    private struct Sheet {
        var from = matrix_identity_float3x3, to = matrix_identity_float3x3, part = SIMD4<Float>.zero, place = SIMD4<Float>.zero
        var piece = IconRenderer.Piece(opacity: 1, mode: 0, grey: 0, masked: 0)
        var group: Int32 = -1, has: Int32 = 0, looks: Int32 = 0, soft: Int32 = 0
        var strength: Float = 0, reach: Float = 1, inset: Float = 0, n: Float = 0
        var fine: Float = 1, startX: Float = 0, startY: Float = 0, spare: Float = 0
    }
}
