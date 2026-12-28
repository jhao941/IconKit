import { type RGBA, rgba } from './color.js'
import { type Generation, type Group, type IconDocument, type Layer, canvas, colors, isMono, restLight } from './document.js'
import type { Point, Rect } from './geometry.js'
import { bendReach, edges, look, old, oldRim, plate as plateOf, rim as rimOf, tint as ownTint } from './look.js'
import { oldShaders } from './oldShaders.js'
import { oldStackShaders } from './oldStackShaders.js'
import { type Artwork, type Drawn, type Glass, type IconRenderer, Numbers, Steps, type Whole, bell, extentOf, frameOf, lightOf, lightOld, textures, usage, whole } from './renderer.js'
import { shaders } from './shaders.js'
import { deepKernels, oldDeepKernels, oldStackKernels, sharedKernels, stackKernels, stackShaders } from './stackShaders.js'

/** Where a stack is seen from. Angles in radians, lengths in shares of the canvas's side. */
export interface Camera {
  /** Turned about the vertical axis and about the horizontal one. */
  yaw: number; pitch: number
  /** 0: the layers lie on each other, as in the flat icon … 1: apart, each `spacing` in front of the last. */
  open: number; spacing: number
  /** How far away the eye is, how large the canvas is in the view (as a share of its shorter side) and where its middle is, from the view's own. */
  distance: number; zoom: number; offset: Point
}
export const camera = (some: Partial<Camera> = {}): Camera => ({ yaw: -28 * Math.PI / 180, pitch: 16 * Math.PI / 180, open: 1, spacing: 1 / 6, distance: 3.2, zoom: 0.55, offset: { x: 0, y: 0 }, ...some })
/** The flat icon, as large as the view. */
export const flat: Readonly<Camera> = camera({ yaw: 0, pitch: 0, open: 0, zoom: 1, distance: 1e6 })
/** On the way from one to another (0…1): from `flat` it takes the icon apart. */
export function between(a: Camera, b: Camera, t: number): Camera {
  const on = (x: number, y: number) => x + (y - x) * t
  return { yaw: on(a.yaw, b.yaw), pitch: on(a.pitch, b.pitch), open: on(a.open, b.open), spacing: on(a.spacing, b.spacing), distance: Math.exp(on(Math.log(a.distance), Math.log(b.distance))), zoom: on(a.zoom, b.zoom), offset: { x: on(a.offset.x, b.offset.x), y: on(a.offset.y, b.offset.y) } }
}

export interface StackOptions {
  /** Where the light comes from, in radians clockwise from the top. If not said: as the document's look has it (`restLight`). */
  light?: number
  /** Tinted's color, its alpha how strong it is. */
  tint?: RGBA
  /** What lies behind it all; not see-through. */
  stage?: RGBA
  /**
   * How much of its share of the light on the icon's edge each layer has while they are apart (1). With 0 only the lowest plane has any, and over
   * the others it comes when they lie on each other again.
   */
  rims?: number
  /**
   * How much a glass shows of another behind it in its group while they are apart (1): its edges, its light and what it bends. With 0 it hides
   * them, as in the flat icon.
   */
  through?: number
}

/** Three columns. */
type Matrix3 = [number[], number[], number[]]
interface Place { from: [number, number]; at: [number, number]; size: [number, number] }
/** A layer's part of the canvas and of the atlases, whether a shadow of its group falls on it there, and its plane. */
interface Part extends Place { layer: number; l: Layer; under: boolean; plane: number }
/** A layer as it is in the atlases, and what of it goes to the shaders (`Sheet`). */
interface Sheet {
  part: number[]; spot: number[]; piece: number[]; group: number; has: number; looks: number; layer: number
  strength: number; reach: number; inset: number; n: number; across: number
  onto: Matrix3; back: Matrix3
  /** Which plane it is on, from the lowest (0) up; which group of the document it is of, and where it lies. */
  plane: number; of: number; home: Place
  /** Whether it may show other glass of its group behind it. */
  over: boolean
}

/** Around every layer's place in the atlases (`stackPad`). */
const pad = 16

/** The steps on the GPU, each made for a renderer when it is first needed. */
const steps = { shared: sharedKernels, now: stackKernels, nowDeep: deepKernels, old: oldStackKernels, oldDeep: oldDeepKernels }, compiled = new WeakMap<IconRenderer, { modules: [GPUShaderModule?, GPUShaderModule?]; done: Map<keyof typeof steps, Promise<void>> }>()
async function ready(r: IconRenderer, isOld: boolean, ...some: (keyof typeof steps)[]) {
  let made = compiled.get(r)
  if (!made) compiled.set(r, made = { modules: [], done: new Map() })
  const { modules, done } = made
  await Promise.all(some.map(k => {
    let p = done.get(k)
    if (!p) done.set(k, p = r.compile(modules[isOld ? 1 : 0] ??= r.device.createShaderModule({ code: shaders + stackShaders + (isOld ? oldShaders + oldStackShaders : '') }), steps[k]))
    return p
  }))
}

/**
 * An icon with its layers apart, to be seen from any side.
 *
 * Every layer is made once, with its glass and its shadow; a view only puts them together again: what lies behind glass is bent and blurred as it
 * is seen from there. This has nothing to do with drawing a flat icon (`IconRenderer`), which is faster for that.
 */
export class IconStack {
  readonly document: IconDocument
  readonly pixels: number
  private readonly r: IconRenderer
  private readonly base: GPUTexture
  private readonly rim: GPUTexture
  private frame!: Glass
  private readonly fills: GPUTexture
  private readonly shades: GPUTexture
  private readonly glass: GPUTexture
  private readonly marks: GPUTexture
  private readonly edges: GPUTexture
  private readonly bends: GPUTexture | undefined
  /** The shadows as they are in the flat icon, where a glass casts one along the edge of another that lies on it in its group, too. */
  private readonly joint: GPUTexture | undefined
  /** For what isn't there. */
  private readonly none: GPUTexture
  private readonly smooth: GPUSampler
  private readonly numbers: Numbers
  private readonly sheets: Sheet[] = []
  private readonly groups: Whole[] = []
  /** Each group's, in shares of the canvas (0: none). */
  private readonly blurs: number[] = []
  private lit: number | undefined
  // For a view of one size, to use again.
  private done: GPUTexture | undefined
  private views: GPUTexture[] = []
  private soft: GPUTexture | undefined
  private loose: GPUTexture[] = []

  private constructor(r: IconRenderer, doc: IconDocument, n: number, wide: number, high: number, bends: boolean, joint: boolean) {
    this.r = r; this.document = doc; this.pixels = n
    const atlas = (format: GPUTextureFormat, k = 1, small = true) => this.texture(format, wide / k, high / k, small)
    this.fills = atlas('rgba16float'); this.shades = atlas('rgba16float', 2); this.glass = atlas('rgba8unorm'); this.marks = atlas(doc.generation === 26 ? 'rgba16float' : 'rgba8unorm'); this.edges = atlas('rg32float', 1, false)
    this.bends = bends ? atlas('rgba16float', 1, false) : undefined; this.joint = joint ? atlas('rgba16float', 2) : undefined
    this.base = this.texture('rgba16float', n, n); this.rim = this.texture('rgba16float', n, n); this.none = this.texture('rgba16float', 1, 1, false)
    this.smooth = r.device.createSampler({ magFilter: 'linear', minFilter: 'linear', mipmapFilter: 'linear', maxAnisotropy: 4 }); this.numbers = new Numbers(r.device)
  }

  /** `pixels`: the canvas's side in the layers' pictures, about as large as it is in the view. To be given back with `destroy`. */
  static async make(r: IconRenderer, doc: IconDocument, pixels = 1024): Promise<IconStack> {
    const isOld = doc.generation === 26
    await ready(r, isOld, 'shared', isOld ? 'old' : 'now')

    // Which layers there are, and the part of the canvas each takes with its shadow.
    const n = pixels, unit = n / canvas, parts: { group: number; layer: number; from: [number, number]; size: [number, number] }[] = []
    doc.groups.forEach((g, group) => {
      if (g.visible && g.opacity > 0) g.layers.forEach((l, layer) => {
        const e = l.visible && (l.opacity > 0 || l.glass) ? filled(l, g) : undefined
        if (!e) return
        // (In the look of iOS 26 all layers cast a shadow, down and to the right.)
        const shaded = (l.glass || isOld) && g.shadow !== 'none', out = shaded ? isOld ? old.shadowSigma * old.shadowReach + 4 : 46 : 8, down = shaded ? isOld ? old.shadowOffset : look.shadowOffset : 0, aside = isOld ? down : 0, before = out - aside, end = (v: number) => Math.min(Math.max(v, 0), n)
        const x = end(Math.floor((e.x - before) * unit)), y = end(Math.floor((e.y - before) * unit)), right = end(Math.ceil((e.x + e.width + out + aside) * unit)), bottom = end(Math.ceil((e.y + e.height + out + down) * unit))
        if (right > x && bottom > y) parts.push({ group, layer, from: [x, y], size: [right - x, bottom - y] })
      })
    })
    const packed = pack(parts.map(p => p.size), r.device.limits.maxTextureDimension2D)
    if (!packed) return IconStack.make(r, doc, Math.ceil(pixels / 2))   // (many large layers)
    const { places, wide, high } = packed, groupOf = (i: number) => doc.groups[parts[i]!.group]!, layerOf = (i: number) => groupOf(i).layers[parts[i]!.layer]!
    // Those under another glass of their group; in the look of iOS 26 those over any other of its layers.
    const extent = (l: Layer, g: Group) => l.picture && extentOf(l.picture, frameOf(l.picture, l, g), l)
    const under = new Set(parts.keys().filter(i => {
      const g = groupOf(i), e = isOld ? filled(layerOf(i), g) : extent(layerOf(i), g)
      if (isOld) return g.shadow !== 'none' && e && parts.some((p, k) => p.group === parts[i]!.group && p.layer < parts[i]!.layer && meet(filled(layerOf(k), g), e))
      return g.shadow !== 'none' && g.individual && layerOf(i).glass && e && parts.some((p, k) => p.group === parts[i]!.group && p.layer > parts[i]!.layer && layerOf(k).glass && meet(extent(layerOf(k), g), e))
    }))
    const it = new IconStack(r, doc, n, wide, high, !isOld && parts.some((_, i) => groupOf(i).refraction !== 0 && layerOf(i).glass), under.size > 0)
    try {
      await it.fill(parts.map((p, i) => ({ ...p, at: places[i]! })), under, wide, high)
      if (it.sheets.some(s => s.over)) await ready(r, isOld, isOld ? 'oldDeep' : 'nowDeep')
      return it
    } catch (e) { it.destroy(); throw e }
  }

  private async fill(parts: { group: number; layer: number; from: [number, number]; size: [number, number]; at: [number, number] }[], under: Set<number>, wide: number, high: number) {
    const { r, document: doc, pixels: n } = this, mono = isMono(doc.appearance), isOld = doc.generation === 26
    // The background and the icon's shape.
    const first = new Steps(r, n)
    first.run(isOld && mono ? 'placeBaseOld' : 'copy', [r.plate(doc, first)], [this.base])
    this.frame = r.frame(doc, first)
    this.shrink(first, [this.base])
    first.finish(textures(this.frame))
    this.sheets.push(sheet())

    // An opaque copy of itself a layer lies under in its group: it stays with that, as it shows nothing but its shadow. (Some icons have such a
    // pair for Tinted, where one of them is clear.)
    const cover = (i: number, g: Group) => {
      const l = g.layers[i]!
      return !l.picture?.vector ? -1 : g.layers.findLastIndex((o, k) => {
        const c = k > i && o.visible && o.opacity >= 1 && !o.blend && o.picture === l.picture && o.offset.x === l.offset.x && o.offset.y === l.offset.y && o.scale === l.scale ? colors(o.fill, doc.generation) : undefined
        return c !== undefined && Math.min(c[0].a, c[1].a) >= 1
      })
    }
    let next = 0; const planes = new Map<string, number>()
    for (const p of parts) if (cover(p.layer, doc.groups[p.group]!) < 0) planes.set(`${p.group} ${p.layer}`, ++next)

    // Each group's layers. (One at a time where none lies on another: every one needs some textures as large as the canvas until it is done.)
    for (const [of, g] of doc.groups.entries()) {
      const own = [...parts.keys()].filter(i => parts[i]!.group === of), layers = own.map(i => g.layers[parts[i]!.layer]!)
      if (!own.length) continue
      const joined = !isOld && !g.individual && layers.filter(l => l.glass).length > 1, lit = g.layers.filter(l => l.visible && l.glass && l.picture), vector = lit.some(l => l.picture!.vector)
      this.groups.push(whole(g, lit.map(l => extentOf(l.picture!, frameOf(l.picture!, l, g), l)), doc, n / canvas))
      this.blurs.push(g.blur > 0 ? look.blur * g.blur / canvas : 0)
      const count = joined || own.some(i => under.has(i)) ? own.length : 1
      for (let k = 0; k < own.length; k += count) {
        const some = own.slice(k, k + count)
        this.layers(some.map((i): Part => ({ ...parts[i]!, l: g.layers[parts[i]!.layer]!, under: under.has(i), plane: planes.get(`${of} ${parts[i]!.layer}`) ?? planes.get(`${of} ${cover(parts[i]!.layer, g)}`) ?? 0 })), g, of, mono, joined, vector, wide, high)
        await r.device.queue.onSubmittedWorkDone()   // (the page goes on in between)
      }
    }
    const s = new Steps(r, n)
    this.shrink(s, [this.fills, this.shades, this.glass, ...(this.joint ? [this.joint] : [])])
    s.finish([])
    r.clear()
  }

  /** Some of a group's layers into the atlases. */
  private layers(some: Part[], g: Group, of: number, mono: boolean, joined: boolean, vector: boolean, wide: number, high: number) {
    const { r, pixels: n } = this, isOld = this.document.generation === 26, s = new Steps(r, n), colored = g.shadow === 'layerColor' && !mono
    const made = some.map(p => r.artwork(p.l, g, mono, s, this.document.generation)), glassy = some.keys().filter(i => some[i]!.l.glass && made[i]).map(i => made[i]!).toArray()
    // Combined: the group's glass is one piece, and each layer has its part of the light on that.
    let one: Glass | undefined, deepest = s.nothing, all = s.nothing; const casts: (() => void)[] = []   // (all: the fills so far, for the shadow they cast in the look of iOS 26)
    if (joined && glassy.length) {
      let shape = glassy[0]!.shape
      // (The first one's own shape is still needed: only what comes of the joining may be written over.)
      if (vector) for (const [i, a] of glassy.slice(1).entries()) { const next = s.texture(), before = shape; s.run('join', [a.shape, before], [next]); if (i) s.drop(before); shape = next }
      one = r.piece(shape, [0, 1, 2, 3].map(i => Math.max(...glassy.map(a => a.ends[i]!))), some.every(p => !p.l.glass || p.l.picture?.vector), g, s)
    }
    some.forEach((p, i) => {
      const a: Artwork | undefined = made[i], l = p.l
      if (!a) return
      const it = sheet(), home: Place = { from: p.from, at: p.at, size: p.size }, room = (k = 1): [number, number] => p.size.map(v => k === 1 ? v + 2 * pad : Math.floor(v / 2) + 1 + pad) as [number, number], place = (k = 1) => [...p.from, ...p.at, ...room(k)]
      it.part = [...p.from, ...p.size].map(v => v / n); it.spot = [p.at[0] / wide, p.at[1] / high, p.size[0] / wide, p.size[1] / high]
      it.piece = [l.opacity, l.blend, mono ? 1 : 0, !l.picture!.vector && l.fill.kind !== 'artwork' ? 1 : 0]
      it.group = this.groups.length - 1; it.n = n; it.of = of; it.home = home; it.plane = p.plane
      s.run('placeFills', [a.art], [this.fills], place(), [], room())
      const shade = (cast: GPUTexture, to: GPUTexture) => { s.run('placeShadow', [cast], [to], place(2), [], room(2)); s.drop(cast) }
      if (isOld) {
        if (l.glass) {
          const piece = r.piece(a.shape, a.ends, l.picture!.vector !== undefined, g, s, true)
          s.run('placeGlassOld', [a.shape, piece.field], [this.glass, this.edges], [...place(), s.unit, old.clearEdge], [], room())
          s.drop(piece.field)
          it.has = g.specular === 'off' ? 1 : 5
          if (g.blur > 0) it.looks = 2
        }
        if (g.shadow !== 'none' && g.shadowOpacity > 0 && l.opacity > 0) {
          // The group casts one shadow, all its layers together. Each has what it adds to that, and one of its own for when they are apart.
          const over = (below: GPUTexture) => { const to = s.texture(); s.run('addLayer', [a.art, below], [to], it.piece); return to }, alone = over(s.nothing), before = all
          shade(r.castOld(alone, colored, g.shadowOpacity, s), this.shades)
          s.drop(alone)
          it.has |= 2
          if (some.some(q => q.under)) {
            all = over(before)
            if (this.joint && p.under) { shade(r.castOld(all, colored, g.shadowOpacity, s, before), this.joint); it.has |= 8 }
            s.drop(before)
          }
        }
      } else if (l.glass) {
        const piece = one ?? r.piece(a.shape, a.ends, l.picture!.vector !== undefined, g, s)
        s.run('placeGlass', [a.shape, piece.shape, piece.field], [this.glass, this.edges], [...place(), s.unit, one ? 1 : 0], [], room())
        it.has = g.specular === 'off' ? 1 : 5
        if (piece.ways && this.bends) {
          s.run('placeFills', [piece.ways], [this.bends], place(), [], room())
          it.looks |= 1
          it.strength = look.bend * g.refraction / canvas; it.reach = bendReach(g.depth) / canvas; it.inset = g.blur > 0 ? look.blurInset / canvas : 0
        }
        if (g.blur > 0) it.looks |= 2
        if (g.shadow !== 'none' && g.shadowOpacity > 0 && l.opacity > 0) {
          const cast = (deep: GPUTexture, to: GPUTexture) => shade(r.cast(a.caster, deep, colored, g.shadowOpacity * l.opacity, s), to)
          const deep = s.redraw(s.nothing, (from, to) => s.run('deepen', [piece.field, piece.shape, from], [to]))
          cast(deep, this.shades)
          s.drop(deep)
          it.has |= 2
          if (this.joint && p.under) { it.has |= 8; casts.push(() => cast(deepest, this.joint!)) }
        }
        if (some.some(q => q.under)) deepest = s.redraw(deepest, (from, to) => s.run('deepen', [piece.field, piece.shape, from], [to]))
        if (!one) { s.drop(piece.field); if (piece.ways) s.drop(piece.ways) }
      }
      it.over = it.looks !== 0 && this.sheets.some(s => s.group === it.group && s.has & 1) && !solid(l, g, this.document.generation)
      this.sheets.push(it)
    })
    for (const c of casts) c()
    s.finish([])
  }

  /** What it takes, in bytes, without what a view needs. */
  get size(): number {
    const each: Partial<Record<GPUTextureFormat, number>> = { rgba16float: 8, rgba8unorm: 4, rg32float: 8, rgba32float: 16 }
    return [this.base, this.rim, ...textures(this.frame), this.fills, this.shades, this.glass, this.marks, this.edges, this.bends, this.joint].reduce((sum, t) => sum + (t ? t.width * t.height * each[t.format]! * (t.mipLevelCount > 1 ? 4 / 3 : 1) : 0), 0)
  }
  destroy() {
    for (const t of [this.base, this.rim, ...(this.frame ? textures(this.frame) : []), this.fills, this.shades, this.glass, this.marks, this.edges, this.bends, this.joint, this.none, this.done, this.soft, ...this.views, ...this.loose]) t?.destroy()
    this.numbers.destroy()
  }

  /**
   * The view from there, in extended sRGB, brighter than white in places (some 1.2; 1.9 in the look of iOS 26), for `renderer.show` or `renderer.read`. It is the stack's own
   * and good until the next one.
   */
  draw(from: Camera, width: number, height: number, options: StackOptions = {}): Pick<Drawn, 'texture' | 'space'> {
    const { r, sheets, pixels: n } = this, doc = this.document, isOld = doc.generation === 26, light = options.light ?? restLight(doc.generation, doc.matching), stage = options.stage ?? rgba(0.36, 0.36, 0.36), a = doc.appearance, side = from.zoom * Math.min(width, height), top = Math.max(...sheets.map(s => s.plane))
    const encoder = r.device.createCommandEncoder(), pass = encoder.beginComputePass()
    const go = (name: string, entries: [number, GPUBindingResource][], w: number, h: number) => {
      const p = r.pipelines.get(name)!
      pass.setPipeline(p)
      pass.setBindGroup(0, r.device.createBindGroup({ layout: p.getBindGroupLayout(0), entries: entries.map(([binding, resource]) => ({ binding, resource })) }))
      pass.dispatchWorkgroups(Math.ceil(w / 8), Math.ceil(h / 8))
    }
    if (this.lit !== light) { this.shine(light, go); this.lit = light }
    for (const s of sheets) { s.onto = plane(from, s.plane, top, width, height); s.back = inverse(s.onto) }

    const blurred = sheets.filter(s => s.looks & 2)
    // What a glass blurs is made in its own plane, no finer than it takes or than it shows.
    // (Glass shows other glass of its group behind it, too: that takes three pictures instead of one.)
    const { plate, tint } = plateOf(a, options.tint ?? ownTint), shut = Math.min(Math.max(from.open / 0.35, 0), 1), laid = 1 - shut * shut * (3 - 2 * shut), through = options.through ?? 1, deep = laid < 1 && through > 0
    let slices = 0
    for (const s of sheets) if (s.over) s.looks = s.looks & 3 | (deep ? 4 : 0)
    blurred.forEach(s => { s.layer = slices; slices += s.looks & 4 ? 3 : 1; s.across = Math.min(Math.max(Math.floor(Math.min(3 / this.blurs[s.group]!, side) / 16) * 16, 64), n) })
    const fine = Math.max(0, ...blurred.map(s => s.across))
    if (blurred.length && (!this.soft || this.soft.width < fine || this.soft.width > fine * 2 || this.soft.depthOrArrayLayers < slices)) {
      for (const t of [this.soft, ...this.loose]) t?.destroy()
      this.soft = this.texture('rgba16float', fine, fine, false, slices); this.loose = (slices > blurred.length ? [0, 1, 2, 3] : [0, 1]).map(() => this.texture('rgba16float', fine, fine, false))
    }
    // The groups whose glass needs a picture of what is below end a part of the drawing.
    const ends: number[] = []
    sheets.forEach((s, i) => { if (i && s.looks) { const start = sheets.findIndex((o, k) => k > 0 && o.group === s.group); if (ends.at(-1) !== start) ends.push(start) } })
    if (this.done?.width !== width || this.done.height !== height) { for (const t of [this.done, ...this.views]) t?.destroy(); this.views = []; this.done = this.texture('rgba16float', width, height, false) }
    while (this.views.length < Math.min(ends.length, 2)) this.views.push(this.texture('rgba16float', width, height, false))

    const list = this.numbers.write(this.groups.length ? this.groups.flatMap(g => Array.from({ length: 33 }, (_, i) => g.fade[i] ?? 0)) : Array<number>(33).fill(0)), wholes = this.numbers.write(this.groups.length ? this.groups.flatMap(g => g.values) : Array<number>(7).fill(0)), about = this.numbers.write(sheets.flatMap(s => numbers(s)))
    const seen = (t: GPUTexture) => t.createView(), written = (t: GPUTexture) => t.createView({ mipLevelCount: 1 }), many = (this.soft ?? this.none).createView({ dimension: '2d-array' })
    const all: [number, GPUBindingResource][] = [...[this.fills, this.shades, this.glass, this.marks, this.bends ?? this.none, this.base, this.rim].map((t, i): [number, GPUBindingResource] => [i, seen(t)]), [10, list], [11, r.sampler], [13, many], [14, seen(this.joint ?? this.none)], [15, about], [16, wholes], [17, this.smooth]]
    const bound = isOld ? all.filter(([i]) => i !== 4) : all   // (nothing bends there)
    let below = this.none
    for (const [part, stop] of [...ends, sheets.length].entries()) {
      const last = stop === sheets.length, to = last ? this.done : this.views[part % 2]!
      const bent = bending(sheets.slice(part ? ends[part - 1]! : 1, stop).filter(s => (s.looks & 7) === 5), width, height)
      const view = this.numbers.write([stage.r, stage.g, stage.b, part ? ends[part - 1]! : 0, ...plate, stop, ...tint, part ? 0 : 1, width, height, last ? 1 : 0, isMono(a) ? 1 : 0, a === 'tinted-dark' ? 1 : 0, laid, options.rims ?? 1, through, ...bent], 4), entries: [number, GPUBindingResource][] = [...bound, [7, seen(below)], [8, written(to)], [18, view]]
      go(isOld ? 'stackOld' : 'stack', entries, width, height)
      if (bent[2] > bent[0] && bent[3] > bent[1]) go('stackThrough', entries, bent[2] - bent[0], bent[3] - bent[1])
      below = to
      if (!last) for (const s of blurred) if (s.group === sheets[stop]!.group) {
        // Only where the glass is, and as far around as the blur reaches.
        const k = s.across, weights = bell(this.blurs[s.group]! * k, look.blurReach), reach = (weights.length - 1) / 2, [x, y, w, h] = s.part.map(v => v * k) as [number, number, number, number]
        const room = (rx: number, ry: number) => { const x0 = Math.max(Math.floor(x) - 2 - rx, 0), y0 = Math.max(Math.floor(y) - 2 - ry, 0); return { start: [x0, y0], w: Math.min(Math.ceil(x + w) + 2 + rx, k) - x0, h: Math.min(Math.ceil(y + h) + 2 + ry, k) - y0 } }
        const whole = room(reach, reach), across = room(0, reach), rest = room(0, 0), bells = this.numbers.write(weights), [one, two] = this.loose as [GPUTexture, GPUTexture], own = this.numbers.write(numbers(s, whole.start, sheets.indexOf(s)), 4), pictures = s.looks & 4 ? [one, ...this.loose.slice(2)] : [one]
        if (pictures.length > 1) go(isOld ? 'stackGatherAllOld' : 'stackGatherAll', [...bound.filter(([i]) => i !== 5), [7, seen(below)], ...pictures.map((t, i): [number, GPUBindingResource] => [i ? 18 + i : 8, written(t)]), [12, own], [18, view]], whole.w, whole.h)
        else go('stackGather', [[0, seen(below)], [1, seen(this.bends ?? this.none)], [8, written(one)], [11, r.sampler], [12, own], [18, view]], whole.w, whole.h)
        pictures.forEach((t, i) => {
          const soften = (way: number[], start: number[]) => this.numbers.write([...way, ...start, k, reach, s.looks & 1 || i ? 0 : 1], 4)
          go('stackBlur', [[0, seen(t)], [1, seen(this.base)], [8, written(two)], [10, bells], [11, r.sampler], [12, soften([1, 0], across.start)]], across.w, across.h)
          go('stackBlur', [[0, seen(two)], [1, seen(this.base)], [8, this.soft!.createView({ dimension: '2d', baseArrayLayer: s.layer + i, arrayLayerCount: 1 })], [10, bells], [11, r.sampler], [12, soften([0, 1], rest.start)]], rest.w, rest.h)
        })
      }
    }
    pass.end()
    this.numbers.send()
    r.device.queue.submit([encoder.finish()])
    return { texture: this.done, space: 'srgb' }
  }

  /** The light on all glass and on the icon's edge. */
  private shine(light: number, go: (name: string, entries: [number, GPUBindingResource][], w: number, h: number) => void) {
    const { pixels: n, document: doc } = this, toward = [Math.sin(light), -Math.cos(light)], mono = isMono(doc.appearance), isOld = doc.generation === 26, unit = n / canvas
    // (In points it is as large as in pixels: always one of the large ones, which look alike.)
    for (const s of this.sheets) if (s.has & 4) {
      const g = doc.groups[s.of]!, values = isOld ? lightOld(g, doc, unit, n, toward) : lightOf(g, doc, n, toward), room = s.home.size.map(v => v + 2 * pad) as [number, number]
      if (values) go(isOld ? 'lightLayerOld' : 'lightLayer', [[0, this.edges.createView()], [1, this.glass.createView({ mipLevelCount: 1 })], [8, this.marks.createView({ mipLevelCount: 1 })], [12, this.numbers.write([...values, ...(isOld ? [] : [0, 0]), ...s.home.at, ...room], 4)]], ...room)
    }
    const edge = mono ? rimOf(doc.appearance, n) : { sharp: 0, soft: 0, dark: 0, darkReach: 1 }
    const brim = isOld ? [...toward, unit, 0, ...oldRim(doc.appearance, n), 0, 0, 0, 0, 0, 0, 0] : [0, 0, 0, unit, 0, 0, 0, 0, ...toward, 0, edge.sharp, edge.soft, edge.dark, edge.darkReach, 0, mono ? 0 : edges(n).line]
    go(isOld ? 'lightRimOld' : 'lightRim', [[0, this.frame.shape.createView()], [1, this.frame.field.createView()], [8, this.rim.createView({ mipLevelCount: 1 })], [12, this.numbers.write(brim, 4)]], n, n)
    for (const t of [this.marks, this.rim]) smaller(t, (name, from, to, w, h) => go(name, [[0, from], [8, to]], w, h))
  }

  private texture(format: GPUTextureFormat, width: number, height: number, small = true, layers = 1): GPUTexture {
    // (Smaller versions as far as the room around the parts goes.)
    return this.r.device.createTexture({ size: [width, height, layers], format, mipLevelCount: small ? Math.min(Math.floor(Math.log2(Math.max(width, height))) + 1, 5) : 1, usage: usage.sampled | usage.storage | usage.copyFrom })
  }
  private shrink(s: Steps, all: GPUTexture[]) { for (const t of all) smaller(t, (name, from, to, w, h) => s.view(name, from, to, [w, h])) }
}

/** The smaller versions of a texture, each from the one before. */
function smaller(t: GPUTexture, go: (name: string, from: GPUTextureView, to: GPUTextureView, w: number, h: number) => void) {
  const level = (i: number) => t.createView({ baseMipLevel: i, mipLevelCount: 1 })
  for (let i = 1; i < t.mipLevelCount; i++) go(t.format === 'rgba8unorm' ? 'halveBytes' : 'halve', level(i - 1), level(i), Math.max(t.width >> i, 1), Math.max(t.height >> i, 1))
}

const one: Matrix3 = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
const sheet = (): Sheet => ({ part: [0, 0, 0, 0], spot: [0, 0, 0, 0], piece: [1, 0, 0, 0], group: -1, has: 0, looks: 0, layer: 0, strength: 0, reach: 1, inset: 0, n: 0, across: 1, onto: one, back: one, plane: 0, of: -1, home: { from: [0, 0], at: [0, 0], size: [0, 0] }, over: false })
const numbers = (s: Sheet, start = [0, 0], index = 0) => [...s.back.flatMap(c => [...c, 0]), ...s.onto.flatMap(c => [...c, 0]), ...s.part, ...s.spot, ...s.piece, s.group, s.has, s.looks, s.layer, s.strength, s.reach, s.inset, s.n, s.across, ...start, index]

/** The part of the view with these on it: left, top, right, bottom. */
function bending(some: Sheet[], width: number, height: number): [number, number, number, number] {
  let [left, top, right, bottom] = [Infinity, Infinity, -Infinity, -Infinity]
  for (const { part, onto: [a, b, c] } of some) for (const [i, j] of [[0, 0], [1, 0], [0, 1], [1, 1]] as const) {
    const u = part[0]! + i * part[2]!, v = part[1]! + j * part[3]!, [x, y, h] = [0, 1, 2].map(k => a[k]! * u + b[k]! * v + c[k]!) as [number, number, number]
    if (h <= 1e-6) return [0, 0, width, height]
    left = Math.min(left, x / h); right = Math.max(right, x / h); top = Math.min(top, y / h); bottom = Math.max(bottom, y / h)
  }
  const on = [Math.max(Math.floor(left - 2), 0), Math.max(Math.floor(top - 2), 0), Math.min(Math.floor(right + 2), width), Math.min(Math.floor(bottom + 2), height)] as [number, number, number, number]
  return on[2] > on[0] && on[3] > on[1] ? on : [0, 0, 0, 0]
}

/** Whether nothing shows through a layer, whatever it is drawn over. */
function solid(l: Layer, g: Group, look: Generation): boolean {
  const c = l.picture?.vector && l.opacity >= 1 && !l.blend && !g.translucency ? colors(l.fill, look) : undefined
  return c !== undefined && Math.min(c[0].a, c[1].a) >= 1
}

/** The part of the canvas a layer has anything on. (A bitmap's extent is its whole frame, however much of that is empty.) */
function filled(l: Layer, g: Group): Rect | undefined {
  const p = l.picture
  if (!p) return
  const f = frameOf(p, l, g), d = p.filled
  return p.vector ? extentOf(p, f, l) : d ? { x: f.x + d.x * f.width, y: f.y + d.y * f.height, width: d.width * f.width, height: d.height * f.height } : undefined
}
const meet = (a: Rect | undefined, b: Rect) => a !== undefined && Math.min(a.x + a.width, b.x + b.width) > Math.max(a.x, b.x) && Math.min(a.y + a.height, b.y + b.height) > Math.max(a.y, b.y)

/** From a place on the canvas (0…1 each way) of the plane `depth` steps above the lowest to a pixel of the view, homogeneous. */
function plane(c: Camera, depth: number, top: number, width: number, height: number): Matrix3 {
  const k = c.zoom * Math.min(width, height), z = (depth - top / 2) * c.spacing * c.open, sy = Math.sin(c.yaw), cy = Math.cos(c.yaw), sp = Math.sin(c.pitch), cp = Math.cos(c.pitch), mx = width / 2 + c.offset.x * k, my = height / 2 + c.offset.y * k
  const seen = (px: number, py: number, pz: number, w: number) => { const x = px * cy + pz * sy, z = pz * cy - px * sy, y = py * cp - z * sp, h = w - (py * sp + z * cp) / c.distance; return [x * k + mx * h, y * k + my * h, h] }
  return [seen(1, 0, 0, 0), seen(0, 1, 0, 0), seen(-0.5, -0.5, z, 1)]
}
function inverse([a, b, c]: Matrix3): Matrix3 {
  const cross = (u: number[], v: number[]) => [u[1]! * v[2]! - u[2]! * v[1]!, u[2]! * v[0]! - u[0]! * v[2]!, u[0]! * v[1]! - u[1]! * v[0]!], rows = [cross(b, c), cross(c, a), cross(a, b)], d = a[0]! * rows[0]![0]! + a[1]! * rows[0]![1]! + a[2]! * rows[0]![2]!
  return [0, 1, 2].map(i => rows.map(r => r[i]! / d)) as Matrix3
}

/** Places for parts of these sizes, in rows, and how large the whole gets. undefined: larger than `most` a side. */
function pack(sizes: [number, number][], most: number): { places: [number, number][]; wide: number; high: number } | undefined {
  const up = (v: number, k: number) => Math.ceil(v / k) * k, room = sizes.map(([w, h]) => [up(w + 2 * pad, 4), up(h + 2 * pad, 4)] as const), order = [...room.keys()].sort((a, b) => room[b]![1] - room[a]![1])
  const widest = Math.max(4, ...room.map(r => r[0])), all = room.reduce((sum, r) => sum + r[0] * r[1], 0); let best: { places: [number, number][]; wide: number; high: number } | undefined
  if (widest > most) return
  for (const k of [1, 1.15, 1.3, 1.5, 1.75, 2, 2.5]) {
    const limit = Math.min(Math.max(widest, Math.floor(Math.sqrt(all) * k / 4) * 4), most), places: [number, number][] = []; let x = 0, y = 0, row = 0, used = 4
    for (const i of order) {
      const [w, h] = room[i]!
      if (x + w > limit) { y += row; x = 0; row = 0 }
      places[i] = [x + pad, y + pad]; x += w; row = Math.max(row, h); used = Math.max(used, x)
    }
    // (By 32, so that the smaller versions are exact halves, of the shadows too, which are half as large.)
    const wide = up(used, 32), high = up(Math.max(y + row, 4), 32)
    if (wide <= most && high <= most && (!best || wide * high < best.wide * best.high)) best = { places, wide, high }
  }
  return best
}
