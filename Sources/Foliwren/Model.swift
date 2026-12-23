import AppKit
import AVFoundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum Tool: String, CaseIterable, Identifiable {
    case select = "Select", highlight = "Highlight", underline = "Underline", strike = "Strikethrough", note = "Note", text = "Text box",
         ink = "Draw", rect = "Rectangle", oval = "Oval", line = "Line", arrow = "Arrow", erase = "Erase", place = "Place", redact = "Redact", crop = "Crop"
    var id: Self { self }
    static let dock: [[Tool]] = [[.select], [.highlight, .underline, .strike], [.note, .text, .ink], [.rect, .oval, .line, .arrow], [.erase]]
    var symbol: String {
        switch self {
        case .select: "cursorarrow"; case .highlight: "highlighter"; case .underline: "underline"; case .strike: "strikethrough"
        case .note: "note.text"; case .text: "character.textbox"; case .ink: "scribble"; case .rect: "rectangle"; case .oval: "oval"
        case .line: "line.diagonal"; case .arrow: "arrow.up.right"; case .erase: "eraser"; case .place: "signature"; case .redact: "rectangle.fill"; case .crop: "crop"
        }
    }
}

enum Action: String, CaseIterable, Identifiable {
    case sign = "Sign", organize = "Organize Pages", ocr = "Recognize Text (OCR)", stamp = "Rubber Stamp", insert = "Insert Files", pageText = "Watermark & Numbers",
         crop = "Crop Page", redact = "Redact", protect = "Add Password", unlock = "Remove Password", flatten = "Flatten Markup",
         compress = "Compress", split = "Split", word = "Export to Word", text = "Export to Text", images = "Export to Images", speak = "Read Aloud", ask = "Ask AI"
    var id: Self { self }
    /// Every tool keeps one colour everywhere, so the eye finds it before the label.
    var hue: Color {
        switch self {
        case .sign: Color(hue: 0.71, saturation: 0.62, brightness: 0.88); case .stamp: Color(hue: 0.38, saturation: 0.72, brightness: 0.66)
        case .pageText, .images: Color(hue: 0.57, saturation: 0.78, brightness: 0.86); case .crop, .insert: Color(hue: 0.07, saturation: 0.8, brightness: 0.92)
        case .organize, .text: Color(hue: 0.46, saturation: 0.85, brightness: 0.62); case .split: Color(hue: 0.92, saturation: 0.62, brightness: 0.88)
        case .ocr, .word: Color(hue: 0.61, saturation: 0.72, brightness: 0.92); case .redact: Color(hue: 0.99, saturation: 0.7, brightness: 0.86)
        case .protect: Color(hue: 0.11, saturation: 0.88, brightness: 0.86); case .unlock: Color(hue: 0.32, saturation: 0.6, brightness: 0.66)
        case .flatten: Color(hue: 0.77, saturation: 0.55, brightness: 0.8); case .compress: Color(hue: 0.03, saturation: 0.72, brightness: 0.92)
        case .speak: Color(hue: 0.84, saturation: 0.55, brightness: 0.82); case .ask: Color(hue: 0.74, saturation: 0.6, brightness: 0.92)
        }
    }
    static let groups: [(String, [Action])] = [("Fill and edit", [.sign, .stamp, .pageText, .crop]), ("Pages", [.organize, .insert, .split, .ocr]),
        ("Protect", [.redact, .protect, .unlock, .flatten]), ("Export", [.word, .text, .images, .compress, .speak])]
    /// Label for tiles, where space is tight.
    var short: String {
        switch self { case .organize: "Organize"; case .ocr: "OCR"; case .insert: "Insert"; case .pageText: "Watermark"; case .protect: "Lock"; case .unlock: "Unlock"; case .flatten: "Flatten"; case .word: "Word"; case .text: "Text"; case .images: "Images"; case .crop: "Crop"; default: rawValue }
    }
    var symbol: String {
        switch self {
        case .sign: "signature"; case .organize: "square.grid.2x2"; case .ocr: "text.viewfinder"; case .stamp: "checkmark.seal"; case .insert: "doc.badge.plus"
        case .pageText: "textformat.123"; case .crop: "crop"; case .redact: "rectangle.fill.badge.xmark"; case .protect: "lock"; case .unlock: "lock.open"
        case .flatten: "square.stack.3d.down.right"; case .compress: "arrow.down.right.and.arrow.up.left"; case .split: "scissors"
        case .word: "doc.richtext"; case .text: "doc.plaintext"; case .images: "photo.on.rectangle"; case .speak: "speaker.wave.2"; case .ask: "sparkles"
        }
    }
}

enum Sheet: String, Identifiable { case sign, pageText, protect, split; var id: Self { self } }

@MainActor final class DocModel: ObservableObject {
    @Published var pdf: PDFDocument { didSet { view.document = pdf; revision += 1 } }
    @Published var tool = Tool.select { didSet { view.toolChanged() } }
    @Published var color = Color(red: 1, green: 0.8, blue: 0.2)
    @Published var lineWidth = 2.0
    @Published var organizing = false
    @Published var showTools = true
    @Published var asking = false
    let ask = Asker()
    @Published var sheet: Sheet?
    @Published var revision = 0 { didSet { subtitle() } }
    var pageIndex = 0 { // not published: scrolling must not redraw the window
        didSet { subtitle() } }
    @Published var progress: (label: String, value: Double)?
    @Published var toast: String?
    @Published var results: [PDFSelection] = []
    @Published var speaking = false
    let view = CanvasView()
    var password: String?
    var placing: CGImage?; var placingWidth: CGFloat = 170
    weak var owner: NSDocument?
    var cancelled = false
    private let speech = AVSpeechSynthesizer()
    var undo: UndoManager? { owner?.undoManager }
    var restricted: Bool { pdf.isEncrypted && pdf.permissionsStatus != .owner && password == nil }
    var nsColor: NSColor { NSColor(color).usingColorSpace(.sRGB) ?? .systemYellow }
    var name: String { (owner?.fileURL?.deletingPathExtension().lastPathComponent) ?? owner?.displayName ?? "Document" }

    init(_ pdf: PDFDocument) {
        self.pdf = pdf
        view.model = self; view.document = pdf
        NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, let p = self.view.currentPage else { return }; self.pageIndex = self.pdf.index(for: p) }
        }
    }

    func subtitle() { view.window?.subtitle = "Page \(pageIndex + 1) of \(pdf.pageCount)" }
    func say(_ s: String) {
        toast = s
        Task { try? await Task.sleep(for: .seconds(3)); if toast == s { toast = nil } }
    }
    func fail(_ e: Error) { let a = NSAlert(error: e); a.runModal() }
    /// Files locked by their author stay read-only.
    func editable() -> Bool {
        if restricted { fail(FWError("The author of this PDF restricted changes. You can read it, but editing needs the owner password.")) }
        return !restricted
    }

    // MARK: Undoable annotation edits

    func add(_ anns: [(PDFAnnotation, PDFPage)], _ name: String) {
        guard editable() else { return }
        for (a, p) in anns { if a.userName == nil { a.userName = NSFullUserName() }; a.modificationDate = Date(); p.addAnnotation(a) }
        undo?.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.remove(anns, name) } }
        undo?.setActionName(name); touch()
    }
    func remove(_ anns: [(PDFAnnotation, PDFPage)], _ name: String) {
        guard editable() else { return }
        for (a, p) in anns { p.removeAnnotation(a) }
        view.selected = nil
        undo?.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.add(anns, name) } }
        undo?.setActionName(name); touch()
    }
    func edit(_ a: PDFAnnotation, from old: (CGRect, String?)? = nil, bounds: CGRect, contents: String?) {
        guard editable() else { return }
        let old = old ?? (a.bounds, a.contents)
        a.bounds = bounds; a.contents = contents
        undo?.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.edit(a, bounds: old.0, contents: old.1) } }
        undo?.setActionName("Edit Markup"); touch()
    }
    /// Page previews are drawn one at a time off the main thread and kept until something changes.
    actor Previews {
        private let cache = NSCache<PDFPage, NSImage>(); private var seen = -1
        func image(_ p: PDFPage, _ revision: Int) -> NSImage? {
            if revision != seen { cache.removeAllObjects(); cache.countLimit = 300; seen = revision }
            if let i = cache.object(forKey: p) { return i }
            guard !Task.isCancelled else { return nil }
            let i = p.thumbnail(of: CGSize(width: 280, height: 360), for: .cropBox); cache.setObject(i, forKey: p); return i
        }
    }
    let previews = Previews()
    func touch() { revision += 1; view.refresh() }

    // MARK: Undoable page edits. A memento of page objects, so undo restores the exact originals.

    private struct PageState { let page: PDFPage; let annotations: [PDFAnnotation]; let rotation: Int; let crop: CGRect }
    private func capture() -> [PageState] {
        pages.map { PageState(page: $0, annotations: $0.annotations, rotation: $0.rotation, crop: $0.bounds(for: .cropBox)) }
    }
    var pages: [PDFPage] { (0..<pdf.pageCount).compactMap { pdf.page(at: $0) } }

    func setPages(_ target: [PDFPage]) {
        for (i, p) in target.enumerated() where i >= pdf.pageCount || pdf.page(at: i) !== p {
            if let j = pages.firstIndex(where: { $0 === p }) { pdf.removePage(at: j) }
            pdf.insert(p, at: min(i, pdf.pageCount))
        }
        while pdf.pageCount > target.count { pdf.removePage(at: pdf.pageCount - 1) }
    }
    private func restore(_ s: [PageState], _ name: String) {
        let now = capture()
        setPages(s.map(\.page))
        for st in now { st.annotations.forEach { st.page.removeAnnotation($0) } }
        for st in s {
            st.page.annotations.forEach { st.page.removeAnnotation($0) }
            st.annotations.forEach { st.page.addAnnotation($0) }
            st.page.rotation = st.rotation; st.page.setBounds(st.crop, for: .cropBox)
        }
        register(now, name)
    }
    private func register(_ old: [PageState], _ name: String) {
        undo?.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.restore(old, name) } }
        undo?.setActionName(name); view.selected = nil; view.layoutDocumentView(); touch()
    }
    func change(_ name: String, _ body: () -> Void) {
        guard editable() else { return }
        let old = capture(); body(); register(old, name)
    }
    /// Swaps pages for rebuilt versions, moving their markup across.
    func replace(_ swaps: [(old: PDFPage, new: PDFPage)], _ name: String, keep: (PDFPage, PDFAnnotation) -> Bool = { _, _ in true }) {
        let at = pageIndex
        change(name) {
            var list = pages
            for (old, new) in swaps {
                guard let i = list.firstIndex(where: { $0 === old }) else { continue }
                for a in old.annotations { old.removeAnnotation(a); if keep(old, a) { new.addAnnotation(a) } }
                list[i] = new
            }
            setPages(list)
        }
        if let p = pdf.page(at: at) { view.go(to: p) }
    }

    // MARK: Actions

    func run(_ a: Action) {
        if [.sign, .organize, .ocr, .stamp, .insert, .pageText, .crop, .redact, .protect, .unlock, .flatten].contains(a), a != .organize, !editable() { return }
        if [.word, .text, .images, .split, .compress, .speak, .ask].contains(a), restricted, !pdf.allowsCopying { _ = editable(); return }
        if a != .organize, a != .ask { organizing = false }
        switch a {
        case .organize: organizing.toggle()
        case .ask: if asking && showTools { showTools = false } else { asking = true; showTools = true }
        case .sign: sheet = .sign
        case .pageText: sheet = .pageText
        case .protect: sheet = .protect
        case .split: sheet = .split
        case .crop: tool = .crop; say("Drag over the area to keep")
        case .redact: tool = .redact; say("Drag over anything to remove, then choose Apply")
        case .stamp: chooseStamp()
        case .insert: insertFiles(at: pageIndex + 1)
        case .ocr: Task { await ocr() }
        case .speak: speak()
        case .unlock:
            guard pdf.isEncrypted else { return say("This PDF has no password") }
            attempt { let d = Engine.document(try Engine.pages(self.pdf, password: self.password)); save(d.dataRepresentation(), "\(name) unlocked", .pdf) }
        case .flatten: save(pdf.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true]), "\(name) flattened", .pdf)
        case .compress: compress()
        case .word: attempt { try self.needText(); self.save(try Engine.docx(self.pdf), self.name, UTType("org.openxmlformats.wordprocessingml.document")!) }
        case .text: attempt { try self.needText(); self.save(self.pdf.string?.data(using: .utf8), self.name, .plainText) }
        case .images: exportImages()
        }
    }
    func attempt(_ f: () throws -> Void) { do { try f() } catch { fail(error) } }
    private func needText() throws {
        if (pdf.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw FWError("There is no text in this PDF yet. Run Recognize Text (OCR) first.") }
    }

    func save(_ data: Data?, _ name: String, _ type: UTType) {
        guard let data else { return fail(FWError("The file could not be created.")) }
        let p = NSSavePanel(); p.allowedContentTypes = [type]; p.nameFieldStringValue = name
        guard p.runModal() == .OK, let u = p.url else { return }
        attempt { try data.write(to: u, options: .atomic); say("Saved \(u.lastPathComponent), \(Self.size(data.count))"); NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }
    static func size(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
    private func folder(_ prompt: String) -> URL? {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = prompt
        return p.runModal() == .OK ? p.url : nil
    }
    /// Never overwrites: picks the next free name.
    private func free(_ dir: URL, _ base: String, _ ext: String) -> URL {
        var u = dir.appendingPathComponent("\(base).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = dir.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
        return u
    }

    func ocr() async {
        guard progress == nil else { return }
        let todo = pages.filter { ($0.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count < 8 }
        guard !todo.isEmpty else { return say("Every page already has selectable text") }
        cancelled = false; var swaps: [(old: PDFPage, new: PDFPage)] = []
        for (i, p) in todo.enumerated() {
            progress = ("Recognizing page \(i + 1) of \(todo.count)", Double(i) / Double(todo.count))
            guard let img = Engine.displayImage(p) else { continue }
            do {
                let lines = try await Task.detached(priority: .userInitiated) { try Engine.recognize(img) }.value
                if !lines.isEmpty, let n = Engine.addTextLayer(p, lines) { swaps.append((p, n)) }
            } catch { progress = nil; return fail(error) }
            if cancelled { progress = nil; return say("Stopped. Nothing changed.") }
        }
        progress = nil
        guard !swaps.isEmpty else { return say("No text found") }
        replace(swaps, "Recognize Text"); say("Text is now selectable on \(swaps.count) page\(swaps.count == 1 ? "" : "s")")
    }

    var redactions: [(PDFPage, [CGRect])] {
        pages.compactMap { p in let r = p.annotations.filter { $0.userName == Engine.redactMark }.map(\.bounds); return r.isEmpty ? nil : (p, r) }
    }
    func applyRedactions() {
        let marks = redactions
        var swaps: [(old: PDFPage, new: PDFPage)] = []
        for (p, r) in marks {
            guard let n = Engine.redact(p, r) else { return fail(FWError("A page could not be redacted. Nothing was changed.")) }
            swaps.append((p, n))
        }
        replace(swaps, "Redact") { page, a in a.userName != Engine.redactMark && !(marks.first { $0.0 === page }?.1.contains { $0.intersects(a.bounds) } ?? false) }
        tool = .select; say("Permanently removed. Save to keep the change.")
    }

    func stampText(_ text: String, _ place: Engine.Place, _ size: CGFloat) {
        let all = pages
        replace(all.enumerated().compactMap { i, p in
            let s = text.replacingOccurrences(of: "{page}", with: "\(i + 1)").replacingOccurrences(of: "{pages}", with: "\(all.count)")
            return Engine.overlay(p) { Engine.drawText(s, place, size, $0, $1) }.map { (p, $0) }
        }, place.rawValue)
    }

    func insertFiles(at i: Int) {
        guard editable() else { return }
        let p = NSOpenPanel(); p.allowedContentTypes = [.pdf, .image]; p.allowsMultipleSelection = true; p.prompt = "Insert"
        guard p.runModal() == .OK else { return }
        attempt { let new = try Engine.pages(from: p.urls); change("Insert Pages") { var l = pages; l.insert(contentsOf: new, at: min(i, l.count)); setPages(l) } }
    }

    func split(every n: Int) {
        guard n > 0, let dir = folder("Split Here") else { return }
        attempt {
            var part = 0
            for s in stride(from: 0, to: pdf.pageCount, by: n) {
                part += 1
                let d = try Engine.copy(pdf, Array(s..<min(s + n, pdf.pageCount)), password: password)
                guard d.write(to: free(dir, "\(name) part \(part)", "pdf")) else { throw FWError("Part \(part) could not be saved.") }
            }
            say("Saved \(part) files"); NSWorkspace.shared.open(dir)
        }
    }

    private func exportImages() {
        guard let dir = folder("Export Here") else { return }
        attempt {
            for (i, p) in pages.enumerated() {
                let s = Engine.displaySize(p), img = p.thumbnail(of: CGSize(width: s.width * 2, height: s.height * 2), for: .cropBox)
                guard let t = img.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { throw FWError("Page \(i + 1) could not be exported.") }
                try d.write(to: free(dir, "\(name) page \(i + 1)", "png"))
            }
            say("Saved \(pdf.pageCount) images"); NSWorkspace.shared.open(dir)
        }
    }

    private func compress() {
        guard let before = pdf.dataRepresentation()?.count,
              let d = pdf.dataRepresentation(options: [PDFDocumentWriteOption.saveImagesAsJPEGOption: true, PDFDocumentWriteOption.optimizeImagesForScreenOption: true]) else { return fail(FWError("This PDF could not be compressed.")) }
        guard d.count < before * 95 / 100 else { return say("This PDF is already as small as it gets") }
        save(d, "\(name) compressed", .pdf)
    }

    private func speak() {
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate); speaking = false; return }
        let s = (pageIndex..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        guard !s.isEmpty else { return say("No text to read. Run OCR first.") }
        speech.speak(AVSpeechUtterance(string: s)); speaking = true
    }
    func stopSpeaking() { speech.stopSpeaking(at: .immediate) }

    private func chooseStamp() {
        let a = NSAlert(); a.messageText = "Rubber stamp"; a.informativeText = "Pick one or type your own, then click the page."
        let f = NSComboBox(frame: NSRect(x: 0, y: 0, width: 240, height: 26)); f.addItems(withObjectValues: ["APPROVED", "DRAFT", "CONFIDENTIAL", "PAID", "RECEIVED", "FINAL", "✓", "✗"]); f.selectItem(at: 0)
        a.accessoryView = f; a.addButton(withTitle: "Place"); a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn, !f.stringValue.isEmpty else { return }
        let c = f.stringValue == "✓" ? NSColor.systemGreen : NSColor.systemRed, mark = f.stringValue.count == 1
        let s = NSAttributedString(string: f.stringValue, attributes: [.font: NSFont.systemFont(ofSize: 80, weight: .heavy), .foregroundColor: c])
        let m = s.size(), img = NSImage(size: NSSize(width: m.width + 60, height: m.height + 30), flipped: false) { r in
            if !mark { c.setStroke(); let b = NSBezierPath(roundedRect: r.insetBy(dx: 6, dy: 6), xRadius: 16, yRadius: 16); b.lineWidth = 8; b.stroke() }
            s.draw(at: NSPoint(x: 30, y: 15)); return true
        }
        place(img, width: mark ? 34 : 170)
    }
    func place(_ image: NSImage, width: CGFloat = 170) {
        guard let c = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        placing = c; placingWidth = width; tool = .place; say("Click the page to place it")
    }

    func search(_ q: String) {
        results = q.count < 2 ? [] : pdf.findString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
        results.forEach { $0.color = .systemYellow.withAlphaComponent(0.5) }
        view.highlightedSelections = results.isEmpty ? nil : results
        if let f = results.first { view.go(to: f) }
    }
    static let markupTypes: Set = ["Highlight", "Underline", "StrikeOut", "Text", "FreeText", "Ink", "Square", "Circle", "Line", "Stamp"]
    var comments: [(PDFAnnotation, PDFPage)] {
        pages.flatMap { p in p.annotations.filter { Self.markupTypes.contains($0.type ?? "") && $0.userName != Engine.redactMark }.map { ($0, p) } }
    }
}

extension Engine {
    /// Loose copies of every page, free of the source file's password.
    static func pages(_ d: PDFDocument, password: String?) throws -> [PDFPage] {
        let c = try copy(d, password: password)
        return (0..<c.pageCount).compactMap { c.page(at: $0) }.map { objc_setAssociatedObject($0, &sourceKey, c, .OBJC_ASSOCIATION_RETAIN); return $0 }
    }
}
