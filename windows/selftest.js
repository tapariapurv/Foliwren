/** `npm test`: drives the real window through every tool and checks the result with PDF.js, not with the library that wrote it. */
export async function run({ E, pdfjs, S, $, call, openBytes, edit, undo, redo, output, ocr, pageLines, applyRedactions, setTool, panel, go, organize, write, sample }) {
  const log = [], red = [.9, .2, .2], wait = ms => new Promise(r => setTimeout(r, ms)); let bad = 0
  const ok = (name, pass, got) => { log.push(`${pass ? 'ok  ' : 'FAIL'} ${name}${pass || got === undefined ? '' : ` (got ${JSON.stringify(got)})`}`); if (!pass) bad++ }
  const step = async (name, go) => { try { await go() } catch (e) { ok(name, false, String(e?.stack ?? e).slice(0, 400)) } }
  const n = () => S.cur.view.pdf.numPages, page = i => S.cur.view.pdf.getPage(i + 1), text = async () => (await pageLines(S.cur)).flat().map(l => l.s).join('\n')
  const annots = async (i = 0) => (await page(i)).getAnnotations(), kinds = async () => (await annots()).map(a => a.subtype), shot = async (name, ms = 700) => { await wait(ms); await call('shot', name) }
  const answer = async pw => { for (let t = 0; t < 100 && !$('dialog input[type=password]'); t++) await wait(50); $('dialog input').value = pw; $('dialog .main').click(); await wait(300) }
  addEventListener('error', e => ok('no script errors', false, e.message)); addEventListener('unhandledrejection', e => ok('no lost errors', false, String(e.reason)))
  try {
    await shot('home'); await sample(); await wait(500); const first = await text(), pages = n()
    await step('opens', async () => { ok('opens the sample', pages > 0 && first.length > 50, pages); ok('page is drawn', !!$('.page canvas')); ok('icons have shapes', [...document.querySelectorAll('svg.i')].every(s => s.childElementCount && !s.querySelector('use'))); for (let k = 0; k < 30 && !$('.textLayer span'); k++) await wait(100); ok('text can be selected', !!$('.textLayer span')) })
    await step('showcase', async () => { // also the pictures for the website
      const it = (await (await page(0)).getTextContent()).items.filter(t => /^(The garden|Neighbors)/.test(t.str)), [x, y] = it[0].transform.slice(4)
      await edit(async lib => { E.markup(lib, 0, 'Highlight', [[x, y - 3, x + it[0].width * .56, y + it[0].height]], [1, .84, .35], { author: 'Sam', text: 'Can we add two more benches here?' }); E.note(lib, 0, [500, 720], 'Looks great. Ready to sign?', 'Alex'); await E.rubber(lib, 0, [330, 130], 'APPROVED', [.17, .47, .44], 'Sam') })
      const id = (await annots()).find(a => a.subtype === 'Text').id; await edit(lib => E.reply(lib, 0, id, 'Yes, signing today.', 'Sam')); panel('comments', true); await shot('light', 900); await call('set', { look: 'dark' }); await shot('night'); await call('set', { look: 'light' }); for (let k = 0; k < 2; k++) await undo()
    })
    await step('markup', async () => {
      const base = (await kinds()).length
      await edit(lib => { E.markup(lib, 0, 'Highlight', [[72, 600, 300, 620]], [1, .8, .2], { author: 'Sam' }); E.markup(lib, 0, 'Underline', [[72, 560, 300, 580]], red); E.markup(lib, 0, 'StrikeOut', [[72, 520, 300, 540]], red) })
      await edit(async lib => { for (const k of ['pen', 'rect', 'ellipse', 'line', 'arrow', 'dot']) E.shape(lib, 0, k, [[320, 300], [360, 340], [400, 320]], red, 2, 'Sam'); E.tick(lib, 0, 'check', [420, 420], 18, red, 'Sam'); await E.rubber(lib, 0, [320, 200], 'APPROVED', red, 'Sam'); E.note(lib, 0, [500, 700], 'Is this the final date?', 'Sam') })
      const k = await kinds(); ok('highlights, shapes, stamps and notes', k.length >= base + 12 && ['Highlight', 'Underline', 'StrikeOut', 'Ink', 'Square', 'Circle', 'Line', 'Stamp', 'Text'].every(t => k.includes(t)), k)
      const note = (await annots()).find(a => a.subtype === 'Text'); await edit(lib => E.reply(lib, 0, note.id, 'Yes, it is.', 'Alex')); ok('replies', (await annots()).some(a => a.inReplyTo === note.id))
      await edit(lib => E.setWords(lib, note.id, 'Changed')); ok('comment text changes', (await annots()).some(a => a.contentsObj?.str === 'Changed'))
      const sq = (await annots()).find(a => a.subtype === 'Square'); await edit(lib => E.setRect(lib, sq.id, [100, 100, 200, 160])); ok('objects move', (await annots()).some(a => a.subtype === 'Square' && Math.abs(a.rect[0] - 100) < 1))
      await edit(lib => E.removeAnnot(lib, 0, sq.id)); const less = await kinds(); ok('objects delete', !less.includes('Square'))
      await undo(); ok('undo', (await kinds()).includes('Square')); await redo(); ok('redo', !(await kinds()).includes('Square'))
    })
    await step('typing', async () => {
      await edit(lib => write(lib, 0, [72, 150], 'Typed words')); await edit(lib => write(lib, 0, [72, 110], '日本語')); const a = await annots()
      ok('typed text', a.some(x => x.contentsObj?.str === 'Typed words')); ok('typed text in any script', a.length > 0 && a.some(x => x.subtype === 'Stamp' && x.contentsObj?.str === '日本語'), a.slice(-1).map(x => [x.subtype, x.contentsObj?.str]))
      await edit(lib => E.link(lib, 0, [72, 60, 200, 80], { url: 'https://example.com/' })); ok('links', (await annots()).some(x => x.url === 'https://example.com/'))
    })
    await step('mouse', async () => { // the same events a hand makes
      setTool('select'); S.cur.view.viewer.currentPageNumber = 1; await wait(400)
      const pg = () => $('.viewer.on .page').getBoundingClientRect(), ev = (type, x, y) => (document.elementFromPoint(x, y) ?? document.body).dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y, pointerId: 1, button: 0 }))
      const drag = async (a, b) => { ev('pointerdown', ...a); ev('pointermove', ...b); ev('pointerup', ...b); await wait(900) }, count = async t => (await kinds()).filter(k => k === t).length, r = pg(), x = r.left + r.width * .5, y = r.top + r.height * .3
      const boxes = await count('Square'); setTool('rect'); await drag([x, y], [x + 90, y + 50]); ok('drawing a box with the mouse', await count('Square') === boxes + 1)
      setTool('text'); ev('pointerdown', x, y + 80); await wait(100); const t = $('.typing'); t.value = 'By hand'; t.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', ctrlKey: true })); await wait(900); ok('typing on the page', (await annots()).some(a => a.contentsObj?.str === 'By hand'))
      const lit = await count('Highlight'), span = [...document.querySelectorAll('.viewer.on .textLayer span')].find(e => e.offsetWidth && e.textContent.trim().length > 20), q = span.getBoundingClientRect(); setTool('highlight'); ev('pointerdown', q.left + 2, q.top + 2); getSelection().selectAllChildren(span); ev('pointerup', q.right - 2, q.top + 2); await wait(900); ok('highlighting selected text', await count('Highlight') === lit + 1)
      setTool('eraser'); ev('pointerdown', x + 45, y + 1); await wait(900); ok('erasing with the mouse', await count('Square') === boxes); setTool('select')
    })
    await step('screens', async () => { panel('comments', true); await shot('comments'); panel('marks', true); panel('ask', true); await shot('ask'); await call('set', { look: 'dark' }); panel('comments', true); await shot('dark'); await call('set', { look: 'light' }) })
    await step('pages', async () => {
      const was = n(); await edit(lib => E.blank(lib, 1)); ok('blank page', n() === was + 1); await edit(lib => E.rotate(lib, [0])); ok('rotate', (await page(0)).rotate === 90); await undo()
      await edit(lib => E.move(lib, [0], 2)); ok('move', !(await (await page(0)).getTextContent()).items.length); await edit(lib => E.remove(lib, [0])); ok('delete', n() === was)
      await edit(lib => E.crop(lib, [0], [50, 50, 400, 500])); ok('crop', Math.abs((await page(0)).view[2] - 400) < 1, (await page(0)).view); await undo()
      const two = await E.combine([{ name: 'a.pdf', data: S.cur.bytes }, { name: 'b.pdf', data: S.cur.bytes }].map(f => Object.assign(f, { bytes: f.data }))); ok('combine', (await pdfjs.getDocument({ data: two.slice() }).promise).numPages === was * 2)
      const one = await E.extract(S.cur.bytes, [0]); ok('extract', (await pdfjs.getDocument({ data: one.slice() }).promise).numPages === 1)
      await edit(lib => E.pageText(lib, { header: 'Top line', footer: 'Page {n} of {total}', mark: 'DRAFT' })); const t = await text(); ok('header, footer and watermark', t.includes('Top line') && t.includes(`Page 1 of ${was}`) && t.includes('DRAFT'))
      organize(); await shot('organize'); $('#grid').hidden = true
    })
    await step('bookmarks', async () => { await edit(lib => { E.addBookmark(lib, 'One', 0); E.addBookmark(lib, 'Two', 0) }); const o = (await S.cur.view.pdf.getOutline()).map(x => x.title); ok('bookmarks', o.slice(-2).join() === 'One,Two', o); await edit(lib => E.renameBookmark(lib, [o.length - 1], 'Three')); await edit(lib => E.removeBookmark(lib, [o.length - 2])); const p = (await S.cur.view.pdf.getOutline()).map(x => x.title); ok('bookmarks change', p.at(-1) === 'Three' && p.length === o.length - 1, p) })
    await step('word', async () => { const z = fflate.unzipSync(E.docx(await pageLines(S.cur))), x = new DOMParser().parseFromString(fflate.strFromU8(z['word/document.xml']), 'text/xml'); ok('Word export', !x.querySelector('parsererror') && x.documentElement.textContent.includes(first.split('\n')[0])) })
    await step('smaller', async () => { const t = await text(); await edit(E.compress); ok('compress keeps the text', await text() === t); await edit(lib => E.flatten(lib)); ok('flatten', (await kinds()).every(k => k === 'Link'), await kinds()) })
    await step('redact', async () => {
      const it = (await (await page(0)).getTextContent()).items.find(x => x.str.trim().length > 5), [x, y] = it.transform.slice(4), d = S.cur; d.marks = [{ i: 0, rect: [x - 2, y - 4, x + it.width + 2, y + it.height + 4] }]; await applyRedactions()
      const left = await (await page(0)).getTextContent(); ok('redaction removes the text', !left.items.length); ok('redaction clears undo', !d.undo.length)
      const raw = await E.load(S.cur.bytes); let hit = false; for (const [, o] of raw.context.enumerateIndirectObjects()) if (o.getContentsString && !/Image/.test(String(o.dict))) { try { hit ||= String.fromCharCode(...PDFLib.decodePDFRawStream(o).decode().slice(0, 1e5)).includes(it.str) } catch {} } ok('nothing hidden is left in the file', !hit)
      await ocr(S.cur); const back = await text(); ok('text recognition reads the picture', first.split(/\s+/).filter(w => w.length > 5 && back.includes(w)).length > 5, back.slice(0, 120)); ok('text recognition did not read the redacted words', !back.includes(it.str))
    })
    await step('password', async () => {
      const plain = S.cur.bytes, tabs = S.docs.length, locked = await E.protect(plain, { user: 'open me', owner: 'change me', limited: true }); let no; try { await pdfjs.getDocument({ data: locked.slice() }).promise } catch (e) { no = e.name } ok('password is needed', no === 'PasswordException', no)
      const p = openBytes('Locked.pdf', locked); await answer('wrong'); ok('wrong password is refused', S.docs.length === tabs); await answer('open me'); await p; await wait(500); ok('right password opens', S.docs.length === tabs + 1 && n() > 0); ok('limited files cannot be changed', S.cur.limited && !await edit(lib => E.rotate(lib, [0])) && (await page(0)).rotate === 0)
      const own = await E.load(locked, 'change me'); const free = await E.finish(own); ok('owner password unlocks', (await pdfjs.getDocument({ data: free.slice() }).promise).numPages === n())
      S.cur.dirty = false
    })
    await step('forms', async () => {
      const lib = await E.load(await E.blankDoc()), f = lib.getForm(), t = f.createTextField('name'); t.addToPage(lib.getPage(0), { x: 72, y: 700, width: 220, height: 24 }); f.createCheckBox('agree').addToPage(lib.getPage(0), { x: 72, y: 650, width: 18, height: 18 })
      await openBytes('Form.pdf', await lib.save()); for (let i = 0; i < 60 && !$('.annotationLayer input[type=text]'); i++) await wait(50)
      const box = [...document.querySelectorAll('.annotationLayer input[type=text]')].at(-1), ck = [...document.querySelectorAll('.annotationLayer input[type=checkbox]')].at(-1); box.value = 'Ada'; for (const e of ['input', 'change', 'blur']) box.dispatchEvent(new Event(e)); ck.click()
      const back = (await E.load(await output(S.cur))).getForm(); ok('form fields save', back.getTextField('name').getText() === 'Ada' && back.getCheckBox('agree').isChecked(), back.getTextField('name').getText())
    })
    setTool('select'); ok('ready to use', S.tool === 'select')
  } catch (e) { ok('finishes', false, String(e?.stack ?? e).slice(0, 500)) }
  await call('done', { text: log.join('\n') + `\n${log.length - bad} of ${log.length} checks passed`, ok: !bad })
}
