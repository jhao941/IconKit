import { type RGBA, coded, fromP3, light, rgba, toP3 } from './color.js'
import type { Appearance } from './document.js'
import table from './look.json' with { type: 'json' }

/** The numbers the drawing goes by, from the Swift version (`Look.swift` says what each of them is). Lengths are in canvas units. */
export const look = table.numbers

const step = <T extends { from: number }>(rows: T[], pixels: number) => rows.find(r => pixels >= r.from) ?? rows.at(-1)!
/** The light on the edges of a layer's glass, which goes by the icon's size. */
export const edges = (pixels: number) => step(table.edges, pixels)
/** The same on the icon's own edge in Clear and Tinted. */
export const rim = (a: Appearance, pixels: number) => step(table.rim[a as keyof typeof table.rim], pixels)
export const bendReach = (depth: number) => look.bendReachAtDepth0 + (look.bendReachAtDepth1 - look.bendReachAtDepth0) * depth
/** How much a glass group lets through from its top to its bottom, for a translucency. */
export function fade(t: number): number[] {
  const x = Math.min(Math.max(t, 0), 1) * 10, i = Math.min(Math.floor(x), 9), a = table.translucency[i]!, b = table.translucency[i + 1]!
  return a.map((v, k) => v + (b[k]! - v) * (x - i))
}

/** The numbers of the look of iOS 26, which shares `look`'s only where these have none. Lengths in canvas units; those of its `pane` in points. */
export const old = table.old.numbers
/** Its light on edges, which goes by the icon's size in points; `band` and `onPale` (on a pale background): from, to, glow, facing, fall. */
export const oldEdges = (points: number) => step(table.old.edges, points)
/** The icon's rim there: how far it reaches in, how strong it is all around, facing the light and facing away. */
export function oldRim(a: Appearance, points: number): number[] {
  const e = oldEdges(points)
  return [e.reach, ...(a === 'dark' || a === 'clear-dark' || a === 'tinted-dark' ? e.rimInDark : e.rim)]
}
/** A light on what Clear and Tinted lie on there, which fades from this at the top to 0. */
export const oldPlateLight = (a: Appearance) => table.old.plateLight[a as keyof typeof table.old.plateLight]
/** The tint of the glass below them on its Home Screen, weakened by its alpha, in sRGB. */
export const oldPaneTint = (t: RGBA) => { const y = 0.2126 * t.r + 0.7152 * t.g + 0.0722 * t.b; return [t.r, t.g, t.b].map(v => y + (v - y) * t.a) }

/** What icons in Settings have of their own (`symbols.ts`). `oldPale` and what follows is only in the look of iOS 26. */
export const symbols = table.symbols.numbers
/** How much larger the symbol is on an icon shown at so many points. */
export const symbolGrowth = (points: number) => table.symbols.growth.find(([most]) => points <= most!)?.[1] ?? 1
/** The system's colors in iOS 27 and macOS 27, each for light appearances and for Dark, from 0 to 255. */
export const symbolColors = table.symbols.colors

/** Icon Composer's own tint: halfway from blue to purple, five eighths strong. */
export const tint: RGBA = rgba(table.tint[0]!, table.tint[1]!, table.tint[2]!, table.tint[3]!)

/** The plate Icon Composer shows Clear and Tinted on, in sRGB, and the tint for gray 1 (Tinted Dark), in Display P3. */
export function plate(a: Appearance, tint: RGBA): { plate: number[]; tint: number[] } {
  const t = toP3(tint), y = 0.2126 * t.r + 0.7152 * t.g + 0.0722 * t.b, gray = (v: number) => [v, v, v]
  switch (a) {
    case 'tinted-light': {   // nine tenths of the tint's strength, mixed as light
      const k = 0.9 * tint.a, g = light(0.5), mix = (v: number) => coded(g + (light(v) - g) * k), p = fromP3(rgba(mix(t.r), mix(t.g), mix(t.b)))
      return { plate: [p.r, p.g, p.b], tint: gray(1) }
    }
    case 'tinted-dark': return { plate: gray(0.1), tint: [t.r, t.g, t.b].map(v => y + (v - y) * tint.a) }
    case 'clear-dark': return { plate: gray(0.17), tint: gray(1) }
    default: return { plate: gray(0.5), tint: gray(1) }
  }
}
