import { type RGBA, fromP3, lightness, lumaInP3, parse, rgba, toP3 } from './color.js'
import type { Point } from './geometry.js'
import type { IconFile } from './source.js'
import type { Picture } from './picture.js'

export const appearances = ['default', 'dark', 'clear-light', 'clear-dark', 'tinted-light', 'tinted-dark'] as const
export type Appearance = typeof appearances[number]
/** Clear or Tinted: drawn in grays. */
export const isMono = (a: Appearance) => a !== 'default' && a !== 'dark'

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

const all = (v: number) => rgba(v / 255, v / 255, v / 255)
/** The two colors, top to bottom where there is no axis. */
export function colors(f: Fill): [RGBA, RGBA] | undefined {
  switch (f.kind) {
    case 'solid': return [f.color, f.color]
    case 'gradient': return [f.from, f.to]
    case 'automatic': return derived(f.color)
    case 'light': return [all(255), all(245)]
    case 'dark': return [all(31), all(15)]
  }
}
/** The colors as written in the file, which Dark's rules go by. */
const written = (f: Fill): RGBA[] => f.kind === 'automatic' ? [f.color] : colors(f) ?? []

/** In Display P3 the luma picks how much lighter (or darker) the other color is; saturation goes up a little. */
function derived(c: RGBA): [RGBA, RGBA] {
  const k = toP3(c), y = lumaInP3(c), lighten = y <= 0.25 ? 0.04 : y <= 0.5 ? 0.08 : y <= 0.75 ? 0.15 : -0.05
  const one = (v: number) => { const s = v + 0.2 * (v - y); return Math.min(Math.max(lighten > 0 ? s + lighten * (1 - s) : s * (1 + lighten), 0), 1) }
  const made = fromP3(rgba(one(k.r), one(k.g), one(k.b), c.a))
  return lighten > 0 ? [made, c] : [c, made]
}

export interface Layer {
  name: string; image?: string; picture?: Picture
  visible: boolean; opacity: number; blend: number; fill: Fill; glass: boolean
  offset: Point; scale: number                                // from the canvas's middle, y down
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
export interface IconDocument { appearance: Appearance; background: Fill; groups: Group[] }   // bottom to top

export const canvas = 1024

type Json = Record<string, unknown>
const object = (v: unknown) => v !== null && typeof v === 'object' && !Array.isArray(v) ? v as Json : undefined
const list = (v: unknown) => Array.isArray(v) ? v.filter(x => object(x)) as Json[] : []
const number = (v: unknown) => typeof v === 'number' ? v : undefined
const truth = (v: unknown) => typeof v === 'boolean' ? v : typeof v === 'number' ? v !== 0 : undefined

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
    visible: !v.truth('hidden'), opacity: v.number('opacity') ?? 1, blend: v.blend, fill: f === undefined ? { kind: 'artwork' } : fill(f), glass: v.truth('glass') ?? true, ...v.place, ownDark: v.ownDark,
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

/** The document of a .icon in one appearance, with the pictures it needs. */
export async function read(file: IconFile, appearance: Appearance): Promise<IconDocument> {
  const root = object(file.json) ?? {}, key = isMono(appearance) ? 'tinted' : appearance, r = new Values(root, key), f = r.get('fill'), own = f === undefined ? undefined : fill(f)
  const automatic = own?.kind === 'artwork' || own?.kind === 'none'
  const doc: IconDocument = { appearance, background: automatic ? { kind: 'light' } : own ?? { kind: 'solid', color: rgba(1, 1, 1) }, groups: list(root['groups']).reverse().map(g => group(g, key)) }
  await Promise.all(doc.groups.flatMap(g => g.layers).map(async l => { if (l.image !== undefined) { const p = await file.picture(l.image); if (p) l.picture = p } }))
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
    if (light) l.fill = f.kind === 'gradient' ? { ...f, start: { x: 0.5, y: 0 }, stop: { x: 0.5, y: 1 } } : f
  }
}
