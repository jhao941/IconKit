// icon-compare [--appearance default,dark,clear-light,clear-dark,tinted-light,tinted-dark] [--size 512] [--vitro path] [--out folder] [--behind picture] [--tint r,g,b,a] [--layers] [--generation 26 [--scale 3] [--fills]] icon…
// Draws each icon, has the system's renderer draw it too (`vitro render`, kept in the folder), and prints how far apart
// they are (with --behind or --tint the system's pictures have to be in the folder already): the mean over the icon in levels of 255 in Display P3, largest first, with what the icon uses that isn't drawn yet.
// --layers: compares the layers of an `IconStack` laid on each other with the flat icon instead, both on grey. --fills: with every shape in SVG files filled, as iOS 26 has it.
// (The program at --vitro has to write 16-bit pictures. The 8-bit ones ImageIO makes of the system's are some 2 % too dark under about
// 150 px and a level noisy above, more than what is measured here.)
import Foundation
import IconKit
import ImageIO
import UniformTypeIdentifiers

var icons: [String] = [], options = ["--appearance": "default,dark", "--size": "512", "--out": "out", "--behind": "", "--tint": "", "--generation": "27", "--scale": "1", "--vitro": "/Applications/Vitro.app/Contents/MacOS/Vitro"]
var rest = Array(CommandLine.arguments.dropFirst()), layers = false, fills = false
while !rest.isEmpty { let a = rest.removeFirst(); if a == "--layers" { layers = true } else if a == "--fills" { fills = true } else if options[a] != nil, !rest.isEmpty { options[a] = rest.removeFirst() } else { icons.append(a) } }
let size = Int(options["--size"]!) ?? 512, out = URL(fileURLWithPath: options["--out"]!)
let space = CGColorSpace(name: CGColorSpace.extendedDisplayP3)!
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func pixels(_ i: CGImage, on grey: Double? = nil) -> [Float] {
    var a = [Float](repeating: 0, count: size * size * 4)
    a.withUnsafeMutableBytes {
        let c = CGContext(data: $0.baseAddress, width: size, height: size, bitsPerComponent: 32, bytesPerRow: size * 16, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.interpolationQuality = .none
        if let grey { c.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: size, height: size)) }
        c.draw(i, in: CGRect(x: 0, y: 0, width: size, height: size))
    }
    for q in a.indices { a[q] = min(max(a[q], 0), 1) }
    return a
}
/// The two pictures and eight times their difference, side by side.
func sheet(_ a: [Float], _ b: [Float], _ url: URL) {
    var p = [UInt8](repeating: 255, count: size * 3 * size * 4)
    for y in 0..<size { for x in 0..<size { for k in 0..<3 {
        let q = (y * size + x) * 4 + k, w = 1 - a[q - k + 3], v = 1 - b[q - k + 3]
        for (i, s) in [a[q] + w, b[q] + v, abs(a[q] - b[q]) * 8].enumerated() { p[(y * size * 3 + x + i * size) * 4 + k] = UInt8(min(max(s, 0), 1) * 255) }
    } } }
    let i = p.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: size * 3, height: size, bitsPerComponent: 8, bytesPerRow: size * 12, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! }
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d)
}

let renderer = try IconRenderer(), generation = Generation(rawValue: Int(options["--generation"]!) ?? 27) ?? .ios27
let picture = CGImageSourceCreateWithURL(URL(fileURLWithPath: options["--behind"]!) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
let numbers = options["--tint"]!.split(separator: ",").compactMap { Double($0) }, tint = numbers.count == 4 ? RGBA(numbers[0], numbers[1], numbers[2], numbers[3]) : Look.tint
var rows: [(Double, String)] = [], done: [Double] = [], time = 0.0
for path in icons {
    let icon = URL(fileURLWithPath: path), name = icon.deletingPathExtension().lastPathComponent
    for look in options["--appearance"]!.split(separator: ",").compactMap({ Appearance(rawValue: String($0)) }) {
        let kept = out.appendingPathComponent("system-\(name)-\(look.rawValue)-\(size).png")
        if !layers, !FileManager.default.fileExists(atPath: kept.path) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: options["--vitro"]!)
            p.arguments = ["render", icon.path, "--plain", "--appearance", look.rawValue, "--size", "\(size)", "-o", kept.path] + (generation == .ios27 ? [] : ["--generation", "\(generation.rawValue)"])
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
        }
        autoreleasepool { do {
            var doc = try IconDocument(contentsOf: icon, appearance: look, generation: generation, fillsShapes: fills); let other: CGImage
            doc.isInSettings = true; doc.place = .iconComposer   // (what the program at --vitro makes are such pictures, and such glass)
            if layers { other = try IconStack(doc, pixels: size, renderer).render(.flat, size: (size, size), tint: tint) } else {
                guard let s = CGImageSourceCreateWithURL(kept as CFURL, nil), let system = CGImageSourceCreateImageAtIndex(s, 0, nil) else { print("no system picture: \(name) \(look.rawValue)"); return }
                other = system
            }
            let t = Date()
            let ours = try renderer.render(doc, pixels: size, scale: Double(options["--scale"]!) ?? 1, tint: tint, behind: picture.map { .picture($0) } ?? .plate)
            time += Date().timeIntervalSince(t)
            let a = pixels(ours, on: layers ? 0.36 : nil), b = pixels(other)
            var sum = 0.0, count = 0
            for q in 0..<size * size where max(a[q * 4 + 3], b[q * 4 + 3]) > 0.5 { for k in 0..<3 { sum += Double(abs(a[q * 4 + k] - b[q * 4 + k])); count += 1 } }
            let mean = sum / Double(max(count, 1)) * 255, missing = IconRenderer.missing(in: doc)
            rows.append((mean, String(format: "%6.2f  %@ %@%@", mean, name, look.rawValue, missing.isEmpty ? "" : "  (not drawn yet: \(missing.joined(separator: ", ")))")))
            if missing.isEmpty { done.append(mean) }
            sheet(a, b, out.appendingPathComponent("\(name)-\(look.rawValue).png"))
        } catch { print("failed: \(name) \(look.rawValue): \(error)") } }
    }
}
rows.sort { $0.0 > $1.0 }
rows.forEach { print($0.1) }
func median(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }
print(String(format: "\n%d pictures, median %.2f levels; %d with everything drawn, median %.2f, under 1 level %d, under 2 %d; %.0f ms each",
             rows.count, median(rows.map(\.0)), done.count, median(done), done.filter { $0 < 1 }.count, done.filter { $0 < 2 }.count, time / Double(max(rows.count, 1)) * 1000))
