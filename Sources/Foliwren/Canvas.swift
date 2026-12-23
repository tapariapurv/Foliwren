import AppKit
import PDFKit

/// PDFView plus markup tools. Live strokes and selection handles are drawn on a click-through overlay.
final class CanvasView: PDFView, NSTextFieldDelegate {
    weak var model: DocModel?
    var selected: (PDFAnnotation, PDFPage)? { didSet { overlay.needsDisplay = true } }
    private let overlay = Overlay()
    private var points: [CGPoint] = [], dragPage: PDFPage?, dragStart = CGPoint.zero
    private var moving: (CGRect, String?)?, resizing = false
    private var editor: NSTextField?, editing: (PDFPage, CGRect, PDFAnnotation?)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoScales = true; displayMode = .singlePageContinuous; displaysPageBreaks = true
        pageBreakMargins = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        backgroundColor = .underPageBackgroundColor
        overlay.canvas = self; overlay.autoresizingMask = [.width, .height]; overlay.frame = bounds; addSubview(overlay)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(scrolled), name: .PDFViewScaleChanged, object: self)
        nc.addObserver(self, selector: #selector(scrolled), name: .PDFViewVisiblePagesChanged, object: self)
        nc.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(widgetHit(_:)), name: .PDFViewAnnotationHit, object: self)
        nc.addObserver(self, selector: #selector(formTyped(_:)), name: NSText.didChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// Only a selection or a live stroke needs to follow the page.
    @objc private func scrolled() { if selected != nil || !points.isEmpty || model?.boxes == true || model?.spelling == true { redraw() } }
    @objc private func redraw() { overlay.needsDisplay = true }
    // PDFKit does not report form edits, so mark the document changed when a field is used.
    @objc private func widgetHit(_ n: Notification) {
        if (n.userInfo?["PDFAnnotationHit"] as? PDFAnnotation)?.type == "Widget" { model?.owner?.updateChangeCount(.changeDone) }
    }
    @objc private func formTyped(_ n: Notification) {
        guard let v = n.object as? NSView, v.isDescendant(of: self), editor?.currentEditor() !== v else { return }
        model?.owner?.updateChangeCount(.changeDone)
    }
    func refresh(_ only: PDFPage? = nil) { for p in only.map({ [$0] }) ?? visiblePages { annotationsChanged(on: p) }; redraw() }
    func toolChanged() { commitText(); selected = nil; clearSelection(); window?.invalidateCursorRects(for: self) }

    private func hit(_ e: NSEvent) -> (PDFPage, CGPoint)? {
        let v = convert(e.locationInWindow, from: nil)
        return page(for: v, nearest: false).map { ($0, convert(v, to: $0)) }
    }
    private func markup(_ page: PDFPage, _ pt: CGPoint) -> PDFAnnotation? {
        page.annotations.last { DocModel.markupTypes.contains($0.type ?? "") && $0.bounds.insetBy(dx: -3, dy: -3).contains(pt) }
    }
    fileprivate func handle(_ a: PDFAnnotation, _ page: PDFPage) -> CGRect? {
        guard ["FreeText", "Square", "Circle", "Stamp"].contains(a.type ?? "") else { return nil }
        let r = convert(a.bounds, from: page); return CGRect(x: r.maxX - 5, y: r.minY - 5, width: 10, height: 10)
    }

    override func mouseDown(with e: NSEvent) {
        guard let m = model else { return super.mouseDown(with: e) }
        commitText(); window?.makeFirstResponder(self)
        guard let (page, pt) = hit(e) else { selected = nil; return super.mouseDown(with: e) }
        dragPage = page; dragStart = pt
        switch m.tool {
        case .select:
            if let (a, p) = selected, let h = handle(a, p), h.insetBy(dx: -4, dy: -4).contains(convert(e.locationInWindow, from: nil)) { resizing = true; moving = (a.bounds, a.contents); return }
            guard let a = markup(page, pt) else { selected = nil; dragPage = nil; return super.mouseDown(with: e) }
            selected = (a, page)
            if e.clickCount == 2 { a.type == "FreeText" ? beginText(page, a.bounds, a) : promptNote(a) } else { moving = (a.bounds, a.contents) }
        case .highlight, .underline, .strike: super.mouseDown(with: e); if NSEvent.pressedMouseButtons == 0 { markSelection() }
        case .note:
            guard let s = ask("Note", "") else { return }
            let a = PDFAnnotation(bounds: CGRect(x: pt.x - 12, y: pt.y - 12, width: 24, height: 24), forType: .text, withProperties: nil)
            a.contents = s; a.color = m.nsColor; a.iconType = .comment; m.add([(a, page)], "Add Note")
        case .text: beginText(page, CGRect(x: pt.x, y: pt.y - 12, width: 220, height: 24), nil)
        case .place:
            guard let img = m.placing else { return }
            let a = ImageStamp(img, center: pt, width: m.placingWidth, turn: page.rotation)
            m.add([(a, page)], "Place"); if !m.keepPlacing { m.tool = .select; selected = (a, page) }
        case .erase: if let a = markup(page, pt) { m.remove([(a, page)], "Erase") }
        default: points = [pt]
        }
    }

    override func mouseDragged(with e: NSEvent) {
        guard let m = model, let page = dragPage else { return super.mouseDragged(with: e) }
        let pt = convert(convert(e.locationInWindow, from: nil), to: page)
        switch m.tool {
        case .select:
            guard let (a, _) = selected, let o = moving?.0 else { return }
            if resizing {
                let top = o.maxY, w = max(12, pt.x - o.minX)
                let h = a.type == "Stamp" ? w * o.height / o.width : max(12, top - pt.y)
                a.bounds = CGRect(x: o.minX, y: top - h, width: w, height: h)
            } else { a.bounds = o.offsetBy(dx: pt.x - dragStart.x, dy: pt.y - dragStart.y) }
            refresh(page)
        case .highlight, .underline, .strike: super.mouseDragged(with: e)
        case .erase: if let a = markup(page, pt) { m.remove([(a, page)], "Erase") }
        case .ink: points.append(pt); redraw()
        case .rect, .oval, .line, .arrow, .redact, .crop, .link: points = [dragStart, pt]; redraw()
        default: break
        }
    }

    override func mouseUp(with e: NSEvent) {
        guard let m = model, let page = dragPage else { return super.mouseUp(with: e) }
        defer { points = []; dragPage = nil; moving = nil; resizing = false; redraw() }
        switch m.tool {
        case .select:
            guard let (a, _) = selected, let o = moving, a.bounds != o.0 else { return }
            m.edit(a, from: o, bounds: a.bounds, contents: a.contents)
        case .highlight, .underline, .strike: super.mouseUp(with: e); markSelection()
        case .ink, .rect, .oval, .line, .arrow, .redact, .crop, .link: finish(page)
        default: break
        }
    }

    private func markSelection() {
        guard let m = model, let s = currentSelection else { return }
        let type: PDFAnnotationSubtype = m.tool == .underline ? .underline : m.tool == .strike ? .strikeOut : .highlight
        let anns = s.selectionsByLine().flatMap { l in l.pages.map { p -> (PDFAnnotation, PDFPage) in
            let a = PDFAnnotation(bounds: l.bounds(for: p), forType: type, withProperties: nil)
            a.color = m.nsColor; return (a, p) } }.filter { $0.0.bounds.width > 1 }
        clearSelection(); if !anns.isEmpty { m.add(anns, m.tool.rawValue) }
    }

    private func finish(_ page: PDFPage) {
        guard let m = model, points.count > 1, let first = points.first, let last = points.last else { return }
        let w = m.lineWidth
        let xs = points.map(\.x), ys = points.map(\.y)
        let r = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        guard max(r.width, r.height) > 3 else { return }
        let box = r.insetBy(dx: -w * 4, dy: -w * 4), rel = { (p: CGPoint) in CGPoint(x: p.x - box.minX, y: p.y - box.minY) }
        let border = PDFBorder(); border.lineWidth = w
        let a: PDFAnnotation
        switch m.tool {
        case .crop:
            guard r.width > 20, r.height > 20 else { return }
            m.change("Crop") { page.setBounds(r.intersection(page.bounds(for: .cropBox)), for: .cropBox) }; m.tool = .select; return
        case .link:
            points = []; redraw(); m.tool = .select
            guard var s = ask("Link to web address", "https://") else { return }
            if !s.contains(":") { s = "https://" + s }
            guard let u = URL(string: s), ["http", "https", "mailto"].contains(u.scheme?.lowercased()) else { return m.say("That is not a web address") }
            a = PDFAnnotation(bounds: r, forType: .link, withProperties: nil); a.url = u; m.add([(a, page)], "Add Link"); return
        case .redact:
            a = PDFAnnotation(bounds: r, forType: .square, withProperties: nil)
            a.userName = Engine.redactMark; a.color = .systemRed; a.interiorColor = NSColor.systemRed.withAlphaComponent(0.2); a.border = border
            m.add([(a, page)], "Mark for Redaction"); return
        case .ink:
            a = PDFAnnotation(bounds: box, forType: .ink, withProperties: nil)
            let p = NSBezierPath(); p.move(to: rel(first)); points.dropFirst().forEach { p.line(to: rel($0)) }; a.add(p)
        case .line, .arrow:
            a = PDFAnnotation(bounds: box, forType: .line, withProperties: nil)
            a.startPoint = rel(first); a.endPoint = rel(last); if m.tool == .arrow { a.endLineStyle = .closedArrow; a.interiorColor = m.nsColor }
        default: a = PDFAnnotation(bounds: r, forType: m.tool == .oval ? .circle : .square, withProperties: nil)
        }
        a.color = m.nsColor; a.border = border
        m.add([(a, page)], m.tool.rawValue)
    }

    // MARK: Text

    private func beginText(_ page: PDFPage, _ rect: CGRect, _ existing: PDFAnnotation?) {
        guard model?.editable() == true else { return }
        let f = NSTextField(frame: convert(rect, from: page).insetBy(dx: -3, dy: -3))
        f.stringValue = existing?.contents ?? ""; f.placeholderString = "Type, then press Return"; f.font = .systemFont(ofSize: 14 * scaleFactor)
        f.delegate = self; f.focusRingType = .none; f.wantsLayer = true; f.layer?.cornerRadius = 4
        f.textColor = .black; f.backgroundColor = .white; f.sizeToFit(); f.frame.size.width = max(260, f.frame.width)
        addSubview(f); editor = f; editing = (page, rect, existing); window?.makeFirstResponder(f)
    }
    func controlTextDidEndEditing(_ n: Notification) { commitText() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard s == #selector(cancelOperation(_:)) else { return false }
        let f = editor; editor = nil; editing = nil; f?.removeFromSuperview(); return true
    }
    private func commitText() {
        guard let f = editor, let (page, r, old) = editing, let m = model else { return }
        editor = nil; editing = nil; let s = f.stringValue; f.removeFromSuperview()
        guard !s.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 14), size = (s as NSString).size(withAttributes: [.font: font])
        let box = CGRect(x: r.minX, y: r.maxY - size.height - 6, width: size.width + 12, height: size.height + 6)
        if let old { if s != old.contents { m.edit(old, bounds: box, contents: s) }; return }
        // ponytail: free text follows page space, so it lies sideways on rotated pages. Draw it like ImageStamp if that matters.
        let a = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
        a.contents = s; a.font = font; a.fontColor = m.nsColor.brightnessComponent > 0.85 && m.nsColor.greenComponent > 0.6 ? .black : m.nsColor; a.color = .clear
        m.add([(a, page)], "Add Text"); m.tool = .select; selected = (a, page)
    }
    private func ask(_ title: String, _ text: String) -> String? {
        let a = NSAlert(); a.messageText = title; let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 72)); f.stringValue = text
        a.accessoryView = f; a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel"); a.window.initialFirstResponder = f
        return a.runModal() == .alertFirstButtonReturn && !f.stringValue.isEmpty ? f.stringValue : nil
    }
    private func promptNote(_ a: PDFAnnotation) {
        moving = nil; if let s = ask("Note", a.contents ?? "") { model?.edit(a, bounds: a.bounds, contents: s) }
    }

    override func keyDown(with e: NSEvent) {
        if [51, 117].contains(e.keyCode), let s = selected { model?.remove([s], "Delete Markup") }
        else if e.keyCode == 53 { model?.tool = .select } else { super.keyDown(with: e) }
    }

    /// Text lines and misspelled words of a page, worked out once.
    private var found: [ObjectIdentifier: (lines: [CGRect], typos: [CGRect])] = [:], foundAt = -1
    private func inspect(_ p: PDFPage) -> (lines: [CGRect], typos: [CGRect]) {
        if foundAt != model?.revision { found = [:]; foundAt = model?.revision ?? 0 }
        if let f = found[ObjectIdentifier(p)] { return f }
        let s = p.string ?? "", all = p.selection(for: NSRange(location: 0, length: (s as NSString).length))
        var typos: [CGRect] = [], at = 0
        while typos.count < 500 {
            let r = NSSpellChecker.shared.checkSpelling(of: s, startingAt: at, language: nil, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
            guard r.length > 0 else { break }
            if let b = p.selection(for: r)?.bounds(for: p) { typos.append(b) }; at = r.upperBound
        }
        let f = ((all?.selectionsByLine() ?? []).map { $0.bounds(for: p) }, typos); found[ObjectIdentifier(p)] = f; return f
    }
    fileprivate func paint() {
        if let m = model, m.boxes || m.spelling {
            for p in visiblePages {
                let f = inspect(p)
                if m.boxes { NSColor.controlAccentColor.withAlphaComponent(0.6).setStroke(); f.lines.forEach { NSBezierPath(rect: convert($0, from: p).insetBy(dx: -1, dy: -1)).stroke() } }
                if m.spelling { NSColor.systemRed.setFill(); f.typos.forEach { let r = convert($0, from: p); CGRect(x: r.minX, y: r.minY - 1, width: r.width, height: 2).fill() } }
            }
        }
        if let (a, p) = selected, p.document != nil {
            let r = convert(a.bounds, from: p).insetBy(dx: -2, dy: -2)
            NSColor.controlAccentColor.setStroke(); let b = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3); b.lineWidth = 1.5; b.stroke()
            if let h = handle(a, p) { NSColor.white.setFill(); let c = NSBezierPath(ovalIn: h); c.fill(); c.lineWidth = 1.5; c.stroke() }
        }
        guard points.count > 1, let page = dragPage, let m = model else { return }
        let v = points.map { convert($0, from: page) }, r = CGRect(x: min(v[0].x, v.last!.x), y: min(v[0].y, v.last!.y), width: abs(v[0].x - v.last!.x), height: abs(v[0].y - v.last!.y))
        let b: NSBezierPath
        switch m.tool {
        case .rect, .redact, .crop, .link: b = NSBezierPath(rect: r)
        case .oval: b = NSBezierPath(ovalIn: r)
        default: b = NSBezierPath(); b.move(to: v[0]); v.dropFirst().forEach { b.line(to: $0) }
        }
        (m.tool == .redact ? NSColor.systemRed : [.crop, .link].contains(m.tool) ? .controlAccentColor : m.nsColor).setStroke()
        b.lineWidth = m.lineWidth * scaleFactor; b.lineCapStyle = .round; b.lineJoinStyle = .round; b.stroke()
    }
}

private final class Overlay: NSView {
    weak var canvas: CanvasView?
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: NSRect) { canvas?.paint() }
}
