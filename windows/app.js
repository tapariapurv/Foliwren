import * as E from './engine.js'
import * as pdfjs from './node_modules/pdfjs-dist/build/pdf.min.mjs'
globalThis.pdfjsLib = pdfjs
const V = await import('./node_modules/pdfjs-dist/web/pdf_viewer.mjs'), base = new URL('node_modules/pdfjs-dist/', location.href).href
pdfjs.GlobalWorkerOptions.workerSrc = base + 'build/pdf.worker.min.mjs'

// MARK: Small helpers
export const $ = s => document.querySelector(s), S = { docs: [], cur: null, tool: 'select', color: '#fac83a', width: 2, size: 14, mode: 'all', panel: null, info: null, chat: [] }
const call = async (name, arg) => { const r = await api.call(name, arg); if (r.error != null) throw new Error(r.error); return r.ok }
function h(tag, props = {}, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props)) if (v != null && v !== false) k.startsWith('on') ? el.addEventListener(k.slice(2), v) : k in el && k !== 'list' && typeof v !== 'string' ? el[k] = v : el.setAttribute(k, v === true ? '' : v)
  el.append(...kids.flat().filter(k => k != null && k !== false)); return el
}
// Read once before anything is drawn: icons pointing into the file by <use> sometimes never appeared on Windows.
const sprite = new DOMParser().parseFromString(await (await fetch('node_modules/lucide-static/sprite.svg')).text(), 'image/svg+xml')
const icon = (id, cls = '') => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), at = i => { const g = sprite.getElementById(i), u = g.querySelector('use'); return u ? at(u.getAttribute('href').slice(1)) : g }, g = at(id); s.setAttribute('class', 'i ' + cls); s.setAttribute('aria-hidden', 'true'); s.setAttribute('viewBox', '0 0 24 24'); s.append(...[...g.childNodes].map(n => document.importNode(n, true))); return s }
const ib = (id, title, onclick, more = {}) => h('button', { class: 'ib', title, 'aria-label': title.replace(/ \(.*/, ''), onclick, ...more }, icon(id))
let toastTimer; export const toast = m => { const t = $('#toast'); t.textContent = m; t.classList.add('on'); clearTimeout(toastTimer); toastTimer = setTimeout(() => t.classList.remove('on'), 3800) }
const fail = e => { if (e?.message) { console.warn(e.stack); toast(e.message) } }
const safe = go => async (...a) => { try { return await go(...a) } catch (e) { fail(e) } }
const rgb = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16) / 255), stem = d => d.name.replace(/\.pdf$/i, ''), me = () => S.info.settings.name
const mb = n => n > 1e6 ? (n / 1e6).toFixed(1) + ' MB' : Math.ceil(n / 1e3) + ' KB', blobBytes = async b => new Uint8Array(await b.arrayBuffer())
async function busy(go) { const t = setTimeout(() => document.body.classList.add('busy'), 200); try { return await go() } finally { clearTimeout(t); document.body.classList.remove('busy') } }

function menu(anchor, items) {
  const m = h('div', { class: 'menu', popover: 'auto' }, items.map(it => it === '-' ? h('hr') : it instanceof Node ? it : h('button', { class: 'row', onclick: () => { m.remove(); safe(it[2])() } }, it[1] && icon(it[1]), it[0])))
  document.body.append(m); m.showPopover(); m.addEventListener('toggle', e => e.newState === 'closed' && m.remove())
  const a = anchor.getBoundingClientRect(), b = m.getBoundingClientRect(), side = anchor.closest('#strip,#rail')
  let x = side ? (a.right + b.width + 12 > innerWidth ? a.left - b.width - 8 : a.right + 8) : Math.min(a.left, innerWidth - b.width - 8), y = side ? a.top : a.bottom + 5
  m.style.left = Math.max(8, x) + 'px'; m.style.top = Math.max(8, Math.min(y, innerHeight - b.height - 8)) + 'px'; m.querySelector('button')?.focus({ focusVisible: false })
}
/** One dialog for every question. Resolves to the values, or null when cancelled. */
export function form(title, fields, ok = 'Done', note) {
  return new Promise(done => {
    let out = null; const vals = () => Object.fromEntries(fields.filter(f => f.k).map(f => [f.k, f.type === 'checkbox' ? f.el.checked : f.el.value]))
    const show = () => { const v = vals(); for (const f of fields) if (f.when) f.box.hidden = !f.when(v) }
    const kids = fields.map(f => {
      if (f.node) return f.box = f.node
      const p = { value: f.value ?? '', placeholder: f.hint, oninput: show, checked: !!f.value, autocomplete: 'off' }
      f.el = f.type === 'select' ? h('select', { onchange: show }, f.options.map(([v, t]) => h('option', { value: v, selected: v === f.value }, t))) : f.type === 'textarea' ? h('textarea', { ...p, rows: 4 }) : h('input', { ...p, type: f.type || 'text', ...(f.type === 'checkbox' && { value: 'on' }), min: f.min, max: f.max })
      if (f.type !== 'select' && f.type !== 'checkbox') f.el.value = f.value ?? ''
      return f.box = f.type === 'checkbox' ? h('label', { class: 'ck' }, f.el, f.label) : h('label', {}, f.label, f.el)
    })
    const d = h('dialog', { onclose: () => { d.remove(); done(out) } }, h('form', { method: 'dialog', onsubmit: () => { out = vals() } }, h('h2', {}, title), note && h('p', {}, note), kids, h('div', { class: 'end' }, ok && h('button', { type: 'button', class: 'btn', onclick: () => d.close() }, 'Cancel'), h('button', { class: 'btn main' }, ok || 'Close'))))
    document.body.append(d); show(); d.showModal(); fields.find(f => f.el)?.el.focus()
  })
}

// MARK: Documents
const source = (bytes, password) => pdfjs.getDocument({ data: bytes.slice(), password, cMapUrl: base + 'cmaps/', cMapPacked: true, standardFontDataUrl: base + 'standard_fonts/', wasmUrl: base + 'wasm/', iccUrl: base + 'iccs/' })
async function unlockOpen(name, bytes) {
  for (let pw, wrong = false; ;) {
    try { const pdf = await source(bytes, pw).promise; return { pdf, pw } } catch (e) {
      if (e.name !== 'PasswordException') throw new Error(`${name} is damaged or is not a PDF.`)
      const v = await form(wrong ? 'That password did not work' : 'This PDF is locked', [{ k: 'pw', label: 'Password', type: 'password' }], 'Open', name); if (!v) return null
      pw = v.pw; wrong = true
    }
  }
}
export async function openBytes(name, bytes, path) {
  const o = await unlockOpen(name, bytes); if (!o) return
  const perms = await o.pdf.getPermissions(), d = { name, path, bytes, undo: [], redo: [], marks: [], dirty: !path, text: [] }
  if (perms || o.pw) {
    d.openPw = o.pw ?? ''; d.limited = !!perms && !new Set(perms).has(pdfjs.PermissionFlag.MODIFY_CONTENTS); d.locked = bytes
    d.bytes = await (await E.load(bytes, d.openPw)).save({ updateFieldAppearances: false, addDefaultPage: false }); d.pw = { user: d.openPw, owner: d.openPw }
  }
  o.pdf.loadingTask.destroy(); S.docs.push(d); go(d); await mount(d); if (path) call('recent', path)
  if (d.limited) toast('The owner limited this file. You can read and fill it; Remove Password unlocks editing.')
  return d
}
export const openPaths = safe(async paths => {
  const pics = paths.filter(p => !/\.pdf$/i.test(p))
  for (const p of paths.filter(p => /\.pdf$/i.test(p))) { const had = S.docs.find(d => d.path === p); if (had) { go(had); continue } const f = await call('read', p); await busy(() => openBytes(f.name, new Uint8Array(f.data), p)) }
  if (pics.length) await openBytes('Images.pdf', await E.combine(await readAll(pics)))
})
const readAll = async paths => { const out = []; for (const p of paths) { const f = await call('read', p); out.push({ name: f.name, data: new Uint8Array(f.data) }) } return out }
const pick = safe(async folder => openPaths(await call('pick', { kind: 'both', many: true, folder })))

/** Shows the document's current bytes. The new view is drawn behind the old one, so edits never flash. */
async function mount(d) {
  const old = d.view, pdf = await source(d.bytes).promise, eventBus = new V.EventBus(), linkService = new V.PDFLinkService({ eventBus, externalLinkTarget: 2 }), findController = new V.PDFFindController({ eventBus, linkService })
  await pdf.getPage(1)
  const box = h('div', { class: 'viewer', tabindex: '0' }, h('div', { class: 'pdfViewer' })); $('#views').prepend(box)
  const viewer = new V.PDFViewer({ container: box, viewer: box.firstChild, eventBus, linkService, findController, textLayerMode: 1, annotationMode: d.limited ? 1 : 2, annotationEditorMode: -1, imageResourcesPath: base + 'web/images/', maxCanvasPixels: 2 ** 25 })
  const view = { box, pdf, viewer, eventBus, linkService }, n = Math.min(old?.viewer.currentPageNumber ?? 1, pdf.numPages)
  const init = new Promise(ok => eventBus.on('pagesinit', ok, { once: true }))
  linkService.setViewer(viewer); viewer.setDocument(pdf); linkService.setDocument(pdf); await init
  viewer.currentScaleValue = old?.viewer.currentScaleValue ?? 'auto'
  if (old) {
    await Promise.race([viewer.pagesPromise, new Promise(r => setTimeout(r, 3000))])
    if (pdf.numPages === old.pdf.numPages) { box.scrollTop = old.box.scrollTop; box.scrollLeft = old.box.scrollLeft } else viewer.currentPageNumber = n
    for (let k = 0; k < 60 && viewer.getPageView(viewer.currentPageNumber - 1).renderingState !== 3; k++) await new Promise(r => setTimeout(r, 25))
  }
  d.view = view; d.sel = null; d.text = []; d.items = null
  pdf.annotationStorage.onSetModified = () => { if (!d.dirty) { d.dirty = true; drawTabs() } }
  eventBus.on('pagechanging', () => d === S.cur && drawRail()); eventBus.on('pagerendered', e => d.view === view && overlay(d, e.pageNumber - 1))
  eventBus.on('updatefindmatchescount', e => found(e.matchesCount)); eventBus.on('updatefindcontrolstate', e => found(e.matchesCount, e.state))
  box.classList.toggle('on', d === S.cur); if (old) { old.box.remove(); old.viewer.setDocument(null); old.pdf.loadingTask.destroy() }
  for (let i = 0; i < pdf.numPages; i++) if (viewer.getPageView(i)?.renderingState === 3) overlay(d, i)
  if (d === S.cur) { drawTabs(); drawRail(); drawBar(); drawRight(); if (!$('#grid').hidden) organize() }
  d.ready = readItems(d, view)
}
/** Every markup item in the file, read in the background. */
async function readItems(d, view) {
  const all = []
  for (let i = 0; i < view.pdf.numPages; i++) { if (d.view !== view) return; for (const a of await (await view.pdf.getPage(i + 1)).getAnnotations()) if (!['Link', 'Widget', 'Popup'].includes(a.subtype)) all.push({ id: a.id, i, type: a.subtype, rect: a.rect, words: a.contentsObj?.str ?? '', by: a.titleObj?.str ?? '', to: a.inReplyTo, color: a.color }) }
  if (d.view === view) { d.items = all; if (S.panel === 'comments' && d === S.cur) drawRight() }
}
function push(d, bytes) { d.undo.push(d.bytes); d.bytes = bytes; d.redo = []; d.dirty = true; while (d.undo.length > 40 || d.undo.reduce((n, b) => n + b.length, 0) > 4e8 && d.undo.length > 1) d.undo.shift() }
async function sync(d) { const s = d.view.pdf.annotationStorage; if (s.size && s.serializable.map) { const b = await d.view.pdf.saveDocument(); s.resetModified(); push(d, new Uint8Array(b)); return true } }
let chain = Promise.resolve()
const next = go => { const p = chain.then(() => busy(go)); chain = p.catch(() => {}); return p.catch(fail) }
/** Runs one change: load, change, save, show. ponytail: rewrites the whole file per change, write increments if huge files feel slow. */
export function edit(go) {
  const d = S.cur; if (!d) return
  if (d.limited) return toast('The owner limited changes to this file. Use Remove Password with the owner password.')
  return next(async () => { await sync(d); const lib = await E.load(d.bytes); if (await go(lib, d) === false) return; push(d, await E.finish(lib)); await mount(d); return true })
}
export const history = (from, to) => { const d = S.cur; return d && next(async () => { if (from === 'undo') await sync(d); if (!d[from].length) return; d[to].push(d.bytes); d.bytes = d[from].pop(); d.dirty = true; await mount(d) }) }
export const undo = () => history('undo', 'redo'), redo = () => history('redo', 'undo')
export async function output(d) { await chain; await sync(d); return d.pw?.user || d.pw?.owner ? E.protect(d.bytes, d.pw) : d.bytes }
export const save = safe(async (as, d = S.cur) => {
  if (!d) return; if (d.limited && !d.path) return
  const data = d.limited && !d.view.pdf.annotationStorage.size ? d.locked : await busy(() => output(d))
  if (d.path && !as) await call('save', { path: d.path, data }); else { const p = await call('saveAs', { name: stem(d), ext: 'pdf', data }); if (!p) return false; d.path = p; d.name = p.split(/[\\/]/).pop(); call('recent', p) }
  d.dirty = false; drawTabs(); toast('Saved'); return true
})
async function mayClose(d) {
  if (!d.dirty) return true; go(d)
  const n = await call('confirm', { message: `Save changes to ${d.name}?`, buttons: ['Save', "Don't save", 'Cancel'] }); return n === 1 || n === 0 && await save(false, d) === true
}
export const close = safe(async (d = S.cur) => { if (!d || !await mayClose(d)) return; await chain; hush(); d.view?.box.remove(); d.view?.pdf.loadingTask.destroy(); const k = S.docs.indexOf(d); S.docs.splice(k, 1); if (S.cur === d) go(S.docs[Math.min(k, S.docs.length - 1)] ?? null); else drawTabs() })
export function go(d) {
  if (d !== S.cur) { hush(); S.chat = d ? d.chat ??= [] : []; $('#grid').hidden = true } S.cur = d; document.body.classList.toggle('home', !d)
  for (const x of S.docs) x.view?.box.classList.toggle('on', x === d)
  drawTabs(); if (d) { drawBar(); drawLeft(); drawStrip(); drawRail(); drawRight() } else home()
}
const page = () => S.cur.view.viewer.currentPageNumber - 1, count = () => S.cur.view.pdf.numPages, goto = i => { S.cur.view.viewer.currentPageNumber = Math.max(1, Math.min(count(), i + 1)) }

// MARK: Reading pages
async function content(d, i) { return d.text[i] ??= (async () => { const c = await (await d.view.pdf.getPage(i + 1)).getTextContent(), lines = [{ s: '', size: 0 }]; for (const t of c.items) { const l = lines.at(-1); l.s += t.str; l.size = Math.max(l.size, t.height || 0); if (t.hasEOL) lines.push({ s: '', size: 0 }) } return lines.filter(l => l.s.trim()).map(l => ({ s: l.s, size: l.size || 11 })) })() }
export const pageLines = async d => { const out = []; for (let i = 0; i < d.view.pdf.numPages; i++) out.push(await content(d, i)); return out }
export async function render(d, i, scale, max = 5000) {
  const p = await d.view.pdf.getPage(i + 1), one = p.getViewport({ scale: 1 }), k = Math.min(scale, max / Math.max(one.width, one.height)), viewport = p.getViewport({ scale: k }), c = h('canvas', { width: Math.round(viewport.width), height: Math.round(viewport.height) })
  await p.render({ canvas: c, viewport, annotationMode: 3 }).promise; c.k = k; return c
}
const jpg = (c, q = .9) => new Promise(ok => c.toBlob(async b => ok(await blobBytes(b)), 'image/jpeg', q)), png = c => new Promise(ok => c.toBlob(async b => ok(await blobBytes(b))))

// MARK: Tools
const chosen = () => S.pages?.size && !$('#grid').hidden ? [...S.pages].sort((a, b) => a - b) : null
async function which(title, more = [], ok) {
  const v = await form(title, [...more, { k: 'on', label: 'Pages', type: 'select', value: 'all', options: [['all', 'All pages'], ['this', 'This page']] }], ok); if (!v) return
  return { ...v, list: v.on === 'all' ? Array.from({ length: count() }, (_, i) => i) : [page()] }
}
export async function ocr(d, lang = 'eng') {
  if (!window.Tesseract) await new Promise((ok, no) => document.head.append(h('script', { src: 'node_modules/tesseract.js/dist/tesseract.min.js', onload: ok, onerror: () => no(new Error('Text recognition is missing. Reinstall Foliwren.')) })))
  const at = p => new URL('node_modules/' + p, location.href).href, w = await Tesseract.createWorker(lang, 1, { workerPath: at('tesseract.js/dist/worker.min.js'), corePath: at('tesseract.js-core'), langPath: at('@tesseract.js-data/eng/4.0.0_best_int'), workerBlobURL: false, cacheMethod: 'none' }), found = {}
  try {
    for (let i = 0; i < d.view.pdf.numPages; i++) {
      if ((await content(d, i)).length) continue; toast(`Reading page ${i + 1} of ${d.view.pdf.numPages}`)
      const c = await render(d, i, 3), H = c.height / c.k, r = await w.recognize(c, {}, { blocks: true, text: false })
      const words = (r.data.blocks ?? []).flatMap(b => b.paragraphs.flatMap(p => p.lines.flatMap(l => l.words))).filter(x => x.confidence > 30); if (words.length) found[i] = words.map(x => ({ s: x.text, x: x.bbox.x0 / c.k, y: H - x.bbox.y1 / c.k, w: (x.bbox.x1 - x.bbox.x0) / c.k, h: (x.bbox.y1 - x.bbox.y0) / c.k }))
    }
  } finally { await w.terminate() } return found
}
export async function applyRedactions() {
  const d = S.cur, by = Object.groupBy(d.marks, m => m.i); d.marks = []
  const ok = await edit(async lib => {
    const out = {}; for (const [i, marks] of Object.entries(by)) { const c = await render(d, +i, 2.5), x = c.getContext('2d'), v = (await d.view.pdf.getPage(+i + 1)).getViewport({ scale: c.k }); x.fillStyle = '#000'; for (const m of marks) { const r = [...v.convertToViewportPoint(m.rect[0], m.rect[1]), ...v.convertToViewportPoint(m.rect[2], m.rect[3])]; x.fillRect(Math.floor(Math.min(r[0], r[2])) - 1, Math.floor(Math.min(r[1], r[3])) - 1, Math.ceil(Math.abs(r[2] - r[0])) + 2, Math.ceil(Math.abs(r[3] - r[1])) + 2) } out[i] = await jpg(c, .92) }
    await E.redact(lib, out)
  })
  if (ok) { d.undo = []; d.redo = []; drawBar(); setTool('select'); toast('Redacted for good. Those pages are now pictures; run Recognize Text to search them.') } else d.marks = Object.values(by).flat()
}
let speaking = false; const hush = () => { speaking = false; speechSynthesis.cancel() }
async function aloud() {
  if (speaking) return hush(); const d = S.cur; speaking = true; toast('Reading aloud. Choose Read Aloud again to stop.')
  for (let i = page(); speaking && i < d.view.pdf.numPages; i++) { const t = (await content(d, i)).map(l => l.s).join(' '); if (!t) continue; goto(i); for (const s of t.match(/[^.!?]{1,220}(?:[.!?]+|\s|$)/g) ?? []) { if (!speaking) return; await new Promise(ok => { const u = new SpeechSynthesisUtterance(s); u.onend = u.onerror = ok; speechSynthesis.speak(u) }) } } speaking = false
}
async function print() { const d = S.cur; await sync(d) && await mount(d); await busy(async () => { const urls = []; for (let i = 0; i < d.view.pdf.numPages; i++) { const u = URL.createObjectURL(new Blob([await jpg(await render(d, i, 2.2), .93)])); urls.push(u); const im = h('img', { src: u }); $('#print').append(im); await im.decode() } try { await call('print') } finally { $('#print').replaceChildren(); urls.forEach(URL.revokeObjectURL) } }) }
/** Asks for a signature: drawn, typed or a picture. */
function signature(kind) {
  return new Promise(done => {
    let how = 'Draw', out = null, down = false; const pad = h('canvas', { class: 'pad', width: 760, height: 300 }), x = pad.getContext('2d'), typed = h('input', { placeholder: kind === 'initials' ? 'Your initials' : 'Your name', style: 'width:100%' }), pic = h('button', { type: 'button', class: 'btn' }, 'Choose a picture'); x.lineWidth = 5; x.lineCap = x.lineJoin = 'round'; x.strokeStyle = x.fillStyle = '#14233c'; let last
    const pt = e => [e.offsetX * 760 / pad.clientWidth, e.offsetY * 300 / pad.clientHeight]
    pad.onpointerdown = e => { if (how !== 'Draw') return; pad.setPointerCapture(e.pointerId); down = true; last = pt(e) }; pad.onpointermove = e => { if (!down) return; const p = pt(e), m = [(last[0] + p[0]) / 2, (last[1] + p[1]) / 2]; x.beginPath(); x.moveTo(...last); x.quadraticCurveTo(...m, ...p); x.stroke(); last = p }; pad.onpointerup = () => { down = false }
    typed.oninput = () => { x.clearRect(0, 0, 760, 300); let s = 130; do x.font = `italic ${s}px "Segoe Script","Ink Free","Snell Roundhand",cursive`; while (x.measureText(typed.value).width > 700 && --s > 20); x.textBaseline = 'middle'; x.fillText(typed.value, 24, 150) }
    pic.onclick = safe(async () => { const [p] = await call('pick', { kind: 'image' }); if (!p) return; const im = await createImageBitmap(new Blob([(await call('read', p)).data])), k = Math.min(760 / im.width, 300 / im.height); x.clearRect(0, 0, 760, 300); x.drawImage(im, 0, 0, im.width * k, im.height * k) })
    const seg = h('div', { class: 'seg' }, ['Draw', 'Type', 'Picture'].map(t => h('button', { type: 'button', 'aria-pressed': String(t === how), onclick: e => { how = t; for (const b of seg.children) b.setAttribute('aria-pressed', b === e.target); x.clearRect(0, 0, 760, 300); typed.hidden = t !== 'Type'; pic.hidden = t !== 'Picture'; if (t === 'Type') typed.focus() } }, t)))
    typed.hidden = pic.hidden = true; const saved = S.info.settings[kind]
    const use = async () => { const d = x.getImageData(0, 0, 760, 300).data; let a = 760, b = 300, c = -1, e = -1; for (let i = 3, n = 0; i < d.length; i += 4, n++) if (d[i]) { const X = n % 760, Y = n / 760 | 0; a = Math.min(a, X); b = Math.min(b, Y); c = Math.max(c, X); e = Math.max(e, Y) } if (c < 0) return toast('Draw, type or choose a signature first.'); const t = h('canvas', { width: c - a + 9, height: e - b + 9 }); t.getContext('2d').drawImage(pad, 4 - a, 4 - b); out = await png(t); S.info.settings[kind] = t.toDataURL(); call('set', { [kind]: S.info.settings[kind] }); dlg.close() }
    const dlg = h('dialog', { onclose: () => { dlg.remove(); done(out) } }, h('h2', {}, kind === 'initials' ? 'Add initials' : 'Add signature'), seg, typed, pic, pad, h('p', {}, 'Stays on this PC. After this, click the page to place it.'), h('div', { class: 'end' }, saved && h('button', { class: 'btn', onclick: async () => { out = await blobBytes(await (await fetch(saved)).blob()); dlg.close() } }, 'Use last one'), h('button', { class: 'btn', onclick: () => x.clearRect(0, 0, 760, 300) }, 'Clear'), h('button', { class: 'btn main', onclick: use }, 'Use')))
    document.body.append(dlg); dlg.showModal()
  })
}
const place = (tool, what, msg) => { S.put = what; setTool(tool); toast(msg) }
const sign = kind => async () => { const p = await signature(kind); if (p) place('put', { png: p, w: kind === 'initials' ? 70 : 170 }, 'Click where it should go.') }
async function fileFor(d) { return d.path && !d.dirty ? d.path : call('temp', { name: d.name.replace(/(\.pdf)?$/i, '.pdf'), data: await output(d) }) }
const mail = (to, subject, body) => call('link', `mailto:${encodeURIComponent(to)}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(body)}`)
async function share(e) {
  const d = S.cur; menu(e?.currentTarget ?? $('#share'), [
    ['Copy file', 'copy', async () => { await call('copyFile', await fileFor(d)); toast('Copied. Paste it into an email, a chat or a cloud folder.') }],
    ['Email', 'mail', async () => { await call('copyFile', await fileFor(d)); await mail('', d.name, 'Here is the PDF.'); toast('The PDF is copied. Paste it into the email.') }],
    ['Show in folder', 'folder', async () => call('reveal', await fileFor(d))], ['Save a copy', 'save', () => save(true)], '-', ['Request signatures', 'signature', T.request[3]]])
}
const A = (title, ic, c, go, home) => [title, ic, c, go, home]
export const T = {
  comments: A('Add comments', 'message-square-text', 2, () => { panel('comments', true); setTool('note'); toast('Click the page to add a comment.') }),
  fill: A('Fill and sign', 'signature', 3, () => { S.mode = 'sign'; go(S.cur) }, 1),
  organize: A('Organize Pages', 'layout-grid', 2, () => organize(), 1),
  insert: A('Insert Files', 'file-plus-2', 0, async () => { const f = await readAll(await call('pick', { kind: 'both', many: true })); if (f.length) await edit(lib => E.insert(lib, page() + 1, f)) }),
  blank: A('Insert Blank Page', 'file-plus', 7, () => edit(lib => E.blank(lib, page() + 1))),
  extract: A('Extract Pages', 'file-output', 1, async () => { const list = chosen() ?? [page()], d = S.cur; await openBytes(`${stem(d)} pages.pdf`, await E.extract(d.bytes, list)) }),
  split: A('Split', 'scissors', 4, async () => { const d = S.cur, v = await form('Split into files', [{ k: 'n', label: 'Pages in each file', type: 'number', value: '1', min: '1' }], 'Split'); if (!v) return; const n = Math.max(1, +v.n | 0), out = []; await sync(d); await busy(async () => { for (let i = 0; i < d.view.pdf.numPages; i += n) out.push({ name: `${stem(d)} ${out.length + 1}.pdf`, data: await E.extract(d.bytes, Array.from({ length: Math.min(n, d.view.pdf.numPages - i) }, (_, k) => i + k)) }) }); const k = await call('saveMany', out); if (k) toast(`Saved ${k} files`) }),
  crop: A('Crop', 'crop', 6, () => { setTool('crop'); toast('Drag over the part to keep.') }),
  ocr: A('Recognize Text (OCR)', 'scan-text', 1, async () => { let n = 0; const ok = await edit(async (lib, d) => { const f = await ocr(d); n = Object.keys(f).length; if (!n) return false; await E.ocr(lib, f) }); toast(ok ? `Text added to ${n} page${n > 1 ? 's' : ''}. You can now search and copy it.` : 'No scanned pages with English text were found.') }, 1),
  redact: A('Redact', 'square', 5, () => { setTool('redact'); toast('Drag over what must go, then choose Apply.') }),
  password: A('Add Password', 'lock', 6, async () => {
    const v = await form('Protect with a password', [{ k: 'user', label: 'Password to open', type: 'password' }, { k: 'limit', label: 'Also stop others from editing', type: 'checkbox' }, { k: 'owner', label: 'Owner password, needed to edit', type: 'password', when: v => v.limit }], 'Protect', 'There is no way to recover a lost password.'); if (!v) return
    if (!v.user && !v.limit) return toast('Type a password first.'); if (v.limit && (!v.owner || v.owner === v.user)) return toast('The owner password must be set, and differ from the one to open.')
    const d = S.cur; if (d.limited) return toast('Unlock this file first.'); d.pw = { user: v.user, owner: v.limit ? v.owner : v.user, limited: v.limit }; d.dirty = true; drawTabs(); toast('Protected when you save.') }),
  unlock: A('Remove Password', 'lock-open', 2, async () => {
    const d = S.cur; if (!d.pw) return toast('This file has no password.')
    if (d.limited) { const v = await form('Unlock editing', [{ k: 'pw', label: 'Owner password', type: 'password' }], 'Unlock'); if (!v) return; try { if (!v.pw || v.pw === d.openPw) throw 0; await E.load(d.locked, v.pw) } catch { return toast('That is not the owner password.') } d.limited = false; await next(() => mount(d)) }
    d.pw = null; d.dirty = true; drawTabs(); toast('Password removed. Save to keep it that way.') }),
  flatten: A('Flatten Markup', 'layers', 3, async () => { if (await edit(E.flatten)) toast('Markup and form answers are now part of the page.') }),
  word: A('Export to Word', 'file-text', 1, async () => { const d = S.cur, p = await busy(() => pageLines(d)); if (!p.flat().length) return toast('No text here. Run Recognize Text first.'); if (await call('saveAs', { name: stem(d), ext: 'docx', data: E.docx(p) })) toast('Saved') }, 1),
  text: A('Export to Text', 'type', 2, async () => { const d = S.cur, p = await busy(() => pageLines(d)); if (await call('saveAs', { name: stem(d), ext: 'txt', data: new TextEncoder().encode(p.map(l => l.map(x => x.s).join('\r\n')).join('\r\n\r\n')) })) toast('Saved') }),
  images: A('Export to Images', 'image', 1, async () => { const d = S.cur, out = []; await busy(async () => { for (let i = 0; i < d.view.pdf.numPages; i++) out.push({ name: `${stem(d)} ${i + 1}.png`, data: await png(await render(d, i, 2)) }) }); const n = await call('saveMany', out); if (n) toast(`Saved ${n} images`) }),
  compress: A('Compress', 'shrink', 0, async () => { const d = S.cur, a = d.bytes.length; if (await edit(E.compress)) { if (d.bytes.length > a * .97) { await undo(); d.redo = []; toast('This file is already small.') } else toast(`${mb(a)} is now ${mb(d.bytes.length)}. Undo brings back full quality.`) } }, 1),
  combine: A('Combine Files', 'combine', 4, async () => { const f = await readAll(await call('pick', { kind: 'both', many: true })); if (f.length) await busy(async () => openBytes('Combined.pdf', await E.combine(f))) }, 1),
  aloud: A('Read Aloud', 'volume-2', 4, aloud),
  type: A('Add Text', 'type', 1, () => setTool('text')),
  image: A('Add Image', 'image', 2, async () => { const [p] = await call('pick', { kind: 'image' }); if (p) place('put', { png: new Uint8Array((await call('read', p)).data) }, 'Click where the picture should go.') }),
  link: A('Add Link', 'link', 1, () => { setTool('link'); toast('Drag over the area to link.') }),
  stamp: A('Add Stamp', 'stamp', 5, async () => { const v = await form('Add a stamp', [{ k: 'w', label: 'Words', value: 'APPROVED' }, { k: 'c', label: 'Color', type: 'select', value: '#2d9146', options: [['#2d9146', 'Green'], ['#c4353a', 'Red'], ['#2f66d0', 'Blue']] }], 'Place'); if (v?.w) place('put', { words: v.w, c: v.c }, 'Click where the stamp should go.') }),
  header: A('Header and Footer', 'hash', 7, async () => { const v = await form('Header and footer', [{ k: 'header', label: 'Header', hint: 'Optional' }, { k: 'footer', label: 'Footer', value: 'Page {n} of {total}' }], 'Add', '{n} is the page number, {total} the page count.'); if (v && (v.header || v.footer)) await edit(lib => E.pageText(lib, v)) }),
  mark: A('Watermark', 'file-text', 3, async () => { const v = await form('Watermark', [{ k: 'mark', label: 'Words', value: 'DRAFT' }], 'Add'); if (v?.mark) await edit(lib => E.pageText(lib, v)) }),
  sign: A('Add Signature', 'signature', 3, sign('signature')), initials: A('Add Initials', 'pen-line', 3, sign('initials')),
  date: A('Add Date', 'hash', 7, () => place('put', { text: new Date().toLocaleDateString() }, 'Click where the date should go.')),
  check: A('Add Check Mark', 'check', 2, () => setTool('check')), cross: A('Add Cross', 'x', 5, () => setTool('cross')), dot: A('Add Dot', 'circle', 1, () => setTool('dot')),
  request: A('Request Signatures', 'mail', 0, async () => { const d = S.cur, v = await form('Request signatures', [{ k: 'to', label: 'Email addresses', hint: 'Separate with commas' }, { k: 'msg', label: 'Message', type: 'textarea', value: `Please sign ${d.name} and send it back. In Foliwren (free), open it and choose E-Sign.` }], 'Write email', 'Opens your own email app. Foliwren has no server and does not track replies.'); if (!v?.to) return; await call('copyFile', await fileFor(d)); await mail(v.to.split(/[,;\s]+/).filter(Boolean).join(','), `Signature needed: ${d.name}`, v.msg); toast('The PDF is copied. Paste it into the email.') })
}
const PANELS = {
  all: ['All tools', ['@edit', '@convert', 'comments', 'fill'], 'Pages', ['organize', 'insert', 'split', 'ocr', 'crop'], 'Protect', ['redact', 'password', 'unlock', 'flatten'], 'Export', ['word', 'text', 'images', 'compress', 'aloud'], 'Add', ['stamp', 'image', 'link', 'header', 'mark']],
  edit: ['Edit', ['type', 'image', 'link', 'crop'], 'Page design', ['header', 'mark', 'stamp'], 'Pages', ['organize', 'insert', 'blank', 'extract']],
  convert: ['Convert', ['word', 'text', 'images'], 'Make a PDF', ['combine', 'compress', 'split'], 'Scans', ['ocr']],
  sign: ['E-Sign', ['sign', 'initials', 'date', 'type'], 'Fill a paper form', ['check', 'cross', 'dot'], 'From others', ['request']]
}
const run = id => { if (id[0] === '@') { S.mode = id.slice(1); drawBar(); drawLeft(); return } if (!S.cur && !['combine'].includes(id)) return pick().then(() => S.cur && safe(T[id][3])()); return safe(T[id][3])() }

// MARK: Chrome
function drawTabs() {
  $('#tabs').replaceChildren(h('button', { class: 'tab', 'aria-selected': String(!S.cur), onclick: () => go(null) }, icon('house'), 'Home'),
    ...S.docs.map(d => h('div', { class: 'tabwrap' }, h('button', { class: 'tab' + (d.dirty ? ' dirty' : ''), 'aria-selected': String(d === S.cur), title: d.path ?? d.name, onclick: () => go(d), onauxclick: e => e.button === 1 && close(d) }, h('span', {}, d.name)), h('button', { class: 'x', 'aria-label': 'Close ' + d.name, title: 'Close (Ctrl+W)', onclick: () => close(d) }, icon('x')))),
    h('button', { class: 'tab', onclick: e => menu(e.currentTarget, [['Open', 'folder-open', () => pick()], ['Blank PDF', 'file-plus', async () => openBytes('Untitled.pdf', await E.blankDoc())], ['Combine files', 'combine', T.combine[3]]]) }, icon('plus'), h('span', {}, 'Create')), h('i', { class: 'grow' }),
    ib('circle-question-mark', 'Help', e => menu(e.currentTarget, [['Quick tour', 'sparkles', tour], ['Shortcuts', 'hash', keys], ['Common questions', 'book-open', () => call('link', 'https://tapariapurv.github.io/Foliwren/#faq')], ['Report a problem', 'message-square-text', () => call('link', 'https://github.com/tapariapurv/Foliwren/issues')]])), ib('settings', 'Settings', safe(settings)))
}
let query = ''
function drawBar() {
  const d = S.cur, m = (id, t, ic) => h('button', { class: 'mode', 'aria-pressed': String(S.mode === id), onclick: () => { S.mode = S.mode === id ? null : id; drawBar(); drawLeft(true) } }, ic && icon(ic), t)
  const box = h('input', { id: 'find', placeholder: 'Find text or tools', 'aria-label': 'Find text or tools', value: query, oninput: () => { query = box.value; hits() }, onkeydown: e => { if (e.key === 'Enter') { find(e.shiftKey); e.preventDefault() } if (e.key === 'Escape') { box.value = query = ''; find(); box.blur(); $('.hits')?.remove() } }, onblur: () => setTimeout(() => $('.hits')?.remove(), 150) }); box.value = query
  const hits = () => { $('.hits')?.remove(); const q = query.toLowerCase().trim(); if (!q) return; const r = box.getBoundingClientRect(), found = Object.entries(T).filter(([, t]) => t[0].toLowerCase().includes(q)).slice(0, 6); $('#bar').append(h('div', { class: 'menu hits', style: `left:${r.left}px;top:${r.bottom + 5}px;width:${r.width}px` }, h('button', { class: 'row', onclick: () => find() }, icon('search'), `Find "${query}"`), found.map(([id, t]) => h('button', { class: 'row', onclick: () => { query = box.value = ''; run(id) } }, icon(t[1], 'c' + t[2]), t[0])))) }
  $('#bar').replaceChildren(m('all', 'All tools', 'layout-grid'), m('edit', 'Edit'), m('convert', 'Convert'), m('sign', 'E-Sign'), h('i', { class: 'grow' }), h('div', { class: 'find' }, icon('search'), box, h('small', { id: 'hits' })),
    ib('undo-2', 'Undo (Ctrl+Z)', undo, { disabled: !d?.undo.length }), ib('redo-2', 'Redo (Ctrl+Y)', redo, { disabled: !d?.redo.length }), ib('save', 'Save (Ctrl+S)', () => save()), ib('printer', 'Print (Ctrl+P)', safe(print)),
    h('button', { id: 'share', class: 'btn dark', onclick: safe(share) }, 'Share'), h('button', { class: 'btn ai', onclick: () => panel('ask') }, icon('sparkles'), 'Ask AI'))
}
function find(back) { $('.hits')?.remove(); const v = S.cur?.view; if (v) v.eventBus.dispatch('find', { source: window, type: v.q === query ? 'again' : '', query, caseSensitive: false, entireWord: false, highlightAll: true, findPrevious: !!back, matchDiacritics: false }), v.q = query }
function found(c, state) { const el = $('#hits'); if (el) el.textContent = !query ? '' : c?.total ? `${c.current || 1}/${c.total}` : state === 1 ? 'None' : '' }
function drawLeft(move) {
  const el = $('#left'), p = PANELS[S.mode]; el.hidden = !p; if (!p) return; el.classList.toggle('in', !!move)
  const row = id => { const t = id === '@edit' ? ['Edit a PDF', 'pencil', 0] : id === '@convert' ? ['Convert a PDF', 'refresh-cw', 1] : T[id]; return h('button', { class: 'row', onclick: () => run(id) }, icon(t[1], 'c' + t[2]), t[0]) }
  el.replaceChildren(h('header', {}, h('h2', {}, p[0]), ib('x', 'Close panel', () => { S.mode = null; drawBar(); drawLeft() })), ...p.slice(1).flatMap(x => Array.isArray(x) ? x.map(row) : [h('h3', {}, x)]), h('br')); el.scrollTop = 0
}
const GROUPS = { mark: [['highlight', 'Highlight', 'highlighter'], ['underline', 'Underline', 'underline'], ['strike', 'Strike out', 'strikethrough']], draw: [['pen', 'Draw', 'pencil'], ['line', 'Line', 'minus'], ['arrow', 'Arrow', 'move-up-right'], ['rect', 'Rectangle', 'square'], ['ellipse', 'Ellipse', 'circle']] }, last = { mark: 'highlight', draw: 'pen' }
const COLORS = ['#fac83a', '#5fc378', '#6fa8f7', '#ec7dbd', '#c4353a', '#232225']
function drawStrip() {
  const one = (id, t, ic, more) => ib(ic, t, () => setTool(id), { 'aria-pressed': String(S.tool === id), ...more })
  const many = g => { const x = GROUPS[g].find(y => y[0] === last[g]), b = one(x[0], x[1] + ' (right-click for more)', x[2], { class: 'ib more' }); const open = () => menu(b, GROUPS[g].map(y => [y[1], y[2], () => { last[g] = y[0]; setTool(y[0]) }])); b.addEventListener('contextmenu', e => { e.preventDefault(); open() }); b.addEventListener('click', () => S.tool === x[0] && b.dataset.on && open()); if (S.tool === x[0]) b.dataset.on = 1; return b }
  const style = h('button', { class: 'ib', title: 'Color and size', 'aria-label': 'Color and size', onclick: e => { const w = h('input', { type: 'range', min: '1', max: '12' }), s = h('input', { type: 'range', min: '8', max: '48' }); w.value = S.width; s.value = S.size; w.oninput = () => { S.width = +w.value }; s.oninput = () => { S.size = +s.value }; menu(e.currentTarget, [h('div', { class: 'cols' }, COLORS.map(c => h('button', { class: 'dot', style: '--c:' + c, 'aria-label': 'Color ' + c, onclick: ev => { S.color = c; ev.target.closest('.menu').remove(); drawStrip() } }))), h('label', { class: 'cols' }, 'Line', w), h('label', { class: 'cols' }, 'Text', s)]) } }, h('span', { class: 'dot', style: '--c:' + S.color }))
  $('#strip').replaceChildren(one('select', 'Select (V)', 'mouse-pointer-2'), one('note', 'Comment (C)', 'message-square-text'), many('mark'), many('draw'), one('text', 'Text (T)', 'type'), one('eraser', 'Eraser (E)', 'eraser'), h('hr'), style, ib('signature', 'Sign', () => run('sign')))
}
export function setTool(t) {
  S.tool = t; const c = $('#views').classList; c.toggle('drawing', !['select', 'highlight', 'underline', 'strike', 'eraser'].includes(t)); c.toggle('marking', ['highlight', 'underline', 'strike'].includes(t)); c.toggle('erasing', t === 'eraser')
  if (S.cur?.sel) { const i = S.cur.sel.i; S.cur.sel = null; overlay(S.cur, i) } drawStrip(); applyButton(); if (c.contains('marking') && !getSelection().isCollapsed) markSelection()
}
function applyButton() { $('#apply')?.remove(); if (S.cur?.marks.length) $('#stage').append(h('button', { id: 'apply', class: 'btn main', onclick: safe(async () => { const n = S.cur.marks.length; if (await call('confirm', { message: `Remove ${n} marked area${n > 1 ? 's' : ''} for good?`, detail: 'This cannot be undone.', buttons: ['Redact', 'Cancel'] }) === 0) await applyRedactions(); applyButton() }) }, 'Apply redactions')) }
export function panel(p, keep) { S.panel = S.panel === p && !keep ? null : p; drawRail(); drawRight(true) }
function drawRail() {
  const v = S.cur?.view?.viewer; if (!v) return $('#rail').replaceChildren(); const p = (id, t, ic) => ib(ic, t, () => panel(id), { 'aria-pressed': String(S.panel === id) }), n = h('input', { 'aria-label': 'Page number', onchange: () => goto(n.value - 1 || 0), onfocus: () => n.select() }); n.value = v.currentPageNumber
  $('#rail').replaceChildren(p('ask', 'Ask AI', 'sparkles'), p('comments', 'Comments', 'message-square-text'), p('marks', 'Bookmarks', 'bookmark'), p('pages', 'Pages', 'files'), h('i', { class: 'grow' }), n, h('small', {}, count()), ib('chevron-up', 'Previous page', () => goto(page() - 1)), ib('chevron-down', 'Next page', () => goto(page() + 1)), h('hr'),
    ib('rotate-cw', 'Rotate page', () => { const i = page(); edit(lib => E.rotate(lib, [i])) }), ib('expand', 'Fit page (Ctrl+0)', fit), ib('zoom-in', 'Zoom in (Ctrl++)', () => v.increaseScale()), ib('zoom-out', 'Zoom out (Ctrl+-)', () => v.decreaseScale()),
    ib('book-open', 'Page layout', e => menu(e.currentTarget, [['One page wide', 'file-text', () => { v.spreadMode = 0; v.scrollMode = 0 }], ['Two pages', 'book-open', () => { v.spreadMode = 1; v.scrollMode = 0; v.currentScaleValue = 'page-width' }], ['One page at a time', 'file', () => { v.spreadMode = 0; v.scrollMode = 3; fit() }]])))
  for (const t of document.querySelectorAll('#right .th')) t.setAttribute('aria-selected', String(+t.dataset.i === page()))
}
new ResizeObserver(() => { const v = S.cur?.view?.viewer; if (v && isNaN(v.currentScaleValue)) v.currentScaleValue = v.currentScaleValue }).observe($('#views'))
const fit = () => { S.cur.view.viewer.currentScaleValue = 'page-fit' }
function drawRight(move) {
  const el = $('#right'); el.hidden = !S.panel || !S.cur?.view; el.classList.toggle('in', !!move); if (el.hidden) return el.replaceChildren()
  const head = (t, ...more) => h('header', {}, h('h2', {}, t), h('span', {}, ...more, ib('x', 'Close panel', () => panel(S.panel)))); ({ ask: drawAsk, comments: drawComments, marks: drawMarks, pages: drawPages })[S.panel](el, head)
}
function drawComments(el, head) {
  const d = S.cur, all = d.items ?? [], roots = all.filter(a => !a.to && (a.type === 'Text' || a.words && !['FreeText', 'Stamp'].includes(a.type)))
  const card = (a, inner) => h('div', { class: 'card', onclick: e => { if (!inner && !e.target.closest('button')) { goto(a.i); d.sel = a; overlay(d, a.i) } } }, h('div', { class: 'top' }, h('span', { class: 'dot', style: `--c:${a.color ? `rgb(${[...a.color].join()})` : '#fac83a'};width:10px;height:10px` }), h('b', {}, a.by || 'Someone'), h('small', {}, inner ? '' : `Page ${a.i + 1}`), ib('ellipsis', 'More', e => menu(e.currentTarget, [
    ...(inner ? [] : [['Reply', 'message-square-text', async () => { const v = await form('Reply', [{ k: 'w', label: a.words.slice(0, 80) || 'Reply', type: 'textarea' }], 'Reply'); if (v?.w.trim()) edit(lib => E.reply(lib, a.i, a.id, v.w.trim(), me())) }]]),
    ['Edit', 'pencil', async () => { const v = await form('Edit comment', [{ k: 'w', label: 'Comment', type: 'textarea', value: a.words }], 'Save'); if (v?.w.trim()) edit(lib => E.setWords(lib, a.id, v.w.trim())) }], ['Delete', 'trash-2', () => edit(lib => E.removeAnnot(lib, a.i, a.id))]]))), h('p', {}, a.words), all.filter(r => r.to === a.id).map(r => card(r, true)))
  const box = h('textarea', { rows: 1, placeholder: 'Add a comment to this page', 'aria-label': 'Add a comment', onkeydown: e => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); post() } } }), post = () => { const w = box.value.trim(), i = page(); if (w) { box.value = ''; edit(lib => { const u = E.upright(lib.getPage(i)).m, s = E.upright(lib.getPage(i)), X = s.w - 40, Y = s.h - 18; E.note(lib, i, [u[0] * X + u[2] * Y + u[4], u[1] * X + u[3] * Y + u[5]], w, me()) }) } }
  el.replaceChildren(head('Comments'), ...(roots.length ? roots.map(a => card(a)) : [h('p', { class: 'empty' }, d.items ? 'No comments yet.' : 'Reading comments…')]), h('div', { class: 'foot' }, box, h('button', { class: 'btn main', onclick: post }, 'Post')))
}
async function drawMarks(el, head) {
  const d = S.cur, view = d.view, tree = await view.pdf.getOutline() ?? []; if (S.panel !== 'marks' || d !== S.cur || d.view !== view) return
  const rows = (list, path) => list.flatMap((b, k) => { const p = [...path, k]; return [h('div', { style: `display:flex;padding-left:${path.length * 14}px` }, h('button', { class: 'row', style: 'flex:1;margin-right:0;min-width:0', onclick: () => b.dest && view.linkService.goToDestination(b.dest) }, icon('bookmark', 'c7'), b.title), ib('ellipsis', 'More', e => menu(e.currentTarget, [['Rename', 'pencil', async () => { const v = await form('Rename bookmark', [{ k: 't', label: 'Name', value: b.title }], 'Rename'); if (v?.t) edit(lib => E.renameBookmark(lib, p, v.t)) }], ['Delete', 'trash-2', () => edit(lib => E.removeBookmark(lib, p))]]))), ...rows(b.items, p)] })
  el.replaceChildren(head('Bookmarks', ib('plus', 'Bookmark this page', safe(async () => { const i = page(), v = await form('New bookmark', [{ k: 't', label: 'Name', value: `Page ${i + 1}` }], 'Add'); if (v?.t) edit(lib => E.addBookmark(lib, v.t, i)) }))), ...(tree.length ? rows(tree, []) : [h('p', { class: 'empty' }, 'No bookmarks yet. Use + to mark this page.')]))
}
function thumbs(width, on) {
  const d = S.cur, see = new IntersectionObserver(es => { for (const e of es) if (e.isIntersecting) { see.unobserve(e.target); render(d, +e.target.dataset.i, 1, width * 2.2).then(c => { c.style.width = Math.min(width, width * c.width / c.height) + 'px'; e.target.firstChild.replaceWith(c) }).catch(() => {}) } }, { rootMargin: '300px' })
  return h('div', { class: 'thumbs', role: 'listbox', 'aria-label': 'Pages' }, Array.from({ length: count() }, (_, i) => { const t = h('button', { class: 'th', role: 'option', 'data-i': String(i), ...on(i) }, h('canvas', { width, height: Math.round(width * 1.3), style: `width:${Math.round(width * .75)}px` }), String(i + 1)); see.observe(t); return t }))
}
function drawPages(el, head) { el.replaceChildren(head('Pages', ib('layout-grid', 'Organize pages', () => organize())), thumbs(190, i => ({ 'aria-selected': String(i === page()), onclick: () => goto(i) }))) }
export function organize() {
  const g = $('#grid'), first = g.hidden; g.hidden = false; const pages = S.pages = new Set(first ? [page()] : [...S.pages].filter(i => i < count())), top = g.scrollTop; let anchor = [...pages][0] ?? 0, drag
  const act = (t, ic, go) => h('button', { class: 'lb', onclick: safe(async () => { if (!pages.size) return toast('Choose a page first.'); await go([...pages].sort((a, b) => a - b)) }) }, icon(ic), t), paint = () => { for (const t of g.querySelectorAll('.th')) t.setAttribute('aria-selected', String(pages.has(+t.dataset.i))) }
  const at = l => Math.max(...l) + 1, list = thumbs(200, i => ({
    'aria-selected': String(pages.has(i)), draggable: true, onclick: e => { if (e.shiftKey) for (let k = Math.min(anchor, i); k <= Math.max(anchor, i); k++) pages.add(k); else if (e.ctrlKey || e.metaKey) pages.has(i) ? pages.delete(i) : pages.add(i); else { pages.clear(); pages.add(i) } anchor = i; paint() }, ondblclick: () => { g.hidden = true; goto(i) },
    ondragstart: () => { drag = true; if (!pages.has(i)) { pages.clear(); pages.add(i); paint() } }, ondragover: e => { if (drag) { e.preventDefault(); e.stopPropagation(); g.querySelector('.before')?.classList.remove('before'); e.currentTarget.classList.add('before') } }, ondragend: () => { drag = false; g.querySelector('.before')?.classList.remove('before') },
    ondrop: e => { if (!drag) return; e.preventDefault(); e.stopPropagation(); const l = [...pages]; if (!l.includes(i)) edit(lib => { E.move(lib, l, i) }).then(() => { S.pages.clear(); organize() }) }
  }))
  g.replaceChildren(h('div', { class: 'head' }, h('h2', { style: 'margin-right:10px' }, 'Organize Pages'), act('Rotate', 'rotate-cw', l => edit(lib => E.rotate(lib, l))), act('Delete', 'trash-2', l => { edit(lib => E.remove(lib, l)); pages.clear() }), act('Extract', 'file-output', T.extract[3]), act('Insert files', 'file-plus-2', async l => { const f = await readAll(await call('pick', { kind: 'both', many: true })); if (f.length) edit(lib => E.insert(lib, at(l), f)) }), act('Blank page', 'file-plus', l => edit(lib => E.blank(lib, at(l)))), act('Move earlier', 'chevron-up', l => l[0] > 0 && edit(lib => E.move(lib, l, l[0] - 1)).then(() => { S.pages = new Set(l.map((_, k) => l[0] - 1 + k)); organize() })), act('Move later', 'chevron-down', l => at(l) < count() && edit(lib => E.move(lib, l, at(l) + 1)).then(() => { const s = at(l) + 1 - l.length; S.pages = new Set(l.map((_, k) => s + k)); organize() })), h('i', { class: 'grow' }), h('button', { class: 'btn main', onclick: () => { g.hidden = true } }, 'Done')), list); g.scrollTop = top
}

// MARK: Drawing on pages
const spot = e => { const el = document.elementsFromPoint(e.clientX, e.clientY).find(x => x.classList.contains('page')); if (!el) return; const i = el.dataset.pageNumber - 1, v = S.cur.view.viewer.getPageView(i), r = el.getBoundingClientRect(), x = e.clientX - r.left - el.clientLeft, y = e.clientY - r.top - el.clientTop; return { i, el, v, x, y, p: v.viewport.convertToPdfPoint(x, y) } }
const norm = r => [Math.min(r[0], r[2]), Math.min(r[1], r[3]), Math.max(r[0], r[2]), Math.max(r[1], r[3])], toPdf = (v, a, b, c, d) => norm([...v.viewport.convertToPdfPoint(a, b), ...v.viewport.convertToPdfPoint(c, d)]), toCss = (v, r) => norm([...v.viewport.convertToViewportPoint(r[0], r[1]), ...v.viewport.convertToViewportPoint(r[2], r[3])])
const boxStyle = r => `left:${r[0]}px;top:${r[1]}px;width:${r[2] - r[0]}px;height:${r[3] - r[1]}px`
/** Marks and the selected item, redrawn whenever a page is. */
function overlay(d, i) {
  const v = d.view.viewer.getPageView(i); if (!v) return; v.div.querySelectorAll('.mark,.sel').forEach(x => x.remove())
  d.marks.filter(m => m.i === i).forEach(m => v.div.append(h('div', { class: 'mark', style: boxStyle(toCss(v, m.rect)) })))
  const s = d.sel; if (!s || s.i !== i) return
  let r = toCss(v, s.rect); const fixed = /Highlight|Underline|StrikeOut|Squiggly/.test(s.type) || d.limited, grip = h('i', { hidden: fixed || s.type === 'Text' }), el = h('div', { class: 'sel', style: boxStyle(r) }, ib('trash-2', 'Delete', () => edit(lib => E.removeAnnot(lib, i, s.id))), grip)
  el.onpointerdown = e => { if (fixed || e.target.closest('button')) return; e.stopPropagation(); e.preventDefault(); el.setPointerCapture(e.pointerId); const size = e.target === grip, a = [e.clientX, e.clientY], r0 = r, keep = s.type === 'Stamp' && (r[2] - r[0]) / (r[3] - r[1])
    el.onpointermove = m => { const x = m.clientX - a[0], y = m.clientY - a[1]; if (size) { const w = Math.max(8, r0[2] - r0[0] + x); r = [r0[0], r0[1], r0[0] + w, r0[1] + (keep ? w / keep : Math.max(8, r0[3] - r0[1] + y))] } else r = [r0[0] + x, r0[1] + y, r0[2] + x, r0[3] + y]; el.style.cssText = boxStyle(r) }
    el.onpointerup = () => { el.onpointermove = el.onpointerup = null; if (r === r0) return; const to = toPdf(v, ...r); edit(lib => E.setRect(lib, s.id, to)) } }
  v.div.append(el)
}
function typeAt(s, note, done) {
  const k = s.v.viewport.scale, t = h('textarea', { class: 'typing' + (note ? ' note' : ''), placeholder: note ? 'Comment' : '', style: `left:${s.x}px;top:${s.y}px;font-size:${S.size * k}px` }); let over
  const end = ok => { if (over) return; over = true; const w = t.value.trimEnd(); t.remove(); if (ok && w.trim()) done(w) }
  t.onblur = () => end(true); t.onkeydown = e => { e.stopPropagation(); if (e.key === 'Escape') end(false); if (e.key === 'Enter' && (note ? !e.shiftKey : e.ctrlKey || e.metaKey)) { e.preventDefault(); end(true) } }; s.el.append(t); setTimeout(() => t.focus())
}
/** Writes text; letters outside Latin become a picture, since the built-in PDF font has none. */
export async function write(lib, i, p, words, size = S.size, color = ink()) {
  if (await E.text(lib, i, p, words, size, rgb(color), me())) return
  const c = h('canvas'), x = c.getContext('2d'), font = `${size * 4}px "Segoe UI",sans-serif`, lines = words.split('\n'); x.font = font; c.width = Math.max(...lines.map(l => x.measureText(l).width)) + 16; c.height = lines.length * size * 5 + 8; x.font = font; x.fillStyle = color; x.textBaseline = 'top'; lines.forEach((l, k) => x.fillText(l, 8, 4 + k * size * 5)); await E.picture(lib, i, await png(c), { at: p, w: c.width / 4, h: c.height / 4, words }, me())
}
const ink = () => S.color === '#fac83a' ? '#232225' : S.color
function markSelection() {
  const sel = getSelection(), type = { highlight: 'Highlight', underline: 'Underline', strike: 'StrikeOut' }[S.tool]; if (!type || sel.isCollapsed) return; const range = sel.getRangeAt(0), by = {}, w = document.createTreeWalker(range.commonAncestorContainer.nodeType === 3 ? range.commonAncestorContainer.parentNode : range.commonAncestorContainer, 4)
  while (w.nextNode()) { const n = w.currentNode, pg = n.parentElement.closest('.textLayer')?.closest('.page'); if (!pg || !range.intersectsNode(n) || !n.data.trim()) continue; const r = document.createRange(); r.selectNodeContents(n); if (n === range.startContainer) r.setStart(n, range.startOffset); if (n === range.endContainer) r.setEnd(n, range.endOffset)
    const i = pg.dataset.pageNumber - 1, v = S.cur.view.viewer.getPageView(i), o = pg.getBoundingClientRect(); for (const c of r.getClientRects()) { if (c.width < 1) continue; const a = [c.left - o.left - pg.clientLeft, c.top - o.top - pg.clientTop, c.right - o.left - pg.clientLeft, c.bottom - o.top - pg.clientTop], l = (by[i] ??= []).at(-1); if (l && Math.abs(l[1] - a[1]) < (a[3] - a[1]) * .4 && a[0] - l[2] < (a[3] - a[1]) && a[0] > l[0]) { l[2] = a[2]; l[1] = Math.min(l[1], a[1]); l[3] = Math.max(l[3], a[3]) } else by[i].push(a) } }
  const jobs = Object.entries(by).map(([i, rs]) => [+i, rs.map(r => toPdf(S.cur.view.viewer.getPageView(+i), ...r))]), color = rgb(type === 'Highlight' ? S.color : S.color === '#fac83a' ? '#c4353a' : S.color), words = undefined; sel.removeAllRanges(); if (jobs.length) return edit(lib => { for (const [i, r] of jobs) E.markup(lib, i, type, r, color, { author: me(), text: words }) })
}
const hit = s => (S.cur.items ?? []).findLast(a => a.i === s.i && !a.to && s.p[0] >= a.rect[0] - 2 && s.p[0] <= a.rect[2] + 2 && s.p[1] >= a.rect[1] - 2 && s.p[1] <= a.rect[3] + 2)
$('#views').addEventListener('pointerdown', e => {
  if (e.button || e.target.closest('.sel,.typing') || !S.cur?.view) return; const s = spot(e), d = S.cur, t = S.tool; if (!s) return
  if (t === 'select') { if (d.sel) { const i = d.sel.i; d.sel = null; overlay(d, i) } if (e.target.closest('a,input,select,textarea,button')) return; const a = hit(s); if (!a) return; const soft = /Highlight|Underline|StrikeOut/.test(a.type); const pickIt = () => { d.sel = a; overlay(d, a.i) }; if (soft) addEventListener('pointerup', u => { if (Math.hypot(u.clientX - e.clientX, u.clientY - e.clientY) < 3) pickIt() }, { once: true }); else { e.preventDefault(); pickIt() } return }
  if (['highlight', 'underline', 'strike'].includes(t)) return addEventListener('pointerup', () => setTimeout(markSelection), { once: true })
  if (t === 'eraser') { const a = hit(s); if (a) edit(lib => E.removeAnnot(lib, a.i, a.id)); return }
  e.preventDefault()
  if (t === 'text') return typeAt(s, false, w => edit(lib => write(lib, s.i, s.p, w)))
  if (t === 'note') return typeAt(s, true, w => { edit(lib => { E.note(lib, s.i, s.p, w, me()) }); setTool('select') })
  if (t === 'check' || t === 'cross') return edit(lib => { E.tick(lib, s.i, t, s.p, 15, rgb(ink()), me()) })
  if (t === 'dot') return edit(lib => { E.shape(lib, s.i, 'dot', [[s.p[0] - 4, s.p[1] - 4], [s.p[0] + 4, s.p[1] + 4]], rgb(ink()), 1, me()) })
  if (t === 'put') { const w = S.put; setTool('select'); return edit(async lib => { if (w.png) await E.picture(lib, s.i, w.png, { at: s.p, w: w.w }, me()); else if (w.words) await E.rubber(lib, s.i, s.p, w.words, rgb(w.c), me()); else await write(lib, s.i, s.p, w.text, 12) }) }
  // Everything else is a drag.
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), path = document.createElementNS(svg.namespaceURI, 'path'), pts = [[s.x, s.y]], color = t === 'redact' ? '#c4353a' : ['link', 'crop'].includes(t) ? '#0b7a77' : ink(), free = t === 'pen', k = s.v.viewport.scale
  svg.setAttribute('class', 'ov'); path.setAttribute('fill', t === 'redact' ? color + '55' : 'none'); path.setAttribute('stroke', color); path.setAttribute('stroke-width', ['redact', 'link', 'crop'].includes(t) ? 1.5 : S.width * k); path.setAttribute('stroke-linecap', 'round'); path.setAttribute('stroke-linejoin', 'round'); svg.append(path); s.el.append(svg); const o = s.el.getBoundingClientRect()
  const move = m => { const p = [m.clientX - o.left - s.el.clientLeft, m.clientY - o.top - s.el.clientTop]; free ? pts.push(p) : pts[1] = p; const [a, b] = [pts[0], pts.at(-1)]; path.setAttribute('d', free || t === 'line' || t === 'arrow' ? 'M' + pts.join('L') : t === 'ellipse' ? `M${a[0]},${(a[1] + b[1]) / 2}a${Math.abs(b[0] - a[0]) / 2},${Math.abs(b[1] - a[1]) / 2} 0 1,0 ${b[0] - a[0]},0a${Math.abs(b[0] - a[0]) / 2},${Math.abs(b[1] - a[1]) / 2} 0 1,0 ${a[0] - b[0]},0` : `M${a}H${b[0]}V${b[1]}H${a[0]}Z`) }
  const up = async () => {
    removeEventListener('pointermove', move); removeEventListener('pointercancel', up); const a = pts[0], b = pts.at(-1); if (pts.length < 2 || Math.hypot(b[0] - a[0], b[1] - a[1]) < 4 && !free) return svg.remove(); const r = toPdf(s.v, ...a, ...b)
    if (t === 'redact') { svg.remove(); d.marks.push({ i: s.i, rect: r }); overlay(d, s.i); return applyButton() }
    if (t === 'crop') { svg.remove(); const v = await which('Crop pages', [], 'Crop'); if (v) edit(lib => E.crop(lib, v.list.length > 1 ? v.list : [s.i], r)); return setTool('select') }
    if (t === 'link') { svg.remove(); const v = await form('Add a link', [{ k: 'url', label: 'Web address', hint: 'https://' }, { k: 'n', label: 'Or a page number', type: 'number', min: '1', max: String(count()) }], 'Add'); setTool('select'); if (!v || !v.url && !v.n) return; let url; if (v.url) { url = /^[a-z][a-z0-9+.-]*:/i.test(v.url) ? v.url : 'https://' + v.url; if (!/^(https?|mailto):/i.test(url)) return toast('Use a web or email address.') } return edit(lib => E.link(lib, s.i, r, { url, page: Math.max(0, Math.min(count(), +v.n) - 1) })) }
    const q = pts.map(p => s.v.viewport.convertToPdfPoint(...p)); await edit(lib => { E.shape(lib, s.i, t, q, rgb(ink()), S.width, me()) }); svg.remove()
  }
  addEventListener('pointermove', move); addEventListener('pointerup', up, { once: true }); addEventListener('pointercancel', up, { once: true })
})
$('#views').addEventListener('wheel', e => { if (e.ctrlKey && S.cur) { e.preventDefault(); S.cur.view.viewer.updateScale({ drawingDelay: 200, scaleFactor: Math.exp(-e.deltaY / 300), origin: [e.clientX, e.clientY] }) } }, { passive: false })

// MARK: Ask AI
const PROVIDERS = [['ollama', 'Ollama (on this PC)'], ['claude', 'Claude (your key)'], ['other', 'OpenAI-compatible (your key)']], BUDGET = { ollama: 40000, claude: 1500000, other: 300000 }
function rich(s) { const box = document.createDocumentFragment(); let ul; for (const l of s.split('\n')) { const li = /^\s*[-*•]\s+(.*)/.exec(l), into = li ? (ul ??= box.appendChild(h('ul'))).appendChild(h('li')) : (ul = null, box.appendChild(h('div', { style: l.trim() ? '' : 'height:6px' }))); for (const p of (li ? li[1] : l).split(/(\*\*[^*]+\*\*|\[p\. ?\d+\])/)) { const n = /^\[p\. ?(\d+)\]$/.exec(p); into.append(n ? h('button', { onclick: () => goto(n[1] - 1) }, p) : p.startsWith('**') && p.length > 4 ? h('b', {}, p.slice(2, -2)) : p) } } return box }
let answering = null; api.on('token', t => { if (answering) { answering.text += t; if (S.cur === answering.d && S.panel === 'ask') { const m = $('#right .msg:last-of-type'); m?.replaceChildren(rich(answering.text)); $('#right').scrollTop = 1e9 } } })
function drawAsk(el, head) {
  const s = S.info.settings, d = S.cur, name = PROVIDERS.find(p => p[0] === s.provider)?.[1], box = h('textarea', { rows: 1, placeholder: 'Ask about this PDF', 'aria-label': 'Ask about this PDF', onkeydown: e => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); if (!answering) send(box.value) } } })
  const send = safe(async q => { q = q.trim(); if (!q || answering) return; if (!s.provider || !s.model) return settings(); const quote = getSelection().toString().trim(), log = d.chat; box.value = ''; const pages = (await busy(() => pageLines(d))).map(p => p.map(l => l.s).join('\n')); if (!pages.join('').trim()) return toast('No text here. Run Recognize Text first.')
    const c = E.context(pages, q, BUDGET[s.provider]); log.push({ role: 'user', content: quote ? `About this selected text: "${quote.slice(0, 4000)}"\n\n${q}` : q, show: q }); const a = { role: 'assistant', content: '' }; answering = { text: '', d }; log.push(a); drawRight()
    try { await call('ask', { provider: s.provider, model: s.model, base: s.base, system: E.RULES + '\n\n' + c.text, log: log.slice(0, -1).map(({ role, content }) => ({ role, content })) }) } catch (e) { fail(e) } a.content = answering.text; a.note = c.note; answering = null; if (!a.content) log.splice(-2); drawRight(); $('#right').scrollTop = 1e9 })
  el.replaceChildren(head('Ask AI', ib('settings', 'AI settings', safe(settings))), ...(d.chat.length ? d.chat.map(m => h('div', { class: 'msg' + (m.role === 'user' ? ' me' : '') }, m.role === 'user' ? m.show : answering && m === d.chat.at(-1) ? answering.text ? rich(answering.text) : 'Reading…' : rich(m.content), m.note && h('small', {}, m.note))) : [h('div', { class: 'empty' }, icon('sparkles', 'c7'), h('p', {}, s.provider && s.model ? s.provider === 'ollama' ? 'Answers come from a model on this PC. Nothing leaves it.' : `The text of this PDF is sent to ${name} when you ask.` : 'Use a free model on this PC with Ollama, or your own API key.'), s.provider && s.model ? ['Summarize this', 'List the key points', 'What should I check?'].map(q => h('button', { class: 'btn', style: 'margin:3px', onclick: () => send(q) }, q)) : h('button', { class: 'btn main', onclick: safe(settings) }, 'Set up'))]), h('div', { class: 'foot' }, box, answering ? h('button', { class: 'btn', onclick: () => call('stop') }, 'Stop') : h('button', { class: 'btn main', 'aria-label': 'Ask', onclick: () => send(box.value) }, icon('send'))))
}
async function settings() {
  const s = S.info.settings, local = await call('models'), v = await form('Settings', [{ k: 'look', label: 'Look', type: 'select', value: s.look || 'system', options: [['system', 'Same as Windows'], ['light', 'Light'], ['dark', 'Dark']] }, { k: 'name', label: 'Your name, shown on comments', value: s.name },
    { k: 'provider', label: 'Ask AI', type: 'select', value: s.provider || '', options: [['', 'Off'], ...PROVIDERS] }, { k: 'ollama', label: 'Model', type: 'select', value: s.model, options: local?.length ? local.map(m => [m, m]) : [['', local ? 'No models yet: run "ollama pull llama3.2"' : 'Ollama is not running']], when: v => v.provider === 'ollama' }, { k: 'claude', label: 'Model', value: s.provider === 'claude' ? s.model : 'claude-opus-5-6', when: v => v.provider === 'claude' }, { k: 'base', label: 'Server address', value: s.base, hint: 'https://…/v1', when: v => v.provider === 'other' }, { k: 'other', label: 'Model', value: s.provider === 'other' ? s.model : '', when: v => v.provider === 'other' },
    { k: 'key', label: 'API key', type: 'password', hint: S.info.hasKey.includes(s.provider) ? 'Saved. Type to replace it.' : 'Stored encrypted on this PC', when: v => ['claude', 'other'].includes(v.provider) }, { k: 'updates', label: 'Check for updates once a day', type: 'checkbox', value: s.updates !== false }, { node: h('p', {}, `Foliwren ${S.info.version}. `, h('button', { type: 'button', style: 'color:var(--wren);font-weight:600', onclick: safe(() => update(true)) }, 'Check for updates')) }], 'Save'); if (!v) return
  await call('set', { look: v.look, name: v.name.trim() || s.name, provider: v.provider, base: v.base.trim(), updates: v.updates, ...(v.provider && { model: v[v.provider].trim() }) }); if (v.key.trim()) await call('key', { provider: v.provider, key: v.key.trim() }); await refresh(); if (S.cur) drawRight(); else home()
}
async function update(loud) {
  const u = await call('update'); await call('set', { checked: Date.now() }); if (!u) return loud && toast('You have the newest version.')
  if (await call('confirm', { message: `Foliwren ${u.version} is ready.`, detail: 'It downloads from GitHub and restarts the app.', buttons: ['Update', 'Later'] }) !== 0) return
  for (const d of S.docs) if (!await mayClose(d)) return; toast('Downloading the update…'); await busy(() => call('install'))
}
const keys = () => form('Shortcuts', [{ node: h('p', { style: 'line-height:2' }, ...'Open Ctrl+O|Save Ctrl+S|Save a copy Ctrl+Shift+S|Print Ctrl+P|Find Ctrl+F|Undo Ctrl+Z|Redo Ctrl+Y|Close tab Ctrl+W|Next tab Ctrl+Tab|Zoom Ctrl + and Ctrl -|Fit page Ctrl+0|Select V, Comment C, Highlight H, Draw D, Text T, Eraser E'.split('|').flatMap(x => [x, h('br')])) }], null)
async function tour() { const steps = [['Welcome to Foliwren', 'Open a PDF, or drop one on the window. Every tool is free, and your files stay on this PC.'], ['Tools on the left', 'Pick All tools, Edit, Convert or E-Sign. The small bar beside the page marks, draws and writes.'], ['Panels on the right', 'Ask AI, comments, bookmarks and pages open from the right edge. Turn on Ask AI in Settings.']]; for (const [k, [t, p]] of steps.entries()) if (!await form(t, [], k === 2 ? 'Start' : 'Next', p)) break; call('set', { toured: true }); S.info.settings.toured = true }

// MARK: Home
let where = 'recent'
function home() {
  const i = S.info, list = i[where] ?? [], nav = (id, t, ic) => h('button', { class: 'row', 'aria-pressed': String(where === id), onclick: () => { where = id; home() } }, icon(ic), t), stars = new Set(i.starred.map(s => s.path))
  $('#homepage').replaceChildren(h('nav', {}, nav('recent', 'Recent', 'clock'), nav('starred', 'Starred', 'star'), h('h3', {}, 'Open from'), h('button', { class: 'row', onclick: () => pick() }, icon('monitor'), 'This PC'), i.folders.map(f => h('button', { class: 'row', onclick: () => pick(f.path) }, icon(f.name === 'Documents' ? 'folder' : 'cloud'), f.name))),
    h('div', { class: 'hp' }, h('h1', {}, 'What do you want to do?'), h('div', { class: 'cards' }, h('button', { class: 'tc', onclick: () => pick() }, icon('folder-open', 'c7'), 'Open a PDF'), Object.entries(T).filter(([, t]) => t[4]).map(([id, t]) => h('button', { class: 'tc', onclick: () => run(id) }, icon(t[1], 'c' + t[2]), t[0]))), h('h2', { style: 'margin-bottom:8px' }, where === 'recent' ? 'Recent' : 'Starred'),
      list.length ? list.map(f => h('div', { style: 'display:flex;align-items:center' }, h('button', { class: 'file', title: f.path, onclick: () => openPaths([f.path]) }, icon('file-text', 'c5'), h('b', {}, f.name), h('small', {}, f.time ? new Date(f.time).toLocaleDateString() : ''), h('small', {}, mb(f.size))), h('button', { class: 'ib', 'aria-label': 'Star', title: 'Star', onclick: safe(async () => { await call('star', f.path); await refresh(); home() }) }, icon('star', stars.has(f.path) ? 'star' : '')))) : h('p', { class: 'empty' }, where === 'recent' ? ['Files you open show up here. ', h('button', { style: 'color:var(--wren);font-weight:600', onclick: safe(sample) }, 'Try a sample PDF')] : 'Star a file to keep it here.')))
}
const sample = async () => openBytes('Harbor Garden.pdf', new Uint8Array(await call('sample'))), refresh = async () => { S.info = await call('list') }

// MARK: Keys, drops, start
addEventListener('keydown', e => {
  const k = e.key.toLowerCase(), typing = e.target.matches?.('input,textarea,select,[contenteditable]'), d = S.cur; if (document.querySelector('dialog[open]')) return; const no = go => { e.preventDefault(); go?.() }
  if (e.ctrlKey || e.metaKey) { if (typing && ['z', 'y', 'c', 'v', 'x', 'a'].includes(k)) return; const m = { o: () => pick(), s: () => save(e.shiftKey), p: d && safe(print), f: d && (() => { $('#find').focus(); $('#find').select() }), z: () => e.shiftKey ? redo() : undo(), y: redo, w: () => close(), '=': d && (() => d.view.viewer.increaseScale()), '+': d && (() => d.view.viewer.increaseScale()), '-': d && (() => d.view.viewer.decreaseScale()), 0: d && fit, tab: () => { const all = [null, ...S.docs]; go(all[(all.indexOf(d) + (e.shiftKey ? all.length - 1 : 1)) % all.length]) } }; if (k in m) no(m[k]); return }
  if (typing || !d || e.altKey) return; const t = { v: 'select', c: 'note', h: 'highlight', d: 'pen', t: 'text', e: 'eraser' }[k]
  if (t) no(() => setTool(t)); else if (k === 'escape') { $('#grid').hidden = true; setTool('select') } else if (k === 'delete' && d.sel) { const s = d.sel; no(() => edit(lib => E.removeAnnot(lib, s.i, s.id))) }
})
addEventListener('dragover', e => { if ([...e.dataTransfer.types].includes('Files')) { e.preventDefault(); document.body.classList.add('drop') } }); addEventListener('dragleave', e => { if (!e.relatedTarget) document.body.classList.remove('drop') })
addEventListener('drop', safe(async e => { e.preventDefault(); document.body.classList.remove('drop'); const ps = []; for (const f of [...e.dataTransfer.files]) ps.push(await call('dropped', api.path(f))); await openPaths(ps) }))
api.on('open', openPaths); api.on('closing', safe(async () => { for (const d of [...S.docs]) if (!await mayClose(d)) return; call('quit') }))
await refresh(); go(null)
if (location.search === '?test') (await import('./selftest.js')).run({ E, V, pdfjs, S, $, api, call, openBytes, edit, undo, redo, output, ocr, pageLines, render, applyRedactions, setTool, panel, go, organize, write, rgb, T, sample })
else { if (!S.info.settings.toured) tour(); if (S.info.settings.updates !== false && Date.now() - (S.info.settings.checked ?? 0) > 864e5) update().catch(() => {}) }
