import { type Matrix, at, inverted } from './geometry.js'
import type { Ink } from './raster.js'

const lanczos = (x: number) => Math.abs(x) < 1e-9 ? 1 : Math.abs(x) >= 2 ? 0 : 2 * Math.sin(Math.PI * x) * Math.sin(Math.PI * x / 2) / (Math.PI * x) ** 2
/** Between two pixels, by eighths of the way: how much of the second. */
const between = [0, 1 / 16, 1 / 8, 1 / 4, 1 / 2, 3 / 4, 7 / 8, 15 / 16, 1]
/**
 * How Core Graphics (at its best quality) makes a row of `from` pixels `to` long: the first that counts for pixel `x`, and how much it and those
 * after it do. Smaller: by a Lanczos filter in which the nearest pixel counts as if it lay right there, and the middles of the first and of the last
 * pixels stay where they are. Beyond the ends comes more of the last pixel (`taps` sees to that).
 */
function sized(from: number, to: number, x: number): [number, number[]] {
  if (from === to) return [x, [1]]
  if (from < to) { const middle = (x + 0.5) * from / to - 0.5, i = Math.floor(middle), k = between[Math.round((middle - i) * 8)]!; return [i, [1 - k, k]] }
  const r = to > 1 ? (from - 1) / (to - 1) : from, middle = to > 1 ? x * r : (from - 1) / 2
  const first = Math.ceil(middle - 2 * r), last = Math.floor(middle + 2 * r), nearest = Math.floor(middle + 0.5), w: number[] = []
  for (let i = first; i <= last; i++) w.push(i === nearest ? 1 : lanczos((i - middle) / r))
  const sum = w.reduce((a, b) => a + b, 0)
  return [first, w.map(v => v / sum)]
}

/** For each of `size` pixels: the first of those before that count for it, and then how much `count` of them do. */
export interface Taps { size: number; count: number; list: number[]; moves: boolean }
/**
 * How a picture's `from` pixels come to lie from `start` on, `length` long, on a row of `n`. As the system does it: made as large as they show, in
 * whole pixels, then moved (and fitted) by the rest with a cubic filter. Those are two steps where both can overshoot, else one.
 */
export function taps(from: number, start: number, length: number, n: number): Taps[] {
  const w = Math.max(Math.round(length), 1), off = Math.max(Math.abs(start - Math.round(start)), Math.abs(length - w)) > 0.002, two = off && w < from
  type Row = [number, number[]][]
  const cubic = (q: number): Row[number] => {
    const at = off ? (q + 0.5 - start) / length * w - 0.5 : q - Math.round(start), i = Math.floor(at), t = at - i
    return off ? [i - 1, [((-0.5 * t + 1) * t - 0.5) * t, (1.5 * t - 2.5) * t * t + 1, ((-1.5 * t + 2) * t + 0.5) * t, (0.5 * t - 0.5) * t * t]] : [i, [1]]
  }
  const pack = (rows: Row, moves: boolean): Taps => { const count = Math.max(...rows.map(([, r]) => r.length), 1); return { size: rows.length, count, moves, list: rows.flatMap(([first, r]) => [first, ...Array.from({ length: count }, (_, i) => r[i] ?? 0)]) } }
  // (Beyond a picture's ends more of its last pixels when it is sized, nothing when it is moved.)
  const placed = (q: number, size: number, get: (x: number) => Row[number]): Row[number] => {
    let first = Infinity; const all = new Map<number, number>(), [begin, much] = cubic(q)
    much.forEach((m, i) => { const x = begin + i; if (x < 0 || x >= w || m === 0) return; const [f, v] = get(x); v.forEach((k, j) => { const at = Math.min(Math.max(f + j, 0), size - 1); all.set(at, (all.get(at) ?? 0) + k * m); first = Math.min(first, at) }) })
    const row: number[] = []
    for (const [i, k] of all) row[i - first] = k
    return [first === Infinity ? 0 : first, row]
  }
  const whole = (size: number) => Array.from({ length: size }, (_, x) => x)
  if (!two) return [pack(whole(n).map(q => placed(q, from, x => sized(from, w, x))), off)]
  return [pack(whole(w).map(x => { const [f, v] = sized(from, w, x); return edged(f, v, from) }), false), pack(whole(n).map(q => placed(q, w, x => [x, [1]])), true)]
}
function edged(first: number, v: number[], size: number): [number, number[]] {
  if (first >= 0 && first + v.length <= size) return [first, v]
  const begin = Math.max(first, 0), row = new Array<number>(Math.min(first + v.length, size) - begin).fill(0)
  v.forEach((k, i) => { row[Math.min(Math.max(first + i, 0), size - 1) - begin]! += k })
  return [begin, row]
}
/**
 * The steps a picture's rows and columns go through, in order, and what the system does with their numbers: 0: cuts them at 0 and 1; 1: so too, and
 * there is as much alpha as color at least; 2: nothing; 3: cuts alpha at 0 and 1, and colors at 0 and alpha.
 */
export function passes(across: Taps[], down: Taps[]): { taps: Taps; down: boolean; cut: 0 | 1 | 2 | 3 }[] {
  const all = [0, 1].flatMap(i => [{ taps: across[i], down: false }, { taps: down[i], down: true }]).filter((p): p is { taps: Taps; down: boolean } => p.taps !== undefined)
  return all.map((p, i) => ({ ...p, cut: !p.taps.moves ? p.down ? 1 : 0 : i === all.length - 1 ? 3 : 2 }))
}

/** A bitmap's numbers: premultiplied, extended sRGB. */
export interface Pixels { width: number; height: number; data: Float32Array }

/** Of a picture within an SVG, which is drawn along with its shapes. */
export async function pixelsOf(file: Blob): Promise<Pixels> {
  const b = await createImageBitmap(file), { width, height } = b, c = new OffscreenCanvas(width, height).getContext('2d', { willReadFrequently: true, colorSpace: 'display-p3' })!
  c.drawImage(b, 0, 0)
  b.close()
  const from = c.getImageData(0, 0, width, height, { colorSpace: 'srgb' }).data, one = from instanceof Uint8ClampedArray ? 255 : 1, data = new Float32Array(from.length)
  for (let i = 0; i < from.length; i += 4) { const a = from[i + 3]! / one; for (let k = 0; k < 3; k++) data[i + k] = from[i + k]! / one * a; data[i + 3] = a }
  return { width, height, data }
}

/** The picture seen through `m`, on a canvas `width` by `height`. */
export function sampled(p: Pixels, m: Matrix, width: number, height: number): Ink {
  if (m[1] === 0 && m[2] === 0 && m[0] > 0 && m[3] > 0) {   // upright: across and down, before anything is asked for
    let now = p
    for (const { taps: t, down, cut } of passes(taps(p.width, m[4], m[0] * p.width, width), taps(p.height, m[5], m[3] * p.height, height))) {
      const w = down ? now.width : t.size, h = down ? t.size : now.height, to = new Float32Array(w * h * 4), from = now.data, step = down ? now.width * 4 : 4
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
        const row = (down ? y : x) * (t.count + 1), o = (y * w + x) * 4; let i = (down ? t.list[row]! * now.width + x : y * now.width + t.list[row]!) * 4, r = 0, g = 0, b = 0, a = 0
        for (let k = 1; k <= t.count; k++, i += step) { const much = t.list[row + k]!; if (much) { r += from[i]! * much; g += from[i + 1]! * much; b += from[i + 2]! * much; a += from[i + 3]! * much } }
        if (cut !== 2) {
          a = Math.min(Math.max(a, cut === 1 ? Math.max(r, g, b) : 0, 0), 1)
          const most = cut === 3 ? a : 1
          r = Math.min(Math.max(r, 0), most); g = Math.min(Math.max(g, 0), most); b = Math.min(Math.max(b, 0), most)
        }
        to[o] = r; to[o + 1] = g; to[o + 2] = b; to[o + 3] = a
      }
      now = { width: w, height: h, data: to }
    }
    const all = now.data
    return (x, y, out) => { const i = (Math.floor(y) * width + Math.floor(x)) * 4; for (let k = 0; k < 4; k++) out[k] = all[i + k]! }
  }
  const back = inverted(m), many = Math.min(Math.max(Math.ceil(Math.hypot(back[0], back[1])), 1), 8)
  return (x, y, out) => {   // turned: as many points of each pixel as it takes in
    out.fill(0)
    for (let i = 0; i < many; i++) for (let j = 0; j < many; j++) {
      const q = at(back, x + (i + 0.5) / many - 0.5, y + (j + 0.5) / many - 0.5), u = Math.min(Math.max(q.x - 0.5, 0), p.width - 1), v = Math.min(Math.max(q.y - 0.5, 0), p.height - 1), l = Math.floor(u), t = Math.floor(v)
      for (const [a, b, w] of [[l, t, (1 - u + l) * (1 - v + t)], [l + 1, t, (u - l) * (1 - v + t)], [l, t + 1, (1 - u + l) * (v - t)], [l + 1, t + 1, (u - l) * (v - t)]] as const) if (w > 0) for (let k = 0; k < 4; k++) out[k]! += p.data[(b * p.width + a) * 4 + k]! * w / (many * many)
    }
  }
}
