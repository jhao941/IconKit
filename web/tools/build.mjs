// Makes dist/ from src/: the same files with their types taken out. Nothing else is needed (Node 24 or later).
import fs from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { fileURLToPath } from 'node:url'

export const root = fileURLToPath(new URL('..', import.meta.url))
export const compiled = path => stripTypeScriptTypes(fs.readFileSync(path, 'utf8'))

export function build() {
  fs.rmSync(root + 'dist', { recursive: true, force: true })
  fs.mkdirSync(root + 'dist')
  for (const f of fs.readdirSync(root + 'src')) {
    if (f.endsWith('.ts')) fs.writeFileSync(root + 'dist/' + f.replace(/\.ts$/, '.js'), compiled(root + 'src/' + f))
    else fs.writeFileSync(root + 'dist/' + f, fs.readFileSync(root + 'src/' + f))   // (look.json is a link to the Swift version's)
  }
}
if (process.argv[1] === fileURLToPath(import.meta.url)) build()
