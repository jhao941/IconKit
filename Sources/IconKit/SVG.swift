import CoreGraphics
import Foundation
import ImageIO

/// An SVG file, read into shapes and drawn with Core Graphics (iOS has no public reader). Once read nothing in it changes.
///
/// Shapes, groups, `use`, fills, strokes, gradients, clips, masks, embedded pictures, opacity and simple style sheets, all as the
/// system's reader takes them, which an icon's look depends on, also where it departs from the standard: `display`, `visibility`,
/// `clip-rule`, blend modes and a clip path's own transform don't count; an attribute goes before a style sheet; a fill it doesn't
/// know (`#rrggbbaa` is one) is black; an opacity within others counts them again. Not text, filters, patterns or markers.
final class SVG: @unchecked Sendable {
    /// Which opacities and colours count.
    enum Reading: Equatable {
        case own
        /// As `own`, with the greys Clear and Tinted turn a gradient's stops into.
        case grey
        /// Only the shape: whatever can be seen is opaque.
        case shape
        /// What iOS 26 takes for the shape: every outline filled, whether that can be seen or not, with its stroke. Only a group at opacity 0
        /// doesn't count, and pictures keep their opacity. Notes how far iOS thinks that reaches, where it cuts it off (see `Reach.unit`).
        case filled(Reach)
        /// Shapes at opacity 0 as well. Notes how far they reach.
        case everything(Reach)
        /// Only the shapes of one tone, opaque or, if `clear`, as clear as they are in the file.
        case tone(Tone, clear: Bool)

        var fills: Bool { if case .filled = self { true } else { false } }
    }
    /// What a file of two tones is told apart by: `primary` is what is opaque, `secondary` whatever is partly clear.
    enum Tone: Hashable, Sendable { case primary, secondary }
    /// The box around everything drawn, in the context's own points.
    final class Reach: Equatable {
        var box = CGRect.null
        /// Whether shapes without a fill count as well.
        let fills: Bool
        /// For `filled`: how many points a unit of the canvas has. iOS 26 takes the strokes of paths, lines and polygons for as wide as in the file there,
        /// however large the layer is.
        let unit: Double
        /// For `filled`: how far it really goes.
        var whole = CGRect.null
        init(fills: Bool = false, unit: Double = 1) { self.fills = fills; self.unit = unit }
        static func == (a: Reach, b: Reach) -> Bool { a === b }
    }

    let size: CGSize
    /// Whether anything in it is partly clear.
    let partlyClear: Bool
    private let root: Element
    private var ids: [String: Element] = [:]

    init?(contentsOf url: URL) {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let reader = Reader(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()   // (what was read before a mistake is drawn)
        guard let root = reader.root, root.name == "svg" else { return nil }
        self.root = root
        let box = root.box, w = root.length("width", of: box.map { Double($0.width) } ?? 100), h = root.length("height", of: box.map { Double($0.height) } ?? 100)
        let shape = box ?? CGRect(x: 0, y: 0, width: 100, height: 100)
        size = CGSize(width: w ?? h.map { $0 * shape.width / shape.height } ?? shape.width, height: h ?? w.map { $0 * shape.height / shape.width } ?? shape.height)
        guard size.width > 0, size.height > 0 else { return nil }
        partlyClear = reader.clear
        let view = box?.size ?? size
        root.each { e in
            if let id = e.own["id"], ids[id] == nil { ids[id] = e }
            e.path = e.outline(view)
            e.transform = e.own["transform"].map(Element.matrix)
            if e.name == "image" { e.picture = e.embedded() }
        }
    }

    /// Draws the page into `page` of a context whose y points up.
    func draw(in c: CGContext, _ page: CGRect, _ reading: Reading = .own) {
        c.saveGState()
        defer { c.restoreGState() }
        c.clip(to: page.insetBy(dx: 1e-6 * page.width, dy: 1e-6 * page.height).integral)   // (`Artwork` cuts the pixels its edges run through)
        c.translateBy(x: page.minX, y: page.maxY)
        c.scaleBy(x: page.width / size.width, y: -page.height / size.height)
        if let fit = root.fit(CGRect(origin: .zero, size: size)) { c.concatenate(fit) }
        var s = Style()
        s.take(root)
        for e in root.children { draw(e, s, in: c, reading, 0) }
    }

    // ---- Drawing

    private func draw(_ e: Element, _ above: Style, in c: CGContext, _ reading: Reading, _ depth: Int) {
        guard depth < 64, Self.seen.contains(e.name) else { return }
        var s = above
        s.take(e)
        s.seen *= min(max(e.number("opacity") ?? 1, 0), 1)
        c.saveGState()
        defer { c.restoreGState() }
        if let clip = target(e.own["clip-path"]) { self.clip(c, to: clip, of: e) }
        if let t = e.transform { c.concatenate(t) }
        let mask = target(e.own["mask"]), own = reading.fills && !Self.whole.contains(e.name) ? 1 : Self.opacity(e.number("opacity") ?? 1, reading.fills && e.name == "image" ? .own : reading)
        guard own > 0 else { return }
        let layered = mask?.name == "mask" || own < 1
        if layered {
            if own < 1 { s.opacity *= own; c.setAlpha(s.opacity) }
            c.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        switch e.name {
        case "use":
            c.translateBy(x: e.length("x", of: size.width) ?? 0, y: e.length("y", of: size.height) ?? 0)
            if let t = target(e.link) {
                if t.name == "symbol" { inner(t, e, s, in: c, reading, depth) } else { draw(t, s, in: c, reading, depth + 1) }
            }
        case "svg":
            c.translateBy(x: e.length("x", of: size.width) ?? 0, y: e.length("y", of: size.height) ?? 0)
            inner(e, e, s, in: c, reading, depth)
        case "image": if Self.has(s.seen, reading) { picture(e, in: c, reading) }
        default:
            if case .filled(let reach) = reading, let path = e.path {
                let whole = Self.reach(path, s, in: c)
                reach.whole = reach.whole.union(whole)
                reach.box = reach.box.union(Self.drawn.contains(e.name) ? Self.reach(path, s, in: c, reach.unit) : whole)
            }
            if let path = e.path { shape(e.name == "rect" || path.isRect(nil) ? Self.firm(path, in: c, reading) : path, s, in: c, reading) }
            for child in e.children { draw(child, s, in: c, reading, depth + 1) }
        }
        if layered {
            if let mask, mask.name == "mask", let i = self.mask(mask, over: e, like: c, reading, depth) {
                c.concatenate(c.ctm.inverted())
                c.setBlendMode(.destinationIn)
                c.draw(i, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
            }
            c.endTransparencyLayer()
        }
    }

    /// The content of an `svg` or `symbol`, in the size `by` gives it.
    private func inner(_ e: Element, _ by: Element, _ s: Style, in c: CGContext, _ reading: Reading, _ depth: Int) {
        let place = CGRect(x: 0, y: 0, width: by.length("width", of: size.width) ?? e.length("width", of: size.width) ?? size.width, height: by.length("height", of: size.height) ?? e.length("height", of: size.height) ?? size.height)
        if e.own["overflow"] != "visible" { c.clip(to: place) }
        if let fit = e.name == "symbol" ? e.box.map({ Element.fit($0, place, "none") }) : e.fit(place) { c.concatenate(fit) }
        var s = s
        s.take(e)
        for child in e.children { draw(child, s, in: c, reading, depth + 1) }
    }

    private func shape(_ path: CGPath, _ s: Style, in c: CGContext, _ reading: Reading) {
        let rule: CGPathFillRule = s.evenOdd ? .evenOdd : .winding
        if reading.fills {
            c.setFillColor(CGColor(gray: 0, alpha: 1)); c.addPath(path); c.fillPath(using: rule)
        } else {
            var fill = s.fill
            if case .everything(let reach) = reading, reach.fills, case .none = fill { fill = .color(RGBA(0, 0, 0)) }
            if has(fill, s.seen * s.fillOpacity, reading) { paint(fill, Self.opacity(s.fillOpacity, reading), path.boundingBoxOfPath, in: c, reading, rule) { c.addPath(path) } }
        }
        guard s.width > 0 else { return }
        if case .none = s.stroke { return }
        let line = (s.dash.isEmpty ? path : path.copy(dashingWithPhase: s.dashPhase, lengths: s.dash)).copy(strokingWithWidth: s.width, lineCap: s.cap, lineJoin: s.join, miterLimit: s.miter)
        if reading.fills { c.addPath(line); c.fillPath(); return }
        guard has(s.stroke, s.seen * s.strokeOpacity, reading) else { return }
        paint(s.stroke, Self.opacity(s.strokeOpacity, reading), line.boundingBoxOfPath, in: c, reading, .winding) { c.addPath(line) }
    }

    /// Whether something that can be seen this much belongs to the tone that is read, if one is.
    private static func has(_ seen: Double, _ reading: Reading) -> Bool {
        guard case .tone(let tone, _) = reading else { return true }
        return (seen > 0.99) == (tone == .primary)
    }
    private func has(_ p: Paint, _ seen: Double, _ reading: Reading) -> Bool {
        guard case .tone = reading else { return true }
        var most = 1.0
        switch p {
        case .none: return false
        case .color(let c): most = c.a
        case .server(let id): if let g = ids[id] { most = stops(g, 1, .own).map(\.opacity).max() ?? 1 }   // (as its most opaque stop)
        }
        return Self.has(seen * most, reading)
    }

    /// The box around a shape and its stroke, in the context's points. `unit`: the stroke is as wide as the file has it, in these units.
    private static func reach(_ path: CGPath, _ s: Style, in c: CGContext, _ unit: Double? = nil) -> CGRect {
        func line(_ p: CGPath, _ width: Double) -> CGPath { p.copy(strokingWithWidth: width, lineCap: s.cap, lineJoin: s.join, miterLimit: s.miter) }
        var t = c.ctm
        guard let there = path.copy(using: &t) else { return .null }
        let box = there.boundingBoxOfPath
        guard s.width > 0 else { return box }
        if case .none = s.stroke { return box }
        return box.union((unit.map { line(there, s.width * $0) } ?? line(path, s.width).copy(using: &t))?.boundingBoxOfPath ?? .null)
    }

    /// A rectangle's edges, where they run through pixels: the system draws those that lie a quarter in a pixel at 0.16, not 0.25 (other
    /// shapes plainly), so they move by as much.
    private static func firm(_ path: CGPath, in c: CGContext, _ reading: Reading) -> CGPath {
        if case .everything = reading { return path }
        let t = c.ctm
        guard (t.b == 0 && t.c == 0) || (t.a == 0 && t.d == 0) else { return path }
        let r = path.boundingBoxOfPath.applying(t)
        func low(_ x: Double) -> Double { let f = x.rounded(.up); return f - Artwork.curve(f - x) }
        func high(_ x: Double) -> Double { let f = x.rounded(.down); return f + Artwork.curve(x - f) }
        guard r.width > 1, r.height > 1 else { return path }
        let x = low(r.minX), y = low(r.minY), w = high(r.maxX) - x, h = high(r.maxY) - y
        guard w > 0, h > 0 else { return path }
        var m = t.concatenating(CGAffineTransform(a: w / r.width, b: 0, c: 0, d: h / r.height, tx: x - r.minX * w / r.width, ty: y - r.minY * h / r.height)).concatenating(t.inverted())
        return path.copy(using: &m) ?? path
    }

    private func paint(_ p: Paint, _ opacity: Double, _ box: CGRect, in c: CGContext, _ reading: Reading, _ rule: CGPathFillRule, _ outline: () -> Void) {
        guard opacity > 0 else { return }
        if case .everything(let reach) = reading {
            // (Where something cuts it off, as far as that.)
            var r = box.applying(c.ctm), t = c.ctm; let cut = c.boundingBoxOfClipPath.applying(t)
            if t.b != 0 && t.c != 0 { outline(); if let p = c.path?.copy(using: &t) { r = p.boundingBoxOfPath }; c.beginPath() }
            let both = r.intersection(cut)
            if r.width - both.width > 1 || r.height - both.height > 1 { r = both }
            reach.box = reach.box.union(r)
        }
        var color: RGBA
        switch p {
        case .none: return
        case .color(let k): color = k
        case .server(let id):
            guard let g = ids[id], g.name.hasSuffix("Gradient") else { color = RGBA(0, 0, 0); break }
            let stops = self.stops(g, opacity, reading)
            guard let last = stops.last else { return }
            if stops.count > 1, let place = Place(g, chain(g), box, size) {
                c.saveGState()
                outline()
                c.clip(using: rule)
                place.draw(stops, in: c)
                c.restoreGState()
                return
            }
            guard stops.count == 1 || chain(g).contains(where: { $0.own["r"] != nil }) else { return }
            color = last.color; color.a = last.opacity / opacity
        }
        color.a = Self.opacity(color.a, reading)
        c.setFillColor(CGColor(colorSpace: Colors.extendedSRGB, components: [color.r, color.g, color.b, color.a * opacity])!)
        outline()
        c.fillPath(using: rule)
    }

    private func picture(_ e: Element, in c: CGContext, _ reading: Reading) {
        guard let i = e.picture else { return }
        let w = e.length("width", of: size.width) ?? Double(i.width), h = e.length("height", of: size.height) ?? Double(i.height)
        let place = CGRect(x: e.length("x", of: size.width) ?? 0, y: e.length("y", of: size.height) ?? 0, width: w, height: h)
        let fit = Element.fit(CGRect(x: 0, y: 0, width: i.width, height: i.height), place, e.own["preserveAspectRatio"])
        if case .filled(let reach) = reading { reach.box = reach.box.union(place.applying(c.ctm)); reach.whole = reach.whole.union(place.applying(c.ctm)) }
        c.saveGState()
        c.clip(to: place)
        c.concatenate(fit)
        c.translateBy(x: 0, y: CGFloat(i.height))
        c.scaleBy(x: 1, y: -1)
        c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        c.restoreGState()
    }

    /// Every shape in one path, not cut by its rules; the clip path's own transform doesn't count, nor does that of what it cuts.
    private func clip(_ c: CGContext, to clip: Element, of e: Element) {
        guard clip.name == "clipPath" else { return }
        var base = CGAffineTransform.identity
        if clip.own["clipPathUnits"] == "objectBoundingBox" {
            guard let b = extent(e).map({ e.transform.map($0.applying) ?? $0 }) else { return }
            base = CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY)
        }
        let all = CGMutablePath()
        for child in clip.children {
            var t = child.transform ?? .identity, shape = child
            if child.name == "use", let to = target(child.link) {
                t = (to.transform ?? .identity).concatenating(CGAffineTransform(translationX: child.length("x", of: size.width) ?? 0, y: child.length("y", of: size.height) ?? 0)).concatenating(t)
                shape = to
            }
            if let path = shape.path { all.addPath(path, transform: t.concatenating(base)) }
        }
        c.addPath(all)
        c.clip()
    }

    /// A mask as the opacity of a picture of the context's size: how light it is there (its light in D50, coded).
    private func mask(_ m: Element, over e: Element, like c: CGContext, _ reading: Reading, _ depth: Int) -> CGImage? {
        guard c.width > 0, let k = CGContext(data: nil, width: c.width, height: c.height, bitsPerComponent: 16, bytesPerRow: c.width * 8, space: Colors.extendedSRGB, bitmapInfo: Artwork.info) else { return nil }
        k.concatenate(c.ctm)
        if let t = m.transform { k.concatenate(t) }
        let whole = m.own["maskUnits"] == "userSpaceOnUse", box = whole ? nil : extent(e)
        if whole || box != nil {
            func side(_ name: String, _ of: Double, _ from: Double, _ instead: Double) -> Double { let v = m.length(name, of: whole ? of : 1) ?? instead * (whole ? of : 1); return whole ? v : from + v * of }
            let b = box ?? CGRect(origin: .zero, size: size), x = side("x", b.width, b.minX, -0.1), y = side("y", b.height, b.minY, -0.1)
            k.clip(to: CGRect(x: x, y: y, width: side("width", b.width, 0, 1.2), height: side("height", b.height, 0, 1.2)))
        }
        if m.own["maskContentUnits"] == "objectBoundingBox", let b = extent(e) { k.concatenate(CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.minX, ty: b.minY)) }
        var s = Style()
        s.take(m)
        for child in m.children { draw(child, s, in: k, Self.inMask(reading), depth + 1) }
        guard let p = k.data?.assumingMemoryBound(to: Half.self) else { return nil }
        for q in stride(from: 0, to: k.bytesPerRow / 2 * k.height, by: 4) where p[q + 3] > 0 {
            let a = Double(p[q + 3]), y = 0.2225 * Colors.light(Double(p[q]) / a) + 0.7169 * Colors.light(Double(p[q + 1]) / a) + 0.0606 * Colors.light(Double(p[q + 2]) / a)
            p[q + 3] = Half(min(max(Colors.coded(y), 0), 1) * a)
            p[q] = 0; p[q + 1] = 0; p[q + 2] = 0
        }
        return k.makeImage()
    }

    /// (A mask counts whole, whichever tone it cuts.)
    private static func inMask(_ reading: Reading) -> Reading {
        switch reading {
        case .grey, .tone: .own
        case .filled: .shape
        default: reading
        }
    }

    /// The box around an element's shapes, in its own units.
    private func extent(_ e: Element, _ depth: Int = 0) -> CGRect? {
        guard depth < 64 else { return nil }
        var all = e.path?.boundingBoxOfPath ?? .null
        for child in e.children + (e.name == "use" ? [target(e.link)].compactMap { $0 } : []) where Self.seen.contains(child.name) {
            if let b = extent(child, depth + 1) { all = all.union(child.transform.map(b.applying) ?? b) }
        }
        return all.isNull ? nil : all
    }

    private func target(_ s: String?) -> Element? {
        guard let s, let hash = s.firstIndex(of: "#") else { return nil }
        return ids[String(s[s.index(after: hash)...].prefix { !")\"' ".contains($0) })]
    }

    private static func opacity(_ v: Double, _ reading: Reading) -> Double {
        switch reading {
        case .own, .grey, .tone(_, clear: true): min(max(v, 0), 1)
        case .shape, .filled, .tone: v > 0 ? 1 : 0
        case .everything: 1
        }
    }

    /// Those whose own opacity counts in `filled`.
    private static let whole: Set<String> = ["g", "svg", "image"]
    /// Those whose strokes iOS 26 doesn't scale in `Reach.unit`.
    private static let drawn: Set<String> = ["path", "line", "polyline", "polygon"]
    private static let seen: Set<String> = ["g", "svg", "use", "image", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon"]

    // ---- Gradients

    private struct Stop { var offset: Double, color: RGBA, opacity: Double }

    /// A gradient and those it takes its values from.
    private func chain(_ g: Element) -> [Element] {
        var all = [g]
        while all.count < 8, let next = target(all.last!.link), !all.contains(where: { $0 === next }) { all.append(next) }
        return all
    }

    /// The stops as the system mixes them: premultiplied (a clear stop's own colour doesn't show on the way to it), in sRGB, their
    /// colours cut to Generic RGB. In Clear and Tinted each is the grey as bright as its light (an SVG's other colours aren't).
    private func stops(_ g: Element, _ opacity: Double, _ reading: Reading) -> [Stop] {
        let whole: Bool = switch reading { case .shape, .filled, .everything, .tone(_, clear: false): true; default: false }
        guard let from = chain(g).first(where: { $0.children.contains { $0.name == "stop" } }) else { return [] }
        var stops: [Stop] = []
        for e in from.children where e.name == "stop" {
            var c = Self.color(e.own["stop-color"] ?? "black", RGBA(0, 0, 0)) ?? RGBA(0, 0, 0), k = Colors.convert(c, from: Colors.extendedSRGB, to: Self.generic)
            let a = whole ? 1 : min(max(e.number("stop-opacity") ?? 1, 0), 1)
            k = RGBA(min(max(k.r, 0), 1), min(max(k.g, 0), 1), min(max(k.b, 0), 1))
            c = Colors.convert(k, from: Self.generic, to: Colors.extendedSRGB)
            if reading == .grey {
                let v = Colors.coded(0.2126 * Colors.light(c.r) + 0.7152 * Colors.light(c.g) + 0.0722 * Colors.light(c.b))
                c = RGBA(v, v, v)
            }
            stops.append(Stop(offset: max(min(max(e.number("offset") ?? 0, 0), 1), stops.last?.offset ?? 0), color: c, opacity: a * opacity))
        }
        // Core Graphics mixes straight: so with stops in between that come out the same.
        var all: [Stop] = []
        for (a, b) in zip(stops, stops.dropFirst()) {
            all.append(a)
            guard b.offset > a.offset, a.opacity != b.opacity else { continue }
            for i in 1...16 {
                let t = Double(i) / 16, o = a.opacity + (b.opacity - a.opacity) * t
                // Where nothing is left to divide by, the colour it comes from.
                func mix(_ x: Double, _ y: Double) -> Double { o > 1e-6 ? (x * a.opacity * (1 - t) + y * b.opacity * t) / o : x }
                all.append(Stop(offset: a.offset + (b.offset - a.offset) * t, color: RGBA(mix(a.color.r, b.color.r), mix(a.color.g, b.color.g), mix(a.color.b, b.color.b)), opacity: o))
            }
        }
        return all + stops.suffix(1)
    }
    /// `kCGColorSpaceGenericRGB`, which Swift has no name for.
    private static let generic = CGColorSpace(name: "kCGColorSpaceGenericRGB" as CFString) ?? Colors.extendedSRGB

    /// Where a gradient lies.
    private struct Place {
        var start = CGPoint.zero, stop = CGPoint.zero, inner = 0.0, outer: Double?, transform: CGAffineTransform

        /// nil: it has no length, or the shape no size to go by.
        init?(_ g: Element, _ chain: [Element], _ box: CGRect, _ page: CGSize) {
            func first(_ name: String) -> Element? { chain.first { $0.own[name] != nil } }
            let onPage = first("gradientUnits")?.own["gradientUnits"] == "userSpaceOnUse"
            transform = first("gradientTransform")?.own["gradientTransform"].map(Element.matrix) ?? .identity
            if !onPage {
                guard box.width > 0, box.height > 0 else { return nil }
                transform = transform.concatenating(CGAffineTransform(a: box.width, b: 0, c: 0, d: box.height, tx: box.minX, ty: box.minY))
            }
            guard abs(transform.a * transform.d - transform.b * transform.c) > 1e-12 else { return nil }
            func value(_ name: String, _ whole: Double, _ share: Double) -> Double { let of = onPage ? whole : 1; return first(name)?.length(name, of: of) ?? share * of }
            let w = page.width, h = page.height
            if g.name == "linearGradient" {
                start = CGPoint(x: value("x1", w, 0), y: value("y1", h, 0)); stop = CGPoint(x: value("x2", w, 1), y: value("y2", h, 0))
                guard start != stop else { return nil }
            } else {
                let d = (w * w + h * h).squareRoot() / 2.0.squareRoot(), r = value("r", d, 0.5)
                stop = CGPoint(x: value("cx", w, 0.5), y: value("cy", h, 0.5))
                start = CGPoint(x: first("fx") == nil ? stop.x : value("fx", w, 0.5), y: first("fy") == nil ? stop.y : value("fy", h, 0.5))
                inner = value("fr", d, 0); outer = r
                guard r > 0 else { return nil }
            }
        }

        func draw(_ stops: [Stop], in c: CGContext) {
            let parts = stops.flatMap { s -> [CGFloat] in [s.color.r, s.color.g, s.color.b, s.opacity] }, places = stops.map { CGFloat($0.offset) }
            guard let g = CGGradient(colorSpace: Colors.extendedSRGB, colorComponents: parts, locations: places, count: places.count) else { return }
            c.concatenate(transform)
            let on: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            if let outer { c.drawRadialGradient(g, startCenter: start, startRadius: inner, endCenter: stop, endRadius: outer, options: on) } else { c.drawLinearGradient(g, start: start, end: stop, options: on) }
        }
    }

    // ---- Colours and style

    fileprivate enum Paint { case none, color(RGBA), server(String) }

    /// What an element hands on to those in it.
    private struct Style {
        var fill = Paint.color(RGBA(0, 0, 0)), stroke = Paint.none, fillOpacity = 1.0, strokeOpacity = 1.0, evenOdd = false, color = RGBA(0, 0, 0)
        /// Of all the layers around it with an opacity.
        var opacity = 1.0
        /// How much of it can be seen by all the opacities in the file.
        var seen = 1.0
        var width = 1.0, cap = CGLineCap.butt, join = CGLineJoin.miter, miter = 4.0, dash: [CGFloat] = [], dashPhase = 0.0

        mutating func take(_ e: Element) {
            guard !e.own.isEmpty else { return }
            if let v = e.own["color"], v != "inherit" { color = SVG.color(v, color) ?? RGBA(0, 0, 0) }
            if let v = e.own["fill"], v != "inherit" { fill = SVG.paint(v, color) ?? .color(RGBA(0, 0, 0)) }
            if let v = e.own["stroke"], v != "inherit" { stroke = SVG.paint(v, color) ?? .none }
            if let v = e.number("fill-opacity") { fillOpacity = v }
            if let v = e.number("stroke-opacity") { strokeOpacity = v }
            if let v = e.own["fill-rule"], v != "inherit" { evenOdd = v == "evenodd" }
            if let v = e.length("stroke-width", of: 100) { width = v }
            if let v = e.number("stroke-miterlimit") { miter = max(v, 1) }
            if let v = e.own["stroke-linecap"] { cap = v == "round" ? .round : v == "square" ? .square : .butt }
            if let v = e.own["stroke-linejoin"] { join = v == "round" ? .round : v == "bevel" ? .bevel : .miter }
            if let v = e.own["stroke-dasharray"] {
                dash = v == "none" ? [] : Numbers.all(v).map { CGFloat($0) }
                if dash.count % 2 == 1 { dash += dash }
                if dash.contains(where: { $0 < 0 }) || !dash.contains(where: { $0 > 0 }) { dash = [] }
            }
            if let v = e.length("stroke-dashoffset", of: 100) { dashPhase = v }
        }
    }

    fileprivate static func paint(_ s: String, _ current: RGBA) -> Paint? {
        if s == "none" { return Paint.none }
        guard s.hasPrefix("url("), let hash = s.firstIndex(of: "#") else { return color(s, current).map(Paint.color) }
        return .server(String(s[s.index(after: hash)...].prefix { !")\"' ".contains($0) }))
    }

    /// nil: not one the system knows.
    static func color(_ text: String, _ current: RGBA) -> RGBA? {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("#"), let v = Int(s.dropFirst(), radix: 16) {
            switch s.count {
            case 4: return RGBA(Double(v >> 8) / 15, Double(v >> 4 & 15) / 15, Double(v & 15) / 15)
            case 7: return RGBA(Double(v >> 16) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
            default: return nil
            }
        }
        if s == "currentcolor" { return current }
        if let v = names[s] { return RGBA(Double(v >> 16) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255) }
        guard let open = s.firstIndex(of: "("), s.hasSuffix(")") else { return nil }
        var words = s[s.index(after: open)...].dropLast().split { ", \t\n".contains($0) }.map(String.init), space = ""
        if s[..<open] == "color", !words.isEmpty { space = words.removeFirst() }
        guard words.count == 3 || words.count == 4 else { return nil }
        func number(_ i: Int, _ whole: Double) -> Double { i >= words.count ? 1 : words[i].hasSuffix("%") ? (Double(words[i].dropLast()) ?? 0) / 100 : (Double(words[i]) ?? 0) / whole }
        switch (s[..<open], space) {
        case ("rgb", _), ("rgba", _): return RGBA(number(0, 255), number(1, 255), number(2, 255), number(3, 1))
        case ("hsl", _), ("hsla", _):
            let h = min(number(0, 255), 1) * 12, x = number(1, 100), l = number(2, 100)   // (the hue out of 255, not 360)
            func f(_ n: Double) -> Double { let k = (n + h + 12).truncatingRemainder(dividingBy: 12); return l - x * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1)) }
            return RGBA(f(0), f(8), f(4), number(3, 1))
        case ("color", "srgb"): return RGBA(number(0, 1), number(1, 1), number(2, 1), number(3, 1))
        case ("color", "display-p3"): return Colors.convert(RGBA(number(0, 1), number(1, 1), number(2, 1), number(3, 1)), from: Colors.extendedP3, to: Colors.extendedSRGB)
        default: return nil
        }
    }

    private static let names: [String: Int] = {
        let list = """
        aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a \
        burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b \
        darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 \
        darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff \
        dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520 \
        gray 808080 grey 808080 green 008000 greenyellow adff2f honeydew f0fff0 hotpink ff69b4 indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 \
        lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3 lightpink ffb6c1 \
        lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6 \
        magenta ff00ff maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a \
        mediumturquoise 48d1cc mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 \
        olivedrab 6b8e23 orange ffa500 orangered ff4500 orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 \
        peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 \
        seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb slateblue 6a5acd slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c \
        teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32
        """.split(whereSeparator: \.isWhitespace)
        return Dictionary(uniqueKeysWithValues: stride(from: 0, to: list.count - 1, by: 2).map { (String(list[$0]), Int(list[$0 + 1], radix: 16)!) })
    }()

    /// What `fill:red;opacity:.5` sets.
    private static func values(_ s: String) -> [String: String] {
        var all: [String: String] = [:]
        for one in s.split(separator: ";") {
            guard let colon = one.firstIndex(of: ":") else { continue }
            all[one[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)] = one[one.index(after: colon)...].replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return all
    }

    // ---- The file

    private final class Element {
        let name: String
        var own: [String: String], children: [Element] = [], path: CGPath?, transform: CGAffineTransform?, picture: CGImage?
        init(_ name: String, _ own: [String: String]) { self.name = name; self.own = own }

        var link: String? { own["href"] }
        func embedded() -> CGImage? {
            guard let s = link, s.hasPrefix("data:"), let comma = s.firstIndex(of: ","), let d = Data(base64Encoded: String(s[s.index(after: comma)...]), options: .ignoreUnknownCharacters),
                  let from = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(from, 0, nil)
        }

        func each(_ f: (Element) -> Void) { f(self); for c in children { c.each(f) } }

        func number(_ name: String) -> Double? {
            guard let s = own[name] else { return nil }
            return s.hasSuffix("%") ? Double(s.dropLast()).map { $0 / 100 } : Double(s)
        }
        /// In pixels; `of`: what 100 % is.
        func length(_ name: String, of whole: Double) -> Double? {
            guard let s = own[name]?.trimmingCharacters(in: .whitespaces), let end = s.lastIndex(where: { $0.isNumber || $0 == "." }), let v = Double(s[...end]) else { return nil }
            switch s[s.index(after: end)...] {
            case "%": return v / 100 * whole
            case "pt": return v * 4 / 3
            case "pc": return v * 16
            case "in": return v * 96
            case "cm": return v * 96 / 2.54
            case "mm": return v * 96 / 25.4
            case "em", "rem": return v * 16
            default: return v
            }
        }

        var box: CGRect? {
            let v = Numbers.all(own["viewBox"] ?? "")
            return v.count == 4 && v[2] > 0 && v[3] > 0 ? CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) : nil
        }
        /// From the view box to `place`.
        func fit(_ place: CGRect) -> CGAffineTransform? { box.map { Self.fit($0, place, own["preserveAspectRatio"]) } }
        static func fit(_ box: CGRect, _ place: CGRect, _ how: String?) -> CGAffineTransform {
            var x = place.width / box.width, y = place.height / box.height; let how = how ?? "xMidYMid meet"
            if !how.hasPrefix("none") { x = how.hasSuffix("slice") ? max(x, y) : min(x, y); y = x }
            func shift(_ room: Double, _ low: String, _ high: String) -> Double { how.hasPrefix("none") || how.contains(low) ? 0 : how.contains(high) ? room : room / 2 }
            return CGAffineTransform(a: x, b: 0, c: 0, d: y, tx: place.minX + shift(place.width - box.width * x, "xMin", "xMax") - box.minX * x, ty: place.minY + shift(place.height - box.height * y, "YMin", "YMax") - box.minY * y)
        }

        static func matrix(_ s: String) -> CGAffineTransform {
            var all = CGAffineTransform.identity
            for part in s.split(separator: ")") {
                guard let open = part.firstIndex(of: "(") else { continue }
                let name = part[..<open].trimmingCharacters(in: CharacterSet(charactersIn: ", \n\t\r")), v = Numbers.all(String(part[part.index(after: open)...])), one: CGAffineTransform
                switch (name, v.count) {
                case ("matrix", 6): one = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
                case ("translate", 1...): one = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
                case ("scale", 1...): one = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
                case ("rotate", 1...):
                    let x = v.count > 2 ? v[1] : 0, y = v.count > 2 ? v[2] : 0
                    one = CGAffineTransform(translationX: x, y: y).rotated(by: v[0] * .pi / 180).translatedBy(x: -x, y: -y)
                case ("skewX", 1): one = CGAffineTransform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, tx: 0, ty: 0)
                case ("skewY", 1): one = CGAffineTransform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
                default: continue
                }
                all = one.concatenating(all)
            }
            return all
        }

        /// The element's outline, if it is a shape. `view`: what percentages are of.
        func outline(_ view: CGSize) -> CGPath? {
            func x(_ n: String) -> Double { length(n, of: view.width) ?? 0 }
            func y(_ n: String) -> Double { length(n, of: view.height) ?? 0 }
            let d = (view.width * view.width + view.height * view.height).squareRoot() / 2.0.squareRoot(), p = CGMutablePath()
            switch name {
            case "path": return Path.read(own["d"] ?? "")
            case "rect":
                let r = CGRect(x: x("x"), y: y("y"), width: x("width"), height: y("height"))
                guard r.width > 0, r.height > 0 else { return nil }
                let rx = length("rx", of: view.width), ry = length("ry", of: view.height), a = min(max(rx ?? ry ?? 0, 0), r.width / 2), b = min(max(ry ?? rx ?? 0, 0), r.height / 2)
                if a > 0, b > 0 { p.addRoundedRect(in: r, cornerWidth: a, cornerHeight: b) } else { p.addRect(r) }
            case "circle", "ellipse":
                let r = length("r", of: d) ?? 0, a = name == "circle" ? r : length("rx", of: view.width) ?? length("ry", of: view.height) ?? 0, b = name == "circle" ? r : length("ry", of: view.height) ?? a
                guard a > 0, b > 0 else { return nil }
                p.addEllipse(in: CGRect(x: x("cx") - a, y: y("cy") - b, width: 2 * a, height: 2 * b))
            case "line": p.move(to: CGPoint(x: x("x1"), y: y("y1"))); p.addLine(to: CGPoint(x: x("x2"), y: y("y2")))
            case "polyline", "polygon":
                let v = Numbers.all(own["points"] ?? "")
                guard v.count >= 4 else { return nil }
                p.addLines(between: stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) })
                if name == "polygon" { p.closeSubpath() }
            default: return nil
            }
            return p
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var root: Element?, clear = false
        /// From a style sheet, by `.class`, `#id` or element.
        private var rules: [String: [String: String]] = [:], open: [Element] = [], sheet: String?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            func plain(_ s: String) -> String { s.split(separator: ":").last.map(String.init) ?? s }
            var own: [String: String] = [:]
            for (k, v) in attributes where !k.hasPrefix("xmlns") {
                own[k.hasSuffix(":href") ? "href" : k] = v.trimmingCharacters(in: .whitespacesAndNewlines)
                if k.contains("opacity") || k == "style" && v.contains("opacity") { clear = true }
            }
            let e = Element(plain(name), own)
            if !rules.isEmpty {   // its classes in the order it names them, then its id, then its name
                for key in (own["class"] ?? "").split(separator: " ").map({ "." + $0 }) + ["#" + (own["id"] ?? ""), e.name] { if let more = rules[key] { e.own.merge(more) { $1 } } }
                e.own.merge(own) { $1 }
            }
            if let style = own["style"] { e.own.merge(SVG.values(style)) { $1 } }
            if let last = open.last { last.children.append(e) } else if root == nil { root = e }
            open.append(e)
            if e.name == "style" { sheet = "" }
        }
        func parser(_ parser: XMLParser, foundCharacters s: String) { sheet?.append(s) }
        func parser(_ parser: XMLParser, foundCDATA d: Data) { sheet?.append(String(decoding: d, as: UTF8.self)) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            open.removeLast()
            guard let s = sheet, name.hasSuffix("style") else { return }
            sheet = nil
            if s.contains("opacity") { clear = true }
            for block in s.replacingOccurrences(of: #"(?s)/\*.*?\*/"#, with: "", options: .regularExpression).split(separator: "}") {
                let halves = block.split(separator: "{", maxSplits: 1)
                guard halves.count == 2 else { continue }
                for key in halves[0].split(separator: ",") { rules[key.trimmingCharacters(in: .whitespacesAndNewlines), default: [:]].merge(SVG.values(String(halves[1]))) { $1 } }
            }
        }
    }

    /// Numbers as SVG writes them: `-.5.5e1,3` are three.
    fileprivate struct Numbers {
        private let s: [UInt8]
        private(set) var at = 0
        init(_ text: String) { s = Array(text.utf8) }
        static func all(_ text: String) -> [Double] { var n = Numbers(text), v: [Double] = []; while let x = n.next() { v.append(x) }; return v }

        mutating func skip() { while at < s.count, s[at] <= 32 || s[at] == 44 { at += 1 } }
        mutating func letter() -> UInt8? {
            skip()
            guard at < s.count, s[at] | 32 >= 97, s[at] | 32 <= 122 else { return nil }
            at += 1
            return s[at - 1]
        }
        /// An arc's flags may stand together: `01`.
        mutating func flag() -> Bool? { skip(); guard at < s.count, s[at] == 48 || s[at] == 49 else { return nil }; at += 1; return s[at - 1] == 49 }
        mutating func next() -> Double? {
            skip()
            let from = at; var digits = 0
            if at < s.count, s[at] == 43 || s[at] == 45 { at += 1 }
            while at < s.count, s[at] >= 48, s[at] <= 57 { at += 1; digits += 1 }
            if at < s.count, s[at] == 46 { at += 1; while at < s.count, s[at] >= 48, s[at] <= 57 { at += 1; digits += 1 } }
            guard digits > 0 else { at = from; return nil }
            if at + 1 < s.count, s[at] | 32 == 101 {
                var e = at + 1
                if s[e] == 43 || s[e] == 45 { e += 1 }
                if e < s.count, s[e] >= 48, s[e] <= 57 { while e < s.count, s[e] >= 48, s[e] <= 57 { e += 1 }; at = e }
            }
            return Double(String(decoding: s[from..<at], as: UTF8.self))
        }
    }

    private enum Path {
        /// The path up to the first mistake.
        static func read(_ text: String) -> CGPath {
            let p = CGMutablePath(); var n = Numbers(text), now = CGPoint.zero, start = CGPoint.zero, handle: CGPoint?, before: UInt8 = 0, command: UInt8 = 0, begun = false
            while true {
                if let c = n.letter() { command = c } else if command == 0 || command | 32 == 122 { return p }
                let relative = command >= 97, kind = command | 32, base = relative ? now : .zero
                func point() -> CGPoint? { guard let x = n.next(), let y = n.next() else { return nil }; return CGPoint(x: base.x + x, y: base.y + y) }
                if !begun, kind != 109 { return p }
                // After a closed piece without a move, the next starts where that one did.
                if before | 32 == 122, kind != 109, kind != 122 { p.move(to: now) }
                func mirrored(_ kinds: [UInt8]) -> CGPoint { kinds.contains(before | 32) ? handle.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now : now }
                switch kind {
                case 109:   // m: the pairs after the first are lines
                    guard let q = point() else { return p }
                    p.move(to: q); begun = true; now = q; start = q; before = command; command = relative ? 108 : 76
                    continue
                case 108: guard let q = point() else { return p }; p.addLine(to: q); now = q
                case 104: guard let x = n.next() else { return p }; now.x = base.x * (relative ? 1 : 0) + x; p.addLine(to: now)
                case 118: guard let y = n.next() else { return p }; now.y = base.y * (relative ? 1 : 0) + y; p.addLine(to: now)
                case 99: guard let a = point(), let b = point(), let q = point() else { return p }; p.addCurve(to: q, control1: a, control2: b); handle = b; now = q
                case 115: let a = mirrored([99, 115]); guard let b = point(), let q = point() else { return p }; p.addCurve(to: q, control1: a, control2: b); handle = b; now = q
                case 113: guard let a = point(), let q = point() else { return p }; p.addQuadCurve(to: q, control: a); handle = a; now = q
                case 116: let a = mirrored([113, 116]); guard let q = point() else { return p }; p.addQuadCurve(to: q, control: a); handle = a; now = q
                case 97:
                    guard let rx = n.next(), let ry = n.next(), let turn = n.next(), let large = n.flag(), let sweep = n.flag(), let q = point() else { return p }
                    arc(p, now, q, abs(rx), abs(ry), turn * .pi / 180, large, sweep); now = q
                case 122: p.closeSubpath(); now = start
                default: return p
                }
                before = command
            }
        }

        /// As the SVG specification derives an arc's middle and angles (F.6.5).
        private static func arc(_ p: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx: Double, _ ry: Double, _ turn: Double, _ large: Bool, _ sweep: Bool) {
            guard a != b else { return }
            guard rx > 0, ry > 0 else { p.addLine(to: b); return }
            let c = cos(turn), s = sin(turn), dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2, x = c * dx + s * dy, y = -s * dx + c * dy
            let much = x * x / (rx * rx) + y * y / (ry * ry), grow = much > 1 ? much.squareRoot() : 1, w = rx * grow, h = ry * grow
            let under = w * w * y * y + h * h * x * x, k = (large == sweep ? -1 : 1) * max((w * w * h * h - under) / under, 0).squareRoot(), mx = k * w * y / h, my = -k * h * x / w
            let from = atan2((y - my) / h, (x - mx) / w); var by = atan2((-y - my) / h, (-x - mx) / w) - from
            if sweep, by < 0 { by += 2 * .pi } else if !sweep, by > 0 { by -= 2 * .pi }
            p.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: by, transform: CGAffineTransform(a: c, b: s, c: -s, d: c, tx: c * mx - s * my + (a.x + b.x) / 2, ty: s * mx + c * my + (a.y + b.y) / 2).scaledBy(x: w, y: h))
        }
    }
}
