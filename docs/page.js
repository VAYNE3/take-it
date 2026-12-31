// The live board, and stand-ins for the app so the real extension panel (panel.js, a copy of Extension/panel.js) works on this page.
const $ = s => document.querySelector(s), board = $('#board'), shelf = $('#shelf'), still = matchMedia('(prefers-reduced-motion:reduce)').matches
const touch = matchMedia('(hover:none)').matches
const RATIO = { 1: 1.5, 2: .786, 3: 1.7, 4: .786, 5: 1, 6: 1.7, 7: 1, 8: .714, 9: .786, 10: .786, 11: .786, 12: 1.7, 13: 1.7, 14: .769, 15: 1.7, 16: 1.5 }
const NAMES = { 1: 'Three spheres', 2: 'White steps', 3: 'Sea of mist at dusk', 4: 'Arch with a yellow ball', 5: 'Pink drops', 6: 'Orange dunes', 7: 'Green ring', 8: 'White twist', 9: 'Half-lit sphere', 10: 'Snow field', 11: 'Green arch', 12: 'Pale drops', 13: 'Blue steps', 14: 'Peach ring', 15: 'Purple arch', 16: 'Orange twist' }
const file = n => `pictures/${String(n).padStart(2, '0')}.webp`

// The board

const items = [16, 9, 13, 4, 3, 7, 14, 15, 5, 8, 6, 11].map(n => {
  const e = new Image(); e.src = file(n); e.alt = NAMES[n]; e.draggable = false; e.tabIndex = 0; board.append(e)
  return { n, e, x: 0, y: 0, w: 0, h: 0, r: 0 }
})
const put = i => { const s = i.e.style; s.setProperty('--x', i.x + 'px'); s.setProperty('--y', i.y + 'px'); s.setProperty('--w', i.w + 'px'); s.setProperty('--h', i.h + 'px'); s.setProperty('--r', i.r + 'deg') }
const small = () => innerWidth <= 900
/** Where tidy rows go: beside the words, or the whole width on a phone. */
function room() {
  const b = board.getBoundingClientRect(), g = Math.min(44, Math.max(18, innerWidth * .03))
  return small() ? { x: g, y: 0, w: b.width - 2 * g, h: b.height } : { x: Math.min(b.width * .44, 44 + 600 + b.width * .02), y: 82, w: 0, h: b.height - 82 - 108, right: b.width - g }
}
function rows(list, width, high, gap) {
  const out = []; let row = [], sum = 0
  for (const i of list) { row.push(i); sum += RATIO[i.n]; if (sum * high + gap * (row.length - 1) >= width) { out.push(row); row = []; sum = 0 } }
  if (row.length) out.push(row)
  return out.map(r => ({ r, h: Math.min(high * 1.35, (width - gap * (r.length - 1)) / r.reduce((a, i) => a + RATIO[i.n], 0)) }))
}
let tidy = true
function arrange() {
  tidy = true; mark()
  const a = room(), w = a.w || a.right - a.x, gap = 6
  let best = null
  for (let h = 60; h < 420; h += 4) { const t = rows(items, w, h, gap), all = t.reduce((s, r) => s + r.h + gap, -gap); if (all <= a.h && (!best || all > best.all)) best = { t, all } }
  let y = a.y + (small() ? 0 : (a.h - best.all) / 2)
  for (const { r, h } of best.t) { let x = a.x; for (const i of r) { i.h = h; i.w = h * RATIO[i.n]; i.x = x; i.y = y; i.r = 0; x += i.w + gap; put(i) } y += h + gap }
}
let seed = 7
const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647
function scatter() {
  tidy = false; mark()
  const b = board.getBoundingClientRect(), a = room(), left = small() ? 0 : a.x * .96, w = b.width - left, cols = small() ? 3 : 4, lines = Math.ceil(items.length / cols)
  items.forEach((i, k) => {
    const s = Math.sqrt((small() ? .058 : .062) * w * b.height); i.w = s * Math.sqrt(RATIO[i.n]) * (.85 + rnd() * .4); i.h = i.w / RATIO[i.n]
    i.x = left + (k % cols + .5 + (rnd() - .5) * .6) * w / cols - i.w / 2; i.y = 40 + (Math.floor(k / cols) + .5 + (rnd() - .5) * .5) * (b.height - 90) / lines - i.h / 2
    i.x = Math.min(b.width - i.w * .8, Math.max(left, i.x)); if (!small()) i.y = Math.max(84, i.y); i.r = (rnd() - .5) * 22; put(i)
  })
}
function mark() { $('#tidy').classList.toggle('on', tidy); $('#mess').classList.toggle('on', !tidy) }
$('#tidy').onclick = arrange; $('#mess').onclick = scatter
$('#gray').onclick = e => e.currentTarget.setAttribute('aria-pressed', board.classList.toggle('gray'))
let wide = innerWidth
addEventListener('resize', () => { if (innerWidth !== wide) { wide = innerWidth; tidy ? arrange() : scatter() } })

if (still) arrange(); else { items.forEach(i => i.e.classList.add('held')); scatter(); setTimeout(() => { items.forEach(i => i.e.classList.remove('held')); arrange() }, 1100) }

let front = 3
for (const i of items) {
  const take = (x, y) => TakeItPanel.open({ n: i.n, at: [x, y] })
  i.e.addEventListener('contextmenu', e => { e.preventDefault(); take(e.clientX, e.clientY) })
  i.e.addEventListener('keydown', e => { if (e.key === 'Enter') { const r = i.e.getBoundingClientRect(); take(r.x + 20, r.y + 20) } })
  if (touch) i.e.addEventListener('click', e => take(e.clientX, e.clientY))
  else i.e.addEventListener('pointerdown', e => {
    if (e.button || e.ctrlKey) return
    const ox = e.clientX - i.x, oy = e.clientY - i.y
    i.e.setPointerCapture(e.pointerId); i.e.classList.add('held'); i.e.style.zIndex = ++front > 900 ? front = 3 : front
    const move = m => { i.x = m.clientX - ox; i.y = m.clientY - oy; put(i); tidy = false; mark() }
    const up = () => { i.e.classList.remove('held'); i.e.removeEventListener('pointermove', move) }
    i.e.addEventListener('pointermove', move); i.e.addEventListener('pointerup', up, { once: true }); i.e.addEventListener('pointercancel', up, { once: true })
  })
}
if (touch) { document.querySelector('#folders h2').innerHTML = '<span>Tap one above,</span> then look here' }

// The folders

let folders = [['Lighting', [9, 3, 13]], ['Architecture', [2, 11]], ['Sculpture', [8, 14, 5]], ['Colour', [16, 15, 7, 12]], ['Landscape', [10, 6]]].map(([name, list], k) => ({ id: 'f' + k, name, list, parent: null }))
let gone = [], last = null, count = folders.length
function draw() {
  shelf.replaceChildren(...folders.filter(f => !f.parent).map(f => {
    const c = document.createElement('article'), p = document.createElement('div'), b = document.createElement('b'), s = document.createElement('small'), l = f.list.slice(0, 4)
    c.className = 'card' + (last === f.id ? ' new' : ''); p.className = `pics n${l.length}`
    for (const n of l) { const i = new Image(); i.src = file(n); i.alt = ''; p.append(i) }
    const kids = folders.filter(k => k.parent === f.id).length
    b.textContent = f.name; s.textContent = last === f.id ? 'Just saved' : (f.list.length === 0 ? 'Empty' : f.list.length === 1 ? '1 picture' : f.list.length + ' pictures') + (kids ? ` · ${kids} folder${kids > 1 ? 's' : ''}` : '')
    c.append(p, b, s); return c
  }))
}
const state = () => { const out = [], walk = (p, d) => folders.filter(f => f.parent === p).forEach(f => { out.push({ id: f.id, name: f.name, depth: d, count: f.list.length, cover: f.list[0] ? file(f.list[0]) : '' }); walk(f.id, d + 1) }); walk(null, 0); return out }
const app = {
  state: () => ({ folders: state() }),
  create(m) { const f = { id: 'f' + count++, name: m.name, list: [], parent: m.parent || null }; folders.push(f); draw(); return { id: f.id, folders: state() } },
  delete(m) { gone = folders.filter(f => f.id === m.id || f.parent === m.id); folders = folders.filter(f => !gone.includes(f)); draw(); return { folders: state() } },
  restore() { folders.push(...gone); gone = []; draw(); return { folders: state() } },
  check: m => ({ ok: true, image: file(m.job.n), kind: 'jpeg', size: `${RATIO[m.job.n] > 1 ? 1700 : 1100} × ${RATIO[m.job.n] > 1 ? Math.round(1700 / RATIO[m.job.n]) : Math.round(1100 / RATIO[m.job.n])}` }),
  save(m) { const f = folders.find(f => f.id === m.folder), had = f.list.includes(m.job.n); if (!had) f.list.unshift(m.job.n); last = f.id; draw(); return { saved: true, already: had, folders: state() } }
}
// The panel talks to the extension through this name. Here it reaches the lines above instead.
globalThis.chrome = Object.assign(Object.create(globalThis.chrome || null), { runtime: { sendMessage: async m => app[m.do](m) } })
draw()

// The browsers

const steps = {
  chromium: (p, o) => ['Unzip the extension, or press Connect browser in the app.', ['Open ', p, ' in a new tab and turn on Developer mode.'], 'Drag the extension folder onto that page.', o ? 'On the Take It card, open Details and allow access to search results, so Google Images works too.' : 'Right-click any picture and choose Take it.'],
  firefox: () => [['Open ', 'about:debugging#/runtime/this-firefox', ' in a new tab.'], 'Press Load Temporary Add-on and choose manifest.json from the unzipped extension.', 'Right-click a picture, choose Take it, and say yes to Firefox in the app.', 'Firefox forgets add-ons loaded this way when it quits.'],
  safari: () => ['Safari does not take this extension. The app works without it.', 'Drag a picture from the page onto a folder or an open board.', 'Or right-click it, choose Copy Image, and paste on a board.']
}
const tabs = [...document.querySelectorAll('[role=tab]')]
function choose(t) {
  for (const o of tabs) { o.setAttribute('aria-selected', o === t); o.tabIndex = o === t ? 0 : -1 }
  $('#steps').replaceChildren(...steps[t.dataset.b](t.dataset.p, 'o' in t.dataset).map(s => {
    const li = document.createElement('li'), d = document.createElement('div')
    if (Array.isArray(s)) { const c = document.createElement('code'); c.textContent = s[1]; d.append(s[0], c, s[2]) } else d.append(s)
    li.append(d); return li
  }))
}
tabs.forEach((t, k) => { t.onclick = () => choose(t); t.onkeydown = e => { const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (d) { const n = tabs[(k + d + tabs.length) % tabs.length]; choose(n); n.focus() } } })
choose(tabs[0])
