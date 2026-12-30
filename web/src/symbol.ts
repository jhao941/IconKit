import { type RGBA, rgba } from './color.js'
import { type Appearance, type Fill, type Generation, type Group, type IconDocument, type IconPlace, type Layer, canvas } from './document.js'
import type { Point } from './geometry.js'
import { Glyph } from './glyph.js'
import { symbolColors, symbolGrowth, symbols } from './look.js'
import { Picture } from './picture.js'
import { SVG } from './svg.js'

export type SymbolColorName = keyof typeof symbolColors
/** The system's colors in iOS 27 and macOS 27, for a picker. */
export const symbolColorNames: readonly SymbolColorName[] = ['red', 'orange', 'yellow', 'green', 'mint', 'teal', 'cyan', 'blue', 'indigo', 'purple', 'pink', 'brown', 'gray', 'black', 'white']
/** One of the system's, another as `#rrggbb` or in numbers, or one with another for Dark. */
export type SymbolColor = SymbolColorName | `#${string}` | RGBA | { light: `#${string}` | RGBA; dark: `#${string}` | RGBA }

/**
 * The parts of an icon that are glass. A glyph has only one part, and so does an SVG file of one tone: there the first three look the same.
 *
 * - `combined`: both tones are one piece, with light along its outer edges. In the look of iOS 26 every layer has its own light, so it is close to `layered`.
 * - `layered`: each tone is a piece of its own.
 * - `primary-only`: the opaque tone is glass, the partly clear one below it is flat.
 * - `none`: all of it is flat.
 */
export type SymbolGlass = 'combined' | 'layered' | 'primary-only' | 'none'

export interface SymbolOptions {
  /** The background. */
  on: SymbolColor
  /** The symbol's own color (white). In Dark it takes the background's, but for a white or black background; in Clear and Tinted it is white. */
  color?: SymbolColor
  glass?: SymbolGlass
  /** How opaque the second tone of an SVG file is. If not said: as in the file. */
  secondaryOpacity?: number
  /** How much larger the symbol is than by itself, and where its middle is from there, in shares of the icon's side, y down. */
  scale?: number
  offset?: Point
}
export interface GlyphOptions extends SymbolOptions {
  /** The font's family, as the page's style sheets call it. */
  font: string
  /** For fonts with more than one (400). */
  weight?: number | string
}

/**
 * An icon like those in Settings: a symbol on a color, from an SVG file or an icon font.
 *
 *     const bell = await SymbolIcon.svg('icons/bell.svg', { on: 'red' })
 *     renderer.render(bell.document('default', { points: 29 }), 29 * devicePixelRatio, { scale: devicePixelRatio })
 */
export class SymbolIcon {
  readonly picture: Picture
  readonly options: SymbolOptions
  /** The tones it has, bottom to top. (With nothing opaque in it all of it is the first.) */
  private readonly tones: ('secondary' | 'primary')[]
  private constructor(picture: Picture, options: SymbolOptions) {
    this.picture = picture; this.options = options
    this.tones = picture.vector instanceof SVG ? (['secondary', 'primary'] as const).filter(t => picture.drawn(false, t)) : ['primary']
    both(options.on); both(options.color ?? 'white')   // (says now if there is no such color)
  }

  /**
   * An SVG file, by its address or as its text. Only its shapes count, not their colors: what is opaque has the symbol's color, what is partly clear
   * is the second tone, below it. Its page takes 73% of the icon and lies in the middle, so the margins and the balance are the file's own.
   */
  static async svg(source: string | URL, options: SymbolOptions): Promise<SymbolIcon> {
    let text = String(source)
    if (!/^\s*</.test(text)) { const r = await fetch(text); if (!r.ok) throw new Error(`${text}: ${r.status}`); text = await r.text() }
    const v = await SVG.read(text), icon = v && new SymbolIcon(Picture.of(v), options)
    if (!icon?.tones.length) throw new Error('The SVG file can’t be read or has nothing in it.')
    return icon
  }

  /** A glyph of an icon font that the page has: its character, or its name if the font goes by names. It has one tone. */
  static async glyph(text: string, { font, weight = 400, ...options }: GlyphOptions): Promise<SymbolIcon> { return new SymbolIcon(Picture.of(await Glyph.read(text, font, weight)), options) }

  /** The same symbol with other options. */
  with(options: Partial<SymbolOptions>): SymbolIcon { return new SymbolIcon(this.picture, { ...this.options, ...options }) }

  /**
   * Ready to draw. `points`: the side the icon is shown at. Small ones have a larger symbol, in the look of iOS 27 without highlights and less
   * translucent; if not said: as in a large one.
   */
  document(appearance: Appearance, { generation = 27, matching = 'home-screen', points = Infinity }: { generation?: Generation; matching?: IconPlace; points?: number } = {}): IconDocument {
    const { picture, tones: all } = this, side = picture.vector instanceof Glyph ? picture.vector.side : Math.max(picture.width, picture.height), { on, glass = 'combined', secondaryOpacity: clear, scale = 1, offset = { x: 0, y: 0 } } = this.options, ground = both(on), own = both(this.options.color ?? 'white')
    const plain = [0, 1].some(v => [ground.light, ground.dark].every(c => c.r === v && c.g === v && c.b === v && c.a === 1)), color = appearance === 'default' ? own.light : appearance === 'dark' ? (plain ? own : ground).dark : rgba(1, 1, 1)
    const group: Omit<Group, 'layers'> = {
      name: 'Symbol', visible: true, opacity: 1, blend: 0, individual: false, specular: generation === 27 && points < symbols.plainBelow ? 'off' : 'automatic', shadow: 'neutral', shadowOpacity: generation === 26 ? 0.2 : 0.5,
      translucency: generation === 26 || points < symbols.plainBelow ? 0.1 : 0.3, blur: 0, refraction: 0, depth: 0, offset: { x: 0, y: 0 }, scale: 1, ownDark: new Set(),
    }
    const layers = all.filter(t => t === 'primary' || all.length === 1 || clear === undefined || clear > 0).map((tone): Layer => {
      const two = all.length > 1, second = two && tone === 'secondary', a = second && clear !== undefined ? Math.min(Math.max(clear, 0), 1) : 1, fill: Fill = { kind: 'solid', color: { ...color, a: color.a * a } }
      return {
        name: tone, picture, visible: true, opacity: 1, blend: 0, fill, glass: glass !== 'none' && !(glass === 'primary-only' && second), offset: { x: offset.x * canvas, y: offset.y * canvas },
        scale: symbols.page * symbolGrowth(points) * scale * canvas / side, fillsShapes: false, ...(two && { tone }), ...(second && clear === undefined && { keepsOpacity: true }), ownDark: new Set(),
      }
    })
    const groups = (glass === 'layered' ? layers.map(l => [l]) : [layers]).map(l => ({ ...group, layers: l }))
    return { appearance, generation, matching, background: appearance === 'dark' ? { kind: 'dark' } : { kind: 'automatic', color: ground.light }, groups, inSettings: true }
  }
}

/** A color for light appearances and for Dark. */
function both(c: SymbolColor): { light: RGBA; dark: RGBA } {
  if (typeof c === 'object' && 'light' in c) return { light: one(c.light), dark: one(c.dark) }
  const known = typeof c === 'string' && Object.hasOwn(symbolColors, c) ? symbolColors[c as SymbolColorName].map(([r, g, b]) => rgba(r! / 255, g! / 255, b! / 255)) : undefined
  if (known) return { light: known[0]!, dark: known[1]! }
  const v = one(c as `#${string}` | RGBA)
  return { light: v, dark: v }
}
function one(c: string | RGBA): RGBA {
  if (typeof c !== 'string') return c
  const v = /^#([0-9a-f]{6})$/i.exec(c), n = v && parseInt(v[1]!, 16)
  if (n === null) throw new Error(`“${c}” isn’t a color such as red or #ff383c.`)
  return rgba((n >> 16) / 255, (n >> 8 & 255) / 255, (n & 255) / 255)
}
