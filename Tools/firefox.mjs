// Checks the extension in a real Firefox with a throwaway profile, including the browser's own right-click menu.
// node Tools/firefox.mjs <Firefox.app>, after build.sh. The app runs on test data and its own address.
import { spawn } from 'node:child_process'
import http from 'node:http'
import net from 'node:net'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import zlib from 'node:zlib'
const here = path.resolve(import.meta.dirname, '..'), tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'takeit-firefox-'))
const wait = ms => new Promise(r => setTimeout(r, ms)), PORT = 47750, MAR = 47751, ID = 'take-it@vayne3.github.io', uuid = '0f8fad5b-d9cb-469f-a165-70867728950e'
let bad = 0; const ok = (c, n, x = '') => { console.log(c ? '  ok ' : 'FAIL ', n, c ? '' : x); if (!c) bad++ }
function png(w, h, r, g, b) {
  const ch = (t, d) => { const o = Buffer.alloc(12 + d.length); o.writeUInt32BE(d.length); o.write(t, 4); d.copy(o, 8); o.writeUInt32BE(zlib.crc32(o.subarray(4, 8 + d.length)), 8 + d.length); return o }
  const ih = Buffer.alloc(13); ih.writeUInt32BE(w); ih.writeUInt32BE(h, 4); ih[8] = 8; ih[9] = 2
  const raw = Buffer.alloc((w * 3 + 1) * h); for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const o = y * (w * 3 + 1) + 1 + x * 3; raw[o] = r * (1 - y / h / 2); raw[o + 1] = g; raw[o + 2] = b }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), ch('IHDR', ih), ch('IDAT', zlib.deflateSync(raw)), ch('IEND', Buffer.alloc(0))])
}
const pics = { plain: png(400, 300, 200, 80, 60), over: png(410, 300, 60, 160, 90), guard: png(420, 300, 220, 200, 60), csp: png(430, 300, 250, 130, 20) }
let base
const srv = http.createServer((q, r) => {
  const send = (t, b, h = {}) => { r.writeHead(200, { 'content-type': t, ...h }); r.end(b) }, css = '<!doctype html><title>t</title><style>body{margin:0}img,div{position:absolute;width:200px;height:150px;top:0}</style>'
  if (q.url === '/guard') return (q.headers.referer || '').startsWith(base) ? send('image/png', pics.guard) : (r.writeHead(403), r.end('no'))
  if (q.url.startsWith('/p/')) return send('image/png', pics[q.url.slice(3)])
  if (q.url === '/csp') return send('text/html', css + '<img src="/p/csp" style="left:0">', { 'content-security-policy': "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'" })
  send('text/html', css + `<img src="/p/plain" style="left:0"><img src="/p/over" style="left:210px"><div style="left:210px"></div><img src="http://localhost:${srv.address().port}/guard" style="left:420px">`)
})
await new Promise(r => srv.listen(0, r)); base = `http://127.0.0.1:${srv.address().port}`

const ext = tmp + '/ext'; fs.cpSync(here + '/Extension', ext, { recursive: true })
fs.writeFileSync(ext + '/worker.js', fs.readFileSync(ext + '/worker.js', 'utf8').replace(/^const PORTS = .*/m, `const PORTS = [${PORT}]`))
fs.mkdirSync(tmp + '/p'); fs.mkdirSync(tmp + '/data')
fs.writeFileSync(tmp + '/p/user.js', Object.entries({ 'marionette.port': MAR, 'extensions.webextensions.uuids': JSON.stringify({ [ID]: uuid }), 'browser.shell.checkDefaultBrowser': false, 'datareporting.policy.dataSubmissionEnabled': false, 'toolkit.telemetry.enabled': false, 'app.update.enabled': false, 'browser.aboutwelcome.enabled': false }).map(([k, v]) => `user_pref(${JSON.stringify(k)}, ${JSON.stringify(v)});`).join('\n'))
// Firefox also gets its own home folder, so it leaves nothing in the real one.
for (const d of ['Application Support', 'Caches', 'Preferences']) fs.mkdirSync(`${tmp}/home/Library/${d}`, { recursive: true })
// The yes to Firefox is given up front, for this run only.
const kids = [spawn(here + '/build/Take It.app/Contents/MacOS/TakeIt', ['--quiet', '-firefox', `("moz-extension://${uuid}")`], { env: { ...process.env, TAKEIT_DATA: tmp + '/data', TAKEIT_PORT: PORT, TAKEIT_UPDATES: 'file:///none' }, stdio: 'ignore' }),
  spawn(process.argv[2] + '/Contents/MacOS/firefox', ['--headless', '--marionette', '--remote-allow-system-access', '--no-remote', '--profile', tmp + '/p'], { stdio: 'ignore', env: { ...process.env, HOME: tmp + '/home', CFFIXED_USER_HOME: tmp + '/home', MOZ_REMOTE_ALLOW_SYSTEM_ACCESS: '1', MOZ_HEADLESS_WIDTH: '900', MOZ_HEADLESS_HEIGHT: '700' } })]
const stop = c => { kids.forEach(k => k.kill()); srv.closeAllConnections(); srv.close(); setTimeout(() => { try { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 }) } catch {} process.exit(c) }, 2500) }
setTimeout(() => { console.log('FAIL  took too long'); stop(1) }, 70000).unref()

let sock, n = 0, buf = Buffer.alloc(0); const pend = new Map()
for (let k = 0; k < 100 && !sock; k++) sock = await new Promise(r => { const s = net.connect(MAR, '127.0.0.1', () => r(s)); s.on('error', () => r(null)) }) || (await wait(250), null)
if (!sock) { console.log('FAIL  Firefox did not start'); stop(1); await wait(3000) }
sock.on('data', d => { buf = Buffer.concat([buf, d]); for (;;) { const c = buf.indexOf(58), l = +buf.subarray(0, c); if (c < 0 || buf.length < c + 1 + l) break; const m = JSON.parse(buf.subarray(c + 1, c + 1 + l)); buf = buf.subarray(c + 1 + l); if (m[0] === 1) { const p = pend.get(m[1]); pend.delete(m[1]); m[2] ? p[1](new Error(m[2].message)) : p[0](m[3]) } } })
const mar = (name, params = {}) => new Promise((a, b) => { pend.set(++n, [a, b]); const s = JSON.stringify([0, n, name, params]); sock.write(Buffer.byteLength(s) + ':' + s) })
const run = async (script, chrome, args = []) => { await mar('Marionette:SetContext', { value: chrome ? 'chrome' : 'content' }); return (await mar('WebDriver:ExecuteAsyncScript', { script: `const done = arguments[arguments.length - 1]; (async (...a) => { ${script} })(...arguments).then(done, e => done('ERR ' + e))`, args, sandbox: 'system', newSandbox: true })).value }
const until = async (f, ms = 6000) => { const t = Date.now(); let v; while (!(v = await f()) && Date.now() - t < ms) await wait(100); return v }
const app = (p, b) => fetch(`http://127.0.0.1:${PORT}${p}`, { method: 'POST', body: JSON.stringify(b || {}), headers: { origin: `moz-extension://${uuid}` } }).then(r => r.json())
const press = async (x, y, button) => { await mar('Marionette:SetContext', { value: 'content' }); await mar('WebDriver:PerformActions', { actions: [{ type: 'pointer', id: 'm', parameters: { pointerType: 'mouse' }, actions: [{ type: 'pointerMove', x: x - 4, y, duration: 0 }, { type: 'pointerMove', x, y, duration: 60 }, { type: 'pause', duration: 150 }, { type: 'pointerDown', button }, { type: 'pointerUp', button }] }] }) }
const panel = s => run(`const h = document.getElementById('take-it-panel'), r = h && h.openOrClosedShadowRoot; if (!r) return null; ${s}`)
const count = async () => (await app('/state')).folders[0].count

async function all() {
  const c = (await mar('WebDriver:NewSession', { capabilities: { alwaysMatch: {} } })).capabilities; console.log('Firefox', c.browserVersion)
  await until(() => app('/state').then(r => r.folders, () => 0)); await app('/new', { name: 'Fox' })
  await mar('Marionette:SetContext', { value: 'content' }); await mar('WebDriver:Navigate', { url: base })
  ok((await mar('Addon:Install', { path: ext, temporary: true })).value === ID, 'extension loads'); await wait(1200)
  const save = async (x, want, name) => {
    await press(x, 75, 2)
    const item = await until(() => run(`const m = document.getElementById('contentAreaContextMenu'); if (m.state !== 'open') return null; return [...m.querySelectorAll('menuitem')].filter(i => !i.hidden && i.label === 'Take it').map(i => i.id)[0] || 'missing'`, true), 4000)
    ok(item && item !== 'missing', name + ': on the right-click menu', item)
    await run(`const m = document.getElementById('contentAreaContextMenu'), i = document.getElementById(a[0]); if (i) m.activateItem(i); else m.hidePopup()`, true, [item])
    const label = await until(() => panel(`const t = r.querySelector('small')?.textContent; return t && t !== 'Getting the picture' ? t : null`), 6000)
    ok(label?.startsWith(want), name + ': right picture', label)
    const had = await count(); await panel(`r.querySelector('button.go').click()`)
    ok(await until(async () => await count() === had + 1), name + ': saved'); ok(await until(async () => !await run(`return !!document.getElementById('take-it-panel')`)), name + ': panel closes')
  }
  await save(100, '400', 'plain'); await save(310, '410', 'covered'); await save(520, '420', 'protected')
  await mar('WebDriver:Navigate', { url: base + '/csp' }); await wait(500); await save(100, '430', 'strict site')
  const errs = await run(`return Services.console.getMessageArray().map(m => String(m.message || m)).filter(m => /moz-extension:/.test(m) && /error/i.test(m)).slice(0, 5)`, true)
  ok(!errs.length, 'no errors from the extension', errs.join('\n'))
}
await all().catch(e => ok(false, 'stopped', e.stack)); console.log(bad ? `${bad} FAILED` : 'ALL GOOD'); stop(bad ? 1 : 0)
