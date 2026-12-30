// The folder list. The same one shows next to a picture and behind the toolbar button.
globalThis.TakeItPanel ||= (() => {
  const CSS = `
  :host{all:initial;display:block}
  *{box-sizing:border-box;margin:0;padding:0;font:500 13.5px/1.3 "Avenir Next",Avenir,system-ui,sans-serif;color:#101112;letter-spacing:0}
  .p{width:300px;max-height:min(460px,calc(100vh - 24px));display:flex;flex-direction:column;overflow:hidden;border-radius:28px;background:linear-gradient(145deg,#eff0f2,#d5d7da 45%,#bfc1c6);box-shadow:inset 0 0 0 1px #ffffffb0,0 18px 50px #0000004d}
  .full .p,.p.full{width:100%;max-height:none;height:100%;border-radius:0;box-shadow:none}
  header{display:flex;align-items:center;gap:12px;padding:14px 14px 12px 18px;flex:none}
  h1{font:300 23px/1.1 "Helvetica Neue",Helvetica,sans-serif;letter-spacing:-.6px;flex:1;min-width:0}
  h1 small{display:block;font:500 12px/1.4 "Avenir Next",Avenir,sans-serif;letter-spacing:0;color:#46484d;margin-top:3px}
  .shot{width:52px;height:52px;border-radius:16px;object-fit:cover;background:#0000000f;flex:none}
  button{border:0;background:none;cursor:pointer;-webkit-user-select:none;user-select:none}
  button:focus-visible,input:focus-visible{outline:2px solid #101112;outline-offset:-2px}
  .new{display:flex;gap:6px;padding:0 12px 10px;flex:none}
  input{flex:1;min-width:0;height:38px;border:0;border-radius:19px;padding:0 16px;background:#ffffffa6;outline:none}
  input::placeholder{color:#5a5c62;opacity:1}
  .c{width:38px;height:38px;border-radius:50%;display:grid;place-items:center;flex:none;background:#101112}
  .c svg{stroke:#fff}
  svg{width:15px;height:15px;fill:none;stroke:#101112;stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round;display:block}
  ul{list-style:none;overflow:auto;padding:0 8px 10px;flex:1;min-height:0;overscroll-behavior:contain;scrollbar-width:none}
  ul::-webkit-scrollbar{display:none}
  li{display:flex;align-items:center;border-radius:19px;position:relative}
  li:hover,li:focus-within{background:#ffffff8c}
  .go{flex:1;min-width:0;display:flex;align-items:center;gap:11px;text-align:left;padding:5px 6px;border-radius:19px;min-height:48px}
  .go[disabled]{cursor:default}
  .i{width:38px;height:38px;border-radius:12px;flex:none;object-fit:cover;background:#ffffff80;box-shadow:inset 0 0 0 1px #10111226;display:grid;place-items:center}
  .n{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
  .k{color:#46484d;font-size:12px;padding-right:8px;font-variant-numeric:tabular-nums}
  .t{display:none;padding-right:6px}
  li:hover .t,li:focus-within .t{display:flex}
  li:hover .k,li:focus-within .k{display:none}
  .t button{width:32px;height:32px;border-radius:50%;display:grid;place-items:center}
  .t button:hover{background:#fff}
  li.done{background:#101112!important}
  li.done *{color:#fff}li.done .t{display:none}li.done .k{display:block;color:#ddf45b}
  li.busy{opacity:.6}
  .ask{display:flex;align-items:center;gap:6px;padding:5px 6px 5px 14px;min-height:48px;flex:1;min-width:0}
  .ask span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
  .b{height:34px;padding:0 14px;border-radius:17px;background:#ffffffb0}
  .b.d{background:#101112;color:#fff}
  .m{padding:6px 20px 22px;flex:none}
  .m p{font:500 14px/1.45 "Avenir Next",Avenir,sans-serif;margin-bottom:14px}
  .foot{display:flex;align-items:center;gap:10px;padding:10px 12px 12px 20px;background:#101112;flex:none}
  .foot span{color:#fff;flex:1}.foot button{color:#ddf45b;padding:8px}
  @media (prefers-reduced-motion:no-preference){.p.in{animation:a .16s cubic-bezier(.2,.8,.2,1)}@keyframes a{from{opacity:0;transform:scale(.97)}}}`
  const ICON = {
    plus: '<path d="M8 3v10M3 8h10"/>', x: '<path d="M4 4l8 8M12 4l-8 8"/>',
    bin: '<path d="M3 4.5h10M6.5 4.5V3h3v1.5M4.5 4.5l.6 8.5h5.8l.6-8.5"/>',
    sub: '<path d="M2 12.5v-9h4l1.5 1.8H14v7.2zM8 7.3v3.4M6.3 9h3.4"/>', folder: '<path d="M2 12.5v-9h4l1.5 1.8H14v7.2z"/>'
  }
  // Built by hand, never from text, so folder names stay plain text on every page.
  function el(tag, props = {}, ...kids) {
    const e = document.createElement(tag)
    for (const [k, v] of Object.entries(props)) k.startsWith('on') ? e.addEventListener(k.slice(2), v) : k === 'class' ? e.className = v : k in e && k !== 'style' ? e[k] = v : e.setAttribute(k, v)
    e.append(...kids.filter(k => k != null))
    return e
  }
  const NS = 'http://www.w3.org/2000/svg'
  function icon(n) {
    const s = document.createElementNS(NS, 'svg'), p = document.createElementNS(NS, 'path')
    s.setAttribute('viewBox', '0 0 16 16'); s.setAttribute('aria-hidden', 'true')
    p.setAttribute('d', [...ICON[n].matchAll(/d="([^"]+)"/g)].map(m => m[1]).join('')); s.append(p)
    return s
  }
  const call = m => { try { return chrome.runtime.sendMessage(m).then(r => r || { error: 'Something went wrong' }, () => ({ error: 'Reload this page and try again' })) } catch { return Promise.resolve({ error: 'Reload this page and try again' }) } }

  /** Fills `root` with the list. With a job, one click on a folder saves the picture there. */
  function fill(root, job, close, full) {
    const sheet = el('style'); sheet.textContent = CSS
    const list = el('ul'), note = el('small'), title = el('h1'), head = el('header', {}, title)
    const name = el('input', { placeholder: 'New folder', maxLength: 80, 'aria-label': 'New folder name', spellcheck: false, dir: 'auto' })
    const make = el('form', { class: 'new', onsubmit: e => { e.preventDefault(); create() } }, name, el('button', { class: 'c', type: 'submit', title: 'Make folder', 'aria-label': 'Make folder' }, icon('plus')))
    const box = el('div', { class: 'p' + (full ? ' full' : ' in'), role: 'dialog', 'aria-label': 'Take It folders' }, head, make, list)
    root.append(sheet, box)
    let folders = [], parent = null, asking = null, done = null, busy = null, foot = null, wait = 0, gone = false
    title.append(job ? 'Take it to' : 'Your folders', note)
    if (close) head.append(el('button', { class: 'c', title: 'Close', 'aria-label': 'Close', onclick: close }, icon('x')))

    function say(t, undo) {
      foot?.remove(); foot = el('div', { class: 'foot', role: 'status' }, el('span', {}, t), undo ? el('button', { onclick: undo }, 'Undo') : null)
      box.append(foot)
      const f = foot; setTimeout(() => f.remove(), 6000)
    }
    function got(r) {
      if (r.closed) return closed()
      if (r.error) { say(r.error); if (/gone/.test(r.error)) refresh(); return false }
      folders = r.folders || folders; draw(); return true
    }
    function closed() {
      make.hidden = true; make.style.display = 'none'; list.style.display = 'none'
      box.querySelector('.m')?.remove()
      box.append(el('div', { class: 'm' }, el('p', {}, 'Take It is not open on this Mac.'), el('button', { class: 'b d', onclick: () => { open() } }, 'Open Take It')))
      clearInterval(wait); wait = setInterval(async () => {
        if (gone) return clearInterval(wait)
        const r = await call({ do: 'state' })
        if (!r.closed && !r.error) { clearInterval(wait); box.querySelector('.m')?.remove(); make.style.display = ''; list.style.display = ''; got(r) }
      }, 1200)
      return false
    }
    function open() { const a = el('a', { href: 'takeit://open' }); root.append(a); a.click(); a.remove() }
    async function refresh() { got(await call({ do: 'state' })) }
    async function create() {
      const n = name.value.trim()
      if (!n) return name.focus()
      const r = await call({ do: 'create', name: n, parent })
      if (got(r)) { name.value = ''; into(null); [...list.children].find(l => l.dataset.id === r.id)?.scrollIntoView({ block: 'nearest' }) }
    }
    function into(f) { parent = f ? f.id : null; name.placeholder = f ? `New folder in ${f.name}` : 'New folder'; if (f) name.focus() }
    async function remove(f) {
      asking = null
      if (got(await call({ do: 'delete', id: f.id }))) say(`${f.name} deleted`, async () => { foot?.remove(); got(await call({ do: 'restore', id: f.id })) })
    }
    async function save(f) {
      if (busy || done) return
      busy = f.id; draw()
      const r = await call({ do: 'save', job, folder: f.id })
      busy = null
      if (r.saved) { done = { id: f.id, text: r.already ? 'Already there' : 'Saved' }; got(r); if (close) setTimeout(close, 900) } else { draw(); got(r) }
    }
    function draw() {
      const y = list.scrollTop, had = root.activeElement?.closest?.('li')?.dataset.id
      list.replaceChildren(...folders.map(f => {
        const pad = `padding-left:${f.depth * 18}px`
        if (asking === f.id) return el('li', { style: pad }, el('div', { class: 'ask' }, el('span', {}, `Delete ${f.name}?`), el('button', { class: 'b', onclick: () => { asking = null; draw() } }, 'Keep'), el('button', { class: 'b d', onclick: () => remove(f) }, 'Delete')))
        const li = el('li', { style: pad, class: done?.id === f.id ? 'done' : busy === f.id ? 'busy' : '' },
          el('button', { class: 'go', disabled: !job, title: f.name, onclick: () => job && save(f) },
            f.cover ? el('img', { class: 'i', src: f.cover, alt: '' }) : el('span', { class: 'i' }, icon('folder')),
            el('span', { class: 'n', dir: 'auto' }, f.name),
            el('span', { class: 'k' }, done?.id === f.id ? done.text : busy === f.id ? 'Saving' : f.count ? String(f.count) : '')),
          el('span', { class: 't' },
            el('button', { title: 'New folder inside', 'aria-label': `New folder inside ${f.name}`, onclick: () => into(f) }, icon('sub')),
            el('button', { title: 'Delete', 'aria-label': `Delete ${f.name}`, onclick: () => { asking = f.id; draw() } }, icon('bin'))))
        li.dataset.id = f.id
        return li
      }))
      if (!folders.length) list.append(el('li', {}, el('div', { class: 'ask' }, el('span', {}, 'Make a folder first.'))))
      list.scrollTop = y
      if (had) [...list.children].find(l => l.dataset.id === had)?.querySelector('button')?.focus({ preventScroll: true })
    }
    if (job) {
      note.textContent = 'Getting the picture'
      call({ do: 'check', job }).then(r => {
        if (gone) return
        note.textContent = r.ok ? [r.size, (r.kind || '').toUpperCase()].filter(Boolean).join('  ') : r.error
        if (r.image) head.prepend(el('img', { class: 'shot', src: r.image, alt: 'The picture you are taking' }))
      })
    } else note.textContent = 'Right-click any picture to fill them'
    refresh()
    return { box, stop() { gone = true; clearInterval(wait) } }
  }

  let now = null
  function shut() { if (!now) return; now.stop(); now.host.remove(); removeEventListener('pointerdown', now.away, true); removeEventListener('keydown', now.key, true); now.back?.focus?.({ preventScroll: true }); now = null }
  function open(job) {
    shut()
    const host = document.createElement('div'); host.id = 'take-it-panel'
    host.style.cssText = 'all:initial;position:fixed;inset:auto;margin:0;padding:0;border:0;background:none;overflow:visible;z-index:2147483647'
    const root = host.attachShadow({ mode: 'closed' }), back = document.activeElement
    const f = fill(root, job, shut, false)
    // Inside an open dialog or a full-screen element, only what is inside it can be clicked.
    const modal = [...document.querySelectorAll('dialog:modal')].pop()
    ;(modal || document.fullscreenElement || document.documentElement).append(host)
    try { host.popover = 'manual'; host.showPopover() } catch {}
    const [x, y] = job.at || [innerWidth / 2 - 150, innerHeight / 2 - 200], h = Math.min(460, innerHeight - 24)
    host.style.left = Math.max(12, Math.min(x + 6, innerWidth - 312)) + 'px'
    host.style.top = Math.max(12, Math.min(y - 20, innerHeight - h - 12)) + 'px'
    // Typing a folder name must not trigger the page's own shortcuts.
    for (const t of ['keydown', 'keyup', 'keypress', 'input', 'paste', 'click', 'mousedown', 'pointerdown', 'mouseup', 'pointerup', 'wheel']) host.addEventListener(t, e => e.stopPropagation(), { passive: true })
    const away = e => { if (!e.composedPath().includes(host)) shut() }
    const key = e => { if (e.key === 'Escape') { e.stopPropagation(); e.preventDefault(); shut() } }
    addEventListener('pointerdown', away, true); addEventListener('keydown', key, true)
    now = { host, away, key, back, stop: f.stop }
    return true
  }
  return { fill, open }
})()
