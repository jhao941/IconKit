import { type RGBA, fromP3, lightness, lumaInP3, parse, rgba, toP3 } from './color.js'
import type { Point } from './geometry.js'
import type { IconFile } from './source.js'
import type { Picture } from './picture.js'

export const appearances = ['default', 'dark', 'clear-light', 'clear-dark', 'tinted-light', 'tinted-dark'] as const
export type Appearance = typeof appearances[number]
/** Clear or Tinted: drawn in grays. */
export const isMono = (a: Appearance) => a !== 'default' && a !== 'dark'

/** The look an icon is drawn in: Apple gave its icons a new one with iOS 27 and macOS 27. */
export type Generation = 26 | 27
/**
 * Where Apple shows an icon the way it is drawn here. In the look of iOS 26 two things differ: where the light comes from, and the glass below Clear
 * and Tinted, which on the Home Screen is darker and blurs more. (In that of iOS 27 nothing does, as drawn here.)
 */
export type IconPlace = 'home-screen' | 'icon-composer'
/**
 * Where the light comes from if nothing else is said, in radians clockwise from the top: in iOS 26 from a little left of it on the Home Screen, where
 * it follows the iPhone (this is where it is at rest), and from the top left in Icon Composer; since then from the top.
 */
export const restLight = (generation: Generation, matching: IconPlace = 'home-screen') => generation !== 26 ? 0 : matching === 'home-screen' ? -Math.PI / 10 : -Math.PI / 4

/** In the order the shaders number them. */
const blends = ['normal', 'darken', 'multiply', 'plus-darker', 'lighten', 'screen', 'plus-lighter', 'overlay', 'hard-light', 'soft-light']

/** What a layer or the background is painted with. */
export type Fill =
  | { kind: 'artwork' }                                       // the artwork's own colors (Automatic)
  | { kind: 'none' }                                          // the same, but never replaced in Dark
  | { kind: 'solid'; color: RGBA }
  | { kind: 'gradient'; from: RGBA; to: RGBA; start: Point; stop: Point }   // unit coordinates, y down
  | { kind: 'automatic'; color: RGBA }                        // the second color derived from the first
  | { kind: 'light' | 'dark' }                                // the system's own

const all = (v: number) => rgba(v, v, v)
/** The two colors, top to bottom where there is no axis. */
export function colors(f: Fill, look: Generation): [RGBA, RGBA] | undefined {
  switch (f.kind) {
    case 'solid': return [f.color, f.color]
    case 'gradient': return [f.from, f.to]
    case 'automatic': return derived(f.color, look)
    case 'light': return look === 26 ? [all(1), all(0.9233)] : [all(1), all(245 / 255)]
    case 'dark': return look === 26 ? [all(0.1921), all(0.0779)] : [all(31 / 255), all(15 / 255)]
  }
}
/** How far down the first color ends and the second begins, where there is no axis. In iOS 26 the color in the file takes 0.3 of an automatic gradient for itself. */
export function span(f: Fill, look: Generation): [number, number] {
  if (look !== 26 || f.kind !== 'automatic') return [0, 1]
  return derived(f.color, look)[0] === f.color ? [0.3, 1] : [0, 0.7]
}
/** The colors as written in the file, which Dark's rules go by. */
const written = (f: Fill): RGBA[] => f.kind === 'automatic' ? [f.color] : colors(f, 27) ?? []

/** In Display P3 the luma picks how much lighter (or darker) the other color is, more so in iOS 26; saturation goes up a little. */
function derived(c: RGBA, look: Generation): [RGBA, RGBA] {
  const k = toP3(c), y = lumaInP3(c), steps = look === 26 ? [0.2, 0.25, 0.3, -0.1] as const : [0.04, 0.08, 0.15, -0.05] as const, lighten = y <= 0.25 ? steps[0] : y <= 0.5 ? steps[1] : y <= 0.75 ? steps[2] : steps[3]
  const one = (v: number) => { const s = v + 0.2 * (v - y); return Math.min(Math.max(lighten > 0 ? s + lighten * (1 - s) : s * (1 + lighten), 0), look === 26 ? 2 : 1) }   // (there it may be brighter than white)
  const made = fromP3(rgba(one(k.r), one(k.g), one(k.b), c.a))
  return lighten > 0 ? [made, c] : [c, made]
}

export interface Layer {
  name: string; image?: string; picture?: Picture
  visible: boolean; opacity: number; blend: number; fill: Fill; glass: boolean
  offset: Point; scale: number                                // from the canvas's middle, y down
  /** Whether every shape in its SVG counts as filled. */
  fillsShapes: boolean
  /** Only that part of its SVG; `keepsOpacity`: as clear as in the file, whatever its fill. */
  tone?: 'primary' | 'secondary'; keepsOpacity?: boolean
  /** The keys with a value for Dark. */
  ownDark: Set<string>
}
export interface Group {
  name: string; layers: Layer[]                               // bottom to top
  visible: boolean; opacity: number; blend: number; individual: boolean
  specular: 'off' | 'automatic' | 'inside' | 'outside'
  shadow: 'none' | 'neutral' | 'layerColor'; shadowOpacity: number; translucency: number
  blur: number; refraction: number; depth: number
  offset: Point; scale: number; ownDark: Set<string>
}
/** An Icon Composer document in one appearance, ready to draw. */
export interface IconDocument {
  appearance: Appearance; generation: Generation; matching: IconPlace; background: Fill; groups: Group[]   // bottom to top
  /** One like those in Settings. iOS 26 shows finished pictures there, whose light differs from the Home Screen's. */
  inSettings?: boolean
}
/** Where the light comes from on it if nothing else is said. (In Settings it is the same as in Icon Composer.) */
export const lightOn = (doc: IconDocument) => restLight(doc.generation, doc.inSettings ? 'icon-composer' : doc.matching)

export const canvas = 1024

type Json = Record<string, unknown>
const object = (v: unknown) => v !== null && typeof v === 'object' && !Array.isArray(v) ? v as Json : undefined
const list = (v: unknown) => Array.isArray(v) ? v.filter(x => object(x)) as Json[] : []
const number = (v: unknown) => typeof v === 'number' ? v : undefined
const truth = (v: unknown) => typeof v === 'boolean' ? v : typeof v === 'number' ? v !== 0 : undefined

/** What icon.json calls an appearance. (Default is "light" there.) */
const keyOf = (a: Appearance) => isMono(a) ? 'tinted' : a === 'dark' ? 'dark' : 'light'

/** An object's values in one appearance: its own, else the one without an appearance, else the plain key. */
class Values {
  readonly ownDark = new Set<string>()
  readonly o: Json
  readonly appearance: string
  constructor(o: Json, appearance: string) {
    this.o = o; this.appearance = appearance
    for (const [k, v] of Object.entries(o)) if (k.endsWith('-specializations') && list(v).some(e => e['appearance'] === 'dark' && Values.general(e))) this.ownDark.add(k.slice(0, -'-specializations'.length))
  }
  static general(e: Json) { return ['idiom', 'platform', 'layout-direction'].every(k => e[k] === undefined) }
  get(key: string): unknown {
    const some = list(this.o[key + '-specializations']).filter(Values.general)
    const e = some.findLast(e => e['appearance'] === this.appearance) ?? some.findLast(e => e['appearance'] === undefined)
    return (e ? e['value'] : this.o[key]) ?? undefined
  }
  number(k: string) { return number(this.get(k)) }
  truth(k: string) { return truth(this.get(k)) }
  get blend() { return Math.max(blends.indexOf(String(this.get('blend-mode'))), 0) }
  get place() {
    const p = object(this.get('position')), t = p?.['translation-in-points'], v = Array.isArray(t) ? t.map(x => number(x) ?? 0) : []
    return { offset: v.length > 1 ? { x: v[0]!, y: v[1]! } : { x: 0, y: 0 }, scale: number(p?.['scale']) ?? 1 }
  }
}

function fill(v: unknown): Fill {
  if (typeof v === 'string') return v === 'system-light' ? { kind: 'light' } : v === 'system-dark' ? { kind: 'dark' } : { kind: v === 'none' ? 'none' : 'artwork' }
  const o = object(v), color = (x: unknown) => typeof x === 'string' ? parse(x) : undefined
  const solid = color(o?.['solid']), one = color(o?.['automatic-gradient']), stops = o?.['linear-gradient']
  if (solid) return { kind: 'solid', color: solid }
  if (one) return { kind: 'automatic', color: one }
  if (Array.isArray(stops) && stops.length > 1) {
    const from = color(stops[0]), to = color(stops.at(-1)), axis = object(o?.['orientation'])
    const point = (k: string, y: number): Point => { const p = object(axis?.[k]); return { x: number(p?.['x']) ?? 0.5, y: number(p?.['y']) ?? y } }
    if (from && to) return { kind: 'gradient', from, to, start: point('start', 0), stop: point('stop', 1) }
  }
  return { kind: 'artwork' }
}

function layer(o: Json, a: string): Layer {
  const v = new Values(o, a), image = v.get('image-name'), f = v.get('fill')
  return {
    name: String(o['name'] ?? image ?? ''), ...(typeof image === 'string' ? { image } : {}),
    visible: !v.truth('hidden'), opacity: v.number('opacity') ?? 1, blend: v.blend, fill: f === undefined ? { kind: 'artwork' } : fill(f), glass: v.truth('glass') ?? true, ...v.place, fillsShapes: false, ownDark: v.ownDark,
  }
}

function group(o: Json, a: string): Group {
  const v = new Values(o, a), s = v.get('specular'), r = object(v.get('refractivity')), t = object(v.get('translucency')), w = object(v.get('shadow')), bent = truth(r?.['enabled']) === true
  return {
    name: String(o['name'] ?? 'Group'), layers: list(o['layers']).reverse().map(l => layer(l, a)),
    visible: !v.truth('hidden'), opacity: v.number('opacity') ?? 1, blend: v.blend, individual: v.get('lighting') !== 'combined',
    specular: s === 'inside' || s === 'outside' ? s : truth(s) === false ? 'off' : 'automatic',
    shadow: !w ? 'neutral' : w['kind'] === 'layer-color' ? 'layerColor' : w['kind'] === 'none' ? 'none' : 'neutral', shadowOpacity: number(w?.['opacity']) ?? 0.5,
    translucency: !t ? 0.3 : truth(t['enabled']) === false ? 0 : number(t['value']) ?? 0.3,
    blur: v.number('blur-material') ?? 0, refraction: bent ? number(r?.['strength']) ?? 0 : 0, depth: bent ? number(r?.['depth']) ?? 0 : 0, ...v.place, ownDark: v.ownDark,
  }
}

/**
 * The document of a .icon in one appearance, with the pictures it needs. `generation`: the look of iOS 26 or 27 (if not said); `matching`: the icons
 * on the Home Screen (if not said) or in Icon Composer.
 *
 * `fillsShapes`: only in the look of iOS 26, which takes every shape in an SVG file for filled: a stroke without a fill, and also what can't be
 * seen, such as the clear frame of an exported SF Symbol. If the layer has a fill in Icon Composer, all of that shows, so some icons look broken
 * there. Else only the edges of the glass and the shadow go by it. If not said, the file is drawn as it is.
 */
export async function read(file: IconFile, appearance: Appearance, { generation = 27, matching = 'home-screen', fillsShapes = false }: { generation?: Generation; matching?: IconPlace; fillsShapes?: boolean } = {}): Promise<IconDocument> {
  const root = object(file.json) ?? {}, key = keyOf(appearance), r = new Values(root, key), f = r.get('fill'), own = f === undefined ? undefined : fill(f)
  const automatic = own?.kind === 'artwork' || own?.kind === 'none'
  const doc: IconDocument = { appearance, generation, matching, background: automatic ? { kind: 'light' } : own ?? { kind: 'solid', color: rgba(1, 1, 1) }, groups: list(root['groups']).reverse().map(g => group(g, key)) }
  await Promise.all(doc.groups.flatMap(g => g.layers).map(async l => { if (l.image !== undefined) { const p = await file.picture(l.image); if (p) l.picture = p } }))
  if (fillsShapes && generation === 26) for (const g of doc.groups) for (const l of g.layers) l.fillsShapes = true
  if (appearance === 'dark') adaptToDark(doc, r.ownDark.has('fill'), automatic)
  return doc
}

/** Dark without a background of its own: System Dark, and light layers take the icon's fill unless that is dark. */
function adaptToDark(doc: IconDocument, own: boolean, automatic: boolean) {
  if (own) { if (automatic) doc.background = { kind: 'dark' }; return }
  const f = doc.background, some = automatic ? [] : written(f)
  doc.background = { kind: 'dark' }
  if (!some.length || some.map(lightness).reduce((a, b) => a + b, 0) / some.length < 0.2) return
  const free = (o: Set<string>, ...keys: string[]) => !keys.some(k => o.has(k))
  for (const g of doc.groups) if (free(g.ownDark, 'opacity', 'blend-mode')) for (const l of g.layers) if (free(l.ownDark, 'opacity', 'blend-mode', 'fill')) {
    const light = l.fill.kind === 'artwork' ? l.picture?.isLight ?? false : l.fill.kind !== 'none' && l.fill.kind !== 'dark' && written(l.fill).every(c => lightness(c) >= 0.85)
    if (!light) continue
    if (doc.generation === 26 && l.fill.kind === 'solid' && l.fill.color.a < 1 && f.kind === 'solid') l.fill = { kind: 'solid', color: { ...f.color, a: f.color.a * l.fill.color.a } }
    else l.fill = f.kind === 'gradient' ? { ...f, start: { x: 0.5, y: 0 }, stop: { x: 0.5, y: 1 } } : f
  }
}
