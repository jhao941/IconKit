// The half floats an artwork's pixels are made of. Swift has them as `Float16`, but not on Intel Macs: there these do the same with their
// bits, down to the last one.

#if arch(x86_64) && (os(macOS) || targetEnvironment(macCatalyst))

struct Half: Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    private(set) var bits: UInt16

    /// The nearest one; of two as near, the even one.
    init(_ v: Double) {
        let m = v.magnitude, sign: UInt16 = v.sign == .minus ? 0x8000 : 0
        if m.isNaN {
            bits = 0x7E00
        } else if m >= 65520 {   // (halfway from the largest to what would be the next)
            bits = sign | 0x7C00
        } else if m < 0x1p-14 {   // Below the least exponent they lie evenly.
            bits = sign | UInt16((m * 0x1p24).rounded(.toNearestOrEven))
        } else {
            // The exponent counts from -15 instead of -1023, and the fraction loses 42 of its 52 bits. (Rounded up, it may carry into the exponent.)
            let all = m.bitPattern - (1008 << 52), odd = all >> 42 & 1
            bits = sign | UInt16((all + (1 << 41) - 1 + odd) >> 42)
        }
    }
    init(_ v: Float) { self.init(Double(v)) }
    init(floatLiteral v: Double) { self.init(v) }
    init(integerLiteral v: Int) { self.init(Double(v)) }

    static func == (a: Half, b: Half) -> Bool { Double(a) == Double(b) }
    static func < (a: Half, b: Half) -> Bool { Double(a) < Double(b) }
    static func *= (a: inout Half, b: Half) { a = Half(Double(a) * Double(b)) }   // (a double holds the whole product: it is rounded once)
}

extension Double {
    init(_ h: Half) {
        let m = UInt64(h.bits & 0x7FFF) << 42   // a double's bits, but for the exponent, which is 1008 too low
        let v = h.bits & 0x7C00 == 0x7C00 ? Double(bitPattern: m | 0x7FF << 52) : Double(bitPattern: m) * 0x1p1008
        self = h.bits & 0x8000 == 0 ? v : -v
    }
}

/// A pixel.
struct Half4 {
    var r, g, b, a: Half
    init(_ v: SIMD4<Float>) { r = Half(v.x); g = Half(v.y); b = Half(v.z); a = Half(v.w) }
    init(repeating v: Half) { r = v; g = v; b = v; a = v }
}

#else

typealias Half = Float16
typealias Half4 = SIMD4<Float16>

#endif
