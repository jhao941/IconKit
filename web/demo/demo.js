// The demo's page: one large icon to move over a background or to take apart, with its six appearances and other icons as small ones.
import { IconFile, IconRenderer, IconStack, SymbolIcon, symbolColorNames, symbolColors, between, camera, flat, isMono, read, restLight, rgba } from './iconkit/index.js'
import { walls } from './walls.js'

const $ = id => document.getElementById(id), clamp = (v, least, most) => Math.min(Math.max(v, least), Math.max(least, most))
const looks = [['default', 'Default'], ['dark', 'Dark'], ['clear-light', 'Clear Light'], ['clear-dark', 'Clear Dark'], ['tinted-light', 'Tinted Light'], ['tinted-dark', 'Tinted Dark']]
const icons = ['IconKit', 'Vitro', 'Glidex', 'TwimShelf', 'Prism'].map(name => ({ name, at: `icons/${name}.icon` }))
const symbols = [['wifi', 'Wi-Fi'], ['bell', 'Bell'], ['lock', 'Lock'], ['settings', 'Settings'], ['folder', 'Folder'], ['camera', 'Camera'], ['calendar', 'Calendar'], ['cloud', 'Cloud'], ['heart', 'Heart'], ['mail', 'Mail'], ['map-pin', 'Map Pin'], ['globe', 'Globe']].map(([symbol, name]) => ({ symbol, name }))
const stage = $('stage'), wall = $('wall'), scale = () => Math.min(devicePixelRatio || 1, 3)

let renderer, kind = 'icons', icon = icons[0], symbol = symbols[1], now = icon, look = 'default', generation = 27, glass = 'home-screen', picture
let center = { x: 0.5, y: 0.5 }                                   // of the icon, in shares of the free part of the window
let busy = false, wanted = false, moving = false, settled, kept   // `kept`: the parts of an icon that is moving

let quiet
/** `stay`: until the next one. */
function say(text, stay = false) { $('said').textContent = text; clearTimeout(quiet); if (text && !stay) quiet = setTimeout(() => say(''), 7000) }

const hinted = new Set(), hint = text => { if (!hinted.has(text)) { hinted.add(text); say(text) } }   // (each once)

const fileOf = icon => icon.file ??= IconFile.at(icon.at)
/** Whether the icon lies on glass that isn't the same on the Home Screen and in Icon Composer. */
const twoGlasses = () => generation === 26 && isMono(look)
const matching = () => twoGlasses() ? glass : 'home-screen'
/** Whether all shapes in SVG files are filled, as iOS 26 does it. */
const fills = () => generation === 26 && $('fills').checked
/** What is chosen for the symbols. */
const chosen = { style: 'two-tone', on: 'blue', glass: 'combined', second: 40 }, made = new Map()
/** A symbol's icon as one shown `points` large, made once. (Only at three sizes does something change.) */
async function symbolOf({ symbol }, look, points) {
  const { style, on, glass, second } = chosen, size = [20, 26, 47].find(s => points <= s) ?? 48, all = { generation, points: size }, key = [symbol, look, ...Object.values(chosen), ...Object.values(all)].join()
  if (made.size > 200) made.clear()
  if (!made.has(key)) made.set(key, SymbolIcon.svg(`symbols/${symbol}-${style}.svg`, { on, glass, secondaryOpacity: second / 100 }).then(s => s.document(look, all)))
  return made.get(key)
}
/** An icon in one appearance, read once. */
function documentOf(icon, look, points) { if (icon.symbol) return symbolOf(icon, look, points); const all = { generation, matching: matching(), fillsShapes: fills() }; return (icon.documents ??= {})[[look, ...Object.values(all)]] ??= fileOf(icon).then(f => read(f, look, all)) }

// ---- Where things are

/** The part of the window between the title and the controls, in CSS pixels. */
function free() {
  const width = stage.clientWidth, height = stage.clientHeight, top = document.querySelector('header').getBoundingClientRect().bottom
  return { width, height, top, room: Math.max($('panel').getBoundingClientRect().top - top, 40) }
}
/** The flat icon: its side and its corner, on whole pixels of the screen. */
function place(f = free()) {
  const k = scale(), pixels = Math.max(Math.round(Math.min(Number($('size').value), f.width - 24, f.room - 20) * k), 16), size = pixels / k, whole = v => Math.round(v * k) / k
  return { pixels, size, x: whole(clamp(center.x * f.width - size / 2, 0, f.width - size)), y: whole(clamp(f.top + center.y * f.room - size / 2, 0, f.top + f.room - size)) }
}
let light   // where the visitor has the light come from, in degrees clockwise from the top; until then it is where the look has it
const angle = () => light ?? (Math.round(restLight(generation, kind === 'symbols' ? 'icon-composer' : matching()) * 180 / Math.PI) + 360) % 360
let sized = false   // by the visitor
/** A size that suits the window. */
function fit() { const f = free(); if (!sized) $('size').value = clamp(Math.min(f.width * 0.72, f.room * 0.74), 120, 380) }
const px = v => v + 'px'

// ---- Drawing

const configure = (context, bright) => context.configure({ device: renderer.device, format: 'rgba16float', colorSpace: 'display-p3', alphaMode: 'premultiplied', toneMapping: { mode: bright ? 'extended' : 'standard' } })
const bright = () => $('hdr').checked && !(kind === 'symbols' && generation === 27) ? 4 : 1   // (iOS 27 shows those in Settings no brighter than white)
const large = {}, small = [], due = new Set()   // `due`: small ones to draw again

/** Asks for a new picture. There is never more than one on the way. */
async function paint() {
  wanted = true
  if (busy || !renderer) return
  busy = true
  try {
    while (wanted) {
      wanted = false
      const document = await documentOf(now, look, Number($('size').value)), hex = $('tint').value, [r, g, b] = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
      const options = { light: angle() * Math.PI / 180, scale: scale(), tint: rgba(r, g, b, Number($('strength').value) / 100) }
      if (apart) await paintApart(document, options); else await paintFlat(document, options)
      if (!moving && !moved) for (const s of due) { if (wanted) break; due.delete(s); await paintSmall(s, options) }
      await new Promise(requestAnimationFrame)
    }
  } catch (e) { say(e.message) } finally { busy = false }
}

async function paintFlat(document, options) {
  const { pixels, size, x, y } = place(), k = scale(), canvas = $('icon')
  const behind = isMono(document.appearance) ? await createImageBitmap(wall, Math.round(x * k), Math.round(y * k), pixels, pixels) : undefined
  if (kept && !(moving && kept.document === document && kept.pixels === pixels)) { renderer.release(kept.parts); kept = undefined }
  if (moving) kept ??= { document, pixels, parts: renderer.prepare(document, pixels, k) }   // (one that moves is drawn from parts; else it is drawn at once)
  const all = { ...options, ...(behind && { behind }) }, d = kept ? renderer.renderPrepared(kept.parts, all) : renderer.render(document, pixels, all)
  if (canvas.width !== pixels) { canvas.width = canvas.height = pixels; canvas.style.width = canvas.style.height = px(size) }
  canvas.style.left = px(x); canvas.style.top = px(y)
  renderer.show(d, large.icon.getCurrentTexture(), bright())
  renderer.release(d); behind?.close()
  stage.classList.remove('apart')
  $('size-said').textContent = `${Math.round(size)} px`
}

async function paintSmall(s, options) {
  const document = await s.document().catch(() => undefined), n = s.context.canvas.width
  if (!document) return
  let behind
  if (isMono(document.appearance)) { const side = Math.min(wall.width, wall.height) / 2; behind = await createImageBitmap(wall, (wall.width - side) / 2, (wall.height - side) / 3, side, side, { resizeWidth: n, resizeHeight: n, resizeQuality: 'high' }) }
  const d = renderer.render(document, n, { ...options, ...(behind && { behind }) })
  renderer.show(d, s.context.getCurrentTexture())
  renderer.release(d); behind?.close()
}

// ---- With its layers apart

const gray = 0.36, start = camera()
let apart = false, stack, opened = 0, moved, turned = { yaw: start.yaw, pitch: start.pitch }
async function paintApart(document, options) {
  const f = free(), k = scale(), canvas = $('space'), at = place(f), size = Math.min(Number($('size').value), Math.min(f.width, f.room) * 0.62)
  const detail = clamp(Math.ceil(size * k / 256) * 256, 256, 1024)
  if (stack?.document !== document || stack.detail < detail || stack.detail > detail * 2) { const layers = await IconStack.make(renderer, document, detail); stack?.layers.destroy(); stack = { document, detail, layers } }
  if (moved) {   // opening or closing
    moved.at ??= performance.now() + 100
    const t = clamp((performance.now() - moved.at) / moved.takes, 0, 1)
    opened = moved.from + (moved.to - moved.from) * (1 - (1 - t) ** 3); wanted = true
    if (t === 1) { if (!moved.to) apart = false; moved = undefined }
  }
  const w = Math.round(f.width * k), h = Math.round(f.height * k), room = Math.min(w, h), middle = f.top + f.room / 2
  // (Closed, the icon lies where it stands when it is flat.)
  const closed = { ...flat, zoom: at.pixels / room, offset: { x: (at.x + at.size / 2 - f.width / 2) / at.size, y: (at.y + at.size / 2 - f.height / 2) / at.size } }
  const wide = camera({ ...turned, open: Number($('open').value) / 100, zoom: size * k / room, offset: { x: 0, y: (middle - f.height / 2) / size } })
  const d = stack.layers.draw(between(closed, wide, opened), w, h, { ...options, stage: rgba(gray, gray, gray), rims: $('rims').checked ? 1 : 0, through: $('through').checked ? 1 : 0 })
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h }
  renderer.show(d, large.space.getCurrentTexture(), bright())
  stage.classList.add('apart')
  $('size-said').textContent = `${Math.round(size)} px`
}
function separate(on) {
  if (on) { if (!apart) opened = 0; apart = true }
  moved = { from: opened, to: on ? 1 : 0, takes: matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 700 }
  if (!on) setTimeout(() => { if (!apart) { stack?.layers.destroy(); stack = undefined } }, 1500)
  dress(); paint()
}

// ---- What can be chosen

/** One of a row: a small picture with a name. */
function choice(group, value, name, checked, side) {
  const label = document.createElement('label'), input = Object.assign(document.createElement('input'), { type: 'radio', name: group, value, checked }), canvas = document.createElement('canvas'), n = Math.round(side * scale())
  canvas.width = canvas.height = n; canvas.setAttribute('aria-hidden', 'true')
  label.append(input, canvas)
  if (name) { const text = document.createElement('span'); text.textContent = name; label.append(text) }
  return { label, input, canvas }
}
function listIcons() {
  for (const s of small.filter(s => s.kind === 'icon')) { small.splice(small.indexOf(s), 1); due.delete(s) }
  $('icons').replaceChildren(...icons.map((icon, i) => {
    const { label, canvas } = choice('icon', i, icon.name, icon === now, 44), context = canvas.getContext('webgpu'), s = { kind: 'icon', context, document: () => documentOf(icon, 'default') }
    configure(context); small.push(s); due.add(s); label.title = icon.name
    return label
  }))
}
function listSymbols() {
  for (const s of small.filter(s => s.kind === 'symbol')) { small.splice(small.indexOf(s), 1); due.delete(s) }
  $('symbols').replaceChildren(...symbols.map((item, i) => {
    const { label, input, canvas } = choice('symbol', i, '', item === symbol, 29), context = canvas.getContext('webgpu'), s = { kind: 'symbol', context, document: () => documentOf(item, 'default', 29) }
    configure(context); small.push(s); due.add(s); label.title = item.name; input.setAttribute('aria-label', item.name)
    return label
  }))
}
function listColors() {
  $('colors').replaceChildren(...symbolColorNames.map(name => {
    const label = document.createElement('label'), input = Object.assign(document.createElement('input'), { type: 'radio', name: 'color', value: name, checked: name === chosen.on })
    label.title = name[0].toUpperCase() + name.slice(1); input.setAttribute('aria-label', label.title); label.style.setProperty('--color', `rgb(${symbolColors[name][0]})`); label.append(input)
    return label
  }))
}
function listLooks() {
  $('looks').replaceChildren(...looks.map(([id, name]) => {
    const { label, canvas } = choice('look', id, name, id === look, 44), context = canvas.getContext('webgpu'), s = { kind: 'look', look: id, context, document: () => documentOf(now, id, 44) }
    configure(context); small.push(s); due.add(s)
    return label
  }))
}
let ownWall
const allWalls = () => ownWall ? [...walls, ownWall] : walls
function listWalls(chosen = 0) {
  $('walls').replaceChildren(...allWalls().map((w, i) => {
    const label = document.createElement('label'), input = Object.assign(document.createElement('input'), { type: 'radio', name: 'wall', value: i, checked: i === chosen }), small = Object.assign(new Image(), { src: w.small ?? `walls/${w.file}-small.webp`, alt: '' })
    input.setAttribute('aria-label', w.name); label.title = w.by ? `${w.name}, photo by ${w.by} on Unsplash` : w.name; label.append(input, small)
    return label
  }))
}
/** Names and rows that go with what is chosen. */
function dress() {
  const name = `${now.name}, ${looks.find(l => l[0] === look)[1]}`
  $('icon').setAttribute('aria-label', name); $('space').setAttribute('aria-label', `${name}, layers separated`)
  const in3d = document.querySelector('[value="3d"]').checked
  $('icon').tabIndex = in3d ? -1 : 0; $('space').tabIndex = in3d ? 0 : -1
  for (const e of document.querySelectorAll('.in3d')) e.hidden = !in3d
  for (const e of document.querySelectorAll('.in2d')) e.hidden = in3d
  for (const e of document.querySelectorAll('.tinted')) e.hidden = !look.startsWith('tinted')
  for (const e of document.querySelectorAll('.of-icons')) e.hidden = kind !== 'icons'
  for (const e of document.querySelectorAll('.of-symbols')) e.hidden = kind !== 'symbols' || e.classList.contains('two') && chosen.style !== 'two-tone'
  $('glass').hidden = in3d || kind === 'symbols' || !twoGlasses(); $('fill').hidden = generation !== 26 || kind !== 'icons'; $('second-said').textContent = `${$('second').value}%`
  $('strength-said').textContent = `${$('strength').value}%`; $('open-said').textContent = `${$('open').value}%`
  for (const e of document.querySelectorAll('input[type=range]')) e.style.setProperty('--part', (e.value - e.min) / (e.max - e.min))
  $('dial').style.setProperty('--turn', `${angle()}deg`); $('dial').setAttribute('aria-valuenow', angle()); $('dial').setAttribute('aria-valuetext', `${angle()} degrees`)
  if (document.activeElement !== $('angle')) $('angle').value = `${angle()}°`
}
/** Changes something of what decides how icons are drawn: with it, the light and the glass of the small ones may change too. */
function choose(change) {
  const all = () => `${generation} ${matching()} ${angle()}`, before = all()
  change(); if (all() !== before) again(() => true)
  dress(); paint()
}
const again = which => { for (const s of small) if (which(s)) due.add(s) }
/** While something is dragged, the small ones wait. */
function move() { moving = true; clearTimeout(settled); settled = setTimeout(() => { moving = false; paint() }, 300); paint() }

/** The background over the whole window, and the title in a color that can be read on it. */
function drawWall() {
  if (!picture) return
  const k = scale(), w = wall.width = Math.round(stage.clientWidth * k), h = wall.height = Math.round(stage.clientHeight * k), z = Math.max(w / picture.width, h / picture.height), c = wall.getContext('2d')
  c.imageSmoothingQuality = 'high'
  c.drawImage(picture, (w - picture.width * z) / 2, (h - picture.height * z) / 2, picture.width * z, picture.height * z)
  const top = new OffscreenCanvas(16, 1).getContext('2d', { willReadFrequently: true }); top.drawImage(wall, 0, 0, w, 60 * k, 0, 0, 16, 1)
  const values = top.getImageData(0, 0, 16, 1).data; let sum = 0
  for (let i = 0; i < values.length; i += 4) sum += 0.2126 * values[i] + 0.7152 * values[i + 1] + 0.0722 * values[i + 2]
  document.body.classList.toggle('bright', sum / 16 > 140)
  again(s => s.kind === 'look')
}
/** One of the photos, fetched when it is wanted. */
async function hang(w) {
  const latest = hang.latest = Symbol()
  try {
    w.picture ??= fetch(`walls/${w.file}.webp`).then(async r => { if (!r.ok) throw new Error(r.statusText); return createImageBitmap(await r.blob()) })
    const got = await w.picture
    if (hang.latest === latest) { picture = got; drawWall(); paint() }
  } catch { w.picture = undefined; say('The background couldn’t be loaded. Check your connection and try again.') }
}

/** Shows an icon of the visitor's. */
async function take(reading, name) {
  $('opener').close(); say('Opening…', true)
  const opened = { name: name.replace(/(\.icon)?(\.zip)?$/i, '') || 'Untitled', own: true, file: reading }
  try { await documentOf(opened, look) } catch (e) { console.info(e); say(`“${name}” couldn’t be opened. Choose an Icon Composer document (.icon) or a ZIP file that contains one.`); return }
  const i = icons.findIndex(x => x.own); if (i < 0) icons.push(opened); else icons[i] = opened
  show('icons', opened); say(''); listIcons(); again(s => s.kind === 'look'); dress(); paint()
}
async function takePicture(file) {
  let own
  try { own = await createImageBitmap(file) } catch { say(`“${file.name}” couldn’t be opened. Choose a picture in a format that your browser supports.`); return }
  if (ownWall) URL.revokeObjectURL(ownWall.small)
  ownWall = { name: file.name, picture: Promise.resolve(own), small: URL.createObjectURL(file) }
  listWalls(walls.length); hang(ownWall)
}

/** Shows an app icon or a symbol: the one chosen last if none is given. */
function show(what, which) {
  if (what === 'symbols') { symbol = which ?? symbol; const flat = document.querySelector('[value="2d"]'); if (!flat.checked) { flat.checked = true; separate(false); say('') } } else icon = which ?? icon
  kind = what; now = what === 'symbols' ? symbol : icon; document.querySelector(`[name=kind][value=${what}]`).checked = true
}

// ---- What the visitor does

function listen() {
  $('icons').addEventListener('change', e => { show('icons', icons[Number(e.target.value)]); again(s => s.kind === 'look'); dress(); paint() })
  $('kind').addEventListener('change', e => { show(e.target.value); again(s => s.kind === 'look'); dress(); paint() })
  $('symbols').addEventListener('change', e => { show('symbols', symbols[Number(e.target.value)]); again(s => s.kind === 'look'); dress(); paint() })
  const change = (k, v) => { chosen[k] = v; again(s => s.kind === 'symbol' || s.kind === 'look'); dress() }
  $('style').addEventListener('change', e => { change('style', e.target.value); paint() })
  $('colors').addEventListener('change', e => { change('on', e.target.value); paint() })
  $('tones').addEventListener('change', e => { change('glass', e.target.value); paint() })
  $('second').addEventListener('input', () => { change('second', Number($('second').value)); move() })
  $('looks').addEventListener('change', e => { choose(() => { look = e.target.value }); if (isMono(look) && !apart) hint('Drag the icon to move it over the background') })
  $('generation').addEventListener('change', e => choose(() => { generation = Number(e.target.value) }))
  $('glass').addEventListener('change', e => choose(() => { glass = e.target.value }))
  $('fills').addEventListener('change', () => { again(() => true); dress(); paint() })
  listenToLight()
  for (const id of ['tint', 'strength']) $(id).addEventListener('input', () => { again(s => s.look?.startsWith('tinted')); dress(); move() })
  for (const id of ['size', 'open', 'rims', 'through']) $(id).addEventListener('input', () => { dress(); paint() })
  $('hdr').addEventListener('change', () => { for (const c of Object.values(large)) configure(c, $('hdr').checked); paint() })
  $('view').addEventListener('change', e => { const on = e.target.value === '3d'; separate(on); if (on) hint(`Drag to rotate the layers, or double-${matchMedia('(pointer: coarse)').matches ? 'tap' : 'click'} to reset the view`); else say('') })
  $('more').addEventListener('click', () => { const out = $('fold').classList.toggle('out'); $('fold').inert = !out; $('more').setAttribute('aria-expanded', out); move() })
  $('walls').addEventListener('change', e => hang(allWalls()[Number(e.target.value)]))

  $('add').addEventListener('click', () => $('opener').showModal())
  $('close').addEventListener('click', () => $('opener').close())
  $('opener').addEventListener('click', e => { if (e.target === $('opener')) { const b = $('opener').getBoundingClientRect(); if (e.clientX < b.left || e.clientX > b.right || e.clientY < b.top || e.clientY > b.bottom) $('opener').close() } })
  for (const [button, input] of [['folder-button', 'folder'], ['file-button', 'file'], ['paper', 'picture']]) $(button).addEventListener('click', () => $(input).click())
  if (!('webkitdirectory' in HTMLInputElement.prototype)) $('folder-button').hidden = true
  for (const id of ['folder', 'file']) $(id).addEventListener('change', e => { const f = [...e.target.files]; e.target.value = ''; if (f.length) take(IconFile.fromInput(f), f[0].webkitRelativePath.split('/')[0] || f[0].name) })
  $('picture').addEventListener('change', e => { const [f] = e.target.files; e.target.value = ''; if (f) takePicture(f) })

  let from
  const twicePressed = { icon: twice(), space: twice() }
  const by = (x, y) => { const f = free(), at = place(f); center = { x: (at.x + at.size / 2 + x) / f.width, y: (at.y + at.size / 2 + y - f.top) / f.room }; move() }
  const turn = (x, y) => { turned = { yaw: turned.yaw + x, pitch: clamp(turned.pitch + y, -1.4, 1.4) }; paint() }
  for (const id of ['icon', 'space']) {
    const canvas = $(id)
    canvas.addEventListener('pointerdown', e => {
      if (e.button) return
      if (twicePressed[id](e)) { if (id === 'space') { turned = { yaw: start.yaw, pitch: start.pitch }; paint() } else { center = { x: 0.5, y: 0.5 }; move() } return }
      const f = free(), at = place(f); from = { x: e.clientX, y: e.clientY, off: { x: e.clientX - at.x - at.size / 2, y: e.clientY - at.y - at.size / 2 } }; canvas.setPointerCapture(e.pointerId)
    })
    canvas.addEventListener('pointermove', e => {
      if (!from) return
      if (id === 'space') { turn((e.clientX - from.x) / 200, (e.clientY - from.y) / -200); from = { x: e.clientX, y: e.clientY } }
      else { const f = free(); center = { x: (e.clientX - from.off.x) / f.width, y: (e.clientY - from.off.y - f.top) / f.room }; move() }
    })
    for (const end of ['pointerup', 'pointercancel']) canvas.addEventListener(end, () => { from = undefined })
    canvas.addEventListener('keydown', e => {
      const way = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]
      if (way) { e.preventDefault(); if (id === 'space') turn(way[0] / 10, way[1] / -10); else by(way[0] * 16, way[1] * 16) }
    })
  }
  $('size').addEventListener('input', () => { sized = true })
  new ResizeObserver(() => { fit(); dress(); drawWall(); paint() }).observe(stage)
  new ResizeObserver(() => moving ? move() : paint()).observe($('panel'))
}
/** In a narrow window, the look stands beside the title, as the controls have no room for it, and the kind of icon above them. */
function arrange() {
  const narrow = matchMedia('(max-width: 700px)'), put = () => { if (narrow.matches) { document.querySelector('header a').before($('generation')); $('panel').prepend($('kind')) } else { $('modes').prepend($('generation')); document.querySelector('header a').before($('kind')) } }
  narrow.addEventListener('change', put); put()
}
/** Tells whether a press is the second one of a double-click or a double tap. */
function twice() {
  let last
  return e => { const second = last && e.timeStamp - last.at < 350 && Math.hypot(e.clientX - last.x, e.clientY - last.y) < 14; last = second ? undefined : { at: e.timeStamp, x: e.clientX, y: e.clientY }; return Boolean(second) }
}
/** The dial and the field beside it. */
function listenToLight() {
  const dial = $('dial'), field = $('angle'), second = twice(); let held = false
  const set = degrees => { light = degrees === undefined ? undefined : ((Math.round(degrees) % 360) + 360) % 360; again(() => true); dress(); move() }   // (undefined: as the look has it)
  const point = e => { const b = dial.getBoundingClientRect(), x = e.clientX - b.left - b.width / 2, y = e.clientY - b.top - b.height / 2, a = Math.atan2(x, -y) * 180 / Math.PI; if (Math.hypot(x, y) > 3) set(e.shiftKey ? Math.round(a / 15) * 15 : a) }
  dial.addEventListener('pointerdown', e => { if (e.button) return; if (second(e)) { held = false; set(); return } held = true; dial.setPointerCapture(e.pointerId); point(e) })
  dial.addEventListener('pointermove', e => { if (held) point(e) })
  for (const end of ['pointerup', 'pointercancel']) dial.addEventListener(end, () => { held = false })
  dial.addEventListener('keydown', e => {
    const by = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 15, PageDown: -15 }[e.key]
    if (by) { e.preventDefault(); set(angle() + by * (e.shiftKey && Math.abs(by) === 1 ? 15 : 1)) } else if (e.key === 'Home') { e.preventDefault(); set() }
  })
  // What isn't a number is left out, and the field shows the angle again. (º, which is easy to type instead of °, becomes an o.)
  const enter = () => { const typed = field.value.normalize('NFKC').replace(',', '.').match(/^\s*([-+]?\d+(\.\d+)?)\s*[°o]?\s*$/); if (typed && Number(typed[1]) !== angle()) set(Number(typed[1])) }
  field.addEventListener('focus', () => { field.value = angle(); field.select() })
  field.addEventListener('blur', () => { enter(); field.value = `${angle()}°` })
  field.addEventListener('keydown', e => {
    const by = { ArrowUp: 1, ArrowDown: -1 }[e.key]
    if (e.isComposing) return
    if (e.key === 'Enter') field.blur()
    else if (e.key === 'Escape') { field.value = angle(); field.blur() }
    else if (by) { e.preventDefault(); enter(); set(angle() + by * (e.shiftKey ? 15 : 1)); field.value = angle(); field.select() }
  })
}
/** What is dropped on the page: an icon, or a picture for the background. */
function listenToDrops() {
  addEventListener('dragover', e => { e.preventDefault(); document.body.classList.add('over') })
  addEventListener('dragleave', e => { if (!e.relatedTarget) document.body.classList.remove('over') })
  addEventListener('drop', e => {
    e.preventDefault(); document.body.classList.remove('over')
    const f = e.dataTransfer.files[0]
    if (f?.type.startsWith('image/')) takePicture(f); else if (f) take(IconFile.fromDrop(e.dataTransfer), f.name)
  })
}

try {
  listWalls()
  const first = hang(walls[0])
  renderer = await IconRenderer.make(); await first
  renderer.device.addEventListener('uncapturederror', e => console.error(e.error.message))
  renderer.device.lost.then(i => { if (i.reason !== 'destroyed') say('The browser stopped rendering this page. Reload the page to continue.', true) })
  $('hdr').checked = matchMedia('(dynamic-range: high)').matches; $('bright').hidden = !$('hdr').checked
  for (const id of ['icon', 'space']) configure(large[id] = $(id).getContext('webgpu'), $('hdr').checked)
  $('panel').hidden = $('kind').hidden = false
  arrange(); fit()
  listIcons(); listSymbols(); listColors(); listLooks(); dress(); listen(); listenToDrops(); paint()
  const own = new URLSearchParams(location.search).get('icon'); if (own) take(IconFile.at(own), own.split('/').filter(Boolean).at(-1) ?? own)
} catch (e) {
  if (e.message !== 'no WebGPU') throw e
  $('icon').hidden = $('space').hidden = true; $('still').src = 'still.webp'; $('still').hidden = false
  say('This browser doesn’t support WebGPU, which is required to render icons. This image shows the six appearances.', true)
  addEventListener('resize', drawWall)
}
