// In the page of `compare.mjs`: draws icons and puts them beside the reference pictures of the Swift version.
import { IconFile, IconRenderer, IconStack, camera, read, rgba } from '/dist/index.js'

const renderer = await IconRenderer.make(), known = new Map(), lost = []
renderer.device.addEventListener('uncapturederror', e => lost.push(e.error.message))
const file = name => { if (known.size > 6) known.delete(known.keys().next().value); let f = known.get(name); if (!f) known.set(name, f = IconFile.at('/icons/' + name)); return f }
const light = v => { const a = Math.abs(v); return Math.sign(v) * (a <= 0.04045 ? a / 12.92 : ((a + 0.055) / 1.055) ** 2.4) }, coded = v => { const a = Math.abs(v); return Math.sign(v) * (a <= 0.0031308 ? a * 12.92 : 1.055 * a ** (1 / 2.4) - 0.055) }
let behind, stack, stackOf

/** A row of index.json: how far off it is, in levels of 255 in Display P3, cut at 0 and 1 (or `most`), over the icon (layers apart: over all that isn't the stage); and three pictures side by side if asked for. */
export async function compare(row, picture, most = 1) {
  const raw = await new Response((await fetch('/pictures/' + row.file)).body.pipeThrough(new DecompressionStream('deflate-raw'))).arrayBuffer(), b = new Float16Array(raw), n = row.width
  const doc = await read(await file(row.icon), row.appearance, { generation: row.generation, matching: row.matching === 'iconComposer' ? 'icon-composer' : 'home-screen', fillsShapes: row.fillsShapes }), start = performance.now()
  if (row.behind === 'picture') behind ??= await createImageBitmap(await (await fetch('/pictures/behind.png')).blob())
  const apart = row.kind === 'apart'
  if (apart && stackOf !== row.icon + row.appearance) { stack?.destroy(); stackOf = undefined; stack = await IconStack.make(renderer, doc, row.layers); stackOf = row.icon + row.appearance }
  const drawn = apart ? stack.draw(camera(row.camera), n, row.height, { light: row.light, rims: row.rims, through: row.through ?? 0, stage: rgba(row.stage, row.stage, row.stage) }) : renderer.render(doc, n, { light: row.light, scale: row.scale, behind: row.behind === 'picture' ? behind : row.behind === 'nothing' ? 'nothing' : 'plate' }), a = await renderer.read(drawn), time = performance.now() - start
  if (!apart) renderer.release(drawn)
  const p3 = (v, i) => {   // the premultiplied numbers in Display P3, on nothing
    const k = v[i + 3]; if (!(k > 0)) return [0, 0, 0]
    let c = [v[i] / k, v[i + 1] / k, v[i + 2] / k]
    if (row.space === 'srgb') { const [r, g, b] = c.map(light); c = [0.822462 * r + 0.177538 * g, 0.0331942 * r + 0.9668058 * g, 0.0170826 * r + 0.0723974 * g + 0.91052 * b].map(coded) }
    return c.map(x => Math.min(Math.max(x, 0), most) * k)
  }
  let sum = 0, count = 0, worst = 0
  const shown = picture ? new OffscreenCanvas(n * 3, n).getContext('2d', { colorSpace: 'display-p3' }) : undefined, d = shown?.createImageData(n * 3, n)
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
    const i = (y * n + x) * 4, p = p3(a, i), q = p3(b, i), off = [0, 1, 2].map(k => Math.abs(p[k] - q[k])); let e = (off[0] + off[1] + off[2]) / 3
    if (row.behind === 'nothing') e = (off[0] + off[1] + off[2] + Math.abs(a[i + 3] - b[i + 3])) / 4
    if (apart ? [0, 1, 2].some(k => Math.abs(b[i + k] - row.stage) > 0.002 || Math.abs(a[i + k] - row.stage) > 0.002) : Math.max(b[i + 3], a[i + 3]) > 0.5) { sum += e; count++; worst = Math.max(worst, e) }
    if (d) for (let k = 0; k < 3; k++) { const at = c => (y * n * 3 + x + c * n) * 4 + k; d.data[at(0)] = 255 * (p[k] + 1 - a[i + 3]); d.data[at(1)] = 255 * (q[k] + 1 - b[i + 3]); d.data[at(2)] = 255 * 8 * off[k] }
  }
  let png
  if (d) { for (let i = 3; i < d.data.length; i += 4) d.data[i] = 255; shown.putImageData(d, 0, 0); const u = new Uint8Array(await (await shown.canvas.convertToBlob()).arrayBuffer()); let s = ''; for (const x of u) s += String.fromCharCode(x); png = btoa(s) }
  return { file: row.file, mean: sum / Math.max(count, 1) * 255, worst: worst * 255, time, png, problem: lost.shift() }
}
