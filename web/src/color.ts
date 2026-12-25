/** Extended sRGB, gamma encoded: below 0 or above 1 where a color lies outside sRGB. */
export interface RGBA { r: number; g: number; b: number; a: number }
export const rgba = (r: number, g: number, b: number, a = 1): RGBA => ({ r, g, b, a })

/** Between a coded sRGB value and its light. */
export const light = (v: number) => Math.abs(v) <= 0.04045 ? v / 12.92 : Math.sign(v) * ((Math.abs(v) + 0.055) / 1.055) ** 2.4
export const coded = (v: number) => Math.abs(v) <= 0.0031308 ? v * 12.92 : Math.sign(v) * (1.055 * Math.abs(v) ** (1 / 2.4) - 0.055)

type Matrix3 = readonly [number, number, number, number, number, number, number, number, number]   // row by row
const times = (m: Matrix3, r: number, g: number, b: number): [number, number, number] =>
  [m[0] * r + m[1] * g + m[2] * b, m[3] * r + m[4] * g + m[5] * b, m[6] * r + m[7] * g + m[8] * b]
const inTheLight = (m: Matrix3, c: RGBA): RGBA => { const [r, g, b] = times(m, light(c.r), light(c.g), light(c.b)); return rgba(coded(r), coded(g), coded(b), c.a) }

const p3FromSRGB: Matrix3 = [0.822462, 0.177538, 0, 0.0331942, 0.9668058, 0, 0.0170826, 0.0723974, 0.91052]
const sRGBFromP3: Matrix3 = [1.2249402, -0.2249402, 0, -0.042057, 1.042057, 0, -0.0196376, -0.078636, 1.0982736]
export const toP3 = (c: RGBA) => inTheLight(p3FromSRGB, c)
export const fromP3 = (c: RGBA) => inTheLight(sRGBFromP3, c)

/** Generic RGB, macOS's old space for uncalibrated colors (gamma 1.8). An SVG's gradients are cut to it. */
const sRGBFromGeneric: Matrix3 = [1.0252417, -0.0265452, 0.0013036, 0.0194008, 0.9480088, 0.0325904, -0.0017621, -0.0014345, 1.0031966]
const genericFromSRGB = inverse(sRGBFromGeneric)
export function cutToGeneric(c: RGBA): RGBA {
  const cut = times(genericFromSRGB, light(c.r), light(c.g), light(c.b)).map(v => Math.min(Math.max(v, 0), 1))
  const [r, g, b] = times(sRGBFromGeneric, cut[0]!, cut[1]!, cut[2]!)
  return rgba(coded(r), coded(g), coded(b), c.a)
}
function inverse(m: Matrix3): Matrix3 {
  const [a, b, c, d, e, f, g, h, i] = m, A = e * i - f * h, B = f * g - d * i, C = d * h - e * g, k = 1 / (a * A + b * B + c * C)
  return [A * k, (c * h - b * i) * k, (b * f - c * e) * k, B * k, (a * i - c * g) * k, (c * d - a * f) * k, C * k, (b * g - a * h) * k, (a * e - b * d) * k]
}

const luma = (c: RGBA) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
export const lumaInP3 = (c: RGBA) => luma(toP3(c))
/** The gray a fill has in Clear and Tinted: its luma in Display P3 (artwork's own colors take theirs in sRGB). */
export const gray = (c: RGBA) => { const y = lumaInP3(c); return rgba(y, y, y, c.a) }
/** HSL lightness in Display P3. */
export const lightness = (c: RGBA) => { const k = toP3(c); return (Math.max(k.r, k.g, k.b) + Math.min(k.r, k.g, k.b)) / 2 }

/** "display-p3:1.00000,0.50000,0.00000,1.00000", as icon.json writes colors. */
export function parse(s: string): RGBA | undefined {
  const parts = s.split(':'), v = (parts[1] ?? '').split(',').map(x => x.trim()).filter(Boolean).map(Number).filter(x => !Number.isNaN(x))
  if (parts.length !== 2) return
  const [x, y, z, w] = v
  if (parts[0] === 'gray' || parts[0] === 'extended-gray') return x === undefined ? undefined : rgba(x, x, x, y ?? 1)
  if (x === undefined || y === undefined || z === undefined) return
  const c = rgba(x, y, z, w ?? 1)
  return parts[0] === 'display-p3' || parts[0] === 'extended-display-p3' ? fromP3(c) : c
}
