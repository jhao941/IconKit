import { lightness, rgba } from './color.js'
import type { Rect } from './geometry.js'
import { Raster } from './raster.js'
import { Reach, SVG, Tone } from './svg.js'
import type { Glyph } from './glyph.js'

/** A picture of a .icon's Assets: an SVG, or a bitmap. A symbol's can also be a glyph. */
export class Picture {
  readonly width: number
  readonly height: number
  /** Drawn from its outlines, and so at any size. */
  readonly vector: SVG | Glyph | undefined
  readonly bitmap: ImageBitmap | undefined
  /** Whether a bitmap has colors beyond sRGB. */
  readonly wide: boolean
  private readonly found: { plain?: Rect | null; filled?: Rect | null; primary?: Rect | null; secondary?: Rect | null } = {}
  private part: Rect | null | undefined
  private light: boolean | undefined
  private constructor(width: number, height: number, vector?: SVG | Glyph, bitmap?: ImageBitmap, wide = false) { this.width = width; this.height = height; this.vector = vector; this.bitmap = bitmap; this.wide = wide }

  static async read(file: Blob, name: string): Promise<Picture | undefined> {
    if (/\.svg$/i.test(name)) { const v = await SVG.read(await file.text()); return v && new Picture(v.width, v.height, v) }
    const b = await createImageBitmap(file, { premultiplyAlpha: 'premultiply' })
    return new Picture(b.width, b.height, undefined, b, await isWide(file))
  }

  static of(vector: SVG | Glyph): Picture { return new Picture(vector.width, vector.height, vector) }

  /** The part of an SVG's page that isn't empty, as shares of it. `fills`: with the shapes that have no fill. `tone`: only what is of that one. */
  drawn(fills = false, tone?: Tone['name']): Rect | null {
    const key = tone ?? (fills ? 'filled' : 'plain'), known = this.found[key]
    if (known !== undefined) return known
    const n = 512, c = Raster.empty(n), reach = new Reach(fills), p = c.data; let x0 = n, y0 = n, x1 = -1, y1 = -1
    // Shapes that can't be seen (opacity 0, as SF Symbols have for their page) count as well.
    this.vector?.draw(c, { x: 0, y: 0, width: n, height: n }, tone ? new Tone(tone) : reach)
    for (let y = 0, i = 3; y < n; y++) for (let x = 0; x < n; x++, i += 4) if (p[i]! > 0.02) { x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y) }
    c.done()
    if (x1 < 0) return this.found[key] = null
    // As exact as its outlines, unless something (a mask) hides their ends.
    const exact = (seen: number, known: number) => (!tone && Math.abs(seen - known) < 1.6 ? known : seen) / n, b = reach.box
    const left = exact(x0, b.left), top = exact(y0, b.top), right = exact(x1 + 1, b.right), bottom = exact(y1 + 1, b.bottom)
    return this.found[key] = { x: left, y: top, width: right - left, height: bottom - top }
  }

  /** The part of a bitmap that isn't empty, as shares of it, a little more rather than less. null: it is empty. */
  get filled(): Rect | null {
    if (this.part !== undefined) return this.part
    const n = 128, c = new OffscreenCanvas(n, n).getContext('2d', { willReadFrequently: true }); let x0 = n, y0 = n, x1 = -1, y1 = -1
    if (!this.bitmap || !c) return this.part = { x: 0, y: 0, width: 1, height: 1 }
    c.imageSmoothingQuality = 'medium'
    c.drawImage(this.bitmap, 0, 0, n, n)
    const p = c.getImageData(0, 0, n, n).data
    for (let y = 0, i = 3; y < n; y++) for (let x = 0; x < n; x++, i += 4) if (p[i]) { x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y) }
    if (x1 < 0) return this.part = null
    const at = (v: number) => Math.min(Math.max(v / n, 0), 1), x = at(x0 - 2), y = at(y0 - 2)
    return this.part = { x, y, width: at(x1 + 3) - x, height: at(y1 + 3) - y }
  }

  /** Whether it is an SVG in light colors only (bitmaps never count): such a layer takes the icon's fill in Dark. */
  get isLight(): boolean {
    if (this.light !== undefined) return this.light
    if (!this.vector) return this.light = false
    const n = 128, c = Raster.empty(n), p = c.data; let any = false, dark = false
    this.vector.draw(c, { x: 0, y: 0, width: n, height: n }, 'own')
    for (let i = 0; i < p.length; i += 4) { const a = p[i + 3]!; if (a > 0.05) { any = true; dark ||= lightness(rgba(p[i]! / a, p[i + 1]! / a, p[i + 2]! / a)) < 0.85 } }   // (light, however clear)
    c.done()
    return this.light = any && !dark
  }
}

/** Whether a bitmap's color profile has a purer red than sRGB. (Browsers convert the colors, but don't tell from what.) */
async function isWide(file: Blob): Promise<boolean> {
  const all = new Uint8Array(await file.arrayBuffer()), view = new DataView(all.buffer), name = (i: number) => String.fromCharCode(all[i]!, all[i + 1]!, all[i + 2]!, all[i + 3]!)
  let profile = all
  if (view.byteLength > 8 && view.getUint32(0) === 0x89504e47) {   // PNG: its profile is packed
    let found: Uint8Array<ArrayBuffer> | undefined
    for (let i = 8; i + 12 <= all.length; i += 12 + view.getUint32(i)) {
      const kind = name(i + 4), from = i + 8
      if (kind === 'IDAT') break
      if (kind === 'cICP') return all[from] === 9 || all[from] === 11 || all[from] === 12
      if (kind === 'iCCP') found = all.slice(all.indexOf(0, from) + 2, from + view.getUint32(i))
    }
    if (!found) return false
    try { profile = new Uint8Array(await new Response(new Blob([found]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer()) } catch { return false }
  }
  // "acsp" is 36 bytes into a profile; its tags follow at 128, each with a name, a place and a length.
  const v = new DataView(profile.buffer, profile.byteOffset, profile.byteLength), is = (i: number, s: string) => [...s].every((c, k) => profile[i + k] === c.charCodeAt(0))
  for (let i = 36; i + 100 < Math.min(profile.length, 1 << 20); i++) if (profile[i] === 0x61 && is(i, 'acsp')) {
    const start = i - 36, count = Math.min(v.getUint32(start + 128), 100)
    for (let k = 0; k < count; k++) { const at = start + 132 + 12 * k; if (at + 12 > v.byteLength) break; if (is(at, 'rXYZ')) { const from = start + v.getUint32(at + 4); return from + 12 <= v.byteLength && v.getInt32(from + 8) / 65536 > 0.45 } }
    return false
  }
  return false
}
