import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension Color { static let wren = Color(red: 0.05, green: 0.50, blue: 0.49); static let ember = Color(red: 0.98, green: 0.62, blue: 0.22) }

struct Canvas_: NSViewRepresentable {
    let view: CanvasView
    func makeNSView(context: Context) -> CanvasView { view }
    func updateNSView(_ v: CanvasView, context: Context) {}
}
struct Thumbs: NSViewRepresentable {
    let view: CanvasView
    func makeNSView(context: Context) -> PDFThumbnailView {
        let t = PDFThumbnailView(); t.pdfView = view; t.thumbnailSize = CGSize(width: 120, height: 150); t.backgroundColor = .clear; t.allowsDragging = false; return t
    }
    func updateNSView(_ v: PDFThumbnailView, context: Context) {}
}
extension View {
    @ViewBuilder func glass<S: Shape>(_ s: S, live: Bool = false) -> some View {
        if #available(macOS 26, *) { background(Color(nsColor: .windowBackgroundColor).opacity(0.6), in: s).glassEffect(live ? .regular.interactive() : .regular, in: s) } else { background(.regularMaterial, in: s).overlay(s.stroke(.separator)) }
    }
    @ViewBuilder func glassButton(main: Bool = false) -> some View {
        if #available(macOS 26, *) { if main { buttonStyle(.glassProminent) } else { buttonStyle(.glass) } } else { if main { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) } }
    }
}
/// Neighbouring glass shapes blend and morph as one.
struct GlassGroup<C: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: C
    var body: some View { if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { content } } else { content } }
}
/// Quiet hover and press feedback for every icon and tile.
struct Soft: ButtonStyle {
    var on = false; var radius: CGFloat = 10
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle())
            .background(on ? AnyShapeStyle(Color.wren) : AnyShapeStyle(.primary.opacity(c.isPressed ? 0.14 : hover ? 0.07 : 0)), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).onHover { hover = $0 }
    }
}

/// A tool icon: its own colour, on a soft tile of the same colour.
struct Badge: View {
    let action: Action; var size: CGFloat = 32
    var body: some View {
        let s = RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
        Image(systemName: action.symbol).font(.system(size: size * 0.47, weight: .semibold)).symbolRenderingMode(.hierarchical).foregroundStyle(action.hue)
            .frame(width: size, height: size).background(LinearGradient(colors: [action.hue.opacity(0.12), action.hue.opacity(0.24)], startPoint: .top, endPoint: .bottom), in: s)
            .overlay(s.strokeBorder(action.hue.opacity(0.18))).accessibilityHidden(true)
    }
}

// MARK: Organize

struct Preview: View {
    let page: PDFPage, model: DocModel; var size = CGSize(width: 140, height: 180)
    @State private var image: NSImage?
    var body: some View {
        Group { if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) } else { Color(nsColor: .textBackgroundColor).aspectRatio(0.77, contentMode: .fit) } }
            .clipShape(RoundedRectangle(cornerRadius: 4)).frame(maxWidth: size.width, maxHeight: size.height)
            .task(id: model.revision) { if let i = await model.previews.image(page, model.revision) { image = i } }
    }
}

struct Organizer: View {
    @ObservedObject var model: DocModel
    @State private var picked: Set<ObjectIdentifier> = []
    private var chosen: [Int] { model.pages.indices.filter { picked.contains(ObjectIdentifier(model.pages[$0])) } }

    var body: some View {
        let _ = model.revision; let pages = model.pages; let sel = chosen
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(sel.isEmpty ? "Drag pages to reorder" : "\(sel.count) selected").lineLimit(1).fixedSize().foregroundStyle(.secondary); Spacer()
                Button("Insert", systemImage: "plus") { model.insertFiles(at: (sel.last ?? pages.count - 1) + 1) }
                Button("Blank Page", systemImage: "doc") { model.blank(after: sel.last ?? pages.count - 1) }
                Group {
                    Button("Rotate", systemImage: "rotate.right") { model.rotate(sel) }.help("Rotate")
                    Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(sel) }.help("Duplicate")
                    Button("Extract", systemImage: "arrow.up.doc") { model.extract(sel) }.help("Save as a new PDF")
                    Button("Delete", systemImage: "trash") { model.delete(sel); picked = [] }.disabled(sel.count == pages.count).help("Delete")
                }.labelStyle(.iconOnly).disabled(sel.isEmpty)
                Button("Done") { model.organizing = false }.buttonStyle(.borderedProminent).keyboardShortcut(.cancelAction)
            }.padding(12)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 20)], spacing: 20) {
                    ForEach(Array(pages.enumerated()), id: \.element) { i, p in
                        let on = picked.contains(ObjectIdentifier(p))
                        VStack(spacing: 8) {
                            Preview(page: p, model: model).shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                                .padding(8).background(on ? Color.wren.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? Color.wren : .clear, lineWidth: 2))
                            Text("\(i + 1)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle()).onTapGesture { if on { picked.remove(ObjectIdentifier(p)) } else { picked.insert(ObjectIdentifier(p)) } }
                        .accessibilityElement().accessibilityLabel("Page \(i + 1)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        .draggable("\(i)")
                        .dropDestination(for: String.self) { v, _ in
                            guard let f = v.first.flatMap(Int.init), f != i else { return false }
                            model.move(sel.contains(f) ? sel : [f], onto: i)
                            return true
                        }
                    }
                }.padding(24)
            }
        }.background(Color(nsColor: .underPageBackgroundColor))
    }
    private func duplicate(_ sel: [Int]) {
        model.attempt {
            let copies = try Engine.pages(model.pdf, password: model.password)
            model.change("Duplicate") { var l = model.pages; for i in sel.reversed() { l.insert(copies[i], at: i + 1) }; model.setPages(l) }
        }
    }
}

// MARK: Sheets

struct InkPad: NSViewRepresentable {
    @Binding var strokes: [[CGPoint]]
    final class Pad: NSView {
        var strokes: [[CGPoint]] = [] { didSet { needsDisplay = true } }
        var changed: ([[CGPoint]]) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func mouseDown(with e: NSEvent) { strokes.append([at(e)]) }
        override func mouseDragged(with e: NSEvent) { if !strokes.isEmpty { strokes[strokes.count - 1].append(at(e)) } }
        override func mouseUp(with e: NSEvent) { changed(strokes) }
        override func draw(_ r: NSRect) {
            NSColor.black.set()
            for s in strokes { let p = NSBezierPath(); p.lineWidth = 3; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.move(to: s[0]); s.forEach(p.line(to:)); p.stroke() }
        }
    }
    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ v: Pad, context: Context) { v.changed = { strokes = $0 }; if v.strokes != strokes { v.strokes = strokes } }
}

struct SignSheet: View {
    @ObservedObject var model: DocModel; var initials = false
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var strokes: [[CGPoint]] = []
    @State private var typed = ""
    @State private var saved: [URL] = []
    private var dir: URL { URL.applicationSupportDirectory.appendingPathComponent(initials ? "Foliwren/Initials" : "Foliwren/Signatures") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(initials ? "Add your initials" : "Add a signature").font(.title2.weight(.semibold))
            if !saved.isEmpty {
                ScrollView(.horizontal) { HStack { ForEach(saved, id: \.self) { u in
                    if let i = NSImage(contentsOf: u) {
                        Button { dismiss(); model.place(i, width: initials ? 60 : 170) } label: { Image(nsImage: i).resizable().scaledToFit().frame(width: 110, height: 44).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel("Saved signature")
                            .contextMenu { Button("Delete") { try? FileManager.default.removeItem(at: u); load() } }
                    } } } }
            }
            Picker("Method", selection: $mode) { Text("Draw").tag(0); Text("Type").tag(1); Text("Image").tag(2) }.pickerStyle(.segmented).labelsHidden()
            Group {
                switch mode {
                case 0:
                    InkPad(strokes: $strokes).accessibilityLabel("Signature drawing area")
                case 1: TextField(initials ? "Initials" : "Your name", text: $typed).textFieldStyle(.plain).font(.custom("Snell Roundhand", size: 52)).foregroundStyle(.black).multilineTextAlignment(.center)
                default: Button("Choose Image…") { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK, let u = p.url, let i = NSImage(contentsOf: u) { use(i) } }
                }
            }.frame(width: 460, height: 170).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator)).environment(\.colorScheme, .light)
            Text("Saved only on this Mac. This adds a visible signature, not a certificate.").font(.caption).foregroundStyle(.secondary)
            HStack { Button("Clear") { strokes = []; typed = "" }; Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Place on Page") { if let i = render() { use(i) } }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(mode == 2 || (mode == 0 ? strokes.isEmpty : typed.isEmpty)) }
        }.padding(24).onAppear(perform: load)
    }
    private func path(_ s: [CGPoint]) -> Path { Path { p in p.addLines(s); if s.count == 1 { p.addEllipse(in: CGRect(x: s[0].x, y: s[0].y, width: 1, height: 1)) } } }
    private func load() { saved = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" } }
    @MainActor private func render() -> NSImage? {
        let r: ImageRenderer<AnyView>
        if mode == 0 {
            let all = strokes.reduce(Path()) { var p = $0; p.addPath(path($1)); return p }, b = all.boundingRect.insetBy(dx: -6, dy: -6)
            r = ImageRenderer(content: AnyView(all.offsetBy(dx: -b.minX, dy: -b.minY).stroke(.black, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).frame(width: b.width, height: b.height)))
        } else { r = ImageRenderer(content: AnyView(Text(typed).font(.custom("Snell Roundhand", size: 60)).foregroundStyle(.black).padding(12).fixedSize())) }
        r.scale = 4; return r.nsImage
    }
    private func use(_ i: NSImage) {
        if let t = i.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try? d.write(to: dir.appendingPathComponent("\(UUID().uuidString).png"))
        }
        dismiss(); model.place(i, width: initials ? 60 : 170)
    }
}

struct FormSheet<C: View>: View {
    let title: String, action: String, ready: Bool, go: () -> Void; @ViewBuilder let content: C
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.weight(.semibold)); content
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Button(action) { dismiss(); DispatchQueue.main.async(execute: go) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!ready) }
        }.padding(24).frame(width: 400)
    }
}
struct PageTextSheet: View {
    let model: DocModel
    @State private var place = Engine.Place.footer; @State private var text = "Page {page} of {pages}"; @State private var size = 11.0
    var body: some View {
        FormSheet(title: "Watermark and numbers", action: "Add to All Pages", ready: !text.isEmpty, go: { model.stampText(text, place, size) }) {
            Picker("Position", selection: $place) { ForEach(Engine.Place.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                .onChange(of: place) { _, p in if p == .watermark { text = "DRAFT"; size = 90 } else { size = 11 } }
            TextField("Text", text: $text).textFieldStyle(.roundedBorder)
            Stepper("Size: \(Int(size)) pt", value: $size, in: 6...200)
            Text("{page} and {pages} fill in the numbers.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct ProtectSheet: View {
    let model: DocModel
    @State private var a = ""; @State private var b = ""
    var body: some View {
        FormSheet(title: "Add a password", action: "Save Copy", ready: !a.isEmpty && a == b, go: { model.save(model.pdf.dataRepresentation(options: [PDFDocumentWriteOption.userPasswordOption: a, PDFDocumentWriteOption.ownerPasswordOption: a]), "\(model.name) protected", .pdf) }) {
            SecureField("Password", text: $a); SecureField("Repeat password", text: $b)
            Text("There is no way to recover a lost password.").font(.caption).foregroundStyle(.secondary)
        }.textFieldStyle(.roundedBorder)
    }
}
struct SplitSheet: View {
    let model: DocModel
    @State private var n = 1
    var body: some View {
        FormSheet(title: "Split into files", action: "Choose Folder…", ready: true, go: { model.split(every: n) }) {
            Stepper("Pages in each file: \(n)", value: $n, in: 1...max(1, model.pdf.pageCount)); Text("Makes \((model.pdf.pageCount + n - 1) / n) files.").foregroundStyle(.secondary)
        }
    }
}

// MARK: First run

/// Soft colour behind home and the tour, so the glass has something to bend.
struct Glow: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            Ellipse().fill(EllipticalGradient(colors: [Color.wren.opacity(scheme == .dark ? 0.5 : 0.35), .clear])).frame(width: 1020, height: 720).offset(x: -260, y: -200)
            Ellipse().fill(EllipticalGradient(colors: [Color.ember.opacity(scheme == .dark ? 0.28 : 0.4), .clear])).frame(width: 780, height: 660).offset(x: 330, y: 170)
        }.clipped().ignoresSafeArea().accessibilityHidden(true)
    }
}

/// First run: three short steps, skippable, ending in a real action.
struct Tour: View {
    let done: () -> Void
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var calm
    private let steps: [(String, String, String)] = [
        ("Your PDFs stay on this Mac", "No account and no subscription. Nothing leaves your Mac unless you connect an online AI model yourself.", "lock.laptopcomputer"),
        ("Tools on the left, pages on the right", "Pick a tab at the top for editing, converting or signing. The strip beside the page has the pens. Undo works for everything.", "highlighter"),
        ("Ask the PDF a question", "Open Ask AI at the top right and jump to the page with the answer. Comments, bookmarks and pages sit in the same rail.", "sparkles")]
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if step == 0 { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 128, height: 128).accessibilityHidden(true) }
            else { Image(systemName: steps[step].2).font(.system(size: 64, weight: .light)).symbolRenderingMode(.hierarchical).foregroundStyle(Color.wren).frame(height: 128).accessibilityHidden(true) }
            Text(steps[step].0).font(.system(size: 30, weight: .bold, design: .serif))
            Text(steps[step].1).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            Spacer()
            HStack(spacing: 8) { ForEach(0..<3) { i in Circle().fill(i == step ? Color.wren : .secondary.opacity(0.3)).frame(width: 7, height: 7) } }.accessibilityLabel("Step \(step + 1) of 3")
            HStack(spacing: 12) {
                if step < 2 { Button("Skip", action: done).glassButton().controlSize(.extraLarge); Button("Continue") { withAnimation(calm ? nil : .spring(duration: 0.3, bounce: 0)) { step += 1 } }.glassButton(main: true).controlSize(.extraLarge).keyboardShortcut(.defaultAction) }
                else { Button("Go to Home", action: done).glassButton().controlSize(.extraLarge); Button("Open a PDF") { done(); NSDocumentController.shared.openDocument(nil) }.glassButton(main: true).controlSize(.extraLarge).keyboardShortcut(.defaultAction) }
            }
        }.padding(40).frame(maxWidth: .infinity, maxHeight: .infinity).background(Glow())
    }
}

struct RequestSheet: View {
    let model: DocModel
    @State private var to = ""; @State private var text = "Hi,\n\nPlease sign the attached PDF and send it back to me.\n\nThank you."
    private var people: [String] { to.split(whereSeparator: { ", ;\n".contains($0) }).map(String.init) }
    var body: some View {
        FormSheet(title: "Request signatures", action: "Open in Mail", ready: !people.isEmpty && people.allSatisfy { $0.contains("@") }, go: { model.request(people, text) }) {
            TextField("Email addresses, separated by commas", text: $to).textFieldStyle(.roundedBorder)
            TextEditor(text: $text).font(.body).frame(height: 110).padding(6).overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator)).accessibilityLabel("Message")
            Text("Writes an email with this PDF attached. You check it and press Send. Foliwren has no server, so signed copies come back to your inbox.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
