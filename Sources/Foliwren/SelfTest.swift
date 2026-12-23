import AppKit
import PDFKit
import SwiftUI

/// `Foliwren --selftest`: checks the parts where a bug would lose or leak someone's data.
@MainActor enum SelfTest {
    static func textPage(_ s: String, rotation: Int = 0) -> PDFPage {
        let p = Engine.makePage(CGRect(x: 0, y: 0, width: 612, height: 792)) { c in
            c.concatenate(Engine.displayToPage(CGRect(x: 0, y: 0, width: 612, height: 792), rotation)); c.textPosition = CGPoint(x: 72, y: 500)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 32)])), c)
        }!
        p.rotation = rotation; return p
    }
    static func run() {
        var n = 0
        func ok(_ c: Bool, _ what: String) { n += 1; print(c ? "PASS" : "FAIL", what); if !c { exit(1) } }
        let host = FWDocument(pages: [textPage("Alpha one"), textPage("Bravo two"), textPage("Charlie three")]), m = host.model!
        m.undo!.groupsByEvent = false
        func step(_ f: () -> Void) { m.undo!.beginUndoGrouping(); f(); m.undo!.endUndoGrouping() }
        func texts() -> [String] { m.pages.map { String(($0.string ?? "").prefix(5)) } }
        func reload() -> PDFDocument { PDFDocument(data: try! host.data(ofType: "com.adobe.pdf"))! }

        step { m.change("Move") { m.setPages([m.pages[2], m.pages[0]]) } }
        ok(texts() == ["Charl", "Alpha"], "reorder and delete pages"); m.undo!.undo()
        ok(texts() == ["Alpha", "Bravo", "Charl"], "undo restores pages"); m.undo!.redo(); ok(texts() == ["Charl", "Alpha"], "redo"); m.undo!.undo()

        let box = CGRect(x: 72, y: 490, width: 200, height: 40), hl = PDFAnnotation(bounds: box, forType: .highlight, withProperties: nil); hl.contents = "keep me"
        step { m.add([(hl, m.pages[0])], "Highlight") }
        let mark = NSImage(size: NSSize(width: 80, height: 40), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        step { m.add([(ImageStamp(mark, center: CGPoint(x: 300, y: 200), width: 120, turn: 0), m.pages[0])], "Place") }
        var r = reload(); ok(r.page(at: 0)!.annotations.contains { $0.contents == "keep me" }, "highlight survives save")
        let bmp = NSBitmapImageRep(data: r.page(at: 0)!.thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox).tiffRepresentation!)!
        let px = bmp.colorAt(x: bmp.pixelsWide * 300 / 612, y: bmp.pixelsHigh * 592 / 792)!.usingColorSpace(.sRGB)!
        ok(px.redComponent > 0.8 && px.greenComponent < 0.4, "signature survives save")

        step { m.stampText("P{page}/{pages}", .footer, 11) }
        ok(m.pages[1].string!.contains("P2/3") && m.pages[0].annotations.count == 2, "page numbers keep text and markup")

        let rd = PDFAnnotation(bounds: box, forType: .square, withProperties: nil); rd.userName = Engine.redactMark
        step { m.add([(rd, m.pages[1])], "Mark") }; step { m.applyRedactions() }; r = reload()
        ok(!(r.string ?? "").contains("Bravo") && r.page(at: 1)!.annotations.isEmpty, "redacted text is gone from the saved file")
        ok((r.page(at: 1)!.pageRef!.dictionary.flatMap { d -> Bool in var res: CGPDFDictionaryRef?, f: CGPDFDictionaryRef?; return CGPDFDictionaryGetDictionary(d, "Resources", &res) && CGPDFDictionaryGetDictionary(res!, "Font", &f) }) == false, "redacted page holds no text objects")
        m.undo!.undo(); ok(m.pages[1].string!.contains("Bravo"), "undo redaction before saving")

        let rots = [0, 90, 180, 270], scans = rots.map { Engine.redact(textPage("Quarterly report", rotation: $0), [])! }
        let images = scans.map { Engine.displayImage($0)! }, lock = NSLock()
        var found: [Int: [Engine.Line]] = [:]
        DispatchQueue.concurrentPerform(iterations: 4) { i in let l = (try? Engine.recognize(images[i])) ?? []; lock.withLock { found[i] = l } }
        for (i, rot) in rots.enumerated() {
            ok((scans[i].string ?? "").isEmpty, "scan \(rot)° starts without text")
            let done = Engine.addTextLayer(scans[i], found[i]!)!
            ok((done.string ?? "").contains("Quarterly report"), "OCR \(rot)°")
            let d = PDFDocument(); d.insert(done, at: 0)
            let s = d.findString("Quarterly", withOptions: []).first!.bounds(for: done).applying(Engine.displayToPage(done.bounds(for: .cropBox), rot).inverted())
            ok(abs(s.minX - 72) < 12 && abs(s.minY - 500) < 25, "OCR text sits on the words \(rot)°")
        }

        m.password = "s3cret"; let locked = reload()
        ok(locked.isLocked && !locked.unlock(withPassword: "no") && locked.unlock(withPassword: "s3cret"), "password protects the file")
        let open = Engine.document(try! Engine.pages(locked, password: "s3cret")), plain = PDFDocument(data: open.dataRepresentation()!)!
        ok(!plain.isEncrypted && plain.pageCount == 3, "password removal"); m.password = nil
        ok(try! Engine.copy(m.pdf, [1]).pageCount == 1 && m.pdf.pageCount == 3, "extract leaves the original alone")
        ok(try! Engine.docx(m.pdf).starts(with: [0x50, 0x4B]), "Word export")
        let long = (0..<200).map { $0 == 120 ? "The lease ends in March." : String(repeating: "filler line ", count: 50) }
        let hit = AI.context(long, "When does the lease end?", budget: 7_000), skim = AI.context(long, "Summarize this document", budget: 7_000)
        ok(hit.text.contains("[Page 121]\nThe lease") && hit.text.utf8.count < 8_000 && hit.note != nil, "Ask AI finds the right page in a long file")
        ok(skim.text.contains("[Page 1]") && skim.text.utf8.count < 8_000 && AI.context(["a"], "b", budget: 100).note == nil, "Ask AI samples long files and says so")
        ok(try! AI.delta(.claude, #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#) == "Hi" && AI.delta(.ollama, #"{"message":{"content":"Hi"}}"#) == "Hi"
            && AI.delta(.other, #"data: {"choices":[{"delta":{"content":"Hi"}}]}"#) == "Hi" && AI.delta(.other, "data: [DONE]") == nil && (try? AI.delta(.claude, #"data: {"type":"error","error":{"message":"x"}}"#)) == nil, "Ask AI reads every stream format")
        func req(_ base: String) -> URLRequest? { try? AI.request(.other, model: "m", key: "k", base: base, system: "", log: []) }
        ok(req("http://example.com/v1") == nil && req("http://localhost:1234/v1") != nil && req("https://example.com/v1")?.url?.path == "/v1/chat/completions", "API keys never travel over plain http")
        let rich = AI.rich("Due [p. 3], see [x](https://evil.example)"); ok(rich.runs.compactMap(\.link) == [URL(string: "page:3")!], "answers link to pages only")
        NSApp.setActivationPolicy(.accessory)
        let w = NSWindow(contentViewController: NSHostingController(rootView: SignSheet(model: m))); w.setFrameOrigin(NSPoint(x: -4000, y: 0)); w.orderFront(nil)
        func spin(_ t: Double) { let end = Date(timeIntervalSinceNow: t); while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(e) } } }
        func ink() -> Int {
            let v = w.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
            let s = r.pixelsWide / Int(v.bounds.width); var c = 0
            for x in stride(from: 60 * s, to: 440 * s, by: s) { for y in stride(from: 125 * s, to: 240 * s, by: s) { if let k = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), k.brightnessComponent < 0.3, k.alphaComponent > 0.5 { c += 1 } } }
            return c
        }
        func mouse(_ t: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) { w.sendEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
        spin(0.4); let before = ink(), midY = w.contentView!.bounds.height - 180
        mouse(.leftMouseDown, 100, midY); for i in 1...20 { mouse(.leftMouseDragged, 100 + CGFloat(i) * 12, midY + CGFloat(i % 5) * 8); spin(0.01) }; mouse(.leftMouseUp, 340, midY); spin(0.3)
        ok(ink() > before + 100, "signature pad draws with the mouse (\(before) → \(ink()))"); w.close()
        do {
        let a = FWDocument(pages: [textPage("One"), textPage("Two"), textPage("Three")]), b = FWDocument(pages: [textPage("Other")]), am = a.model!
        am.pageIndex = 1; am.addBookmark("Second"); am.comment("Look here"); let note = am.comments[0].0; am.reply(note, "Done")
        let back = PDFDocument(data: try! a.data(ofType: "com.adobe.pdf"))!
        ok(back.outlineRoot?.child(at: 0)?.label == "Second" && back.outlineRoot?.child(at: 0)?.destination?.page.map { back.index(for: $0) } == 1, "bookmark survives saving")
        ok((0..<3).compactMap { back.page(at: $0) }.flatMap(\.annotations).contains { $0.contents?.contains("Look here") == true && $0.contents?.contains("Done") == true }, "comment and reply survive saving")
        am.move([0], onto: 2); ok(am.pages.map { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) } == ["Two", "Three", "One"], "page dragged to a new place")
        am.blank(after: 0); ok(am.pdf.pageCount == 4 && am.pages[1].string?.isEmpty != false, "blank page inserted between pages")
        a.updateChangeCount(.changeCleared)
        let s = Shell.shared; s.show(a); s.show(b); ok(s.docs.count == 2 && s.document as? FWDocument === b && a.windowControllers.isEmpty, "two files share one window")
        s.show(a); a.close(); ok(s.docs.count == 1 && s.doc === b && s.window?.isVisible == true, "closing a tab shows its neighbour"); b.close(); ok(s.doc == nil && s.window?.isVisible == true, "closing the last tab shows Home"); s.window?.close()
        }
        ok(Updates.newer("v0.10.0", than: "0.9.1") && !Updates.newer("v0.2.0", than: "0.2.0"), "update versions compare as numbers")
        print("\(n) checks passed")
    }
}
