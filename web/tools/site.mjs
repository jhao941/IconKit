// Makes site/: the demo as plain files, for any web server and any folder on it, such as GitHub Pages.
import fs from 'node:fs'
import { build, root } from './build.mjs'

build()
fs.rmSync(root + 'site', { recursive: true, force: true })
fs.cpSync(root + 'demo', root + 'site', { recursive: true, dereference: true, filter: f => !f.endsWith('.DS_Store') })
fs.cpSync(root + 'dist', root + 'site/iconkit', { recursive: true })
fs.writeFileSync(root + 'site/.nojekyll', '')   // (GitHub Pages: serve the files as they are)
