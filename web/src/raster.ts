import { Box, type Matrix, type Path, type Pen, at, inverted, scaleOf, then } from './geometry.js'

// Drawing on plain numbers: outlines cover pixels by their exact area, as the system's do. A browser's canvas draws curves and edges only
// roughly, each its own way, and a piece of glass shows that all along its edge.

/** What an area is painted with: one color (premultiplied), or one for each point. */
export type Ink = readonly [number, number, number, number] | ((x: number, y: number, out: Float32Array) => void)

/** How much of each pixel something covers, from `left` and `top` on. */
interface Cover { left: number; top: number; width: number; height: number; data: Float32Array }

const spare: Float32Array<ArrayBuffer>[] = []
/** An array of zeros, to be given back with `giveBack`. */
function borrow(length: number): Float32Array<ArrayBuffer> {
  const i = spare.findLastIndex(a => a.length === length)
  return i < 0 ? new Float32Array(length) : spare.splice(i, 1)[0]!.fill(0)
}
const giveBack = (a: Float32Array<ArrayBuffer>) => { if (spare.length > 5) spare.shift(); spare.push(a) }

/** A picture being drawn: RGBA, premultiplied, extended sRGB; with a transform and a clip. */
export class Raster {
  readonly width: number
  readonly height: number
  readonly data: Float32Array<ArrayBuffer>
  readonly m: Matrix
  /** Nothing is drawn outside, in whole pixels. */
  readonly bounds: Box
  /** The box of what may be drawn on, as exact as the outlines that clip it. */
  readonly open: Box
  /** How much of each pixel is let through (undefined: all within the bounds). */
  private readonly mask: Float32Array | undefined

  private constructor(width: number, height: number, data: Float32Array<ArrayBuffer>, m: Matrix, bounds: Box, open: Box, mask?: Float32Array) { this.width = width; this.height = height; this.data = data; this.m = m; this.bounds = bounds; this.open = open; this.mask = mask }
  static empty(width: number, height = width): Raster { const all = Box.of({ x: 0, y: 0, width, height }); return new Raster(width, height, borrow(width * height * 4), [1, 0, 0, 1, 0, 0], all, all) }
  /** Its numbers won't be needed any more. */
  done() { giveBack(this.data) }

  by(m: Matrix): Raster { return new Raster(this.width, this.height, this.data, then(m, this.m), this.bounds, this.open, this.mask) }
  /** Empty, with the same transform and bounds. */
  layer(): Raster { return new Raster(this.width, this.height, borrow(this.data.length), this.m, this.bounds, this.open) }
  within(left: number, top: number, right: number, bottom: number): Raster { const b = new Box(); b.left = left; b.top = top; b.right = right; b.bottom = bottom; return new Raster(this.width, this.height, this.data, this.m, this.bounds.cut(b), this.open.cut(b), this.mask) }
  clip(path: Path): Raster {
    const lines = flat(path, this.m), whole = this.rectangle(lines)
    if (whole) return this.within(whole.left, whole.top, whole.right, whole.bottom)
    const c = this.cover(lines, false), w = this.width, mask = new Float32Array(w * this.height)
    if (!c) return this.within(0, 0, 0, 0)
    for (let y = 0; y < c.height; y++) for (let x = 0, i = y * (c.width + 2), o = (y + c.top) * w + c.left; x < c.width; x++) mask[o + x] = c.data[i + x]! * (this.mask ? this.mask[o + x]! : 1)
    const inside = this.within(c.left, c.top, c.left + c.width, c.top + c.height)
    const exact = new Box(); for (const l of lines) for (let i = 0; i < l.length; i += 2) exact.add(l[i]!, l[i + 1]!)
    return new Raster(this.width, this.height, this.data, this.m, inside.bounds, this.open.cut(exact), mask)
  }
  /** The box of an outline that is an upright rectangle on whole pixels. */
  private rectangle(lines: number[][]): Box | undefined {
    const p = lines.filter(l => l.length > 2)
    if (p.length !== 1 || p[0]!.length !== 8) return
    const v = p[0]!, near = v.every(k => Math.abs(k - Math.round(k)) < 1e-6), b = new Box()
    for (let i = 0; i < 8; i += 2) { b.add(Math.round(v[i]!), Math.round(v[i + 1]!)); const j = (i + 2) % 8; if (Math.abs(v[i]! - v[j]!) > 1e-6 === Math.abs(v[i + 1]! - v[j + 1]!) > 1e-6) return }
    return near ? b : undefined
  }

  fill(path: Path, ink: Ink, evenOdd = false) { this.pour(this.cover(flat(path, this.m), evenOdd), ink) }
  /** A line along a path. */
  stroke(path: Path, pen: Pen, dash: number[], phase: number, ink: Ink) { this.pour(this.cover(stroked(path, pen, dash, phase, this.m), false), ink) }

  /** Another picture of the same size over this one. */
  draw(other: Raster, alpha = 1) {
    const { left, top, right, bottom } = this.bounds.cut(other.bounds), a = this.data, b = other.data, w = this.width
    for (let y = top; y < bottom; y++) for (let x = left; x < right; x++) {
      const p = y * w + x, i = p * 4, k = (this.mask ? this.mask[p]! : 1) * alpha, s = b[i + 3]! * k
      if (s <= 0) continue
      const keep = 1 - s
      a[i] = b[i]! * k + a[i]! * keep; a[i + 1] = b[i + 1]! * k + a[i + 1]! * keep; a[i + 2] = b[i + 2]! * k + a[i + 2]! * keep; a[i + 3] = s + a[i + 3]! * keep
    }
  }
  /** Only as much of this as `alpha` says. */
  keep(alpha: (i: number) => number) { const a = this.data; for (let i = 0; i < a.length; i += 4) if (a[i + 3]! > 0) { const k = alpha(i); a[i]! *= k; a[i + 1]! *= k; a[i + 2]! *= k; a[i + 3]! *= k } }

  /** Only what lies in a box, whose edges may run through pixels. */
  crop(b: Box) {
    const a = this.data, w = this.width, cover = (i: number, from: number, to: number) => Math.min(Math.max(Math.min(i + 1, to) - Math.max(i, from), 0), 1), across = Array.from({ length: w }, (_, x) => cover(x, b.left, b.right))
    for (let y = 0, i = 0; y < this.height; y++) for (let x = 0, down = cover(y, b.top, b.bottom); x < w; x++, i += 4) { const k = across[x]! * down; if (k < 1) { a[i]! *= k; a[i + 1]! *= k; a[i + 2]! *= k; a[i + 3]! *= k } }
  }

  private pour(c: Cover | undefined, ink: Ink) {
    if (!c) return
    const a = this.data, w = this.width, d = c.data, mask = this.mask, own = typeof ink === 'function' ? new Float32Array(4) : Float32Array.from(ink), vary = typeof ink === 'function' ? ink : undefined
    for (let y = 0; y < c.height; y++) {
      const row = y * (c.width + 2), out = (y + c.top) * w + c.left
      for (let x = 0; x < c.width; x++) {
        let k = d[row + x]!
        if (k === 0) continue
        if (mask) { k *= mask[out + x]!; if (k === 0) continue }
        if (vary) vary(x + c.left + 0.5, y + c.top + 0.5, own)
        const i = (out + x) * 4, s = own[3]! * k, keep = 1 - s
        if (keep <= 0) { a[i] = own[0]!; a[i + 1] = own[1]!; a[i + 2] = own[2]!; a[i + 3] = 1; continue }
        a[i] = own[0]! * k + a[i]! * keep; a[i + 1] = own[1]! * k + a[i + 1]! * keep; a[i + 2] = own[2]! * k + a[i + 2]! * keep; a[i + 3] = s + a[i + 3]! * keep
      }
    }
    giveBack(d as Float32Array<ArrayBuffer>)
  }

  private cover(lines: number[][], evenOdd: boolean): Cover | undefined {
    const box = new Box()
    for (const l of lines) for (let i = 0; i < l.length; i += 2) box.add(l[i]!, l[i + 1]!)
    const b = box.cut(this.bounds), left = Math.floor(b.left), top = Math.floor(b.top), width = Math.ceil(b.right) - left, height = Math.ceil(b.bottom) - top
    if (!(width > 0 && height > 0)) return
    const stride = width + 2, d = borrow(stride * height)
    sweep(lines, left, top, width, height, evenOdd, (y, x0, x1, much) => slope(d, y * stride, width, x0, x1, much))
    for (let y = 0; y < height; y++) {
      let sum = 0
      for (let i = y * stride, end = i + width; i < end; i++) { sum += d[i]!; d[i] = Math.min(Math.floor(Math.max(sum, 0) * 256 + 1e-3), 255) / 255 }   // (as the system counts)
    }
    return { left, top, width, height, data: d }
  }
}

/**
 * Goes down an outline, row by row, and tells where what is inside begins (`much` > 0) and ends (< 0): along a line from `x0` to `x1`, over so much of
 * the row's height. A row is cut where a line begins or ends and where two cross, so that within a piece they lie side by side.
 */
function sweep(lines: number[][], left: number, top: number, width: number, height: number, evenOdd: boolean, tell: (y: number, x0: number, x1: number, much: number) => void) {
  let count = 0
  for (const l of lines) count += l.length / 2
  const X = new Float64Array(count), Y = new Float64Array(count), end = new Float64Array(count), lean = new Float64Array(count), way = new Int8Array(count), next = new Int32Array(count), first = new Int32Array(height).fill(-1)
  let m = 0
  for (const l of lines) for (let i = 0, n = l.length; i < n; i += 2) {
    const j = i + 2 < n ? i + 2 : 0; let x0 = l[i]! - left, y0 = l[i + 1]! - top, x1 = l[j]! - left, y1 = l[j + 1]! - top, w = 1
    if (y0 === y1) continue
    if (y0 > y1) { w = -1; [x0, y0, x1, y1] = [x1, y1, x0, y0] }
    if (y1 <= 0 || y0 >= height || Math.min(x0, x1) >= width) continue   // (what lies further left counts as well, what lies further right doesn't)
    X[m] = x0; Y[m] = y0; end[m] = y1; lean[m] = (x1 - x0) / (y1 - y0); way[m] = w
    const row = Math.max(Math.floor(y0), 0); next[m] = first[row]!; first[row] = m++
  }
  let on: number[] = []
  const here: number[] = [], cuts: number[] = [], at = (e: number, y: number) => X[e]! + (y - Y[e]!) * lean[e]!
  const piece = (y: number, a: number, b: number, depth: number) => {
    // In order from the left (nearly so already).
    const middle = (a + b) / 2
    for (let i = 1; i < here.length; i++) { const e = here[i]!, x = at(e, middle); let k = i - 1; while (k >= 0 && at(here[k]!, middle) > x) { here[k + 1] = here[k]!; k-- } here[k + 1] = e }
    if (depth < 6) for (let i = 1; i < here.length; i++) {
      const p = here[i - 1]!, q = here[i]!, above = at(q, a) - at(p, a), below = at(q, b) - at(p, b)
      if (above < -1e-3 || below < -1e-3) { const cut = a + (b - a) * above / (above - below); if (cut > a && cut < b) { piece(y, a, cut, depth + 1); piece(y, cut, b, depth + 1); return } }
    }
    let around = 0
    for (const e of here) {
      const was = evenOdd ? around & 1 : around; around += way[e]!
      const is = evenOdd ? around & 1 : around
      if (was === 0 !== (is === 0)) tell(y, at(e, a), at(e, b), was === 0 ? b - a : a - b)
    }
  }
  for (let y = 0; y < height; y++) {
    if (on.length) on = on.filter(e => end[e]! > y)
    for (let e = first[y]!; e >= 0; e = next[e]!) on.push(e)
    if (!on.length) continue
    cuts.length = 0; cuts.push(y, y + 1)
    for (const e of on) { const a = Y[e]!, b = end[e]!; if (a > y) cuts.push(a); if (b < y + 1) cuts.push(b) }
    if (cuts.length > 2) cuts.sort((a, b) => a - b)
    for (let i = 1; i < cuts.length; i++) {
      const a = cuts[i - 1]!, b = cuts[i]!
      if (b - a < 1e-7) continue
      here.length = 0
      for (const e of on) if (Y[e]! <= a && end[e]! >= b) here.push(e)
      if (here.length) piece(y, a, b, 0)
    }
  }
}

/** Adds the area to the right of a line within the row at `row`, so that the sum from the left is how much of each pixel lies there. */
function slope(d: Float32Array, row: number, width: number, x0: number, x1: number, much: number) {
  let a = Math.min(x0, x1), b = Math.max(x0, x1)
  if (a >= width) return
  if (b <= 0) { d[row]! += much; return }
  if (a < 0) { const out = much * -a / (b - a); d[row]! += out; much -= out; a = 0 }
  if (b > width) { much *= (width - a) / (b - a); b = width }
  const first = Math.floor(a), last = Math.ceil(b)
  if (last <= first + 1) { const k = much * (0.5 * (a + b) - first); d[row + first]! += much - k; d[row + first + 1]! += k; return }
  const s = 1 / (b - a), f = 1 - (a - first), g = b - last + 1, begin = 0.5 * s * f * f, end = 0.5 * s * g * g
  d[row + first]! += much * begin
  if (last === first + 2) d[row + first + 1]! += much * (1 - begin - end)
  else {
    const second = s * (f + 0.5)
    d[row + first + 1]! += much * (second - begin)
    for (let i = first + 2; i < last - 1; i++) d[row + i]! += much * s
    d[row + last - 1]! += much * (1 - (second + (last - first - 3) * s) - end)
  }
  d[row + last]! += much * end
}

/** A path's pieces as points, seen through `m`. */
function flat(path: Path, m: Matrix): number[][] { return path.lines(0.05, m).map(l => l.points) }
function through(p: number[], m: Matrix): number[] { const q = new Array<number>(p.length); for (let i = 0; i < p.length; i += 2) { q[i] = m[0] * p[i]! + m[2] * p[i + 1]! + m[4]; q[i + 1] = m[1] * p[i]! + m[3] * p[i + 1]! + m[5] } return q }

/** The outline of a line along a path: out along its left side and back along its right one. */
function stroked(path: Path, pen: Pen, dash: number[], phase: number, m: Matrix): number[][] {
  const fine = 0.02 / scaleOf(m), all: number[][] = [], r = pen.width / 2, turn = 2 * Math.acos(Math.max(1 - fine / Math.max(r, fine), 0.5))
  for (let { points, closed } of path.lines(fine)) {
    const some = dash.length ? dashes(points, closed, dash, phase).map(p => ({ points: p, closed: false })) : [{ points, closed }]
    for (const line of some) {
      const p = distinct(line.points, line.closed), n = p.length / 2; closed = line.closed && n > 2
      if (n < 2) { if (n === 1 && pen.cap !== 'butt') all.push(through(pen.cap === 'round' ? round(p[0]!, p[1]!, r, turn) : [p[0]! - r, p[1]! - r, p[0]! + r, p[1]! - r, p[0]! + r, p[1]! + r, p[0]! - r, p[1]! + r], m)); continue }
      const back = new Array<number>(p.length)
      for (let i = 0; i < n; i++) { back[2 * i] = p[2 * (n - 1 - i)]!; back[2 * i + 1] = p[2 * (n - 1 - i) + 1]! }
      if (closed) { all.push(through(side(p, true, pen, r, turn), m), through(side(back, true, pen, r, turn), m)) } else all.push(through([...side(p, false, pen, r, turn), ...side(back, false, pen, r, turn)], m))
    }
  }
  return all
}
/** Along the left side of a line, and around its end if it has one. */
function side(p: number[], closed: boolean, pen: Pen, r: number, turn: number): number[] {
  const out: number[] = [], n = p.length / 2, count = closed ? n : n - 1
  const way = (i: number): [number, number, number] => { const a = i % n * 2, b = (i + 1) % n * 2, x = p[b]! - p[a]!, y = p[b + 1]! - p[a + 1]!, l = Math.hypot(x, y); return [x / l, y / l, l] }
  const around = (x: number, y: number, from: number, by: number) => { const k = Math.max(Math.ceil(Math.abs(by) / turn), 1); for (let i = 1; i < k; i++) { const t = from + by * i / k; out.push(x + r * Math.cos(t), y + r * Math.sin(t)) } }
  for (let i = 0; i < count; i++) {
    const [dx, dy, long] = way(i), a = i * 2, b = (i + 1) % n * 2, x = p[b]!, y = p[b + 1]!
    out.push(p[a]! + dy * r, p[a + 1]! - dx * r, x + dy * r, y - dx * r)
    if (closed || i < count - 1) {
      const [ex, ey, longer] = way(i + 1), cross = dx * ey - dy * ex, dot = dx * ex + dy * ey, half = Math.sqrt(Math.max((1 + dot) / 2, 0)), k = r / (1 + dot)   // (the cosine of half the turn)
      if (cross <= 0 && !(cross === 0 && dot < 0)) {   // the inner side: where the two sides meet, if they are long enough to
        if (r * Math.sqrt(1 - half * half) <= half * Math.min(long, longer)) out.push(x + (dy + ey) * k, y - (dx + ex) * k); else out.push(x, y)
        continue
      }
      if (pen.join === 'round') around(x, y, Math.atan2(-dx, dy), Math.atan2(cross, dot))
      else if (pen.join === 'miter' && half > 1e-6 && 1 / half <= pen.miter) out.push(x + (dy + ey) * k, y - (dx + ex) * k)
    } else if (pen.cap === 'round') around(x, y, Math.atan2(-dx, dy), Math.PI)
    else if (pen.cap === 'square') out.push(x + (dy + dx) * r, y + (dy - dx) * r, x + (dx - dy) * r, y + (dy + dx) * r)
  }
  return out
}
function round(x: number, y: number, r: number, turn: number): number[] { const n = Math.ceil(2 * Math.PI / turn), p: number[] = []; for (let i = 0; i < n; i++) p.push(x + r * Math.cos(2 * Math.PI * i / n), y + r * Math.sin(2 * Math.PI * i / n)); return p }
function distinct(p: number[], closed: boolean): number[] {
  const q: number[] = []
  for (let i = 0; i < p.length; i += 2) if (!q.length || Math.hypot(p[i]! - q.at(-2)!, p[i + 1]! - q.at(-1)!) > 1e-9) q.push(p[i]!, p[i + 1]!)
  if (closed) while (q.length > 2 && Math.hypot(q[0]! - q.at(-2)!, q[1]! - q.at(-1)!) <= 1e-9) q.length -= 2
  return q
}
function dashes(p: number[], closed: boolean, dash: number[], phase: number): number[][] {
  const all: number[][] = [], n = p.length, whole = dash.reduce((a, b) => a + b, 0); let at = 0, left = ((phase % whole) + whole) % whole
  while (left >= dash[at]!) { left -= dash[at]!; at = (at + 1) % dash.length }
  left = dash[at]! - left
  let now: number[] | undefined = at % 2 ? undefined : [p[0]!, p[1]!]
  for (let i = 0; i < (closed ? n : n - 2); i += 2) {
    const x = p[i]!, y = p[i + 1]!, dx = p[(i + 2) % n]! - x, dy = p[(i + 3) % n]! - y, l = Math.hypot(dx, dy); let gone = 0
    while (l - gone > left) {
      gone += left
      const q = [x + dx * gone / l, y + dy * gone / l]
      if (now) { now.push(...q); all.push(now); now = undefined } else now = q
      at = (at + 1) % dash.length; left = dash[at]!
    }
    left -= l - gone
    now?.push(x + dx, y + dy)
  }
  if (now) all.push(now)
  return all
}

/**
 * Colors along a line, or from one circle to another, in units of `m`: `stops` straight, mixed as they are. In steps, about as many as it is pixels
 * long, as the system has them; beyond its ends the colors there.
 */
export function gradient(stops: { offset: number; color: { r: number; g: number; b: number }; opacity: number }[], place: { start: { x: number; y: number }; stop: { x: number; y: number }; inner: number; outer?: number }, m: Matrix): Ink {
  const back = inverted(m), { start: s, stop: e, inner, outer } = place, n = stops.length, dx = e.x - s.x, dy = e.y - s.y, long = dx * dx + dy * dy, wider = (outer ?? 0) - inner, a = long - wider * wider
  const length = Math.max(Math.hypot(m[0] * dx + m[2] * dy, m[1] * dx + m[3] * dy), Math.abs(wider) * scaleOf(m)), steps = Math.ceil((Math.min(length, 16000) + 2) / 16) * 16 - 2, table = new Float32Array((steps + 2) * 4)
  for (let i = 0, k = 0; i < steps + 2; i++) {
    const t = i === 0 ? 0 : i > steps ? 1 : (i - 0.5) / steps
    while (k < n - 2 && t >= stops[k + 1]!.offset) k++
    const p = stops[k]!, q = stops[k + 1]!, f = t <= p.offset ? 0 : t >= q.offset ? 1 : (t - p.offset) / (q.offset - p.offset), o = p.opacity + (q.opacity - p.opacity) * f
    table.set([(p.color.r + (q.color.r - p.color.r) * f) * o, (p.color.g + (q.color.g - p.color.g) * f) * o, (p.color.b + (q.color.b - p.color.b) * f) * o, o], i * 4)
  }
  const color = (t: number, out: Float32Array) => { const i = (t < 0 ? 0 : t >= 1 ? t > 1 ? steps + 1 : steps : Math.floor(t * steps) + 1) * 4; out[0] = table[i]!; out[1] = table[i + 1]!; out[2] = table[i + 2]!; out[3] = table[i + 3]! }
  return (px, py, out) => {
    const { x, y } = at(back, px, py), u = x - s.x, v = y - s.y
    if (outer === undefined) { color((u * dx + v * dy) / long, out); return }
    // The largest circle through the point, of those between the two and beyond that have a radius.
    const b = u * dx + v * dy + inner * wider, c = u * u + v * v - inner * inner; let t: number
    if (Math.abs(a) < 1e-12) t = Math.abs(b) < 1e-12 ? NaN : c / (2 * b)
    else {
      const d = b * b - a * c
      if (d < 0) { out.fill(0); return }
      const root = Math.sqrt(d), one = (b + root) / a, two = (b - root) / a
      t = Math.max(one, two)
      if (inner + t * wider < 0) t = Math.min(one, two)
    }
    if (!(inner + t * wider >= 0)) out.fill(0); else color(t, out)
  }
}
