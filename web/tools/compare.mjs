// Holds what this version draws against the pictures the Swift version left (see `icon-reference`):
//   node tools/compare.mjs <folder with icons/ and pictures/> [--look default,dark] [--size 512|apart] [--what light|over|bare, flat|opening|right|plain, composer|over-composer] [--only "Name,Name"] [--pictures <folder>] [--part 1/4] [--bright]
// Prints how far each is off, in levels of 255 on average over the icon, the largest last; with --bright what is brighter than white counts too, up to 2. With --pictures: ours, theirs, and eight times the difference.
import fs from 'node:fs'
import path from 'node:path'
import { browse } from './browser.mjs'
import { serve } from './serve.mjs'

const [folder, ...rest] = process.argv.slice(2), option = (name, instead) => { const i = rest.indexOf('--' + name); return i < 0 ? instead : rest[i + 1] }
const looks = option('look', 'default,dark,clear-light,clear-dark,tinted-light,tinted-dark').split(','), sizes = option('size', '512').split(','), what = option('what', ''), only = option('only')?.split(','), out = option('pictures')
const index = JSON.parse(fs.readFileSync(path.join(folder, 'pictures/index.json'), 'utf8'))
const [part, parts] = option('part', '1/1').split('/').map(Number), rows = index.filter(r => looks.includes(r.appearance) && (!only || only.includes(r.icon.replace(/\.icon$/, ''))) && sizes.some(s => r.file.endsWith(`/${r.appearance}-${s}${what ? '-' + what : ''}`))).filter((_, i) => i % parts === part - 1)
const server = await serve(0, { icons: path.join(folder, 'icons'), pictures: path.join(folder, 'pictures') }), page = await browse(`http://127.0.0.1:${server.address().port}/tools/compare.html`)
try {
  if (out) fs.mkdirSync(out, { recursive: true })
  await page.run('import("/tools/compare.js").then(m => { window.compare = m.compare })')
  const all = []
  for (const row of rows) {
    try {
      const r = await page.run(`compare(${JSON.stringify(row)}, ${Boolean(out)}, ${rest.includes('--bright') ? 2 : 1})`)
      if (r.png) fs.writeFileSync(path.join(out, r.file.replace('/', ' ') + '.png'), Buffer.from(r.png, 'base64'))
      if (r.problem) console.log('FAIL', r.file, r.problem)
      all.push(r)
    } catch (e) { console.log('FAIL', row.file, String(e).split('\n').slice(0, 3).join(' | ')) }
  }
  all.sort((a, b) => a.mean - b.mean)
  for (const r of all.slice(-Number(option('list', 40)))) console.log(`${r.mean.toFixed(3).padStart(8)}  ${r.worst.toFixed(0).padStart(3)}  ${r.file}`)
  const middle = k => { const v = all.map(r => r[k]).sort((a, b) => a - b); return v[v.length >> 1] ?? 0 }
  console.log(`\n${all.length} of ${rows.length} pictures, median ${middle('mean').toFixed(3)} levels, under 0.25: ${all.filter(r => r.mean < 0.25).length}, under 1: ${all.filter(r => r.mean < 1).length}; ${middle('time').toFixed(0)} ms each`)
  for (const p of new Set(page.problems)) console.log('page:', p.slice(0, 600))
} finally { await page.close(); server.close(); server.closeAllConnections() }
