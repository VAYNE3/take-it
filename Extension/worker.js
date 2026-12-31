// Talks to the Take It app, owns the right-click item, and fetches the real picture file.
const PORTS = [47615, 47616, 47617]
const MAX = 110 * 1024 * 1024
const OVER = ['page', 'frame', 'link', 'image', 'video', 'selection', 'editable']

// The app

let port = 0
async function app(path, body) {
  const tries = port ? [port, ...PORTS.filter(p => p !== port)] : PORTS
  for (const p of tries) {
    let r, j
    try {
      r = await fetch(`http://127.0.0.1:${p}${path}`, {
        method: 'POST', body: body instanceof Blob ? body : JSON.stringify(body || {}),
        // Fails fast when nothing is there, but a large picture gets its time.
        signal: AbortSignal.timeout(body instanceof Blob ? 60000 : 4000)
      })
      j = await r.json()
    } catch { continue }
    port = p
    if (!r.ok) return { error: j.error || 'Something went wrong' }
    if (j.extension) renew(j.extension)
    return j
  }
  return { closed: true, error: 'Take It is not open' }
}

// The app brings a newer copy of this folder with every update. Loading it again makes the browser use it.
// Once per version, for a browser that loaded another copy, and never while a folder list is open.
let renewing = 0
async function renew(v) {
  if (v === chrome.runtime.getManifest().version || !chrome.runtime.getURL('').startsWith('chrome-extension:')) return
  if ((await chrome.storage.local.get('renewed')).renewed === v) return
  clearTimeout(renewing)
  renewing = setTimeout(async () => {
    const pages = await chrome.runtime.getContexts({ contextTypes: ['POPUP', 'TAB'] }), tabs = await chrome.tabs.query({ active: true })
    const open = await Promise.all(tabs.map(t => chrome.tabs.sendMessage(t.id, { do: 'open' }, { frameId: 0 }).catch(() => false)))
    if (pages.length || open.some(Boolean)) return renew(v)
    await chrome.storage.local.set({ renewed: v })
    chrome.runtime.reload()
  }, 4000)
}

// The right-click item. By itself it shows on pictures only. When the page puts something over a picture,
// page.js says so before the click, and the item shows there too.

function menu() {
  chrome.contextMenus.removeAll(() => chrome.contextMenus.create({ id: 'take', title: 'Take it', contexts: ['image'] }))
}
let state = ''
function show(s) {
  if (s === state) return
  state = s
  chrome.contextMenus.update('take', { contexts: s === 'over' ? OVER : ['image'], visible: s !== 'broken' }, () => { if (chrome.runtime.lastError) menu() })
}
chrome.runtime.onInstalled.addListener(async () => {
  menu()
  // Pages that were already open work at once, without a reload.
  for (const t of await chrome.tabs.query({ url: ['http://*/*', 'https://*/*'] })) {
    if (!t.discarded) chrome.scripting.executeScript({ target: { tabId: t.id, allFrames: true }, files: ['panel.js', 'page.js'] }).catch(() => {})
  }
})
chrome.runtime.onStartup.addListener(menu)
chrome.tabs.onActivated.addListener(() => show('image'))
chrome.windows.onFocusChanged.addListener(() => show('image'))

chrome.contextMenus.onClicked.addListener(take)
async function take(info, tab) {
  const frame = info.frameId || 0
  let job = null
  if (tab && tab.id >= 0) job = await chrome.tabs.sendMessage(tab.id, { do: 'found', src: info.srcUrl || '' }, { frameId: frame }).catch(() => null)
  if (!job && info.srcUrl) job = { urls: [info.srcUrl], kind: 'image' }
  if (!job) return
  job.page = job.page || info.pageUrl || (tab && tab.url) || ''
  job.frame = frame; job.tab = tab ? tab.id : -1
  job.id = crypto.randomUUID()
  if (frame) job.at = null
  prepare(job)
  const ok = tab && tab.id >= 0 && await chrome.tabs.sendMessage(tab.id, { do: 'pick', job }, { frameId: 0 }).catch(() => false)
  if (!ok) {
    // Pages that do not let extensions in get a small window with the same folders.
    await chrome.storage.session.set({ job })
    chrome.windows.create({ url: 'popup.html?pick', type: 'popup', width: 340, height: 520 })
  }
}

// Getting the picture

const ready = new Map()
function prepare(job) {
  if (!ready.has(job.id)) {
    const p = load(job).catch(() => null)
    ready.set(job.id, p)
    if (ready.size > 4) ready.delete(ready.keys().next().value)
  }
  return ready.get(job.id)
}

/** What the bytes really are, whatever the site calls them. */
async function kind(blob) {
  const b = new Uint8Array(await blob.slice(0, 512).arrayBuffer()), s = String.fromCharCode(...b)
  if (s.startsWith('GIF8')) return 'gif'
  if (b[0] === 0x89 && s.startsWith('PNG', 1)) return 'png'
  if (b[0] === 0xff && b[1] === 0xd8) return 'jpeg'
  if (s.startsWith('RIFF') && s.startsWith('WEBP', 8)) return 'webp'
  if (s.startsWith('ftyp', 4)) return /avif|avis|heic|heix|mif1|msf1/.test(s.slice(8, 32)) ? 'avif' : 'mp4'
  if (s.startsWith('BM')) return 'bmp'
  if (s.startsWith('II*\0') || s.startsWith('MM\0*')) return 'tiff'
  if (b[0] === 0x1a && b[1] === 0x45) return 'webm'
  if (b[0] === 0 && b[1] === 0 && b[2] === 1 && b[3] === 0) return 'ico'
  if (/<svg/i.test(s) || (/^\s*<\?xml/.test(s) && /svg/i.test(await blob.slice(0, 4096).text()))) return /<html/i.test(s) ? '' : 'svg'
  return ''
}

async function get(url) {
  const r = await fetch(url, { credentials: 'include', headers: { Accept: 'image/avif,image/webp,image/apng,image/svg+xml,image/*,video/mp4;q=0.9,*/*;q=0.8' }, signal: AbortSignal.timeout(45000) })
  if (!r.ok || Number(r.headers.get('content-length')) > MAX) { r.body?.cancel(); return null }
  const b = await r.blob()
  return b.size && b.size <= MAX && await kind(b) ? b : null
}

// Some sites only hand pictures to their own pages. This asks the way the page itself would.
let rule = 0
async function asPage(url, page) {
  const id = ++rule % 5000 + 1
  try {
    await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [id], addRules: [{
      id, action: { type: 'modifyHeaders', requestHeaders: [{ header: 'referer', operation: 'set', value: page }, { header: 'origin', operation: 'remove' }] },
      condition: { urlFilter: '|' + url.split('#')[0].slice(0, 1500), tabIds: [-1], resourceTypes: ['xmlhttprequest', 'other'] }
    }] })
    return await get(url)
  } catch { return null } finally { chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [id] }).catch(() => {}) }
}
const fromData = async s => s ? (await fetch(s)).blob() : null
const ask = (job, m) => job.tab >= 0 ? chrome.tabs.sendMessage(job.tab, m, { frameId: job.frame || 0 }).catch(() => null) : null

/** Larger versions that sites keep next to the one on the page. */
function larger(u) {
  const out = []
  try {
    const x = new URL(u)
    if (x.hostname === 'i.pinimg.com') out.push(u.replace(/\/\d+x(\d+)?(_RS)?\//, '/originals/'))
    if (x.hostname === 'pbs.twimg.com' && x.searchParams.has('name')) { x.searchParams.set('name', 'orig'); out.push(x.href) }
  } catch {}
  return out.filter(v => v !== u)
}

async function size(blob) {
  try { const i = await createImageBitmap(blob), s = [i.width, i.height]; i.close(); return s } catch { return null }
}

async function load(job) {
  // `shown` is the address on screen. Everything else must have the same shape, or it is another picture.
  const shown = job.urls[0], list = [...new Set([...(job.better || []), ...job.urls.flatMap(larger), ...job.urls])]
  for (const u of list) {
    let b = null
    try {
      if (/^data:/i.test(u)) { b = await (await fetch(u)).blob(); if (!await kind(b)) b = null }
      else if (/^blob:/i.test(u)) b = await fromData(await ask(job, { do: 'read', url: u }))
      else if (/^https?:/i.test(u)) {
        b = await get(u).catch(() => null)
        if (!b && job.page) b = await asPage(u, job.page)
        if (!b && u === shown) b = await fromData(await ask(job, { do: 'read', url: u }))
      }
    } catch { b = null }
    if (!b) continue
    const k = await kind(b)
    if (!k || k === 'webm') continue
    if (u !== shown && job.ratio) {
      const s = await size(b)
      if (!s || Math.abs(s[0] / s[1] / job.ratio - 1) > 0.03) continue
    }
    return b
  }
  // A video that only plays inside its page still gives the frame on screen.
  if (job.kind === 'video') {
    const b = await fromData(await ask(job, { do: 'frame' })).catch(() => null)
    if (b) return b
    if (job.poster) return await get(job.poster).catch(() => null) || await asPage(job.poster, job.page)
  }
  return null
}
async function preview(blob) {
  try {
    const i = await createImageBitmap(blob), k = Math.min(1, 160 / Math.min(i.width, i.height)), c = new OffscreenCanvas(Math.max(1, i.width * k), Math.max(1, i.height * k))
    c.getContext('2d').drawImage(i, 0, 0, c.width, c.height)
    const s = `${i.width} × ${i.height}`; i.close()
    const b = new Uint8Array(await (await c.convertToBlob({ type: 'image/webp', quality: 0.8 })).arrayBuffer())
    let t = ''; for (const n of b) t += String.fromCharCode(n)
    return { image: 'data:image/webp;base64,' + btoa(t), size: s }
  } catch { return { size: '' } }
}

const does = {
  state: () => app('/state'),
  create: m => app('/new', { name: m.name, parent: m.parent || undefined }),
  delete: m => app('/delete', { id: m.id }),
  restore: m => app('/restore', { id: m.id }),
  async check(m) {
    const b = await prepare(m.job)
    return b ? { ok: true, ...await preview(b), kind: await kind(b) } : { error: 'This site does not hand over the picture' }
  },
  async save(m) {
    const b = await prepare(m.job)
    if (!b) return { error: 'This site does not hand over the picture' }
    return app(`/add?folder=${encodeURIComponent(m.folder)}&page=${encodeURIComponent((m.job.page || '').slice(0, 2000))}`, b)
  }
}
chrome.runtime.onMessage.addListener((m, from, reply) => {
  if (from.id !== chrome.runtime.id) return
  if (m.do === 'under') { if (!from.tab || from.tab.active) show(m.state); return }
  if (!Object.hasOwn(does, m.do)) return
  does[m.do](m).then(reply, () => reply({ error: 'Something went wrong' }))
  return true
})
