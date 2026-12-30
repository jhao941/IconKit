import type { Rect } from './geometry.js'
import type { Raster } from './raster.js'

/** A picture of a glyph that covers its page, `side` pixels a side, and how much each of them is covered. */
interface Made { side: number; cover: Uint8ClampedArray }

/**
 * A glyph of a font the page has, such as one of an icon font. It lies in the middle of its page by its line and its width, as the font has it, with
 * room around it for what reaches beyond them.
 */
export class Glyph {
  /** In the font's size, as all lengths here. */
  readonly width: number
  readonly height: number
  /** What counts as its size: the font's, so that all of a font's are as large as each other, or its own width if that is more. */
  readonly side: number
  readonly partlyClear = false
  private readonly text: string
  private readonly style: string
  /** Where the glyph starts on the page, and its baseline. */
  private readonly at: { x: number; y: number }
  private readonly made: Made[] = []

  private constructor(text: string, style: string, page: number, side: number, at: { x: number; y: number }) { this.text = text; this.style = style; this.width = this.height = page; this.side = side; this.at = at }

  /** `font`: its family, as in the page's style sheets. */
  static async read(text: string, font: string, weight: number | string): Promise<Glyph> {
    const style = `${weight} 1000px ${JSON.stringify(font)}`, fonts = globalThis.document?.fonts ?? (globalThis as unknown as { fonts: FontFaceSet }).fonts
    // (One that is only installed here isn't taken: other visitors wouldn't have it, and the browser doesn't tell.)
    if (!(await fonts.load(style, text)).length) throw new Error(`The page has no font “${font}” with “${text}”.`)
    const c = new OffscreenCanvas(1, 1).getContext('2d')!
    c.font = style
    const m = c.measureText(text), wide = m.width / 1000, high = (m.fontBoundingBoxAscent - m.fontBoundingBoxDescent) / 2000   // (its line's middle above the baseline)
    const reach = [m.actualBoundingBoxLeft / 1000 + wide / 2, m.actualBoundingBoxRight / 1000 - wide / 2, m.actualBoundingBoxAscent / 1000 - high, m.actualBoundingBoxDescent / 1000 + high]
    if (!(m.actualBoundingBoxLeft + m.actualBoundingBoxRight > 0)) throw new Error(`“${text}” in the font “${font}” is empty.`)
    const page = Math.max(1.5, ...reach.map(v => 2.1 * v))
    return new Glyph(text, style, page, Math.max(1, wide), { x: (page - wide) / 2, y: page / 2 + high })
  }

  /** One with at least two pixels for each it is drawn on (but up to 2048 a side). */
  private picture(pixels: number): Made {
    let side = 256
    while (side < pixels * 2 && side < 2048) side *= 2
    const known = this.made.find(m => m.side === side)
    if (known) return known
    const c = new OffscreenCanvas(side, side).getContext('2d', { willReadFrequently: true })!, k = side / this.width
    c.font = this.style
    c.setTransform(k / 1000, 0, 0, k / 1000, this.at.x * k, this.at.y * k)
    c.fillText(this.text, 0, 0)
    const p = c.getImageData(0, 0, side, side).data, cover = new Uint8ClampedArray(side * side)
    for (let i = 0; i < cover.length; i++) cover[i] = p[i * 4 + 3]!
    const m = { side, cover }
    if (this.made.push(m) > 3) this.made.shift()
    return m
  }

  /** In black into `page` of a picture, in pixels: each takes the mean of what lies in it. (Nothing in it is clear, so all readings are the same.) */
  draw(on: Raster, page: Rect) {
    if (!(page.width > 0 && page.height > 0)) return
    const { side, cover } = this.picture(Math.max(page.width, page.height)), out = on.data
    // For each column (row) of the picture from the first with anything: which of the glyph's lie in it, and how much of the first and the last.
    const spans = (n: number, start: number, length: number) => {
      const a = Math.max(Math.floor(start), 0), b = Math.min(Math.ceil(start + length), n), k = side / length, all: { from: number; to: number; head: number; tail: number }[] = []
      for (let q = a; q < b; q++) {
        const from = Math.max((q - start) * k, 0), end = Math.min((q + 1 - start) * k, side), i = Math.min(Math.floor(from), side - 1), j = Math.min(Math.floor(end), side - 1)
        all.push(i === j ? { from: i, to: i, head: (end - from) / k, tail: 0 } : { from: i, to: j, head: (i + 1 - from) / k, tail: (end - j) / k })
      }
      return { first: a, all, each: 1 / k }
    }
    const x = spans(on.width, page.x, page.width), y = spans(on.height, page.y, page.height), sum = new Float32Array(x.all.length)
    y.all.forEach((down, row) => {
      sum.fill(0)
      for (let i = down.from; i <= down.to; i++) {
        const k = (i === down.from ? down.head : i === down.to ? down.tail : y.each) / 255, line = i * side
        if (k > 0) x.all.forEach((s, c) => {
          let v = cover[line + s.from]! * s.head + (s.to > s.from ? cover[line + s.to]! * s.tail : 0)
          for (let q = s.from + 1; q < s.to; q++) v += cover[line + q]! * x.each
          sum[c]! += v * k
        })
      }
      for (let c = 0, o = ((y.first + row) * on.width + x.first) * 4 + 3; c < sum.length; c++, o += 4) out[o] = Math.min(sum[c]!, 1)
    })
  }
}
