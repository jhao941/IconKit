export interface Point { x: number; y: number }
export interface Rect { x: number; y: number; width: number; height: number }

/** As a canvas takes them: x' = a x + c y + e, y' = b x + d y + f. */
export type Matrix = readonly [a: number, b: number, c: number, d: number, e: number, f: number]
export const same: Matrix = [1, 0, 0, 1, 0, 0]
export const moved = (x: number, y: number): Matrix => [1, 0, 0, 1, x, y]
/** `first`, and then `next`. */
export const then = (first: Matrix, next: Matrix): Matrix => [
  next[0] * first[0] + next[2] * first[1], next[1] * first[0] + next[3] * first[1],
  next[0] * first[2] + next[2] * first[3], next[1] * first[2] + next[3] * first[3],
  next[0] * first[4] + next[2] * first[5] + next[4], next[1] * first[4] + next[3] * first[5] + next[5]]
/** How large it shows a unit. */
export const scaleOf = (m: Matrix) => Math.max(Math.hypot(m[0], m[1]), Math.hypot(m[2], m[3]))
export const determinant = (m: Matrix) => m[0] * m[3] - m[1] * m[2]
export function inverted(m: Matrix): Matrix {
  const k = 1 / determinant(m)
  return [m[3] * k, -m[1] * k, -m[2] * k, m[0] * k, (m[2] * m[5] - m[3] * m[4]) * k, (m[1] * m[4] - m[0] * m[5]) * k]
}
export const at = (m: Matrix, x: number, y: number): Point => ({ x: m[0] * x + m[2] * y + m[4], y: m[1] * x + m[3] * y + m[5] })

/** A box that grows. Empty until something is in it. */
export class Box {
  left = Infinity; top = Infinity; right = -Infinity; bottom = -Infinity
  static of(r: Rect) { const b = new Box(); b.add(r.x, r.y); b.add(r.x + r.width, r.y + r.height); return b }
  get empty() { return this.right < this.left || this.bottom < this.top }
  get width() { return Math.max(this.right - this.left, 0) }
  get height() { return Math.max(this.bottom - this.top, 0) }
  get rect(): Rect { return { x: this.left, y: this.top, width: this.width, height: this.height } }
  add(x: number, y: number) { this.left = Math.min(this.left, x); this.right = Math.max(this.right, x); this.top = Math.min(this.top, y); this.bottom = Math.max(this.bottom, y) }
  join(b: Box) { if (!b.empty) { this.add(b.left, b.top); this.add(b.right, b.bottom) } return this }
  cut(b: Box) { const c = new Box(); c.left = Math.max(this.left, b.left); c.top = Math.max(this.top, b.top); c.right = Math.min(this.right, b.right); c.bottom = Math.min(this.bottom, b.bottom); return c }
  by(m: Matrix) {
    const b = new Box()
    if (!this.empty) for (const x of [this.left, this.right]) for (const y of [this.top, this.bottom]) { const p = at(m, x, y); b.add(p.x, p.y) }
    return b
  }
}

export interface Pen { width: number; cap: 'butt' | 'round' | 'square'; join: 'miter' | 'round' | 'bevel'; miter: number }

/** An outline of moves, lines, cubic curves and ends (`M`, `L`, `C`, `Z`). */
export class Path {
  readonly steps: ['M' | 'L' | 'C' | 'Z', ...number[]][] = []
  private now: Point = { x: 0, y: 0 }
  private start: Point = { x: 0, y: 0 }

  move(x: number, y: number) { this.steps.push(['M', x, y]); this.now = this.start = { x, y } }
  line(x: number, y: number) { this.steps.push(['L', x, y]); this.now = { x, y } }
  curve(a: number, b: number, c: number, d: number, x: number, y: number) { this.steps.push(['C', a, b, c, d, x, y]); this.now = { x, y } }
  quad(a: number, b: number, x: number, y: number) {
    const { x: u, y: v } = this.now
    this.curve(u + 2 / 3 * (a - u), v + 2 / 3 * (b - v), x + 2 / 3 * (a - x), y + 2 / 3 * (b - y), x, y)
  }
  close() { this.steps.push(['Z']); this.now = this.start }
  /** Around the origin at radius 1, seen through `m`; joined to what is there by a line, unless there is nothing. */
  arc(from: number, by: number, m: Matrix) {
    const pieces = Math.max(Math.ceil(Math.abs(by) / (Math.PI / 2) - 1e-9), 1), step = by / pieces, k = 4 / 3 * Math.tan(step / 4)
    for (let i = 0; i < pieces; i++) {
      const a = from + step * i, b = a + step, p = at(m, Math.cos(a), Math.sin(a))
      if (i === 0) { if (!this.steps.length) this.move(p.x, p.y); else if (Math.hypot(p.x - this.now.x, p.y - this.now.y) > 1e-9 * (1 + Math.hypot(p.x, p.y))) this.line(p.x, p.y) }
      const c = at(m, Math.cos(a) - k * Math.sin(a), Math.sin(a) + k * Math.cos(a)), d = at(m, Math.cos(b) + k * Math.sin(b), Math.sin(b) - k * Math.cos(b)), e = at(m, Math.cos(b), Math.sin(b))
      this.curve(c.x, c.y, d.x, d.y, e.x, e.y)
    }
  }
  add(other: Path, m: Matrix) {
    for (const [kind, ...v] of other.steps) {
      const w: number[] = []
      for (let i = 0; i < v.length; i += 2) { const p = at(m, v[i]!, v[i + 1]!); w.push(p.x, p.y) }
      this.steps.push([kind, ...w])
    }
    return this
  }
  by(m: Matrix) { return new Path().add(this, m) }

  /** Its pieces as points, seen through `m`, curves as lines: halved, as the system does it, until neither end bends more than `off` across or down. */
  lines(off: number, m: Matrix = [1, 0, 0, 1, 0, 0]): { points: number[]; closed: boolean }[] {
    const all: { points: number[]; closed: boolean }[] = []; let one: { points: number[]; closed: boolean } | undefined, x = 0, y = 0, u = 0, v = 0
    const begin = () => { if (!one) all.push(one = { points: [x, y], closed: false }); return one.points }
    for (const step of this.steps) {
      if (step[0] === 'Z') { begin(); one!.closed = true; one = undefined; x = u; y = v; continue }
      const n: number[] = []
      for (let i = 1; i < step.length; i += 2) { const p = step[i] as number, q = step[i + 1] as number; n.push(m[0] * p + m[2] * q + m[4], m[1] * p + m[3] * q + m[5]) }
      if (step[0] === 'M') { x = u = n[0]!; y = v = n[1]!; one = undefined; begin(); continue }
      if (step[0] === 'C') {
        const p = [x, y, ...n], out = begin(), ax = p[0]! - 2 * p[2]! + p[4]!, ay = p[1]! - 2 * p[3]! + p[5]!, bx = p[2]! - 2 * p[4]! + p[6]! - ax, by = p[3]! - 2 * p[5]! + p[7]! - ay
        const bend = (t: number) => Math.max(Math.abs(ax + bx * t), Math.abs(ay + by * t))
        const halve = (from: number, size: number) => {
          if (size > 1e-3 && 0.75 * size * size * Math.max(bend(from), bend(from + size)) > off) { halve(from, size / 2); halve(from + size / 2, size / 2) }
          else if (from + size < 1) { const q = along(p, from + size); out.push(q.x, q.y) }
        }
        halve(0, 1)
      } else begin()
      x = n[n.length - 2]!; y = n[n.length - 1]!; one!.points.push(x, y)
    }
    return all
  }

  /** Its pieces: straight ones have two points, curves four. */
  private *pieces(): Generator<{ p: number[]; first: boolean; closes: boolean }> {
    let x = 0, y = 0, u = 0, v = 0, first = true
    for (const [kind, ...n] of this.steps) {
      if (kind === 'M') { x = u = n[0]!; y = v = n[1]!; first = true; continue }
      const p = kind === 'Z' ? [x, y, u, v] : [x, y, ...n]
      yield { p, first, closes: kind === 'Z' }
      first = kind === 'Z'; x = p[p.length - 2]!; y = p[p.length - 1]!
    }
  }
  /** The box around the outline itself (not its curves' handles). */
  get box(): Box {
    const b = new Box()
    for (const { p } of this.pieces()) {
      b.add(p[0]!, p[1]!); b.add(p[p.length - 2]!, p[p.length - 1]!)
      if (p.length === 8) for (const t of turns(p)) { const q = along(p, t); b.add(q.x, q.y) }
    }
    return b
  }
  /** The box around the outline drawn with a pen, seen through `m`. (Dashes count as if there were no gaps.) */
  penBox(pen: Pen, m: Matrix = same): Box {
    const b = new Box(), r = pen.width / 2, add = (x: number, y: number) => { const q = at(m, x, y); b.add(q.x, q.y) }
    const round = (x: number, y: number) => {   // a circle through `m` reaches this far from its middle
      const q = at(m, x, y), w = r * Math.hypot(m[0], m[2]), h = r * Math.hypot(m[1], m[3]); b.add(q.x - w, q.y - h); b.add(q.x + w, q.y + h)
    }
    const end = (x: number, y: number, dx: number, dy: number) => {
      if (pen.cap === 'round') round(x, y)
      else { const k = pen.cap === 'square' ? r : 0; add(x + dx * k - dy * r, y + dy * k + dx * r); add(x + dx * k + dy * r, y + dy * k - dx * r) }
    }
    const corner = (x: number, y: number, a: Point, c: Point) => {
      if (pen.join === 'round') { round(x, y); return }
      const half = Math.sqrt(Math.max((1 + a.x * c.x + a.y * c.y) / 2, 0))   // the cosine of half the turn
      if (pen.join === 'miter' && half > 1e-6 && 1 / half <= pen.miter) {
        const side = a.x * c.y - a.y * c.x > 0 ? 1 : -1, nx = side * (a.y + c.y), ny = side * -(a.x + c.x), l = Math.hypot(nx, ny)
        if (l > 1e-9) add(x + nx / l * r / half, y + ny / l * r / half)
      }
    }
    let begin: { x: number; y: number; d: Point } | undefined, last: { x: number; y: number; d: Point } | undefined
    const stop = () => { if (begin && last) { end(begin.x, begin.y, -begin.d.x, -begin.d.y); end(last.x, last.y, last.d.x, last.d.y) } begin = last = undefined }
    for (const { p, first, closes } of this.pieces()) {
      if (first) stop()
      const ts = p.length === 8 ? [...Array.from({ length: 33 }, (_, i) => i / 32), ...turns(p)] : [0, 1], from = way(p, 0), to = way(p, 1)
      if (from && to) {
        for (const t of ts) { const q = along(p, t), d = way(p, t) ?? from; add(q.x - d.y * r, q.y + d.x * r); add(q.x + d.y * r, q.y - d.x * r) }
        if (last) corner(p[0]!, p[1]!, last.d, from); else begin = { x: p[0]!, y: p[1]!, d: from }
        last = { x: p[p.length - 2]!, y: p[p.length - 1]!, d: to }
      }
      if (closes) { if (begin && last) corner(begin.x, begin.y, last.d, begin.d); begin = last = undefined }
    }
    stop()
    return b
  }
  /** Whether it is one upright rectangle. */
  get isRect(): boolean {
    const s = this.steps, n = s.length, closed = s[n - 1]?.[0] === 'Z', p = (closed ? s.slice(0, -1) : s).map(([k, x, y]) => ({ k, x: x!, y: y! }))
    if (p.length === 5 && p[4]!.x === p[0]!.x && p[4]!.y === p[0]!.y) p.pop()
    if (p.length !== 4 || p[0]!.k !== 'M' || p.slice(1).some(q => q.k !== 'L')) return false
    const [a, b, c, d] = p as unknown as [Point, Point, Point, Point]
    return a.x === b.x && b.y === c.y && c.x === d.x && d.y === a.y || a.y === b.y && b.x === c.x && c.y === d.y && d.x === a.x
  }
}

/** Where a curve turns back, left to right or up and down. */
function turns(p: number[]): number[] {
  const all: number[] = []
  for (const k of [0, 1]) {
    const [p0, p1, p2, p3] = [p[k]!, p[k + 2]!, p[k + 4]!, p[k + 6]!], a = p3 - 3 * p2 + 3 * p1 - p0, b = 2 * (p2 - 2 * p1 + p0), c = p1 - p0
    if (Math.abs(a) < 1e-12) { if (Math.abs(b) > 1e-12) all.push(-c / b) } else { const d = b * b - 4 * a * c; if (d >= 0) all.push((-b + Math.sqrt(d)) / (2 * a), (-b - Math.sqrt(d)) / (2 * a)) }
  }
  return all.filter(t => t > 0 && t < 1)
}
function along(p: number[], t: number): Point {
  if (p.length === 4) return { x: p[0]! + (p[2]! - p[0]!) * t, y: p[1]! + (p[3]! - p[1]!) * t }
  const s = 1 - t, a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
  return { x: a * p[0]! + b * p[2]! + c * p[4]! + d * p[6]!, y: a * p[1]! + b * p[3]! + c * p[5]! + d * p[7]! }
}
/** Which way it runs there. */
function way(p: number[], t: number): Point | undefined {
  const pairs = p.length === 4 ? [[0, 1]] : t <= 0 ? [[0, 1], [0, 2], [0, 3]] : t >= 1 ? [[2, 3], [1, 3], [0, 3]] : []
  for (const [a, b] of pairs) { const x = p[b! * 2]! - p[a! * 2]!, y = p[b! * 2 + 1]! - p[a! * 2 + 1]!, l = Math.hypot(x, y); if (l > 1e-9) return { x: x / l, y: y / l } }
  if (pairs.length) return
  const s = 1 - t, d = (k: number) => s * s * (p[k + 2]! - p[k]!) + 2 * s * t * (p[k + 4]! - p[k + 2]!) + t * t * (p[k + 6]! - p[k + 4]!), x = d(0), y = d(1), l = Math.hypot(x, y)
  return l > 1e-9 ? { x: x / l, y: y / l } : undefined
}
