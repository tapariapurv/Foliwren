const { app, BrowserWindow, ipcMain, dialog, shell, safeStorage, protocol, clipboard, Menu, nativeTheme } = require('electron')
const fs = require('fs'), path = require('path'), os = require('os'), crypto = require('crypto'), { spawn, execFile } = require('child_process')

const test = process.argv.includes('--selftest')
if (test) app.commandLine.appendSwitch('force-device-scale-factor', process.env.FOLIWREN_SCALE ?? '2')
if (test) app.setPath('userData', fs.mkdtempSync(path.join(os.tmpdir(), 'foliwren-test-')))
protocol.registerSchemesAsPrivileged([{ scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, stream: true } }])
if (!test && !app.requestSingleInstanceLock()) app.quit()

let win, sure = false, waiting = []
const storeFile = () => path.join(app.getPath('userData'), 'foliwren.json')
let store = { recent: [], starred: [], settings: {}, keys: {} }
const persist = () => fs.writeFileSync(storeFile(), JSON.stringify(store))
/** Only files the user picked, dropped or opened before can be read or written by the page. */
const allowed = new Set()
const allow = p => { p = path.resolve(p); allowed.add(p); return p }
const guard = p => { p = path.resolve(p); if (!allowed.has(p)) throw new Error('That file was not opened by you.'); return p }
const pdfArgs = a => a.slice(1).filter(x => /\.pdf$/i.test(x) && fs.existsSync(x)).map(allow)
const open = files => { if (!files.length) return; win?.webContents.isLoading() === false ? win.webContents.send('open', files) : waiting.push(...files) }

function writeSafely(p, data) {
  const tmp = `${p}.${process.pid}.tmp`
  try { fs.writeFileSync(tmp, data); fs.renameSync(tmp, p) } catch (e) { fs.rmSync(tmp, { force: true }); throw e }
}

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.gif': 'image/gif', '.wasm': 'application/wasm', '.pdf': 'application/pdf' }
const CSP = "default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self' blob:; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data:; font-src 'self' blob: data:; connect-src 'self' blob: data:"

function create() {
  const dark = nativeTheme.shouldUseDarkColors
  win = new BrowserWindow({
    width: test && process.env.FOLIWREN_SMALL ? 880 : 1320, height: test && process.env.FOLIWREN_SMALL ? 560 : 840, minWidth: 880, minHeight: 560, show: false, icon: path.join(__dirname, 'icon.png'),
    backgroundColor: dark ? '#1c1b1d' : '#ffffff', titleBarStyle: 'hidden',
    titleBarOverlay: { color: '#00000000', symbolColor: dark ? '#eeeeee' : '#333333', height: 38 },
    webPreferences: { preload: path.join(__dirname, 'preload.js'), sandbox: true, contextIsolation: true, spellcheck: true, backgroundThrottling: !test }
  })
  win.once('ready-to-show', () => test ? win.showInactive() : win.show())
  win.loadURL('app://foliwren/index.html' + (test ? '?test' : ''))
  win.webContents.setWindowOpenHandler(({ url }) => { if (/^(https?|mailto):/i.test(url)) shell.openExternal(url); return { action: 'deny' } })
  win.webContents.on('will-navigate', e => e.preventDefault())
  win.webContents.session.setPermissionRequestHandler((_, what, done) => done(what === 'clipboard-sanitized-write'))
  win.webContents.on('did-finish-load', () => { if (waiting.length) win.webContents.send('open', waiting.splice(0)) })
  win.webContents.on('context-menu', (_, p) => {
    if (!p.isEditable && !p.selectionText) return
    const word = p.dictionarySuggestions.map(s => ({ label: s, click: () => win.webContents.replaceMisspelling(s) }))
    Menu.buildFromTemplate([...word, ...(word.length ? [{ type: 'separator' }] : []), ...(p.isEditable ? [{ role: 'cut' }] : []), { role: 'copy' }, ...(p.isEditable ? [{ role: 'paste' }] : [])]).popup()
  })
  win.on('close', e => { if (!sure && !test) { e.preventDefault(); win.webContents.send('closing') } })
  if (test) win.webContents.on('console-message', e => console.log(e.message))
}

app.on('second-instance', (_, argv) => { open(pdfArgs(argv)); if (win.isMinimized()) win.restore(); win.focus() })
app.on('window-all-closed', () => app.quit())
app.whenReady().then(() => {
  try { store = { ...store, ...JSON.parse(fs.readFileSync(storeFile(), 'utf8')) } } catch {}
  store.recent = store.recent.filter(r => fs.existsSync(r.path)); store.starred = store.starred.filter(p => fs.existsSync(p))
  for (const p of [...store.recent.map(r => r.path), ...store.starred]) allow(p)
  nativeTheme.themeSource = store.settings.look || 'system'
  if (process.platform !== 'darwin') Menu.setApplicationMenu(null)
  protocol.handle('app', async req => {
    const f = path.join(__dirname, path.normalize(decodeURIComponent(new URL(req.url).pathname)))
    if (!f.startsWith(__dirname + path.sep)) return new Response('', { status: 403 })
    try { return new Response(await fs.promises.readFile(f), { headers: { 'content-type': TYPES[path.extname(f)] || 'application/octet-stream', 'content-security-policy': CSP } }) }
    catch { return new Response('', { status: 404 }) }
  })
  waiting = pdfArgs(process.argv); create()
  nativeTheme.on('updated', () => { try { win.setTitleBarOverlay({ color: '#00000000', symbolColor: nativeTheme.shouldUseDarkColors ? '#eeeeee' : '#333333', height: 38 }) } catch {} })
})

const FILTER = { pdf: { name: 'PDF', extensions: ['pdf'] }, both: { name: 'PDF and images', extensions: ['pdf', 'png', 'jpg', 'jpeg', 'webp'] }, image: { name: 'Images', extensions: ['png', 'jpg', 'jpeg', 'webp'] } }
const clean = n => path.basename(n).replace(/[<>:"/\\|?*\x00-\x1f]/g, '_')
const list = () => ({
  recent: store.recent.map(r => ({ ...r, name: path.basename(r.path), size: fs.statSync(r.path, { throwIfNoEntry: false })?.size ?? 0 })),
  starred: store.starred.map(p => ({ path: p, name: path.basename(p), size: fs.statSync(p, { throwIfNoEntry: false })?.size ?? 0 })),
  folders: [['OneDrive', process.env.OneDrive], ['Google Drive', 'G:\\My Drive'], ['Google Drive', path.join(os.homedir(), 'Google Drive')], ['Dropbox', path.join(os.homedir(), 'Dropbox')], ['Documents', app.getPath('documents')]]
    .filter(([, p]) => p && fs.existsSync(p)).map(([name, path]) => ({ name, path })),
  settings: { name: test ? 'You' : os.userInfo().username, ...store.settings }, hasKey: Object.keys(store.keys), version: app.getVersion()
})

const RELEASE = 'https://api.github.com/repos/tapariapurv/Foliwren/releases/latest'
const newer = (a, b) => { const [x, y] = [a, b].map(v => v.replace(/^v/, '').split('.').map(Number)); for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0); return false }
const release = async () => {
  const r = await fetch(RELEASE, { headers: { accept: 'application/vnd.github+json' } })
  if (r.status === 404) return null
  if (!r.ok) throw new Error('GitHub did not answer. Try again later.')
  const j = await r.json(), a = j.assets.find(a => a.name === 'Foliwren-Setup.exe')
  return a && newer(j.tag_name, app.getVersion()) ? { version: j.tag_name.replace(/^v/, ''), url: a.browser_download_url, digest: a.digest } : null
}

let asking
/** Sends a question to the chosen model. Never follows a redirect: it could carry the key or the page text elsewhere. */
async function ask({ provider, model, base, system, log }) {
  const key = store.keys[provider] ? safeStorage.decryptString(Buffer.from(store.keys[provider], 'base64')) : ''
  const turns = [{ role: 'system', content: system }, ...log]
  let url = 'http://localhost:11434/api/chat', head = {}, body = { model, stream: true, messages: turns, options: { num_ctx: 16384 } }
  if (provider === 'claude') {
    url = 'https://api.anthropic.com/v1/messages'
    head = { 'x-api-key': key, 'anthropic-version': '2026-10-21', 'anthropic-beta': 'server-side-fallback-2026-07-01' }
    body = { model, stream: true, max_tokens: 64000, output_config: { effort: 'medium' }, fallbacks: 'default', messages: log, system: [{ type: 'text', text: system, cache_control: { type: 'ephemeral' } }] }
  } else if (provider === 'other') {
    url = base.replace(/\/$/, '') + '/chat/completions'; if (key) head = { authorization: 'Bearer ' + key }
    body = { model, stream: true, messages: turns }
    const u = new URL(url)
    if (u.protocol !== 'https:' && !(u.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(u.hostname))) throw new Error('Use an https:// address. Plain http:// is only allowed for a server on this PC.')
  }
  asking = new AbortController()
  const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...head }, body: JSON.stringify(body), redirect: 'error', signal: asking.signal })
    .catch(e => { if (e.name === 'AbortError') throw e; throw new Error(provider === 'ollama' ? 'Ollama is not running. Start it, then ask again.' : 'Could not reach the model. Check your connection.') })
  const read = line => {
    let o; try { o = JSON.parse(line.replace(/^data:/, '')) } catch { return '' }
    if (o.error) throw new Error(o.error.message || (typeof o.error === 'string' ? o.error : 'The model returned an error.'))
    if (o.delta?.stop_reason === 'refusal') throw new Error('Claude declined to answer this one.')
    return provider === 'ollama' ? o.message?.content : provider === 'other' ? o.choices?.[0]?.delta?.content : o.delta?.type === 'text_delta' ? o.delta.text : ''
  }
  if (!r.ok) {
    if (r.status === 401 || r.status === 403) throw new Error('The API key was not accepted. Check it in Settings.')
    read((await r.text()).slice(0, 8000)); throw new Error(`The model answered with error ${r.status}.`)
  }
  let rest = ''; const dec = new TextDecoder()
  for await (const part of r.body) {
    const lines = (rest + dec.decode(part, { stream: true })).split('\n'); rest = lines.pop()
    for (const l of lines) { const t = read(l); if (t) win.webContents.send('token', t) }
  }
  const t = read(rest); if (t) win.webContents.send('token', t)
}

const api = {
  list,
  async pick({ kind = 'pdf', many, folder }) {
    const r = await dialog.showOpenDialog(win, { filters: [FILTER[kind]], defaultPath: folder, properties: many ? ['openFile', 'multiSelections'] : ['openFile'] })
    return r.canceled ? [] : r.filePaths.map(allow)
  },
  dropped(p) { if (!/\.(pdf|png|jpe?g|webp)$/i.test(p)) throw new Error('Drop a PDF or an image.'); return allow(p) },
  read: async p => ({ name: path.basename(guard(p)), data: await fs.promises.readFile(guard(p)) }),
  sample: () => fs.promises.readFile(path.join(__dirname, 'sample.pdf')),
  async saveAs({ name, ext, data }) {
    const r = await dialog.showSaveDialog(win, { defaultPath: path.join(app.getPath('documents'), `${clean(name)}.${ext}`), filters: [{ name: ext.toUpperCase(), extensions: [ext] }] })
    if (r.canceled) return null
    writeSafely(r.filePath, data); return allow(r.filePath)
  },
  async saveMany(files) {
    const r = await dialog.showOpenDialog(win, { title: 'Choose a folder', properties: ['openDirectory', 'createDirectory'] })
    if (r.canceled) return null
    const all = files.map(f => [path.join(r.filePaths[0], clean(f.name)), f.data]), there = all.filter(([p]) => fs.existsSync(p)).length
    if (there && await api.confirm({ message: `Replace ${there} file${there > 1 ? 's' : ''} in this folder?`, buttons: ['Replace', 'Cancel'] })) return null
    for (const [p, d] of all) writeSafely(p, d)
    shell.openPath(r.filePaths[0]); return all.length
  },
  save: ({ path: p, data }) => writeSafely(guard(p), data),
  confirm: async ({ message, detail, buttons }) => (await dialog.showMessageBox(win, { type: 'question', message, detail, buttons, defaultId: 0, cancelId: buttons.length - 1, noLink: true })).response,
  recent(p) { guard(p); store.recent = [{ path: p, time: Date.now() }, ...store.recent.filter(r => r.path !== p)].slice(0, 40); persist(); app.addRecentDocument(p) },
  star(p) { guard(p); store.starred = store.starred.includes(p) ? store.starred.filter(x => x !== p) : [p, ...store.starred]; persist() },
  set(s) { Object.assign(store.settings, s); persist(); if (s.look) nativeTheme.themeSource = s.look },
  key({ provider, key }) {
    if (!key) delete store.keys[provider]
    else { if (!safeStorage.isEncryptionAvailable()) throw new Error('Windows cannot store the key safely right now.'); store.keys[provider] = safeStorage.encryptString(key).toString('base64') }
    persist()
  },
  ask, stop: () => asking?.abort(),
  models: async () => { try { return (await (await fetch('http://localhost:11434/api/tags')).json()).models.map(m => m.name) } catch { return null } },
  reveal: p => shell.showItemInFolder(guard(p)),
  link: u => { if (/^(https:|mailto:)/i.test(u)) shell.openExternal(u) },
  /** Puts the file itself on the clipboard, to paste into an email, a chat or a cloud folder. */
  copyFile: p => new Promise((ok, no) => process.platform === 'win32'
    ? execFile('powershell.exe', ['-NoProfile', '-Command', 'Set-Clipboard -LiteralPath $env:FOLIWREN_FILE'], { env: { ...process.env, FOLIWREN_FILE: guard(p) }, windowsHide: true }, e => e ? no(new Error('Could not copy the file.')) : ok())
    : (clipboard.writeText(guard(p)), ok())),
  temp({ name, data }) { const p = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'foliwren-')), clean(name)); fs.writeFileSync(p, data); return allow(p) },
  print: () => new Promise((ok, no) => win.webContents.print({ printBackground: true, margins: { marginType: 'none' } }, (done, why) => done || /cancel/i.test(why) ? ok() : no(new Error(why)))),
  update: release,
  async install() {
    const r = await release(); if (!r) return
    if (!/^https:\/\/github\.com\/tapariapurv\/Foliwren\//.test(r.url)) throw new Error('The update has an unexpected address.')
    const data = Buffer.from(await (await fetch(r.url)).arrayBuffer())
    if (r.digest !== 'sha256:' + crypto.createHash('sha256').update(data).digest('hex')) throw new Error('The download was damaged. Try again.')
    const p = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'foliwren-update-')), 'Foliwren-Setup.exe')
    fs.writeFileSync(p, data); spawn(p, [], { detached: true, stdio: 'ignore' }).unref(); sure = true; app.quit()
  },
  quit() { sure = true; win.close() },
  shot: async name => { if (test && process.env.FOLIWREN_OUT) fs.writeFileSync(path.join(process.env.FOLIWREN_OUT, clean(name) + '.png'), (await win.webContents.capturePage()).toPNG()) },
  done({ text, ok }) { if (!test) return; console.log(text); if (process.env.FOLIWREN_OUT) fs.writeFileSync(path.join(process.env.FOLIWREN_OUT, 'result.txt'), text); app.exit(ok ? 0 : 1) }
}
ipcMain.handle('api', async (e, name, arg) => {
  if (!e.senderFrame?.url.startsWith('app://foliwren/') || !Object.hasOwn(api, name)) throw new Error('Not allowed')
  try { return { ok: await api[name](arg) } } catch (x) { return { error: x.name === 'AbortError' ? '' : x.message } }
})
if (test) setTimeout(() => { console.log('Self-test timed out'); app.exit(2) }, 60000)
