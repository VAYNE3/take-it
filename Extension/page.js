// Runs in every page. Finds the real picture under the pointer and hands it over when asked.
(() => {
  if (globalThis.__takeit?.()) return
  let last = null, sent = 'image', timer = 0, lastX = 0, lastY = 0
  const alive = () => { try { return !!chrome.runtime?.id } catch { return false } }
  globalThis.__takeit = alive

  /** Everything under a point, top first, looking inside web components too. */
  function stack(x, y, root = document, out = []) {
    for (const e of root.elementsFromPoint(x, y)) {
      if (out.includes(e)) continue
      if (e.shadowRoot && e.shadowRoot !== root) stack(x, y, e.shadowRoot, out)
      if (!out.includes(e)) out.push(e)
      if (out.length > 40) break
    }
    return out
  }
  const alpha = c => { const m = c.match(/rgba?\(([^)]+)\)/); if (!m) return c === 'transparent' ? 0 : 1; const p = m[1].split(/[\s,/]+/); return p.length > 3 ? parseFloat(p[3]) : 1 }
  const web = u => { try { const x = new URL(u, document.baseURI); return /^(https?|data|blob):$/.test(x.protocol) ? x.href : '' } catch { return '' } }

  function from(e) {
    const r = e.getBoundingClientRect()
    if (r.width < 24 || r.height < 24) return null
    if (e instanceof HTMLImageElement) {
      const u = web(e.currentSrc || e.src)
      if (!u) return null
      if (e.complete && !e.naturalWidth) return { broken: true, el: e }
      if (!e.complete || (e.naturalWidth < 2 && e.naturalHeight < 2)) return null
      const better = []
      const set = [...e.srcset.matchAll(/(\S+)\s+([\d.]+)([wx])\s*(?:,|$)/g)].map(m => [web(m[1].replace(/^,+/, '')), +m[2]]).filter(m => m[0]).sort((a, b) => b[1] - a[1])
      if (set.length && set[0][0] !== u) better.push(set[0][0])
      return { el: e, kind: 'image', urls: [u], better, ratio: e.naturalWidth / e.naturalHeight }
    }
    if (e instanceof HTMLVideoElement) {
      const urls = [e.currentSrc, e.src, ...[...e.querySelectorAll('source')].map(s => s.src)].map(u => u && web(u)).filter(u => /^https?:/.test(u) && !/\.(m3u8|mpd)(\?|$)/i.test(u))
      if (!urls.length && e.readyState < 2 && !e.poster) return null
      return { el: e, kind: 'video', urls: [...new Set(urls)], poster: e.poster ? web(e.poster) : '' }
    }
    if (e.localName === 'image' && e.href?.baseVal) { const u = web(e.href.baseVal); return u ? { el: e, kind: 'image', urls: [u] } : null }
    return null
  }
  function back(e, css) {
    if (e === document.documentElement || e === document.body) return null
    const m = css.backgroundImage.match(/url\((["']?)(.*?)\1\)/)
    if (!m) return null
    const r = e.getBoundingClientRect(), u = web(m[2])
    // Small ones and tiles are icons and patterns, not pictures.
    if (!u || r.width < 80 || r.height < 80) return null
    if (css.backgroundSize === 'auto' && css.backgroundRepeat === 'repeat') return null
    return { el: e, kind: 'image', urls: [u] }
  }

  function find(x, y) {
    let first = true
    for (const e of stack(x, y)) {
      if (e.id === 'take-it-panel') return null
      const css = getComputedStyle(e)
      if (css.visibility === 'hidden' || +css.opacity === 0) { first = false; continue }
      const hit = from(e) || back(e, css)
      if (hit) { hit.native = first && e instanceof HTMLImageElement; return hit }
      first = false
      // Something solid, or a dimmed page behind a dialog, hides whatever is below it.
      const a = alpha(css.backgroundColor)
      if (a > 0.9) return null
      if (a > 0.25) { const r = e.getBoundingClientRect(); if (r.width >= innerWidth * 0.95 && r.height >= innerHeight * 0.95) return null }
    }
    return null
  }

  function tell(s) {
    if (s === sent || !alive()) return
    sent = s
    chrome.runtime.sendMessage({ do: 'under', state: s }).catch(() => {})
  }
  function look() {
    timer = 0
    const f = find(lastX, lastY)
    tell(!f ? 'image' : f.broken ? 'broken' : f.native ? 'image' : 'over')
  }
  addEventListener('pointerover', e => { lastX = e.clientX; lastY = e.clientY; if (!timer) timer = setTimeout(look, 40) }, { capture: true, passive: true })
  // The right button itself, for pages that changed under a pointer that did not move.
  addEventListener('pointerdown', e => { if (e.button === 2 || e.ctrlKey) { lastX = e.clientX; lastY = e.clientY; look() } }, { capture: true, passive: true })
  addEventListener('contextmenu', e => { last = find(e.clientX, e.clientY); if (last) last.at = [e.clientX, e.clientY]; else last = { none: true, at: [e.clientX, e.clientY] } }, { capture: true, passive: true })
  // Another tab may have changed the menu in the meantime.
  const reset = () => { sent = '' }
  addEventListener('focus', reset); addEventListener('blur', reset); document.addEventListener('visibilitychange', reset)
  document.documentElement?.addEventListener('pointerleave', () => { if (sent === 'over' || sent === 'broken') tell('image') })

  const text = blob => new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = no; r.readAsDataURL(blob) })
  const does = {
    found(m) {
      const p = last
      const at = p?.at || null
      // The browser's own answer wins when it differs from ours.
      if (m.src && (!p || p.none || p.broken || (p.kind === 'image' && !p.urls.includes(web(m.src))))) {
        const el = [...document.images].find(i => i.currentSrc === m.src || i.src === m.src), f = el && from(el)
        return f && !f.broken ? { ...f, el: undefined, at, page: location.href } : { urls: [m.src], kind: 'image', at, page: location.href }
      }
      return p && !p.none && !p.broken ? { ...p, el: undefined, page: location.href } : null
    },
    async read(m) { const r = await fetch(m.url); if (!r.ok) return null; const b = await r.blob(); return b.size && b.size < 40e6 ? text(b) : null },
    async frame() {
      const v = last?.el
      if (!(v instanceof HTMLVideoElement) || !v.videoWidth) return null
      const c = document.createElement('canvas'); c.width = v.videoWidth; c.height = v.videoHeight
      c.getContext('2d').drawImage(v, 0, 0)
      return c.toDataURL('image/png')
    },
    open() { return !!document.getElementById('take-it-panel') },
    pick(m) { return self === top ? !!TakeItPanel.open(m.job) : false }
  }
  chrome.runtime.onMessage.addListener((m, from, reply) => {
    if (!Object.hasOwn(does, m.do)) return
    // Only the top page draws the panel, only the asked frame answers.
    Promise.resolve().then(() => does[m.do](m)).then(reply, () => reply(null))
    return true
  })
})()
