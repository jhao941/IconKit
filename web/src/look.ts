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
