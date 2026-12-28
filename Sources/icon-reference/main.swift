// icon-reference --look <file>   |   icon-reference <folder> [--generation 26] [--fills] [--more name,name] icon…
// What a port to another platform checks itself against. `--look`: the numbers of `Look` as JSON. Otherwise pictures, as this renderer
// draws them: every icon in every appearance, flat at four sizes and with its layers apart; those named after --more also with other
// light, over a picture, without a background and from other sides. index.json says for each file how it was drawn. `--generation 26`: in the
// look of iOS 26, as on the Home Screen; those after --more also as in Icon Composer, and over the picture as an icon of 60 points at 3x.
// `--fills`: with `fillsShapes` there.
// A picture is its pixels alone, row by row from the top: red, green, blue, alpha as half floats (little endian), premultiplied, coded as
// in sRGB or Display P3 (`space`) and not cut at 0 or 1; compressed as a raw deflate stream (`deflate-raw` in a browser).
import Foundation
import IconKit
import ImageIO

struct Shot: Encodable {
    var file = "", icon = "", appearance = "", space = "", width = 0, height = 0, light = 0.0
    var kind = "flat", behind = "plate"                 // flat: "plate", "nothing" or "picture" (behind.png)
    var generation: Int?, matching: String?, scale: Double?, fillsShapes: Bool?     // for iOS 26: the place, and how many pixels a point has
    var layers: Int?, camera: [String: Double]?, stage: Double?, rims: Double?, through: Double?      // apart: the layers' side in pixels, …
}
var icons: [String] = [], more: Set<String> = [], generation = Generation.ios27, fills = false, rest = Array(CommandLine.arguments.dropFirst())
guard let first = rest.first else { print("icon-reference --look <file>   |   icon-reference <folder> [--generation 26] [--fills] [--more name,name] icon…"); exit(1) }
rest.removeFirst()
if first == "--look" { try Look.json().write(to: URL(fileURLWithPath: rest.first ?? "look.json")); exit(0) }
while !rest.isEmpty {
    let a = rest.removeFirst()
    if a == "--more", !rest.isEmpty { more = Set(rest.removeFirst().split(separator: ",").map(String.init)) }
    else if a == "--generation", !rest.isEmpty { generation = Int(rest.removeFirst()).flatMap(Generation.init) ?? .ios27 }
    else if a == "--fills" { fills = true }
    else { icons.append(a) }
}
let out = URL(fileURLWithPath: first), stage = 0.36
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

/// A picture of soft colours with hard lines, to see through glass.
let behind: CGImage = {
    let n = 512; var p = [UInt8](repeating: 255, count: n * n * 4)
    for y in 0..<n { for x in 0..<n {
        let u = Double(x) / 511, v = Double(y) / 511, line = (x + y) % 64 < 6 ? 0.35 : 0
        for (k, c) in [0.15 + 0.8 * u, 0.25 + 0.6 * v * (1 - u), 0.9 - 0.7 * v].enumerated() { p[(y * n + x) * 4 + k] = UInt8((c + (1 - c) * line) * 255) }
    } }
    return p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! }
}()
if !more.isEmpty, let d = CGImageDestinationCreateWithURL(out.appendingPathComponent("behind.png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, behind, nil); CGImageDestinationFinalize(d) }

func draw(_ path: String, _ look: Appearance, _ r: IconRenderer) throws -> [Shot] {
    let url = URL(fileURLWithPath: path), name = url.deletingPathExtension().lastPathComponent, doc = try IconDocument(contentsOf: url, appearance: look, generation: generation, fillsShapes: fills), folder = out.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var shots: [Shot] = []; let old = generation == .ios26, rest = generation.light()
    func keep(_ i: CGImage, _ what: String, _ change: (inout Shot) -> Void = { _ in }) throws {
        guard i.bitsPerComponent == 16, i.bitsPerPixel == 64, let all = i.dataProvider?.data as Data? else { throw CocoaError(.fileWriteUnknown) }
        var rows = Data(capacity: i.width * i.height * 8), s = Shot()
        for y in 0..<i.height { rows += all[y * i.bytesPerRow..<y * i.bytesPerRow + i.width * 8] }
        s.file = "\(name)/\(look.rawValue)-\(what)"; s.icon = url.lastPathComponent; s.appearance = look.rawValue; s.width = i.width; s.height = i.height
        s.space = i.colorSpace?.name == CGColorSpace.extendedDisplayP3 ? "display-p3" : "srgb"; s.light = rest
        if old { s.generation = 26; s.matching = IconPlace.homeScreen.rawValue; s.scale = 1; if fills { s.fillsShapes = true } }
        change(&s)
        try (rows as NSData).compressed(using: .zlib).write(to: out.appendingPathComponent(s.file)); shots.append(s)
    }
    for n in [24, 48, 120, 512] { try keep(r.render(doc, pixels: n), "\(n)") }
    let stack = try IconStack(doc, pixels: 512, r)
    func apart(_ c: IconStack.Camera, _ n: Int, _ what: String, light: Double = rest, rims: Double = 1, through: Double = 1) throws {
        try keep(stack.render(c, size: (n, n), light: light, stage: RGBA(stage, stage, stage), rims: rims, through: through), what) {
            $0.kind = "apart"; $0.layers = 512; $0.stage = stage; $0.rims = rims; $0.through = through; $0.light = light
            $0.camera = ["yaw": c.yaw, "pitch": c.pitch, "open": c.open, "spacing": c.spacing, "distance": c.distance, "zoom": c.zoom]
        }
    }
    try apart(.init(), 256, "apart")
    guard more.contains(name) else { return shots }
    try keep(r.render(doc, pixels: 512, light: 0.8), "512-light") { $0.light = 0.8 }
    if look.isMono {
        try keep(r.render(doc, pixels: 512, behind: .nothing), "512-bare") { $0.behind = "nothing" }
        try keep(r.render(doc, pixels: 512, behind: .picture(behind)), "512-over") { $0.behind = "picture" }
    }
    if old {
        let other = try IconDocument(contentsOf: url, appearance: look, generation: generation, matching: .iconComposer, fillsShapes: fills), light = generation.light(.iconComposer)
        try keep(r.render(other, pixels: 512), "512-composer") { $0.matching = IconPlace.iconComposer.rawValue; $0.light = light }
        if look.isMono {
            try keep(r.render(doc, pixels: 180, scale: 3, behind: .picture(behind)), "180-over") { $0.behind = "picture"; $0.scale = 3 }
            try keep(r.render(other, pixels: 512, behind: .picture(behind)), "512-over-composer") { $0.behind = "picture"; $0.matching = IconPlace.iconComposer.rawValue; $0.light = light }
        }
    }
    try apart(.flat, 512, "apart-flat")
    try apart(.init(yaw: -0.3, pitch: 0.2, open: 0.15), 512, "apart-opening")
    try apart(.init(yaw: 0.9, pitch: -0.35), 512, "apart-right", light: 0.8)
    try apart(.init(), 512, "apart-plain", rims: 0, through: 0)
    return shots
}

let renderers = try Appearance.allCases.map { _ in try IconRenderer() }, lock = NSLock()
var shots: [Shot] = [], failed = 0
DispatchQueue.concurrentPerform(iterations: renderers.count) { k in
    for path in icons { autoreleasepool {
        do { let s = try draw(path, Appearance.allCases[k], renderers[k]); lock.withLock { shots += s } } catch { lock.withLock { failed += 1; print("FAIL", path, Appearance.allCases[k].rawValue, error) } }
    } }
}
let coder = JSONEncoder(); coder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
let lines = try shots.sorted { $0.file < $1.file }.map { String(decoding: try coder.encode($0), as: UTF8.self) }
try ("[\n" + lines.joined(separator: ",\n") + "\n]\n").write(to: out.appendingPathComponent("index.json"), atomically: true, encoding: .utf8)
print("\(shots.count) pictures of \(icons.count) icons, \(failed) failed")
