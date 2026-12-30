import { type RGBA, gray, lightness, toP3 } from './color.js'
import { type Generation, type Group, type IconDocument, type Layer, canvas, colors, isMono, lightOn, span } from './document.js'
import { type Matrix, Path, type Point, type Rect, then } from './geometry.js'
import { bendReach, edges, fade, look, old, oldEdges, oldPaneTint, oldPlateLight, oldRim, plate as plateOf, rim as rimOf, symbols, tint as ownTint } from './look.js'
import { oldShaders } from './oldShaders.js'
import type { Picture } from './picture.js'
import { Raster } from './raster.js'
import { kernels, shaders } from './shaders.js'
import { passes, taps } from './resample.js'
import { Filled, Tone } from './svg.js'

export interface Options {
  /** Where the light comes from, in radians clockwise from the top. If not said: as the document's look has it (`restLight`). */
  light?: number
  /** How many pixels a point has where the icon is shown (1). In the look of iOS 26 the light on edges and the Home Screen's glass go by its size in points; in that of iOS 27 they go by its pixels alone. (A prepared icon has its own.) */
  scale?: number
  /** Tinted's color, its alpha how strong it is. */
  tint?: RGBA
  /** What Clear and Tinted lie on: the plate Icon Composer exports them on (one color each), glass over a picture that covers the icon's square, or nothing. */
  behind?: 'plate' | 'nothing' | ImageBitmap
}
/** A finished picture: half floats, premultiplied, not cut at white. In extended sRGB, or in Display P3 where Clear and Tinted lie on a picture or on nothing. */
export interface Drawn { texture: GPUTexture; pixels: number; space: 'srgb' | 'display-p3' }

/** A shape, where each pixel's nearest outline point lies, and for glass that bends the way out of it at each pixel. */
export interface Glass { shape: GPUTexture; field: GPUTexture; ways?: GPUTexture }
export interface Whole { values: number[]; fade: number[]; veil: boolean }
/** A group: its layers' fills and its shadow, its glass, and how it is laid on the picture below. */
interface Parts { fills: GPUTexture; shadow: GPUTexture; glass: Glass[]; end: Whole; /** In the look of iOS 26: how deep each pixel lies in the glass. */ deep?: GPUTexture }
/** A layer's artwork as pixels of the whole canvas. */
export interface Artwork {
  art: GPUTexture
  /** Its shape and what casts its shadow, where that isn't `art`: glass goes by the shape, however clear its colors or its fill are. */
  shape: GPUTexture; caster: GPUTexture
  /** The glass's extent for the translucency fade (canvas units): an SVG's drawn part, a bitmap's whole frame. */
  extent: Rect
  ends: number[]
}

/**
 * The parts of an icon that stay the same whatever the light, the tint and what is behind it. With them it is drawn again in a fraction of the
 * time: for an icon that moves, not for one that stands still (at 512 px they take some 35 MB). To be given back with `renderer.release`.
 */
export interface Prepared { document: IconDocument; pixels: number; scale: number; plate: GPUTexture; line?: GPUTexture; frame: Glass; groups: (Parts | undefined)[] }

const everywhere = [-1e6, -1e6, 1e6, 1e6]
export const usage = { sampled: 4, storage: 8, copyTo: 2, copyFrom: 1, target: 16 }   // (GPUTextureUsage, which isn't there before a page asks for WebGPU)

/** Draws an Icon Composer document with WebGPU. */
export class IconRenderer {
  readonly device: GPUDevice
  private readonly module: GPUShaderModule
  readonly pipelines = new Map<string, GPUComputePipeline>()
  readonly sampler: GPUSampler
  /** Textures to use again. */
  private pool: GPUTexture[] = []
  private size = 0
  /** The shaders with those of the look of iOS 26, once it is drawn. */
  private old: GPUShaderModule | undefined
  private readonly shows = new Map<GPUTextureFormat, GPURenderPipeline>()

  private constructor(device: GPUDevice) {
    this.device = device
    this.module = device.createShaderModule({ code: shaders })
    this.sampler = device.createSampler({ magFilter: 'linear', minFilter: 'linear' })
  }

  /** `device`: to share one with what else a page draws. */
  static async make(device?: GPUDevice): Promise<IconRenderer> {
    if (!device) {
      const adapter = await navigator.gpu?.requestAdapter()
      if (!adapter) throw new Error('no WebGPU')
      device = await adapter.requestDevice()
    }
    const r = new IconRenderer(device)
    await r.compile(r.module, kernels)
    return r
  }
  /** The steps with these names out of `module`, for `Steps.run` and others. */
  async compile(module: GPUShaderModule, names: readonly string[]) {
    const wrong = (await module.getCompilationInfo()).messages.filter(m => m.type === 'error')
    if (wrong.length) throw new Error(wrong.map(m => `shaders, line ${m.lineNum}: ${m.message}`).join('\n'))
    await Promise.all(names.map(async k => { this.pipelines.set(k, await this.device.createComputePipelineAsync({ layout: 'auto', compute: { module, entryPoint: k } })) }))
  }

  /** A step by its name. (Those that only a flat icon in the look of iOS 26 takes are made when it is first drawn, to keep no other waiting.) */
  kernel(name: string): GPUComputePipeline {
    let p = this.pipelines.get(name)
    if (!p) this.pipelines.set(name, p = this.device.createComputePipeline({ layout: 'auto', compute: { module: this.old ??= this.device.createShaderModule({ code: shaders + oldShaders }), entryPoint: name } }))
    return p
  }

  /** The icon, `pixels` a side, cut to its shape. What comes back is the caller's, who gives it back with `release`. */
  render(doc: IconDocument, pixels: number, options: Options = {}): Drawn { return this.draw(doc, undefined, pixels, options) }

  /** Makes an icon ready to be drawn again and again, under a turning light or over a moving background. `scale`: as in `Options`. */
  prepare(doc: IconDocument, pixels: number, scale = 1): Prepared {
    const s = new Steps(this, pixels), plate = this.plate(doc, s), line = this.line(doc, s, pixels / scale, scale), groups = doc.groups.map(g => this.parts(g, doc, s)), frame = this.frame(doc, s)
    s.finish([plate, ...(line ? [line] : []), ...textures(frame), ...groups.flatMap(g => g ? partsOf(g) : [])])
    return { document: doc, pixels, scale, plate, ...(line && { line }), frame, groups }
  }
  renderPrepared(icon: Prepared, options: Options = {}): Drawn { return this.draw(icon.document, icon, icon.pixels, options) }

  /** For the next picture of that size, or none. */
  release(it: Drawn | Prepared) {
    const all = 'texture' in it ? [it.texture] : [it.plate, ...(it.line ? [it.line] : []), ...textures(it.frame), ...it.groups.flatMap(g => g ? partsOf(g) : [])]
    // (A part with nothing in it can't be drawn into.)
    for (const t of new Set(all)) if (t.width === this.size && t.usage & usage.storage) this.pool.push(t); else t.destroy()
  }
  /** Gives back the memory kept for the next picture. */
  clear() { for (const t of this.pool) t.destroy(); this.pool = [] }

  /** The picture's numbers, row by row. */
  async read(d: Pick<Drawn, 'texture'>): Promise<Float32Array> {
    const { width, height } = d.texture, row = Math.ceil(width * 8 / 256) * 256, b = this.device.createBuffer({ size: row * height, usage: 1 | 8 }), e = this.device.createCommandEncoder()
    e.copyTextureToBuffer({ texture: d.texture }, { buffer: b, bytesPerRow: row }, [width, height])
    this.device.queue.submit([e.finish()])
    await b.mapAsync(1)
    const from = new Uint16Array(b.getMappedRange()), to = new Float32Array(width * height * 4)
    for (let y = 0; y < height; y++) for (let x = 0; x < width * 4; x++) to[y * width * 4 + x] = half(from[y * row / 2 + x]!)
    b.destroy()
    return to
  }

  /**
   * Onto a canvas of the same device, premultiplied. `p3`: the canvas is in Display P3, as it had better be, else colors beyond sRGB are cut.
   * `brightest`: how far above white it may go (1: an ordinary canvas).
   */
  show(d: Pick<Drawn, 'texture' | 'space'>, on: GPUTexture, brightest = 1) {
    let p = this.shows.get(on.format)
    if (!p) this.shows.set(on.format, p = this.device.createRenderPipeline({ layout: 'auto', vertex: { module: this.module, entryPoint: 'corner' }, fragment: { module: this.module, entryPoint: 'show', targets: [{ format: on.format }] } }))
    const values = this.device.createBuffer({ size: 16, usage: 64 | 8 }), e = this.device.createCommandEncoder()
    this.device.queue.writeBuffer(values, 0, new Float32Array([d.space === 'display-p3' ? 1 : 0, brightest]))
    const pass = e.beginRenderPass({ colorAttachments: [{ view: on.createView(), loadOp: 'clear', storeOp: 'store', clearValue: [0, 0, 0, 0] }] })
    pass.setPipeline(p)
    pass.setBindGroup(0, this.device.createBindGroup({ layout: p.getBindGroupLayout(0), entries: [{ binding: 0, resource: d.texture.createView() }, { binding: 11, resource: this.sampler }, { binding: 12, resource: { buffer: values } }] }))
    pass.draw(3)
    pass.end()
    this.device.queue.submit([e.finish()])
    values.destroy()
  }

  take(format: GPUTextureFormat, n: number): GPUTexture {
    if (n !== this.size) { this.clear(); this.size = n }
    const i = this.pool.findLastIndex(t => t.format === format)
    if (i >= 0) return this.pool.splice(i, 1)[0]!
    return this.device.createTexture({ size: [n, n], format, usage: usage.sampled | usage.storage | usage.copyTo | usage.copyFrom })
  }
  keep(t: GPUTexture[]) { this.pool.push(...t) }

  // ---- The parts

  /** What the groups lie on: the background; a clear canvas in Clear and Tinted. */
  plate(doc: IconDocument, s: Steps): GPUTexture {
    // (The canvas is a veil in Clear and Tinted Light; in Tinted Dark a gray, to be tinted, with a light from the top under it. The look of
    // iOS 26 has no veil: there it is always such a gray, for the plate's color (0) to white (1).)
    const g = doc.generation, mono = isMono(doc.appearance), l = g === 26 && mono ? oldPlateLight(doc.appearance) : look.tintedDarkLight
    const some: [RGBA, RGBA] | undefined = mono ? g === 26 || doc.appearance === 'tinted-dark' ? [{ r: l, g: l, b: l, a: 1 }, { r: 0, g: 0, b: 0, a: 1 }] : undefined : colors(doc.background, g)
    if (!some) return s.nothing
    const t = s.texture(), [from, to] = mono ? [0, 1] : span(doc.background, g), high = canvas - 2 * look.backgroundInset
    s.run('ground', [], [t], [...premultiplied(some[0]), ...premultiplied(some[1]), (look.backgroundInset + from * high) * s.unit, (to - from) * high * s.unit])
    return t
  }

  /** The thin line around an icon in iOS 26's Settings, black on a pale background and white on a dark one. undefined: it has none. */
  private line(doc: IconDocument, s: Steps, points: number, scale: number): GPUTexture | undefined {
    const light = doc.generation === 26 && doc.inSettings && !isMono(doc.appearance) ? darkest(doc, Math.max) : undefined, pale = light !== undefined && light >= old.paleGround
    if (light === undefined || !pale && light >= symbols.oldDarkGround) return
    const c = Raster.empty(s.n), a = pale ? symbols.oldBlackLine : symbols.oldWhiteLine, v = pale ? 0 : a
    c.stroke(outline(s.n, look.cornerRadius * s.unit), { width: 2 * oldEdges(points).line * scale, cap: 'butt', join: 'miter', miter: 10 }, [], 0, [v, v, v, a])   // (half of it lies outside)
    return s.upload(c)
  }

  /** The icon's own shape. */
  frame(doc: IconDocument, s: Steps): Glass {
    const c = Raster.empty(s.n)
    c.fill(outline(s.n, look.cornerRadius * s.unit), [1, 1, 1, 1])
    const shape = s.upload(c)
    return { shape, field: s.field(shape, [0, 0, 0, 0], false, isMono(doc.appearance) ? Math.max(look.paneReach * canvas, look.rimReach) : look.rimReach) }
  }

  /** undefined: nothing to draw. */
  private parts(g: Group, doc: IconDocument, s: Steps): Parts | undefined {
    if (!g.visible || !(g.opacity > 0)) return
    const mono = isMono(doc.appearance), old = doc.generation === 26, layers: [Layer, Artwork][] = []
    // (A layer at opacity 0 still bends and blurs what is behind it.)
    for (const l of g.layers) if (l.visible && (l.opacity > 0 || l.glass)) { const a = this.artwork(l, g, mono, s, doc.generation); if (a) layers.push([l, a]) }
    if (!layers.length) return
    let fills = s.nothing, pieces: { shape: GPUTexture; art: GPUTexture; opacity: number; ends: number[]; drawn: boolean }[] = []
    for (const [l, a] of layers) {
      const vector = l.picture!.vector !== undefined
      fills = s.redraw(fills, (from, to) => s.run('addLayer', [a.art, from], [to], [l.opacity, l.blend, mono ? 1 : 0, !vector && l.fill.kind !== 'artwork' ? 1 : 0]))
      if (l.glass) pieces.push({ shape: a.shape, art: a.caster, opacity: l.opacity, ends: a.ends, drawn: vector })
    }
    // Combined: all of the group's glass is one piece. (Of pictures alone the system takes the lowest. In the look of iOS 26 it makes no difference.)
    if (!g.individual && !old && pieces.length > 1) {
      const [first, ...others] = pieces.map(p => p.shape), some = g.layers.some(l => l.visible && l.glass && l.picture?.vector) ? others : []; let one = first!, caster = s.nothing
      for (const p of pieces) caster = s.redraw(caster, (from, to) => s.run('addLayer', [p.art, from], [to], [1, 0, 0, 0]))
      for (const shape of some) one = s.redraw(one, (from, to) => s.run('join', [shape, from], [to]))
      pieces = [{ shape: one, art: caster, opacity: Math.max(...pieces.map(p => p.opacity)), ends: [0, 1, 2, 3].map(i => Math.max(...pieces.map(p => p.ends[i]!))), drawn: pieces.every(p => p.drawn) }]
    }

    const glass: Glass[] = []; let deep = s.nothing, shadow = s.nothing
    for (const p of pieces) {
      const made = this.piece(p.shape, p.ends, p.drawn, g, s, old)
      if (old ? g.translucency > 0 : g.shadow !== 'none') deep = s.redraw(deep, (from, to) => s.run('deepen', [made.field, p.shape, from], [to]))
      glass.push(made)
    }
    const colored = g.shadow === 'layerColor' && !mono
    if (old) {   // one shadow for all of it, glass or not, as clear as it is
      if (g.shadow !== 'none' && g.shadowOpacity > 0) shadow = this.castOld(fills, colored, g.shadowOpacity, s)
    } else if (g.shadow !== 'none' && g.shadowOpacity > 0) for (const p of pieces) if (p.opacity > 0) {
      const ring = this.cast(p.art, deep, colored, g.shadowOpacity * p.opacity, s)
      shadow = s.redraw(shadow, (from, to) => s.run('addShadow', [ring, from], [to]))
      s.drop(ring)
    }
    const edge = old && g.translucency > 0 && pieces.length > 0
    if (!edge) s.drop(deep)
    for (const p of pieces) if (!glass.some(g => g.shape === p.art)) s.drop(p.art)
    return { fills, shadow, glass, end: whole(g, layers.filter(([l]) => l.glass).map(([, a]) => a.extent), doc, s.unit), ...(edge ? { deep } : {}) }
  }

  /** A piece of glass, from its shape. (That of iOS 26, `isOld`, doesn't bend anything.) */
  piece(shape: GPUTexture, ends: number[], drawn: boolean, g: Group, s: Steps, isOld = false): Glass {
    if (isOld) return { shape, field: s.field(shape, ends, drawn, g.specular === 'off' ? old.clearEdge : old.glow) }
    const field = s.field(shape, ends, drawn, Math.max(look.shadowRing, edges(s.n).soft, 4 / s.unit, g.refraction !== 0 ? bendReach(g.depth) : 0))
    if (g.refraction === 0) return { shape, field }
    const ways = s.texture('rgba32float')
    s.run('ways', [field, shape], [ways])
    return { shape, field, ways }
  }
  /** The shadow of `art`, by how deep each pixel lies in the glass (`deep`). */
  cast(art: GPUTexture, deep: GPUTexture, colored: boolean, opacity: number, s: Steps): GPUTexture {
    const ring = s.texture()
    s.run('ring', [art, deep], [ring], [s.unit, (colored ? look.colorShadow : look.neutralShadow) * opacity, colored ? 1 : 0, look.colorShadowBrightness, look.shadowRing])
    return s.blur(ring, look.shadowSigma * s.unit, look.blurReach, { down: Math.max(look.shadowOffset * s.unit - look.shadowLift, 0) })
  }

  /** That of iOS 26: of all that a group's fills cover, to the lower right. `before`: only what they cast more than these. */
  castOld(art: GPUTexture, colored: boolean, opacity: number, s: Steps, before?: GPUTexture): GPUTexture {
    const cast = (from: GPUTexture) => { const to = s.texture(); s.run('castOld', [from], [to], [s.unit, (colored ? old.colorShadow : old.neutralShadow) * opacity, colored ? 1 : 0, 1, 0]); return to }, off = old.shadowOffset * s.unit
    let all = cast(art)
    if (before) { const less = cast(before); all = s.redraw(all, (from, to) => s.run('moreOld', [from, less], [to])); s.drop(less) }
    return s.blur(all, old.shadowSigma * s.unit, old.shadowReach, { down: off, right: off })
  }

  artwork(l: Layer, g: Group, mono: boolean, s: Steps, generation: Generation): Artwork | undefined {
    const p = l.picture
    if (!p) return
    const { n, unit } = s, frame = frameOf(p, l, g), extent = extentOf(p, frame, l), page = scaled(frame, unit), some = colors(l.fill, generation), filled = l.fillsShapes && p.vector !== undefined
    const beyond = [-page.y, page.x + page.width - n, page.y + page.height - n, -page.x]
    // Whether the glass ends at the canvas's top, right, bottom and left, and how many pixels beyond it; -1: it goes on there. (An SVG's page counts
    // as an edge in icons under 256 px, half a pixel out where it ends with the canvas, up to a third of a pixel beyond. A bitmap's doesn't.)
    const ends = beyond.map(b => b < -0.01 ? 0 : n < 256 && p.vector && b < 0.37 ? 0.5 + Math.max(b - 0.2, 0) * 1.5 : -1)
    const edgesOf = (r: Rect) => [r.x * unit, r.y * unit, (r.x + r.width) * unit, (r.y + r.height) * unit], cuts = (r: Rect) => edgesOf(r).some(v => v > 0 && v < n && Math.abs(v - Math.round(v)) > 0.004)
    const inFrame = p.vector ? edgesOf(frame) : everywhere, inExtent = edgesOf(extent)
    const dress = (from: GPUTexture, frame: number[], extent: number[], paint?: { a: RGBA; b: RGBA; line: number[] }) => {
      const to = s.texture()
      s.run('dress', [from], [to], [...frame, ...extent, ...(paint ? [...premultiplied(paint.a), ...premultiplied(paint.b), ...paint.line] : Array<number>(12).fill(0)), paint ? 1 : 0])
      return to
    }
    // (To a layer with a fill of its own an SVG is only a shape: its opacities don't count. In the look of iOS 26 one becomes gray only once it is drawn.)
    const draw = (reading: 'own' | 'gray' | 'shape' | Filled | Tone) => { const c = Raster.empty(n); p.vector!.draw(c, page, reading); if (reading instanceof Filled) reading.cut(c); return s.upload(c) }, solid = () => draw(filled ? new Filled(unit) : l.tone ? new Tone(l.tone) : 'shape')
    // (A layer of one tone can stay as clear as it is in the file.)
    const asInFile = l.keepsOpacity && l.tone ? new Tone(l.tone, true) : undefined
    const from = p.vector ? some ? asInFile ? draw(asInFile) : solid() : draw(mono && generation !== 26 ? 'gray' : 'own') : this.place(p.bitmap!, page, s, p.wide)
    if (some) {
      const [a, b] = mono ? [gray(some[0]), gray(some[1])] : some, [top, bottom] = span(l.fill, generation), axis = l.fill.kind === 'gradient' ? l.fill : { start: { x: 0.5, y: top }, stop: { x: 0.5, y: bottom } }
      const point = (q: Point) => [(extent.x + q.x * extent.width) * unit, (extent.y + q.y * extent.height) * unit], line = [...point(axis.start), ...point(axis.stop)], within = p.vector ? inExtent : everywhere
      const art = dress(from, inFrame, within, { a, b, line }), whole = asInFile || Math.min(a.a, b.a) < 1 ? dress(asInFile ? solid() : from, inFrame, within, { a: { ...a, a: 1 }, b: { ...b, a: 1 }, line }) : art
      return { art, shape: whole, caster: whole, extent, ends }
    }
    const art = p.vector && cuts(frame) ? dress(from, inFrame, everywhere) : from
    // (Its colors aren't cut, but the glass is.)
    const shape = !l.glass ? art : filled || p.vector?.partlyClear ? dress(solid(), inFrame, inExtent) : cuts(extent) ? dress(art, everywhere, inExtent) : art
    return { art, shape, caster: art, extent, ends }
  }

  /** A bitmap in its place, as the system has it: made as large as it shows, in whole pixels, then moved (and fitted) by the rest with a cubic filter. */
  private place(b: ImageBitmap, page: Rect, s: Steps, wide = false): GPUTexture {
    let now = s.odd(b.width, b.height)
    this.device.queue.copyExternalImageToTexture({ source: b }, { texture: now, colorSpace: wide ? 'display-p3' : 'srgb', premultipliedAlpha: true }, [b.width, b.height])
    const done = s.texture(), all = passes(taps(b.width, page.x, page.width, s.n), taps(b.height, page.y, page.height, s.n))
    all.forEach(({ taps: t, down, cut }, i) => {
      const last = i === all.length - 1, w = down ? now.width : t.size, h = down ? t.size : now.height, to = last ? done : s.odd(w, h)
      s.run('place', [now], [to], [t.count, down ? 1 : 0, cut, last && wide ? 1 : 0], t.list, [w, h])
      now = to
    })
    return done
  }

  // ---- The picture

  /** From parts at hand (`kept`) or made on the way, one group's at a time. */
  private draw(doc: IconDocument, kept: Prepared | undefined, n: number, options: Options): Drawn {
    const s = new Steps(this, n), a = doc.appearance, mono = isMono(a), isOld = doc.generation === 26, scale = Math.max(kept?.scale ?? options.scale ?? 1, 0.01), points = n / scale, unit = s.unit, light = options.light ?? lightOn(doc), tint = options.tint ?? ownTint, behind = options.behind ?? 'plate', toward = [Math.sin(light), -Math.cos(light)]
    const under = kept?.plate ?? this.plate(doc, s); let picture = under, dark = s.nothing, line = kept ? kept.line : this.line(doc, s, points, scale)   // (dark: how much of it is from dark edges; Clear keeps that in the picture)
    doc.groups.forEach((g, i) => {
      const p = kept ? kept.groups[i] : this.parts(g, doc, s)
      if (!p) return
      let marks = s.nothing, seen = picture, soft: GPUTexture | undefined
      const shine = isOld ? lightOld(g, doc, unit, points, toward) : lightOf(g, doc, n, toward)
      for (const piece of p.glass) {
        if (shine) marks = s.redraw(marks, (from, to) => s.run(isOld ? 'addGlassOld' : 'addGlass', [piece.shape, piece.field, from], [to], shine))
        if (!(g.blur > 0) && !piece.ways) continue
        if (!soft || piece.ways) {
          if (soft) s.drop(soft)
          let next = picture
          if (piece.ways) { next = s.texture(); s.run('look', [picture, piece.ways], [next], [look.bend * g.refraction * unit, bendReach(g.depth) * unit, g.blur > 0 ? look.blurInset * unit : 0]) }
          if (g.blur > 0) next = s.blur(next, look.blur * g.blur * unit, look.blurReach, { keeping: next === picture, ...(piece.ways ? {} : { over: under }) })
          soft = next
        }
        const below = seen, over = soft, next = s.texture()
        s.run('addLook', [over, piece.shape, below], [next])
        if (below !== picture) s.drop(below)
        seen = next
      }
      if (line && hidesLine(g)) {   // (`kept`'s own stays as it is)
        const left = s.texture(); s.run('coverOld', [line, p.fills], [left], [g.opacity]); if (line !== kept?.line) s.drop(line); line = left
      }
      const next = s.texture(), darker = isOld ? s.nothing : s.texture('r32float')
      if (isOld) s.run('addGroupOld', [seen, p.fills, marks, p.shadow, p.deep ?? s.nothing], [next], p.end.values, p.end.fade)
      else s.run('addGroup', [seen, p.fills, marks, p.shadow, dark], [next, darker], p.end.values, p.end.fade)
      for (const t of [picture, seen, marks, dark, ...(soft ? [soft] : []), ...partsOf(p)]) if (t !== under) s.drop(t)
      picture = next; dark = darker
    })

    const { shape, field } = kept?.frame ?? this.frame(doc, s), done = s.texture()
    // On a plate of one color everything is laid over each other in sRGB. (Tinted Dark's tint has Display P3's numbers all the same.)
    // What lies behind Clear and Tinted, through Icon Composer's glass in the look of iOS 26 and that of iOS 27.
    const pane = (picture: ImageBitmap) => {
      const t = toP3(tint); let soft = s.blur(this.place(picture, { x: 0, y: 0, width: n, height: n }, s), look.paneBlur * n, 3)
      soft = s.redraw(soft, (from, to) => s.run('pane', [from, shape, field], [to], [t.r, t.g, t.b, look.paneBend * n, look.paneReach * n, a === 'tinted-light' ? 2 : a === 'clear-light' ? 0 : 1, a === 'tinted-light' ? tint.a : 0]))
      return s.blur(soft, look.paneSoftness, 3)
    }
    // (The picture is in Display P3 there, and so is its tint.)
    const inP3 = ([r, g, b]: number[]) => { const k = toP3({ r: r!, g: g!, b: b!, a: 1 }); return [k.r, k.g, k.b] }
    if (isOld) {
      const rim = [...toward, unit], on = mono ? plateOf(a, tint) : { plate: [0, 0, 0], tint: [1, 1, 1] }, dark = a === 'tinted-dark', home = doc.matching === 'home-screen'; let glass: GPUTexture | undefined
      if (mono && typeof behind === 'object') {
        if (home) {   // (all in sRGB, though the artwork's tint has the numbers it has in Display P3, as there)
          const k = scale * Math.max(1, points / old.largest), soft = s.blur(this.place(behind, { x: 0, y: 0, width: n, height: n }, s), old.paneBlur * k, 3, { narrow: { share: old.paneSharp, sigma: old.paneCore * k } })
          glass = s.redraw(soft, (from, to) => s.run('paneOld', [from, shape, field], [to], [...oldPaneTint(tint), old.paneBend * k, old.paneReach * k, old.paneCorner * look.cornerRadius * unit, a === 'clear-light' ? 0 : a === 'clear-dark' ? 1 : a === 'tinted-light' ? 2 : 3]))
        } else { glass = pane(behind); if (dark) on.tint = inP3(on.tint) }
      }
      const values = [...rim, glass ? home ? 2 : 1 : 0, ...oldRim(a, points), ...on.plate, dark ? 1 : 0, ...on.tint]
      if (!mono) s.run('finishOld', [picture, shape, field, line ?? s.nothing], [done], values)
      else if (behind === 'nothing') s.run('finishBareOld', [picture, shape], [done], values)
      else s.run('finishMonoOld', [picture, shape, field, glass ?? s.nothing], [done], values)
    } else if (!mono) s.run('finish', [picture, shape, field], [done], [...toward, unit, edges(n).line])
    else {
      const on = plateOf(a, tint), r = rimOf(a, n), glass = typeof behind === 'object' ? pane(behind) : undefined
      if (glass && a === 'tinted-dark') on.tint = inP3(on.tint)
      const values = [...on.plate, unit, ...on.tint, a === 'tinted-dark' ? 1 : 0, ...toward, glass ? 1 : 0, r.sharp, r.soft, r.dark, r.darkReach]
      if (behind === 'nothing') s.run('finishBare', [picture, shape], [done], values); else s.run('finishMono', [picture, shape, field, glass ?? s.nothing], [done], values)
    }
    s.finish([done])
    return { texture: done, pixels: n, space: mono && behind !== 'plate' ? 'display-p3' : 'srgb' }
  }
}

export const textures = (g: Glass) => g.ways ? [g.shape, g.field, g.ways] : [g.shape, g.field]
const partsOf = (g: Parts) => [g.fills, g.shadow, ...(g.deep ? [g.deep] : []), ...g.glass.flatMap(textures)]
const premultiplied = (c: RGBA) => [c.r * c.a, c.g * c.a, c.b * c.a, c.a]
const scaled = (r: Rect, k: number): Rect => ({ x: r.x * k, y: r.y * k, width: r.width * k, height: r.height * k })
const darkest = ({ background: f, generation }: IconDocument, pick: (...v: number[]) => number) => { const c = colors(f, generation); return c && pick(lightness(c[0]), lightness(c[1])) }

/** Where a layer's file lies on the canvas, and the part of that its glass takes. */
export function frameOf(p: Picture, l: Layer, g: Group): Rect {
  const scale = l.scale * g.scale, x = canvas / 2 + l.offset.x * g.scale + g.offset.x, y = canvas / 2 + l.offset.y * g.scale + g.offset.y
  return { x: x - p.width * scale / 2, y: y - p.height * scale / 2, width: p.width * scale, height: p.height * scale }
}
export function extentOf(p: Picture, f: Rect, l: Layer): Rect {
  const d = p.vector ? p.drawn(l.fillsShapes, l.tone) : null
  return d ? { x: f.x + d.x * f.width, y: f.y + d.y * f.height, width: d.width * f.width, height: d.height * f.height } : f
}

/** How a group is laid on the picture below, and how much it lets through from its glass's top to its bottom. `glass`: the extents of its glass. */
export function whole(g: Group, glass: Rect[], doc: IconDocument, unit: number): Whole {
  const mono = isMono(doc.appearance), isOld = doc.generation === 26, colored = g.shadow === 'layerColor' && !mono, veil = mono && !isOld && doc.appearance !== 'tinted-dark'
  const top = Math.max(Math.min(...glass.map(r => r.y)), 0), bottom = Math.min(Math.max(...glass.map(r => r.y + r.height)), canvas), left = Math.min(...glass.map(r => r.x)), right = Math.max(...glass.map(r => r.x + r.width))
  const any = glass.length > 0 && bottom >= top && right >= 0 && left <= canvas, over = g.blend || isOld ? 0 : (colored ? look.colorOver : look.neutralOver) * Math.min(g.translucency / look.overFull, 1)
  const multiplies = (darkest(doc, Math.min) ?? 1) > look.darkGround
  return { values: [g.opacity, g.blend, any ? top * unit : 0, any ? Math.max(bottom - top, 1) * unit : 1, over, veil ? look.veil : 0, multiplies ? 1 : 0], fade: isOld ? [any ? g.translucency : 0, old.clearEdge * unit] : fade(any ? g.translucency : 0), veil }
}

/** The light on a group's glass. undefined: it has none. */
export function lightOf(g: Group, doc: IconDocument, n: number, toward: number[]): number[] | undefined {
  if (g.specular === 'off') return
  // Automatic highlights are Inside (with dark edges) on a background that has a color as light as white.
  const unit = n / canvas, e = edges(n), pale = !isMono(doc.appearance) && (darkest(doc, Math.max) ?? 0) >= 0.99
  return [...toward, unit, g.specular === 'inside' || g.specular === 'automatic' && pale ? 1 : 0, Math.max(e.sharp, 1 / unit), Math.max(e.soft, 4 / unit), e.bright, e.dark, e.band, e.spread]
}

/** The same in the look of iOS 26, which has one kind of highlight. It is another on a pale background, but in Settings the same one, weaker. */
export function lightOld(g: Group, doc: IconDocument, unit: number, points: number, toward: number[]): number[] | undefined {
  if (g.specular === 'off') return
  const e = oldEdges(points), pale = !isMono(doc.appearance) && (darkest(doc, Math.max) ?? 0) >= old.paleGround
  const [start, stop, glow, facing, fall] = (pale && !doc.inSettings ? e.onPale : e.band) as [number, number, number, number, number], much = pale && doc.inSettings ? symbols.oldPale : 1
  return [...toward, unit, start, stop, glow * much, facing * much, fall]
}
/** Whether a group covers iOS 26's line around the icon: not if any of it is a bitmap that doesn't reach beyond the canvas, whatever else there is. */
const hidesLine = (g: Group) => !g.layers.some(l => {
  if (!l.visible || !(l.opacity > 0) || !l.picture || l.picture.vector) return false
  const f = extentOf(l.picture, frameOf(l.picture, l, g), l)
  return f.x >= -0.01 && f.y >= -0.01 && f.x + f.width <= canvas + 0.01 && f.y + f.height <= canvas + 0.01
})

/** The icon's outline, `n` a side: a rounded rectangle whose curves start out flat, as SwiftUI's `.continuous` has them. */
function outline(n: number, r: number): Path {
  const half = [[1.08849296, 0, 0.86840694, 0, 0.63149379, 0.07491139], [0.37282383, 0.16905956, 0.16905956, 0.37282383, 0.07491139, 0.63149379], [0, 0.86840694, 0, 1.08849296, 0, 1.52866498]], p = new Path()
  // From the top edge down to the left one; then the same in the other three corners.
  const turns: Matrix[] = [[1, 0, 0, 1, 0, 0], [0, -1, 1, 0, 0, n], [-1, 0, 0, -1, n, n], [0, 1, -1, 0, n, 0]]
  turns.forEach((m, i) => {
    const k = then([r, 0, 0, r, 0, 0], m), on = (v: number[]) => { const q: number[] = []; for (let j = 0; j < v.length; j += 2) q.push(k[0] * v[j]! + k[2] * v[j + 1]! + k[4], k[1] * v[j]! + k[3] * v[j + 1]! + k[5]); return q }
    const [x, y] = on([1.52866498, 0]) as [number, number]
    if (i) p.line(x, y); else p.move(x, y)
    for (const c of half) p.curve(...on(c) as [number, number, number, number, number, number])
  })
  p.close()
  return p
}

/** A Gaussian (sigma in pixels) cut at `reach` sigmas, its middle `off` pixels before the pixel. `narrow`: with a share of a narrower one in it. */
export function bell(sigma: number, reach: number, off = 0, narrow?: { share: number; sigma: number }): number[] {
  if (narrow) {
    const wide = bell(sigma, reach, off), r = (wide.length - 1) / 2, w = wide.map((_, i) => Math.exp(-0.5 * ((i - r + off) / Math.max(narrow.sigma, 0.01)) ** 2)), sum = w.reduce((a, b) => a + b, 0)
    return wide.map((v, i) => v + narrow.share * (w[i]! / sum - v))
  }
  const r = Math.max(Math.ceil(sigma * reach), 1), w = Array.from({ length: 2 * r + 1 }, (_, i) => Math.exp(-0.5 * ((i - r + off) / Math.max(sigma, 0.01)) ** 2)), sum = w.reduce((a, b) => a + b, 0)
  return w.map(v => v / sum)
}

const half = (h: number) => { const s = h & 0x8000 ? -1 : 1, e = h >> 10 & 31, m = h & 1023; return e === 0 ? s * m * 2 ** -24 : e === 31 ? (m ? NaN : s * Infinity) : s * (1 + m / 1024) * 2 ** (e - 15) }

/** Numbers for the shaders: what is written goes over at once, before the steps that need it run. */
export class Numbers {
  private readonly device: GPUDevice
  private readonly parts: { buffer: GPUBuffer; data: Float32Array<ArrayBuffer>; used: number }[] = []
  private on = 0
  constructor(device: GPUDevice) { this.device = device }

  /** `round`: takes up so many numbers or a multiple of that. */
  write(v: ArrayLike<number>, round = 1): GPUBufferBinding {
    const size = Math.ceil(v.length / round) * round
    while (this.on < this.parts.length && this.parts[this.on]!.used + size > this.parts[this.on]!.data.length) this.on++
    if (this.on === this.parts.length) { const length = Math.max(16384, size); this.parts.push({ buffer: this.device.createBuffer({ size: length * 4, usage: 64 | 128 | 8 }), data: new Float32Array(length), used: 0 }) }
    const p = this.parts[this.on]!, offset = p.used * 4
    p.data.set(v, p.used)
    p.used = Math.ceil((p.used + size) / 64) * 64   // (each starts at a multiple of 256 bytes)
    return { buffer: p.buffer, offset, size: size * 4 }
  }
  /** Right before the steps are handed in. After that it can be written to again. */
  send() { for (const p of this.parts) { if (p.used) this.device.queue.writeBuffer(p.buffer, 0, p.data, 0, Math.min(p.used, p.data.length)); p.used = 0 } this.on = 0 }
  destroy() { for (const p of this.parts) p.buffer.destroy(); this.parts.length = 0 }
}

/** The steps of one picture, which run in order: what a step no longer needs, the next may write over. */
export class Steps {
  readonly n: number
  readonly unit: number
  /** An empty one to start from. */
  readonly nothing: GPUTexture
  private readonly r: IconRenderer
  private readonly encoder: GPUCommandEncoder
  private readonly pass: GPUComputePassEncoder
  private live: GPUTexture[] = []
  private ready: GPUTexture[] = []
  /** Uploads run before all steps: what one fills may only be used again in the next picture. */
  private uploads: GPUTexture[] = []
  private odds: GPUTexture[] = []
  private readonly values: Numbers

  constructor(r: IconRenderer, n: number) {
    this.r = r; this.n = n; this.unit = n / canvas; this.values = new Numbers(r.device)
    this.encoder = r.device.createCommandEncoder()
    this.nothing = r.device.createTexture({ size: [n, n], format: 'rgba16float', usage: usage.sampled | usage.target })   // (WebGPU's are empty at first)
    this.odds.push(this.nothing)
    this.pass = this.encoder.beginComputePass()
  }

  texture(format: GPUTextureFormat = 'rgba16float'): GPUTexture {
    const i = this.ready.findLastIndex(t => t.format === format), t = i >= 0 ? this.ready.splice(i, 1)[0]! : this.r.take(format, this.n)
    this.live.push(t)
    return t
  }
  /** One of another size, for this picture only. */
  odd(width: number, height: number): GPUTexture { const t = this.r.device.createTexture({ size: [width, height], format: 'rgba16float', usage: usage.sampled | usage.storage | usage.copyTo | usage.target }); this.odds.push(t); return t }
  upload(c: Raster): GPUTexture {
    const t = this.r.take('rgba32float', this.n)
    this.uploads.push(t)
    this.r.device.queue.writeTexture({ texture: t }, c.data, { bytesPerRow: this.n * 16 }, [this.n, this.n])
    c.done()
    return t
  }
  /** `t` may be written over from here on. (Uploads and what was kept may not: they aren't in `live`.) */
  drop(t: GPUTexture) { const i = this.live.indexOf(t); if (i >= 0) this.ready.push(this.live.splice(i, 1)[0]!) }

  /** `over`: so many pixels at least, if not all. */
  run(name: string, from: GPUTexture[], to: GPUTexture[], values: number[] = [], list: number[] = [], over: [number, number] = [this.n, this.n]) {
    const p = this.r.kernel(name), entries: GPUBindGroupEntry[] = [...from.map((t, binding) => ({ binding, resource: t.createView() })), ...to.map((t, i) => ({ binding: 8 + i, resource: t.createView({ mipLevelCount: 1 }) }))]
    if (values.length) entries.push({ binding: 12, resource: this.values.write(values, 4) })
    if (list.length) entries.push({ binding: 10, resource: this.values.write(list) })
    if (name === 'look' || name === 'pane' || name === 'paneOld') entries.push({ binding: 11, resource: this.r.sampler })
    this.pass.setPipeline(p)
    this.pass.setBindGroup(0, this.r.device.createBindGroup({ layout: p.getBindGroupLayout(0), entries }))
    this.pass.dispatchWorkgroups(Math.ceil(over[0] / 8), Math.ceil(over[1] / 8))
  }
  /** From one view of a texture into another. */
  view(name: string, from: GPUTextureView, to: GPUTextureView, over: [number, number]) {
    const p = this.r.pipelines.get(name)!
    this.pass.setPipeline(p)
    this.pass.setBindGroup(0, this.r.device.createBindGroup({ layout: p.getBindGroupLayout(0), entries: [{ binding: 0, resource: from }, { binding: 8, resource: to }] }))
    this.pass.dispatchWorkgroups(Math.ceil(over[0] / 8), Math.ceil(over[1] / 8))
  }

  /** A new version of `t`: `draw` gets the old one and where to draw. */
  redraw(t: GPUTexture, draw: (from: GPUTexture, to: GPUTexture) => void): GPUTexture { const next = this.texture(); draw(t, next); this.drop(t); return next }

  /**
   * By a bell of this `sigma`, which ends at `reach` sigmas; `down`, `right`: and moves it by so many pixels; `narrow`: with a share of a narrower
   * bell in it; `over`: beyond the canvas lies that, not nothing; `keeping`: `t` is still needed.
   */
  blur(t: GPUTexture, sigma: number, reach: number, { down = 0, right = 0, narrow, over, keeping = false }: { down?: number; right?: number; narrow?: { share: number; sigma: number }; over?: GPUTexture; keeping?: boolean } = {}): GPUTexture {
    const across = this.texture(), done = this.texture(), aside = Math.floor(right), whole = Math.floor(down), one = bell(sigma, reach, right - aside, narrow), two = bell(sigma, reach, down - whole, narrow), r = (one.length - 1) / 2
    this.run('blur', [t, over ?? this.nothing], [across], [1, 0, r, aside, over ? 1 : 0], one)
    this.run('blur', [across, over ?? this.nothing], [done], [0, 1, r, whole, over ? 1 : 0], two)
    this.drop(across)
    if (!keeping) this.drop(t)
    return done
  }

  /**
   * Where each pixel's nearest outline point lies, for pixels `within` so many canvas units of it. A shape `drawn` from outlines is mended along
   * them first, in icons from 160 px: smaller ones are closer to the system's without.
   */
  field(shape: GPUTexture, ends: number[], drawn: boolean, within: number): GPUTexture {
    let a = this.texture('rgba32float'), b = this.texture('rgba32float')
    this.run('seed', [shape], [a], [...ends, drawn ? 1 : 0, drawn && this.n >= 160 ? 1 : 0])
    const steps = [1], far = Math.min(Math.ceil(within * this.unit) + 6, this.n)
    for (let s = 1; s < far; s *= 2) steps.push(s)
    for (const step of steps.reverse()) { this.run('jump', [a], [b], [step]); [a, b] = [b, a] }
    this.drop(b)
    return a
  }

  /** `kept`: what stays beyond this picture. */
  finish(kept: GPUTexture[]) {
    this.pass.end()
    this.values.send()
    this.r.device.queue.submit([this.encoder.finish()])
    this.values.destroy()
    for (const t of this.odds) if (!kept.includes(t)) t.destroy()
    this.r.keep([...this.live, ...this.ready, ...this.uploads].filter(t => !kept.includes(t)))
  }
}
