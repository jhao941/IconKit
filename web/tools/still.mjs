// Makes demo/still.webp, which the demo shows in browsers without WebGPU (its first icon in the six appearances), and demo/favicon.png. In a
// Chrome of its own.
import fs from 'node:fs'
import { root } from './build.mjs'
import { browse } from './browser.mjs'
import { serve } from './serve.mjs'

const server = await serve(), page = await browse(`http://127.0.0.1:${server.address().port}/tools/compare.html`)
try {
  const [still, favicon] = await page.run(`(async () => {
    const { IconFile, IconRenderer, read } = await import('/dist/index.js'), renderer = await IconRenderer.make(), file = await IconFile.at('/icons/IconKit.icon')
    const n = 400, gap = 60, all = new OffscreenCanvas(3 * n + 2 * gap, 2 * n + gap), c = all.getContext('2d', { colorSpace: 'display-p3' }), one = new OffscreenCanvas(n, n), context = one.getContext('webgpu')
    context.configure({ device: renderer.device, format: 'rgba16float', colorSpace: 'display-p3', alphaMode: 'premultiplied' })
    for (const [i, look] of ['default', 'dark', 'clear-light', 'clear-dark', 'tinted-light', 'tinted-dark'].entries()) {
      const drawn = renderer.render(await read(file, look), n)
      renderer.show(drawn, context.getCurrentTexture()); renderer.release(drawn)
      c.drawImage(one, i % 3 * (n + gap), Math.floor(i / 3) * (n + gap))
    }
    const coded = async (canvas, options) => btoa(Array.from(new Uint8Array(await (await canvas.convertToBlob(options)).arrayBuffer()), b => String.fromCharCode(b)).join(''))
    const small = new OffscreenCanvas(64, 64), drawn = renderer.render(await read(file, 'default'), 64)
    one.width = one.height = 64
    renderer.show(drawn, context.getCurrentTexture()); renderer.release(drawn)
    small.getContext('2d').drawImage(one, 0, 0)
    return [await coded(all, { type: 'image/webp', quality: 0.9 }), await coded(small, { type: 'image/png' })]
  })()`)
  fs.writeFileSync(root + 'demo/still.webp', Buffer.from(still, 'base64'))
  fs.writeFileSync(root + 'demo/favicon.png', Buffer.from(favicon, 'base64'))
} finally { await page.close(); server.close(); server.closeAllConnections() }
