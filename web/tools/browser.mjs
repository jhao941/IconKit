// A Chrome of its own without a window, with a page from `serve.mjs`: `run` has it do something and gives back what comes of it.
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const chrome = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', wait = ms => new Promise(r => setTimeout(r, ms))

export async function browse(address) {
  const profile = fs.mkdtempSync(path.join(process.env.TMPDIR ?? os.tmpdir(), 'iconkit-'))
  const child = spawn(chrome, ['--headless=new', '--no-first-run', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--enable-unsafe-webgpu', 'about:blank'], { stdio: 'ignore' })
  const close = async () => { child.kill(); await wait(300); fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) }
  try {
    let port
    for (let i = 0; i < 100 && !port; i++) { await wait(100); try { port = fs.readFileSync(profile + '/DevToolsActivePort', 'utf8').split('\n')[0] } catch { /* not yet */ } }
    const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(p => p.type === 'page'), socket = new WebSocket(page.webSocketDebuggerUrl)
    await new Promise(r => socket.onopen = r)
    let id = 0; const open = new Map(), problems = []
    socket.onmessage = m => {
      const d = JSON.parse(m.data)
      if (d.id) { open.get(d.id)(d); open.delete(d.id) }
      if (d.method === 'Runtime.exceptionThrown') problems.push(d.params.exceptionDetails.exception?.description ?? d.params.exceptionDetails.text)
      if (d.method === 'Runtime.consoleAPICalled' && ['error', 'warning'].includes(d.params.type)) problems.push(d.params.args.map(a => a.value ?? a.description).join(' '))
      if (d.method === 'Log.entryAdded' && ['error', 'warning'].includes(d.params.entry.level)) problems.push(d.params.entry.text)
    }
    const send = (method, params = {}) => new Promise(r => { open.set(++id, r); socket.send(JSON.stringify({ id, method, params })) })
    const run = async expression => {
      const { result } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true })
      if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? result.exceptionDetails.text)
      return result.result.value
    }
    await send('Runtime.enable'); await send('Log.enable'); await send('Page.enable')
    await send('Page.navigate', { url: address })
    for (let i = 0; i < 100 && !await run('document.readyState === "complete"').catch(() => false); i++) await wait(50)
    return { run, send, problems, close }
  } catch (e) { await close(); throw e }
}
