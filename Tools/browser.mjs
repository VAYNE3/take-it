// Drives a real browser with a throwaway profile, the real extension and the real app on test data.
// node Tools/browser.mjs <browser binary> <name>, with TAKEIT_EXT set by browser.sh
import { spawn } from 'node:child_process'
import http from 'node:http'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import zlib from 'node:zlib'
const [bin, tag, part] = process.argv.slice(2), here = path.resolve(import.meta.dirname, '..'), out = here + '/build/shots'
const wait = ms => new Promise(r => setTimeout(r, ms))
let bad = 0; const ok = (c, n, x = '') => { console.log(c ? '  ok ' : 'FAIL ', n, c ? '' : x); if (!c) bad++ }
const salt = tag.length * 7
function png(w, h, r, g, b) {
  const crc = d => { let c = ~0; for (const x of d) { c ^= x; for (let k = 0; k < 8; k++) c = c & 1 ? c >>> 1 ^ 0xedb88320 : c >>> 1 } return ~c >>> 0 }
  const ch = (t, d) => { const o = Buffer.alloc(12 + d.length); o.writeUInt32BE(d.length); o.write(t, 4); d.copy(o, 8); o.writeUInt32BE(crc(o.subarray(4, 8 + d.length)), 8 + d.length); return o }
  const ih = Buffer.alloc(13); ih.writeUInt32BE(w); ih.writeUInt32BE(h, 4); ih[8] = 8; ih[9] = 2
  const raw = Buffer.alloc((w * 3 + 1) * h); for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) { const o = y * (w * 3 + 1) + 1 + x * 3; raw[o] = r * (1 - y / h / 2); raw[o + 1] = g * (1 - x / w / 2); raw[o + 2] = b + salt }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), ch('IHDR', ih), ch('IDAT', zlib.deflateSync(raw)), ch('IEND', Buffer.alloc(0))])
}
const pics = { plain: png(400, 300, 200, 80, 60), over: png(400, 300, 60, 160, 90), back: png(400, 300, 70, 90, 200), guard: png(400, 300, 220, 200, 60), small: png(200, 150, 90, 200, 200), large: png(1600, 1200, 90, 200, 200), wrong: png(1600, 600, 9, 9, 9), odd: png(200, 150, 160, 60, 160), modal: png(400, 300, 30, 30, 30), frame: png(400, 300, 200, 120, 160), shadow: png(400, 300, 120, 160, 30), csp: png(400, 300, 250, 130, 20) }
let base
const css = '<style>body{margin:0;background:#fff}div,img,video,iframe{position:absolute;width:200px;height:150px;border:0}</style>'
const page = () => `<!doctype html>${css}<title>t</title>
<img id=plain src="/p/plain" style="left:0;top:0"><a href="/elsewhere"><img src="/p/over" style="left:210px;top:0"><div id=over style="left:210px;top:0"></div></a>
<div id=back style="left:420px;top:0;background:url(/p/back) center/cover"></div><img id=broken src="/html.jpg" style="left:630px;top:0">
<img id=guard src="http://localhost:${port}/guard" style="left:0;top:160px"><img id=set src="/p/small" srcset="/p/small 200w, /p/large 1600w" sizes="100px" style="left:210px;top:160px">
<img id=odd src="/p/odd" srcset="/p/odd 2x, /p/wrong 8x" style="left:420px;top:160px"><img id=blob style="left:630px;top:160px">
<iframe id=frame src="http://localhost:${port}/frame" style="left:0;top:320px"></iframe><div id=shadow style="left:210px;top:320px"></div>
<video id=video src="/v.mp4" muted loop autoplay playsinline style="left:420px;top:320px;object-fit:fill"></video><div id=text style="left:630px;top:320px">Only words here</div>
<script>document.body.addEventListener('keydown',()=>window.keys=(window.keys||0)+1);fetch('/p/shadow').then(r=>r.blob()).then(b=>{document.getElementById('blob').src=URL.createObjectURL(new Blob([b,'x'],{type:'image/png'}))})
const s=document.getElementById('shadow').attachShadow({mode:'open'});s.innerHTML='<img src="/p/shadow" style="width:200px;height:150px"><i style="position:absolute;inset:0"></i>'</script>`
const srv = http.createServer((q, r) => {
  const u = q.url, send = (t, b, h = {}) => { r.writeHead(200, { 'content-type': t, ...h }); r.end(b) }
  if (u === '/guard') return (q.headers.referer || '').startsWith(base) ? send('image/png', pics.guard) : (r.writeHead(403), r.end('no'))
  if (u.startsWith('/p/')) return send('image/png', pics[u.slice(3)])
  if (u === '/html.jpg') return send('image/jpeg', '<html><body>not a picture, please sign in first</body></html>')
  if (u === '/v.mp4') { const b = fs.readFileSync(out + '/test.mp4'); const m = /bytes=(\d+)-(\d*)/.exec(q.headers.range || ''); if (!m) return send('video/mp4', b, { 'accept-ranges': 'bytes' }); const a = +m[1], z = m[2] ? +m[2] : b.length - 1; r.writeHead(206, { 'content-type': 'video/mp4', 'accept-ranges': 'bytes', 'content-range': `bytes ${a}-${z}/${b.length}` }); return r.end(b.subarray(a, z + 1)) }
  if (u === '/frame') return send('text/html', css + '<img src="/p/frame" style="left:0;top:0">')
  if (u === '/modal') return send('text/html', css + '<img src="/p/modal" style="left:0;top:0"><dialog style="width:300px;height:300px"><img src="/p/plain" style="left:50px;top:50px">Hello</dialog><script>document.querySelector("dialog").showModal()</script>')
  if (u === '/csp') return send('text/html', css + '<img id=plain src="/p/csp" style="left:0;top:0">', { 'content-security-policy': "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; require-trusted-types-for 'script'" })
  send('text/html', page())
})
await new Promise(r => srv.listen(0, r)); const port = srv.address().port; base = `http://127.0.0.1:${port}`

const prof = fs.mkdtempSync(path.join(os.tmpdir(), 'takeit-browser-'))
const kid = spawn(bin, [`--user-data-dir=${prof}`, '--headless=new', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging', '--no-first-run', '--no-default-browser-check', '--mute-audio', '--use-mock-keychain', '--password-store=basic', '--window-size=900,640', 'about:blank'], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] })
const stop = c => { kid.kill('SIGKILL'); srv.closeAllConnections(); srv.close(); setTimeout(() => { fs.rmSync(prof, { recursive: true, force: true, maxRetries: 5 }); process.exit(c) }, 400) }
setTimeout(() => { console.log('FAIL  took too long'); stop(1) }, 75000).unref()
let n = 0, buf = Buffer.alloc(0); const pend = new Map(), logs = []
kid.stdio[4].on('data', d => { buf = Buffer.concat([buf, d]); let i; while ((i = buf.indexOf(0)) >= 0) { const m = JSON.parse(buf.subarray(0, i)); buf = buf.subarray(i + 1); if (m.id) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p[1](new Error(m.error.message)) : p[0](m.result) } else if (m.method === 'Runtime.exceptionThrown') logs.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text) } })
const cdp = (method, params = {}, sessionId) => new Promise((a, b) => { pend.set(++n, [a, b]); kid.stdio[3].write(JSON.stringify({ id: n, method, params, sessionId }) + '\0') })
const attach = async id => (await cdp('Target.attachToTarget', { targetId: id, flatten: true })).sessionId
const run = async (s, e) => { const r = await cdp('Runtime.evaluate', { expression: e, awaitPromise: true, returnByValue: true }, s); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description); return r.result.value }

async function all() {
  console.log(tag, part || '', (await cdp('Browser.getVersion')).product)
  // Opened before the extension exists, to prove old tabs work without a reload.
  const old = (await cdp('Target.createTarget', { url: base + '/old' })).targetId; await wait(700)
  const { id } = await cdp('Extensions.loadUnpacked', { path: process.env.TAKEIT_EXT }); ok(id === 'ohdgghchinnfhbmfbfijpigddeojnkgk', 'extension loads with its fixed identity', id)
  await wait(900)
  const w = (await cdp('Target.getTargets')).targetInfos.find(t => t.type === 'service_worker' && t.url.includes(id)), sw = await attach(w.targetId); await cdp('Runtime.enable', {}, sw)
  await cdp('Target.activateTarget', { targetId: old }); let s = await attach(old); await cdp('Runtime.enable', {}, s); await cdp('Page.enable', {}, s)
  await cdp('Emulation.setDeviceMetricsOverride', { width: 860, height: 600, deviceScaleFactor: 2, mobile: false }, s)
  const move = (x, y) => cdp('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y }, s)
  const press = async (x, y, b = 'left') => { await cdp('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: b, clickCount: 1 }, s); await cdp('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: b, clickCount: 1 }, s) }
  const state = () => run(sw, 'state')
  const walk = (o, f) => { if (!o) return null; if (f(o)) return o; for (const k of [...(o.shadowRoots || []), ...(o.children || []), ...(o.contentDocument ? [o.contentDocument] : [])]) { const r = walk(k, f); if (r) return r } return null }
  const attr = (o, k) => { const a = o.attributes || [], i = a.indexOf(k); return i % 2 === 0 ? a[i + 1] : undefined }
  const text = o => o.nodeValue || [...(o.shadowRoots || []), ...(o.children || [])].map(text).join('')
  const panel = async () => walk((await cdp('DOM.getDocument', { depth: -1, pierce: true }, s)).root, o => attr(o, 'id') === 'take-it-panel')
  const tap = async f => { const e = walk(await panel(), f); if (!e) throw new Error('not in the panel'); const q = (await cdp('DOM.getBoxModel', { backendNodeId: e.backendNodeId }, s)).model.border; await press((q[0] + q[4]) / 2, (q[1] + q[5]) / 2) }
  const until = async (f, ms = 5000) => { const t = Date.now(); let v; while (!(v = await f()) && Date.now() - t < ms) await wait(80); return v }
  const app = p => run(sw, p)
  const count = async f => (await app("app('/state')")).folders.find(x => x.id === f).count
  const click = async (x, y, src, frame = 0) => {
    await move(x - 3, y - 3); await move(x, y); await wait(90)
    const st = await state()
    await cdp('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'right', clickCount: 1 }, s); await cdp('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'right', clickCount: 1 }, s); await wait(60)
    if (src !== null) {
      let fid = 0; if (frame) fid = (await run(sw, `(async()=>{const t=(await chrome.tabs.query({active:true,lastFocusedWindow:true}))[0]||(await chrome.tabs.query({active:true}))[0];const r=await chrome.scripting.executeScript({target:{tabId:t.id,allFrames:true},func:()=>location.pathname});return r.find(x=>x.result==='/frame').frameId})()`))
      await run(sw, `(async()=>{const t=(await chrome.tabs.query({active:true})).find(t=>t.url.startsWith('http'));await take({frameId:${fid},srcUrl:${JSON.stringify(src || undefined)},pageUrl:t.url},t)})()`)
    }
    return st
  }
  if (part === 'renew') {
    // Developer mode is on for everyone who loads the extension from a folder. The empty profile starts without it.
    const x = (await cdp('Target.createTarget', { url: 'chrome://extensions' })).targetId; await wait(1200)
    ok(await run(await attach(x), 'chrome.developerPrivate.updateProfileConfiguration({ inDeveloperMode: true }).then(() => chrome.developerPrivate.getProfileConfiguration()).then(c => c.inDeveloperMode)'), 'developer mode')
    await cdp('Target.closeTarget', { targetId: x }); await cdp('Target.activateTarget', { targetId: old })
  // A newer copy from the app: the browser loads it by itself, and the tabs that were open keep working.
    await run(sw, "renew('9.9.9')"); ok(await until(async () => !(await cdp('Target.getTargets')).targetInfos.some(t => t.targetId === w.targetId), 9000), 'loads itself again for a new version')
    // The first message from the page wakes the new worker.
    await wait(1500); await move(310, 75); await wait(200); await move(100, 75)
    const w2 = await until(async () => (await cdp('Target.getTargets')).targetInfos.find(t => t.type === 'service_worker' && t.url.includes(id) && t.targetId !== w.targetId), 6000)
    ok(!!w2, 'comes back'); await wait(900)
    if (w2) {
      const s2 = await attach(w2.targetId)
      ok(await run(s2, "chrome.tabs.query({}).then(async l=>{for(const t of l)if(t.url?.endsWith('/old'))return await chrome.tabs.sendMessage(t.id,{do:'open'},{frameId:0})===false})"), 'old tabs work after it')
      await run(s2, "renew('9.9.9')"); await wait(5000)
      ok((await cdp('Target.getTargets')).targetInfos.some(t => t.targetId === w2.targetId), 'only once per version')
    }
    ok(logs.length === 0, 'no errors in the console', logs.join('\n')); console.log(bad ? `${bad} FAILED` : 'ALL GOOD'); return stop(bad ? 1 : 0)
  }
  const f = await app(`app('/new',{name:'${tag} folder'})`); const F = f.id
  const save = async (want, name) => {
    const label = await until(async () => { const p = await panel(); const m = p && walk(p, o => o.localName === 'small'); const t = m && text(m); return t && t !== 'Getting the picture' ? t : null })
    ok(label && label.startsWith(want), name + ': right picture', label)
    const c = await count(F)
    await tap(o => o.localName === 'button' && attr(o, 'title') === `${tag} folder`)
    ok(await until(async () => await count(F) === c + 1), name + ': saved with one click')
    ok(await until(async () => !await panel(), 3000), name + ': panel closes by itself')
  }

  const u = p => base + p
  ok(['', 'image'].includes(await click(100, 75, u('/p/plain'))), 'menu on a picture')
  await until(async () => { const p = await panel(); return p && walk(p, o => attr(o, 'class') === 'shot') })
  await wait(250); fs.writeFileSync(`${out}/ext-${tag}.png`, Buffer.from((await cdp('Page.captureScreenshot', {}, s)).data, 'base64'))
  // Folder name typing, subfolder and delete inside the panel.
  await tap(o => o.localName === 'input'); await cdp('Input.insertText', { text: 'شات ' + tag }, s)
  await cdp('Input.dispatchKeyEvent', { type: 'keyDown', key: 'f', code: 'KeyF', text: 'f' }, s); await cdp('Input.dispatchKeyEvent', { type: 'keyUp', key: 'f', code: 'KeyF' }, s)
  ok(!await run(s, 'window.keys||0'), 'typing does not reach the page')
  await tap(o => attr(o, 'title') === 'Make folder'); let made
  ok(await until(async () => made = (await app("app('/state')")).folders.find(x => x.name === `شات ${tag}f`)), 'new folder from the browser')
  await wait(150); await tap(o => attr(o, 'aria-label') === `New folder inside شات ${tag}f`).catch(async () => { const e = walk(await panel(), o => attr(o, 'title') === `شات ${tag}f`); const q = (await cdp('DOM.getBoxModel', { backendNodeId: e.backendNodeId }, s)).model.border; await move((q[0] + q[4]) / 2, (q[1] + q[5]) / 2); await tap(o => attr(o, 'aria-label') === `New folder inside شات ${tag}f`) })
  await cdp('Input.insertText', { text: 'Sub' }, s); await tap(o => attr(o, 'title') === 'Make folder')
  ok(await until(async () => (await app("app('/state')")).folders.find(x => x.name === 'Sub' && x.parent === made.id)), 'subfolder from the browser')
  await wait(150); { const e = walk(await panel(), o => attr(o, 'title') === `شات ${tag}f`); const q = (await cdp('DOM.getBoxModel', { backendNodeId: e.backendNodeId }, s)).model.border; await move((q[0] + q[4]) / 2, (q[1] + q[5]) / 2) }
  await tap(o => attr(o, 'aria-label') === `Delete شات ${tag}f`); await wait(100); await tap(o => attr(o, 'class') === 'b d')
  ok(await until(async () => !(await app("app('/state')")).folders.some(x => x.id === made.id)), 'delete from the browser')
  await save('400 × 300', 'plain')
  await click(100, 75, u('/p/plain')); await wait(400); let c0 = await count(F); await tap(o => attr(o, 'title') === `${tag} folder`); await wait(500); ok(await count(F) === c0, 'the same picture is not saved twice'); await until(async () => !await panel(), 3000)

  ok(await click(310, 75, '') === 'over', 'menu on a covered picture'); await save('400 × 300', 'covered')
  ok(await click(520, 75, '') === 'over', 'menu on a background picture'); await save('400 × 300', 'background')
  ok(await click(730, 75, null) === 'broken', 'no menu on a broken picture')
  await click(100, 235, `http://localhost:${port}/guard`); await save('400 × 300', 'protected')
  await click(310, 235, u('/p/small')); await save('1600 × 1200', 'larger version')
  await click(520, 235, u('/p/odd')); await save('200 × 150', 'different crop is refused')
  await click(730, 235, await run(s, "document.getElementById('blob').src")); await save('400 × 300', 'made inside the page')
  await click(100, 395, `http://localhost:${port}/p/frame`, 1); await save('400 × 300', 'inside a frame')
  ok(await click(310, 395, '') === 'over', 'menu inside a web component'); { const l = await until(async () => { const p = await panel(); const m = p && walk(p, o => o.localName === 'small'); const t = m && text(m); return t && /\d/.test(t) ? t : null }); ok(!!l, 'web component: right picture') } await cdp('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 }, s); ok(!await panel(), 'Escape closes')
  ok(await click(520, 395, '') === 'over', 'menu on a video')
  { await until(async () => { const p = await panel(); const m = p && walk(p, o => o.localName === 'small'); return m && text(m) !== 'Getting the picture' }); const c = await count(F); await tap(o => attr(o, 'title') === `${tag} folder`); ok(await until(async () => await count(F) === c + 1), 'clip saved'); await until(async () => !await panel(), 3000) }
  ok(await click(730, 395, null) === 'image', 'no menu on words')

  await cdp('Page.navigate', { url: base + '/modal' }, s); await wait(700)
  ok(await click(20, 20, null) === 'image', 'nothing behind an open dialog')
  const d = await run(s, "(()=>{const r=document.querySelector('dialog img').getBoundingClientRect();return [r.x+60,r.y+60]})()")
  await click(d[0], d[1], u('/p/plain')); await wait(500); await tap(o => attr(o, 'title') === `${tag} folder`); ok(await until(async () => { const p = await panel(); return p && /Already there/.test(text(p)) }, 2000), 'works inside a dialog'); await wait(1000)
  await cdp('Page.navigate', { url: base + '/csp' }, s); await wait(700)
  await click(100, 75, u('/p/csp')); await save('400 × 300', 'strict site')

  await cdp('Page.navigate', { url: `chrome-extension://${id}/popup.html` }, s); await wait(800)
  await cdp('Emulation.setDeviceMetricsOverride', { width: 320, height: 460, deviceScaleFactor: 2, mobile: false }, s); await wait(300)
  fs.writeFileSync(`${out}/popup-${tag}.png`, Buffer.from((await cdp('Page.captureScreenshot', {}, s)).data, 'base64'))
  ok(logs.length === 0, 'no errors in the console', logs.join('\n'))
  console.log(bad ? `${bad} FAILED` : 'ALL GOOD'); stop(bad ? 1 : 0)
}
all().catch(e => { ok(false, 'stopped', e.stack); stop(1) })
