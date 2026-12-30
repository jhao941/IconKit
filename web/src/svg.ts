import { type RGBA, coded, cutToGeneric, fromP3, light, rgba } from './color.js'
import { Box, type Matrix, Path, type Pen, type Point, type Rect, determinant, inverted, moved, then } from './geometry.js'
import { names } from './names.js'
import { type Ink, Raster, gradient } from './raster.js'
import { type Pixels, pixelsOf, sampled } from './resample.js'
import { type Node, parseXML } from './xml.js'

/**
 * Which opacities and colors count. `own`: all. `gray`: as `own`, with the grays Clear and Tinted turn a gradient's stops into. `shape`:
 * whatever can be seen is opaque. `Filled`: what iOS 26 takes for the shape. A `Reach`: shapes at opacity 0 as well; it takes note of how far
 * they reach. A `Tone`: only the shapes of one tone.
 */
export type Reading = 'own' | 'gray' | 'shape' | Filled | Reach | Tone
/** What a file of two tones is told apart by: `primary` is what is opaque, `secondary` whatever is partly clear. Opaque, or if `clear` as clear as in the file. */
export class Tone {
  readonly name: 'primary' | 'secondary'
  readonly clear: boolean
  constructor(name: 'primary' | 'secondary', clear = false) { this.name = name; this.clear = clear }
  /** Whether something that can be seen this much belongs to it. */
  has(seen: number) { return seen > 0.99 === (this.name === 'primary') }
}
/** The box around everything drawn, in pixels. `fills`: with the shapes that have no fill. */
export class Reach {
  readonly box = new Box()
  readonly fills: boolean
  constructor(fills = false) { this.fills = fills }
}
/**
 * Every outline filled, whether that can be seen or not, with its stroke. Only a group at opacity 0 doesn't count, and pictures keep their
 * opacity. It takes note of how far that goes (`whole`) and how far iOS thinks it does (`box`), where it cuts it off: iOS takes the strokes of
 * paths, lines and polygons for as wide on the canvas as in the file, however large the layer is. `unit`: how many pixels a unit of the canvas has.
 */
export class Filled {
  readonly box = new Box()
  readonly whole = new Box()
  readonly unit: number
  constructor(unit: number) { this.unit = unit }
  /** Empties what lies beyond the box, on the sides where there is anything. */
  cut(on: Raster) {
    const { box: b, whole: w } = this, c = new Box()
    if (b.empty) return
    c.left = b.left - w.left > 0.01 ? b.left : -Infinity; c.top = b.top - w.top > 0.01 ? b.top : -Infinity
    c.right = w.right - b.right > 0.01 ? b.right : Infinity; c.bottom = w.bottom - b.bottom > 0.01 ? b.bottom : Infinity
    if (c.left > -Infinity || c.top > -Infinity || c.right < Infinity || c.bottom < Infinity) on.crop(c)
  }
}

/** How the system covers a pixel a rectangle's edge runs through. */
export const curve = (a: number) => { const x = Math.min(Math.max(a, 0), 1); return x * x * (3 - 2 * x) }

/**
 * An SVG file, read into shapes and drawn.
 *
 * Shapes, groups, `use`, fills, strokes, gradients, clips, masks, embedded pictures, opacity and simple style sheets, all as the system's
 * reader takes them, which an icon's look depends on, also where it departs from the standard (a browser's own would keep to that):
 * `display`, `visibility`, `clip-rule`, blend modes and a clip path's own transform don't count; an attribute goes before a style sheet; a
 * fill it doesn't know (`#rrggbbaa` is one) is black; an opacity within others counts them again. Not text, filters, patterns or markers.
 */
export class SVG {
  readonly width: number
  readonly height: number
  /** Whether anything in it is partly clear. */
  readonly partlyClear: boolean
  private readonly root: Element
  private readonly ids = new Map<string, Element>()

  private constructor(root: Element, partlyClear: boolean) {
    this.root = root; this.partlyClear = partlyClear
    const box = root.box, w = root.length('width', box?.width ?? 100), h = root.length('height', box?.height ?? 100), shape = box ?? { x: 0, y: 0, width: 100, height: 100 }
    this.width = w ?? (h !== undefined ? h * shape.width / shape.height : shape.width)
    this.height = h ?? (w !== undefined ? w * shape.height / shape.width : shape.height)
    const view = box ?? { width: this.width, height: this.height }
    for (const e of root.all()) {
      const id = e.own.get('id'), t = e.own.get('transform')
      if (id !== undefined && !this.ids.has(id)) this.ids.set(id, e)
      e.path = e.outline(view)
      if (t !== undefined) e.transform = matrix(t)
    }
  }

  static async read(text: string): Promise<SVG | undefined> {
    const node = parseXML(text)
    if (!node) return
    const { root, partlyClear } = elements(node)
    if (root.name !== 'svg') return
    const svg = new SVG(root, partlyClear)
    if (!(svg.width > 0 && svg.height > 0)) return
    await Promise.all([...root.all()].filter(e => e.name === 'image').map(e => e.embed()))
    return svg
  }

  /** Draws the page into `page` of a picture, in pixels. */
  draw(on: Raster, page: Rect, reading: Reading) {
    const x = Math.floor(page.x + 1e-6 * page.width), y = Math.floor(page.y + 1e-6 * page.height), right = Math.ceil(page.x + page.width * (1 - 1e-6)), bottom = Math.ceil(page.y + page.height * (1 - 1e-6))   // (the pixels its edges run through are cut later)
    const fitted = this.root.fit({ x: 0, y: 0, width: this.width, height: this.height }), placed = on.within(x, y, right, bottom).by([page.width / this.width, 0, 0, page.height / this.height, page.x, page.y]), inside = fitted ? placed.by(fitted) : placed
    for (const e of this.root.children) this.element(e, this.root.style(plain), inside, reading, 0)
  }

  // ---- Drawing

  private element(e: Element, above: Style, on: Raster, reading: Reading, depth: number) {
    if (depth >= 64 || !seen.has(e.name)) return
    const s = e.style(above), clip = this.target(e.own.get('clip-path')), mask = this.target(e.own.get('mask')), own = reading instanceof Filled && !solid.has(e.name) ? 1 : opacity(e.number('opacity') ?? 1, reading instanceof Filled && e.name === 'image' ? 'own' : reading), masked = mask?.name === 'mask'
    if (!(own > 0)) return
    s.seen *= Math.min(Math.max(e.number('opacity') ?? 1, 0), 1)
    if (clip) on = this.clip(on, clip, e)
    if (e.transform) on = on.by(e.transform)
    if (own < 1) s.opacity *= own
    if (!masked && own >= 1) { this.content(e, s, on, reading, depth); return }
    const layer = on.layer()
    this.content(e, s, layer, reading, depth)
    if (masked && mask) this.mask(layer, mask, e, on, reading, depth)
    on.draw(layer, own < 1 ? s.opacity : 1)
    layer.done()
  }

  private content(e: Element, s: Style, on: Raster, reading: Reading, depth: number) {
    const place = () => on.by(moved(e.length('x', this.width) ?? 0, e.length('y', this.height) ?? 0))
    if (e.name === 'use') {
      const t = this.target(e.link)
      if (t?.name === 'symbol') this.inner(t, e, s, place(), reading, depth); else if (t) this.element(t, s, place(), reading, depth + 1)
    } else if (e.name === 'svg') this.inner(e, e, s, place(), reading, depth)
    else if (e.name === 'image') { if (!(reading instanceof Tone) || reading.has(s.seen)) this.picture(e, on, reading) }
    else {
      if (e.path && reading instanceof Filled) {
        const lined = s.pen.width > 0 && s.stroke.kind !== 'none', there = e.path.by(on.m), whole = there.box
        if (lined) whole.join(e.path.penBox(s.pen, on.m))
        reading.whole.join(whole)
        reading.box.join(lined && unscaled.has(e.name) ? there.box.join(there.penBox({ ...s.pen, width: s.pen.width * reading.unit })) : whole)
      }
      if (e.path) this.shape(e.name === 'rect' || e.path.isRect ? firm(e.path, on, reading) : e.path, s, on, reading)
      for (const child of e.children) this.element(child, s, on, reading, depth + 1)
    }
  }

  /** The content of an `svg` or `symbol`, in the size `by` gives it. */
  private inner(e: Element, by: Element, s: Style, on: Raster, reading: Reading, depth: number) {
    const size = (name: 'width' | 'height') => by.length(name, this[name]) ?? e.length(name, this[name]) ?? this[name]
    const place = { x: 0, y: 0, width: size('width'), height: size('height') }, fitted = e.name === 'symbol' ? e.box && fit(e.box, place, 'none') : e.fit(place)
    if (e.own.get('overflow') !== 'visible') on = on.clip(rectangle(place))
    if (fitted) on = on.by(fitted)
    for (const child of e.children) this.element(child, e.style(s), on, reading, depth + 1)
  }

  private shape(path: Path, s: Style, on: Raster, reading: Reading) {
    if (reading instanceof Filled) {
      on.fill(path, solidInk, s.evenOdd)
      if (s.pen.width > 0 && s.stroke.kind !== 'none') on.stroke(path, s.pen, s.dash, s.dashPhase, solidInk)
      return
    }
    this.paint(reading instanceof Reach && reading.fills && s.fill.kind === 'none' ? { kind: 'color', color: rgba(0, 0, 0) } : s.fill, opacity(s.fillOpacity, reading), path, undefined, s, on, reading)
    if (s.pen.width > 0 && s.stroke.kind !== 'none') this.paint(s.stroke, opacity(s.strokeOpacity, reading), path, s.pen, s, on, reading)
  }

  /** Fills a path, or draws its line where there is a pen. */
  private paint(p: Paint, opaque: number, path: Path, pen: Pen | undefined, s: Style, on: Raster, reading: Reading) {
    if (!(opaque > 0) || p.kind === 'none') return
    if (reading instanceof Tone && !reading.has(s.seen * (pen ? s.strokeOpacity : s.fillOpacity) * this.most(p))) return
    if (reading instanceof Reach) {   // (Where something cuts it off, as far as that.)
      const r = pen ? path.penBox(pen, on.m) : path.by(on.m).box, both = r.cut(on.open)
      reading.box.join(Math.max(r.width - both.width, r.height - both.height) > 0.999 ? both : r)
    }
    const pour = (ink: Ink) => { if (pen) on.stroke(path, pen, s.dash, s.dashPhase, ink); else on.fill(path, ink, s.evenOdd) }
    let color = p.kind === 'color' ? p.color : rgba(0, 0, 0)
    if (p.kind === 'server') {
      const g = this.ids.get(p.id)
      if (g?.name.endsWith('Gradient')) {
        const chain = this.chain(g), stops = this.stops(chain, opaque, reading), last = stops.at(-1)
        if (!last) return
        const place = stops.length > 1 ? placed(g, chain, pen ? path.penBox(pen) : path.box, this) : undefined
        if (place) { pour(gradient(stops, place, then(place.transform, on.m))); return }
        if (stops.length !== 1 && !chain.some(e => e.own.has('r'))) return
        color = { ...last.color, a: last.opacity / opaque }
      }
    }
    const a = opacity(color.a, reading) * opaque
    pour([color.r * a, color.g * a, color.b * a, a])
  }

  /** How opaque a color is by itself, a gradient as its most opaque stop. */
  private most(p: Paint): number {
    if (p.kind === 'color') return p.color.a
    const g = p.kind === 'server' ? this.ids.get(p.id) : undefined, all = g ? this.stops(this.chain(g), 1, 'own').map(s => s.opacity) : []
    return all.length ? Math.max(...all) : 1
  }

  private picture(e: Element, on: Raster, reading: Reading) {
    const i = e.picture
    if (!i) return
    const place = { x: e.length('x', this.width) ?? 0, y: e.length('y', this.height) ?? 0, width: e.length('width', this.width) ?? i.width, height: e.length('height', this.height) ?? i.height }
    const all = { x: 0, y: 0, width: i.width, height: i.height }, m = then(fit(all, place, e.own.get('preserveAspectRatio')), on.m)
    if (reading instanceof Filled) { const b = Box.of(place).by(on.m); reading.whole.join(b); reading.box.join(b) }
    on.clip(rectangle(place)).by(fit(all, place, e.own.get('preserveAspectRatio'))).fill(rectangle(all), sampled(i, m, on.width, on.height))
  }

  /** Every shape in one path, not cut by its rules; the clip path's own transform doesn't count, nor does that of what it cuts. */
  private clip(on: Raster, clip: Element, e: Element): Raster {
    if (clip.name !== 'clipPath') return on
    let base: Matrix = [1, 0, 0, 1, 0, 0]
    if (clip.own.get('clipPathUnits') === 'objectBoundingBox') {
      const inside = this.extent(e), b = inside && (e.transform ? inside.by(e.transform) : inside)
      if (!b) return on
      base = [b.width, 0, 0, b.height, b.left, b.top]
    }
    const all = new Path()
    for (const child of clip.children) {
      let t: Matrix = child.transform ?? [1, 0, 0, 1, 0, 0], shape = child
      const to = child.name === 'use' ? this.target(child.link) : undefined
      if (to) { t = then(then(to.transform ?? [1, 0, 0, 1, 0, 0], moved(child.length('x', this.width) ?? 0, child.length('y', this.height) ?? 0)), t); shape = to }
      if (shape.path) all.add(shape.path, then(t, base))
    }
    return on.clip(all)
  }

  /** Leaves as much of a layer as a mask is light there (its light in D50, coded). */
  private mask(layer: Raster, m: Element, e: Element, on: Raster, reading: Reading, depth: number) {
    const whole = m.own.get('maskUnits') === 'userSpaceOnUse', extent = this.extent(e), box = whole ? undefined : extent, made = on.layer(); let k = m.transform ? made.by(m.transform) : made
    if (whole || box) {
      const side = (name: string, of: number, from: number, instead: number) => { const v = m.length(name, whole ? of : 1) ?? instead * (whole ? of : 1); return whole ? v : from + v * of }
      const b = box?.rect ?? { x: 0, y: 0, width: this.width, height: this.height }
      k = k.clip(rectangle({ x: side('x', b.width, b.x, -0.1), y: side('y', b.height, b.y, -0.1), width: side('width', b.width, 0, 1.2), height: side('height', b.height, 0, 1.2) }))
    }
    if (m.own.get('maskContentUnits') === 'objectBoundingBox' && extent) k = k.by([extent.width, 0, 0, extent.height, extent.left, extent.top])
    for (const child of m.children) this.element(child, m.style(plain), k, reading === 'gray' || reading instanceof Tone ? 'own' : reading instanceof Filled ? 'shape' : reading, depth + 1)
    const p = made.data
    layer.keep(i => { const a = p[i + 3]!; return a > 0 ? Math.min(Math.max(coded(0.2225 * light(p[i]! / a) + 0.7169 * light(p[i + 1]! / a) + 0.0606 * light(p[i + 2]! / a)), 0), 1) * a : 0 })
    made.done()
  }

  /** The box around an element's shapes, in its own units. */
  private extent(e: Element, depth = 0): Box | undefined {
    if (depth >= 64) return
    const all = new Box(), to = e.name === 'use' ? this.target(e.link) : undefined
    if (e.path) all.join(e.path.box)
    for (const child of to ? [...e.children, to] : e.children) if (seen.has(child.name)) { const b = this.extent(child, depth + 1); if (b) all.join(child.transform ? b.by(child.transform) : b) }
    return all.empty ? undefined : all
  }

  private target(s: string | undefined): Element | undefined { const id = s === undefined ? undefined : named(s); return id === undefined ? undefined : this.ids.get(id) }

  // ---- Gradients

  /** A gradient and those it takes its values from. */
  private chain(g: Element): Element[] {
    const all = [g]
    for (let next = this.target(g.link); next && all.length < 8 && !all.includes(next); next = this.target(next.link)) all.push(next)
    return all
  }

  /**
   * The stops as the system mixes them: premultiplied (a clear stop's own color doesn't show on the way to it), in sRGB, their colors cut to
   * Generic RGB. In Clear and Tinted each is the gray as bright as its light (an SVG's other colors aren't).
   */
  private stops(chain: Element[], opaque: number, reading: Reading): Stop[] {
    const whole = !asInFile(reading), from = chain.find(e => e.children.some(c => c.name === 'stop')), stops: Stop[] = []
    for (const e of from?.children ?? []) if (e.name === 'stop') {
      let color = cutToGeneric(parseColor(e.own.get('stop-color') ?? 'black', rgba(0, 0, 0)) ?? rgba(0, 0, 0))
      if (reading === 'gray') { const v = coded(0.2126 * light(color.r) + 0.7152 * light(color.g) + 0.0722 * light(color.b)); color = rgba(v, v, v) }
      const o = whole ? 1 : Math.min(Math.max(e.number('stop-opacity') ?? 1, 0), 1)
      stops.push({ offset: Math.max(Math.min(Math.max(e.number('offset') ?? 0, 0), 1), stops.at(-1)?.offset ?? 0), color, opacity: o * opaque })
    }
    // These are mixed straight: so with stops in between that come out the same.
    const all: Stop[] = []
    stops.forEach((a, i) => {
      all.push(a)
      const b = stops[i + 1]
      if (!b || b.offset <= a.offset || a.opacity === b.opacity) return
      for (let k = 1; k <= 16; k++) {
        const t = k / 16, o = a.opacity + (b.opacity - a.opacity) * t
        // Where nothing is left to divide by, the color it comes from.
        const mix = (x: number, y: number) => o > 1e-6 ? (x * a.opacity * (1 - t) + y * b.opacity * t) / o : x
        all.push({ offset: a.offset + (b.offset - a.offset) * t, color: rgba(mix(a.color.r, b.color.r), mix(a.color.g, b.color.g), mix(a.color.b, b.color.b)), opacity: o })
      }
    })
    return all
  }
}

const rectangle = (r: Rect): Path => { const p = new Path(); p.move(r.x, r.y); p.line(r.x + r.width, r.y); p.line(r.x + r.width, r.y + r.height); p.line(r.x, r.y + r.height); p.close(); return p }

/**
 * A rectangle's edges, where they run through pixels: the system draws those that lie a quarter in a pixel at 0.16, not 0.25 (other shapes
 * plainly), so they move by as much.
 */
function firm(path: Path, on: Raster, reading: Reading): Path {
  const m = on.m
  if (reading instanceof Reach || !(m[1] === 0 && m[2] === 0 || m[0] === 0 && m[3] === 0)) return path
  const r = path.by(m).box, low = (x: number) => { const f = Math.ceil(x); return f - curve(f - x) }, high = (x: number) => { const f = Math.floor(x); return f + curve(x - f) }
  if (!(r.width > 1 && r.height > 1)) return path
  const x = low(r.left), y = low(r.top), w = high(r.right) - x, h = high(r.bottom) - y
  if (!(w > 0 && h > 0)) return path
  return path.by(then(then(m, [w / r.width, 0, 0, h / r.height, x - r.left * w / r.width, y - r.top * h / r.height]), inverted(m)))
}

const seen = new Set(['g', 'svg', 'use', 'image', 'path', 'rect', 'circle', 'ellipse', 'line', 'polyline', 'polygon'])
/** Those whose own opacity counts in `Filled`. */
const solid = new Set(['g', 'svg', 'image'])
/** Those whose strokes iOS 26 doesn't scale there. */
const unscaled = new Set(['path', 'line', 'polyline', 'polygon'])
const solidInk: Ink = [0, 0, 0, 1]
const asInFile = (r: Reading) => r === 'own' || r === 'gray' || r instanceof Tone && r.clear
const opacity = (v: number, r: Reading) => asInFile(r) ? Math.min(Math.max(v, 0), 1) : r instanceof Reach ? 1 : v > 0 ? 1 : 0

interface Stop { offset: number; color: RGBA; opacity: number }
/** Where a gradient lies. A radial one has an `outer` radius. */
interface Placed { start: Point; stop: Point; inner: number; outer?: number; transform: Matrix }

/** undefined: it has no length, or the shape no size to go by. */
function placed(g: Element, chain: Element[], box: Box, page: { width: number; height: number }): Placed | undefined {
  const first = (name: string) => chain.find(e => e.own.has(name)), onPage = first('gradientUnits')?.own.get('gradientUnits') === 'userSpaceOnUse', t = first('gradientTransform')?.own.get('gradientTransform')
  let transform: Matrix = t === undefined ? [1, 0, 0, 1, 0, 0] : matrix(t)
  if (!onPage) {
    if (!(box.width > 0 && box.height > 0)) return
    transform = then(transform, [box.width, 0, 0, box.height, box.left, box.top])
  }
  if (!(Math.abs(determinant(transform)) > 1e-12)) return
  const value = (name: string, whole: number, share: number) => { const of = onPage ? whole : 1; return first(name)?.length(name, of) ?? share * of }, { width: w, height: h } = page
  if (g.name === 'linearGradient') {
    const start = { x: value('x1', w, 0), y: value('y1', h, 0) }, stop = { x: value('x2', w, 1), y: value('y2', h, 0) }
    return start.x === stop.x && start.y === stop.y ? undefined : { start, stop, inner: 0, transform }
  }
  const d = Math.hypot(w, h) / Math.SQRT2, outer = value('r', d, 0.5), stop = { x: value('cx', w, 0.5), y: value('cy', h, 0.5) }
  return outer > 0 ? { start: { x: first('fx') ? value('fx', w, 0.5) : stop.x, y: first('fy') ? value('fy', h, 0.5) : stop.y }, stop, inner: Math.max(value('fr', d, 0), 0), outer, transform } : undefined
}

// ---- Colors and style

type Paint = { kind: 'none' } | { kind: 'color'; color: RGBA } | { kind: 'server'; id: string }

/** What an element hands on to those in it. */
interface Style {
  fill: Paint; stroke: Paint; fillOpacity: number; strokeOpacity: number; evenOdd: boolean; color: RGBA
  /** Of all the layers around it with an opacity. */
  opacity: number
  /** How much of it can be seen by all the opacities in the file. */
  seen: number
  pen: Pen; dash: number[]; dashPhase: number
}
const black = rgba(0, 0, 0)
const plain: Style = { fill: { kind: 'color', color: black }, stroke: { kind: 'none' }, fillOpacity: 1, strokeOpacity: 1, evenOdd: false, color: black, opacity: 1, seen: 1, pen: { width: 1, cap: 'butt', join: 'miter', miter: 4 }, dash: [], dashPhase: 0 }

/** The name in `url(#name)` or `#name`. */
const named = (s: string) => /#([^)"' ]*)/.exec(s)?.[1]
function parsePaint(s: string, current: RGBA): Paint | undefined {
  if (s === 'none') return { kind: 'none' }
  const id = s.startsWith('url(') ? named(s) : undefined
  if (id !== undefined) return { kind: 'server', id }
  const color = parseColor(s, current)
  return color && { kind: 'color', color }
}

const number = (s: string) => /^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?$/i.test(s) ? Number(s) : undefined

/** undefined: not one the system knows. */
function parseColor(text: string, current: RGBA): RGBA | undefined {
  const s = text.trim().toLowerCase(), bytes = (v: number) => rgba((v >> 16) / 255, (v >> 8 & 255) / 255, (v & 255) / 255)
  if (/^#[0-9a-f]+$/.test(s)) { const v = parseInt(s.slice(1), 16); return s.length === 7 ? bytes(v) : s.length === 4 ? rgba((v >> 8) / 15, (v >> 4 & 15) / 15, (v & 15) / 15) : undefined }
  if (s === 'currentcolor') return current
  const known = names.get(s)
  if (known !== undefined) return bytes(known)
  const m = /^([^(]*)\((.*)\)$/s.exec(s)
  if (!m) return
  const words = m[2]!.split(/[, \t\n]+/).filter(Boolean), space = m[1] === 'color' ? words.shift() : undefined
  if (words.length !== 3 && words.length !== 4) return
  const at = (i: number, whole: number) => { const w = words[i]; return w === undefined ? 1 : w.endsWith('%') ? (number(w.slice(0, -1)) ?? 0) / 100 : (number(w) ?? 0) / whole }
  switch (m[1]) {
    case 'rgb': case 'rgba': return rgba(at(0, 255), at(1, 255), at(2, 255), at(3, 1))
    case 'hsl': case 'hsla': {
      const h = Math.min(at(0, 255), 1) * 12, x = at(1, 100), l = at(2, 100)   // (the hue out of 255, not 360)
      const f = (n: number) => { const k = (n + h + 12) % 12; return l - x * Math.min(l, 1 - l) * Math.max(-1, Math.min(k - 3, 9 - k, 1)) }
      return rgba(f(0), f(8), f(4), at(3, 1))
    }
    case 'color': { const c = rgba(at(0, 1), at(1, 1), at(2, 1), at(3, 1)); return space === 'srgb' ? c : space === 'display-p3' ? fromP3(c) : undefined }
  }
}

// ---- The file

/** What `fill:red;opacity:.5` sets. */
function values(s: string): Map<string, string> {
  const all = new Map<string, string>()
  for (const one of s.split(';')) { const colon = one.indexOf(':'); if (colon >= 0) all.set(one.slice(0, colon).trim(), one.slice(colon + 1).replaceAll('!important', '').trim()) }
  return all
}

const units: Record<string, number> = { pt: 4 / 3, pc: 16, in: 96, cm: 96 / 2.54, mm: 96 / 25.4, em: 16, rem: 16 }

class Element {
  readonly name: string
  readonly own: Map<string, string>
  readonly children: Element[] = []
  path: Path | undefined
  transform: Matrix | undefined
  picture: Pixels | undefined
  constructor(name: string, own: Map<string, string>) { this.name = name; this.own = own }

  *all(): Generator<Element> { yield this; for (const c of this.children) yield* c.all() }
  get link() { return this.own.get('href') }
  async embed() {
    const m = /^data:([^;,]*)[^,]*;base64,(.*)$/s.exec(this.link ?? '')
    if (!m) return
    try { this.picture = await pixelsOf(new Blob([Uint8Array.from(atob(m[2]!.replace(/[^A-Za-z0-9+/=]/g, '')), c => c.charCodeAt(0))], { type: m[1]! })) } catch { /* not one to read */ }
  }

  number(name: string): number | undefined { const s = this.own.get(name); if (s === undefined) return; if (!s.endsWith('%')) return number(s); const v = number(s.slice(0, -1)); return v === undefined ? undefined : v / 100 }
  /** In pixels; `whole`: what 100 % is. */
  length(name: string, whole: number): number | undefined {
    const m = /^(.*[0-9.])([^0-9.]*)$/s.exec(this.own.get(name)?.trim() ?? ''), v = m ? number(m[1]!) : undefined
    return v === undefined ? undefined : m![2] === '%' ? v / 100 * whole : v * (units[m![2]!] ?? 1)
  }

  get box(): Rect | undefined { const [x, y, width, height] = Numbers.all(this.own.get('viewBox') ?? ''), v = Numbers.all(this.own.get('viewBox') ?? ''); return v.length === 4 && width! > 0 && height! > 0 ? { x: x!, y: y!, width: width!, height: height! } : undefined }
  /** From the view box to `place`. */
  fit(place: Rect): Matrix | undefined { const b = this.box; return b && fit(b, place, this.own.get('preserveAspectRatio')) }

  style(above: Style): Style {
    const s = { ...above, pen: { ...above.pen } }, own = this.own, set = (k: string, f: (v: string) => void) => { const v = own.get(k); if (v !== undefined) f(v) }
    if (!own.size) return s
    set('color', v => { if (v !== 'inherit') s.color = parseColor(v, s.color) ?? black })
    set('fill', v => { if (v !== 'inherit') s.fill = parsePaint(v, s.color) ?? { kind: 'color', color: black } })
    set('stroke', v => { if (v !== 'inherit') s.stroke = parsePaint(v, s.color) ?? { kind: 'none' } })
    s.fillOpacity = this.number('fill-opacity') ?? s.fillOpacity
    s.strokeOpacity = this.number('stroke-opacity') ?? s.strokeOpacity
    set('fill-rule', v => { if (v !== 'inherit') s.evenOdd = v === 'evenodd' })
    s.pen.width = this.length('stroke-width', 100) ?? s.pen.width
    s.pen.miter = Math.max(this.number('stroke-miterlimit') ?? s.pen.miter, 1)
    set('stroke-linecap', v => { s.pen.cap = v === 'round' || v === 'square' ? v : 'butt' })
    set('stroke-linejoin', v => { s.pen.join = v === 'round' || v === 'bevel' ? v : 'miter' })
    set('stroke-dasharray', v => {
      s.dash = v === 'none' ? [] : Numbers.all(v)
      if (s.dash.length % 2) s.dash = [...s.dash, ...s.dash]
      if (s.dash.some(x => x < 0) || !s.dash.some(x => x > 0)) s.dash = []
    })
    s.dashPhase = this.length('stroke-dashoffset', 100) ?? s.dashPhase
    return s
  }

  /** The element's outline, if it is a shape. `view`: what percentages are of. */
  outline(view: { width: number; height: number }): Path | undefined {
    const x = (n: string) => this.length(n, view.width) ?? 0, y = (n: string) => this.length(n, view.height) ?? 0, p = new Path()
    switch (this.name) {
      case 'path': return readPath(this.own.get('d') ?? '')
      case 'rect': {
        const l = x('x'), t = y('y'), w = x('width'), h = y('height')
        if (!(w > 0 && h > 0)) return
        const rx = this.length('rx', view.width), ry = this.length('ry', view.height), a = Math.min(Math.max(rx ?? ry ?? 0, 0), w / 2), b = Math.min(Math.max(ry ?? rx ?? 0, 0), h / 2)
        if (a > 0 && b > 0) for (const [i, cx, cy] of [[-1, l + w - a, t + b], [0, l + w - a, t + h - b], [1, l + a, t + h - b], [2, l + a, t + b]] as const) p.arc(i * Math.PI / 2, Math.PI / 2, [a, 0, 0, b, cx, cy])
        else { p.move(l, t); p.line(l + w, t); p.line(l + w, t + h); p.line(l, t + h) }
        p.close()
        return p
      }
      case 'circle': case 'ellipse': {
        const r = this.length('r', Math.hypot(view.width, view.height) / Math.SQRT2) ?? 0, circle = this.name === 'circle'
        const a = circle ? r : this.length('rx', view.width) ?? this.length('ry', view.height) ?? 0, b = circle ? r : this.length('ry', view.height) ?? a
        if (!(a > 0 && b > 0)) return
        p.arc(0, 2 * Math.PI, [a, 0, 0, b, x('cx'), y('cy')])
        p.close()
        return p
      }
      case 'line': p.move(x('x1'), y('y1')); p.line(x('x2'), y('y2')); return p
      case 'polyline': case 'polygon': {
        const v = Numbers.all(this.own.get('points') ?? '')
        if (v.length < 4) return
        p.move(v[0]!, v[1]!)
        for (let i = 2; i + 1 < v.length; i += 2) p.line(v[i]!, v[i + 1]!)
        if (this.name === 'polygon') p.close()
        return p
      }
    }
  }
}

function fit(box: Rect, place: Rect, how = 'xMidYMid meet'): Matrix {
  let x = place.width / box.width, y = place.height / box.height; const free = how.startsWith('none')
  if (!free) { x = how.endsWith('slice') ? Math.max(x, y) : Math.min(x, y); y = x }
  const shift = (room: number, low: string, high: string) => free || how.includes(low) ? 0 : how.includes(high) ? room : room / 2
  return [x, 0, 0, y, place.x + shift(place.width - box.width * x, 'xMin', 'xMax') - box.x * x, place.y + shift(place.height - box.height * y, 'YMin', 'YMax') - box.y * y]
}

function matrix(s: string): Matrix {
  let all: Matrix = [1, 0, 0, 1, 0, 0]
  for (const m of s.matchAll(/([^()]*)\(([^)]*)\)/g)) {
    const name = m[1]!.replace(/^[, \n\t\r]+|[, \n\t\r]+$/g, ''), v = Numbers.all(m[2]!), n = v.length, [a = 0, b = 0, c = 0] = v, turn = a * Math.PI / 180; let one: Matrix
    if (name === 'matrix' && n === 6) one = v as unknown as Matrix
    else if (name === 'translate' && n > 0) one = moved(a, b)
    else if (name === 'scale' && n > 0) one = [a, 0, 0, n > 1 ? b : a, 0, 0]
    else if (name === 'rotate' && n > 0) { const x = n > 2 ? b : 0, y = n > 2 ? c : 0; one = then(then(moved(-x, -y), [Math.cos(turn), Math.sin(turn), -Math.sin(turn), Math.cos(turn), 0, 0]), moved(x, y)) }
    else if (name === 'skewX' && n === 1) one = [1, 0, Math.tan(turn), 1, 0, 0]
    else if (name === 'skewY' && n === 1) one = [1, Math.tan(turn), 0, 1, 0, 0]
    else continue
    all = then(one, all)
  }
  return all
}

/** The file's elements, with what its style sheets set (as far as they come before what they are for). */
function elements(node: Node): { root: Element; partlyClear: boolean } {
  const rules = new Map<string, Map<string, string>>(); let partlyClear = false
  const text = (s: string) => s.split(':').filter(Boolean).at(-1) ?? s
  const sheet = (s: string) => {
    if (s.includes('opacity')) partlyClear = true
    for (const block of s.replace(/\/\*.*?\*\//gs, '').split('}')) {
      const open = block.indexOf('{')
      if (open >= 0) for (const key of block.slice(0, open).split(',')) { const k = key.trim(), r = rules.get(k) ?? new Map<string, string>(); for (const [a, b] of values(block.slice(open + 1))) r.set(a, b); rules.set(k, r) }
    }
  }
  const make = (n: Node): Element => {
    const given = new Map<string, string>(), own = new Map<string, string>()
    for (const [k, v] of n.attributes) if (!k.startsWith('xmlns')) {
      given.set(k.endsWith(':href') ? 'href' : k, v.trim())
      if (k.includes('opacity') || k === 'style' && v.includes('opacity')) partlyClear = true
    }
    const e = new Element(text(n.name), own), add = (m: Map<string, string> | undefined) => m?.forEach((v, k) => own.set(k, v))
    // its classes in the order it names them, then its id, then its name; then its own
    if (rules.size) for (const key of [...(given.get('class') ?? '').split(' ').filter(Boolean).map(c => '.' + c), '#' + (given.get('id') ?? ''), e.name]) add(rules.get(key))
    add(given)
    const style = given.get('style')
    if (style !== undefined) add(values(style))
    for (const c of n.children) if (typeof c !== 'string') e.children.push(make(c))
    if (e.name === 'style') sheet(n.children.filter(c => typeof c === 'string').join(''))
    return e
  }
  const root = make(node)
  return { root, partlyClear }
}

/** Numbers as SVG writes them: `-.5.5e1,3` are three. */
class Numbers {
  private readonly s: string
  private at = 0
  constructor(s: string) { this.s = s }
  static all(s: string): number[] { const n = new Numbers(s), v: number[] = []; for (let x = n.next(); x !== undefined; x = n.next()) v.push(x); return v }
  private take(what: RegExp): string | undefined { what.lastIndex = this.at; const m = what.exec(this.s)?.[1]; if (m !== undefined) this.at = what.lastIndex; return m }
  letter() { return this.take(/[\s,]*([a-z])/iy) }
  /** An arc's flags may stand together: `01`. */
  flag() { const f = this.take(/[\s,]*([01])/y); return f === undefined ? undefined : f === '1' }
  next() { const v = this.take(/[\s,]*([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)/iy); return v === undefined ? undefined : Number(v) }
  /** So many of them; undefined: there are fewer. */
  some(count: number): number[] | undefined { const v: number[] = []; for (let i = 0; i < count; i++) { const x = this.next(); if (x === undefined) return; v.push(x) } return v }
}

/** The path up to the first mistake. */
function readPath(text: string): Path {
  const p = new Path(), n = new Numbers(text); let x = 0, y = 0, u = 0, v = 0, hx = 0, hy = 0, before = '', command = '', begun = false
  for (;;) {
    const c = n.letter()
    if (c !== undefined) command = c; else if (!command || command === 'z' || command === 'Z') return p
    const relative = command >= 'a', kind = command.toLowerCase(), bx = relative ? x : 0, by = relative ? y : 0
    if (!begun && kind !== 'm') return p
    // After a closed piece without a move, the next starts where that one did.
    if (before === 'z' && kind !== 'm' && kind !== 'z') p.move(x, y)
    const mirrored = (kinds: string): [number, number] => kinds.includes(before) ? [2 * x - hx, 2 * y - hy] : [x, y]
    /** So many points. */
    const points = (count: number) => n.some(2 * count)?.map((k, i) => k + (i % 2 ? by : bx))
    let q: number[] | undefined
    switch (kind) {
      case 'm':   // the pairs after the first are lines
        if (!(q = points(1))) return p
        p.move(q[0]!, q[1]!); begun = true; x = u = q[0]!; y = v = q[1]!; before = 'm'; command = relative ? 'l' : 'L'
        continue
      case 'l': if (!(q = points(1))) return p; [x, y] = q as [number, number]; p.line(x, y); break
      case 'h': if (!(q = n.some(1))) return p; x = bx + q[0]!; p.line(x, y); break
      case 'v': if (!(q = n.some(1))) return p; y = by + q[0]!; p.line(x, y); break
      case 'c': case 's': {
        const first = kind === 's' ? mirrored('cs') : []
        if (!(q = points(kind === 's' ? 2 : 3))) return p
        const [a, b, c, d, e, f] = [...first, ...q] as [number, number, number, number, number, number]
        p.curve(a, b, c, d, e, f); hx = c; hy = d; x = e; y = f
        break
      }
      case 'q': case 't': {
        const first = kind === 't' ? mirrored('qt') : []
        if (!(q = points(kind === 't' ? 1 : 2))) return p
        const [a, b, e, f] = [...first, ...q] as [number, number, number, number]
        p.quad(a, b, e, f); hx = a; hy = b; x = e; y = f
        break
      }
      case 'a': {
        const r = n.some(3), large = n.flag(), sweep = n.flag()
        if (!r || large === undefined || sweep === undefined || !(q = points(1))) return p
        arc(p, x, y, q[0]!, q[1]!, Math.abs(r[0]!), Math.abs(r[1]!), r[2]! * Math.PI / 180, large, sweep); x = q[0]!; y = q[1]!
        break
      }
      case 'z': p.close(); x = u; y = v; break
      default: return p
    }
    before = kind
  }
}

/** As the SVG specification derives an arc's middle and angles (F.6.5). */
function arc(p: Path, ax: number, ay: number, bx: number, by: number, rx: number, ry: number, turn: number, large: boolean, sweep: boolean) {
  if (ax === bx && ay === by) return
  if (!(rx > 0 && ry > 0)) { p.line(bx, by); return }
  const c = Math.cos(turn), s = Math.sin(turn), dx = (ax - bx) / 2, dy = (ay - by) / 2, x = c * dx + s * dy, y = -s * dx + c * dy
  const much = x * x / (rx * rx) + y * y / (ry * ry), grow = much > 1 ? Math.sqrt(much) : 1, w = rx * grow, h = ry * grow
  const under = w * w * y * y + h * h * x * x, k = (large === sweep ? -1 : 1) * Math.sqrt(Math.max((w * w * h * h - under) / under, 0)), mx = k * w * y / h, my = -k * h * x / w
  const from = Math.atan2((y - my) / h, (x - mx) / w); let on = Math.atan2((-y - my) / h, (-x - mx) / w) - from
  if (sweep && on < 0) on += 2 * Math.PI; else if (!sweep && on > 0) on -= 2 * Math.PI
  p.arc(from, on, then([w, 0, 0, h, 0, 0], [c, s, -s, c, c * mx - s * my + (ax + bx) / 2, s * mx + c * my + (ay + by) / 2]))
}
