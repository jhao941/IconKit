// Shows demo/ in a browser: `node tools/serve.mjs [port]`. The sources' types are taken out as they are asked for, so a change needs only a reload.
import fs from 'node:fs'
import http from 'node:http'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { compiled, root } from './build.mjs'

const kinds = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.css': 'text/css', '.webp': 'image/webp' }

/** `folders`: more to serve, by the name in front. Only to this computer. */
export const serve = (port = 0, folders = {}) => new Promise(done => {
  const server = http.createServer((request, answer) => {
    const at = path.posix.normalize(decodeURIComponent(new URL(request.url, 'http://x').pathname)), [, first] = at.split('/')
    // (`iconkit/` stands beside the page, as it does on a website: see `site.mjs`.)
    const part = at.replace('/iconkit/', '/dist/'), base = folders[first] ? path.join(folders[first], at.slice(first.length + 1)) : /^\/(dist|src|tools)\//.test(part) ? path.join(root, part) : path.join(root, 'demo', at === '/' ? 'index.html' : at)
    try {
      const ts = part.startsWith('/dist/') && base.endsWith('.js') ? base.replace('/dist/', '/src/').replace(/\.js$/, '.ts') : undefined
      const body = ts ? compiled(ts) : fs.readFileSync(base.replace('/dist/', '/src/'))
      answer.writeHead(200, { 'content-type': kinds[path.extname(base)] ?? 'application/octet-stream', 'cache-control': 'no-store' })
      answer.end(body)
    } catch { answer.writeHead(404); answer.end() }
  })
  server.listen(port, '127.0.0.1', () => done(server))
})
if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(`http://127.0.0.1:${(await serve(Number(process.argv[2]) || Number(process.env.PORT) || 8024)).address().port}/`)
