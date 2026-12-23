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

// MARK: Document window

struct DocView: View {
    @ObservedObject var model: DocModel
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var tab = 0
    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                Picker("Sidebar", selection: $tab) {
                    Image(systemName: "doc.on.doc").help("Pages").accessibilityLabel("Pages").tag(0); Image(systemName: "list.bullet.indent").help("Outline").accessibilityLabel("Outline").tag(1)
                    Image(systemName: "text.bubble").help("Comments").accessibilityLabel("Comments").tag(2); Image(systemName: "magnifyingglass").help("Search").accessibilityLabel("Search").tag(3)
                }.pickerStyle(.segmented).labelsHidden().padding(12)
                switch tab { case 0: Thumbs(view: model.view); case 1: outline; case 2: comments; default: search }
            }.navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
        } detail: {
            ZStack(alignment: .bottom) {
                if model.organizing { Organizer(model: model) } else { Canvas_(view: model.view); dock.padding(.bottom, 20) }
                if let t = model.toast {
                    Text(t).font(.callout.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10).glass(Capsule()).padding(.bottom, 84)
                        .transition(calm ? .opacity : .opacity.combined(with: .offset(y: 8)))
                }
                if let p = model.progress {
                    VStack(spacing: 12) { ProgressView(value: p.value) { Text(p.label) }; Button("Stop") { model.cancelled = true } }.padding(20).frame(width: 300).glass(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.bottom, 84)
                }
            }
            .animation(.spring(duration: 0.22, bounce: 0), value: model.toast)
            .inspector(isPresented: $model.showTools) { panel.inspectorColumnWidth(min: 260, ideal: 290, max: 420) }
            .toolbar {
                ToolbarItemGroup {
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { model.view.zoomOut(nil) }.help("Zoom Out")
                    Button("Fit", systemImage: "arrow.up.left.and.arrow.down.right") { model.view.autoScales = true }.help("Fit to Window")
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { model.view.zoomIn(nil) }.help("Zoom In")
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItem {
                    Menu("Layout", systemImage: "book.pages") {
                        Button("Continuous") { model.view.displayMode = .singlePageContinuous }; Button("Single Page") { model.view.displayMode = .singlePage }
                        Button("Two Pages") { model.view.displayMode = .twoUpContinuous }
                    }.help("Layout")
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItemGroup {
                    Button("Ask AI", systemImage: "sparkles") { model.run(.ask) }.help("Ask AI (⌘J)")
                    Button("Tools", systemImage: "sidebar.trailing") { model.showTools.toggle() }.help("Show or Hide Tools")
                }
            }
        }
        .tint(.wren)
        .sheet(item: $model.sheet) { s in
            Group { switch s { case .sign: SignSheet(model: model); case .pageText: PageTextSheet(model: model); case .protect: ProtectSheet(model: model); case .split: SplitSheet(model: model) } }.tint(.wren)
        }
    }

    @ViewBuilder private var dock: some View {
        let marks = model.redactions
        if model.tool == .redact || !marks.isEmpty {
            HStack(spacing: 12) {
                Label(marks.isEmpty ? "Drag over anything to remove" : "\(marks.reduce(0) { $0 + $1.1.count }) marked, not removed yet", systemImage: "rectangle.fill.badge.xmark")
                Button("Apply") { model.applyRedactions() }.buttonStyle(.borderedProminent).tint(.red).disabled(marks.isEmpty)
                Button("Done") { model.tool = .select }
            }.padding(.horizontal, 18).padding(.vertical, 10).glass(Capsule())
        } else {
            GlassGroup {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach(Array(Tool.dock.enumerated()), id: \.offset) { i, g in
                            if i > 0 { Divider().frame(height: 18).padding(.horizontal, 4) }
                            ForEach(g) { t in
                                Button { model.tool = t } label: { Image(systemName: t.symbol).font(.system(size: 15, weight: .medium)).frame(width: 34, height: 34) }
                                    .buttonStyle(Soft(on: model.tool == t, radius: 17)).help(t.rawValue).accessibilityLabel(t.rawValue).accessibilityAddTraits(model.tool == t ? .isSelected : [])
                            }
                        }
                    }.padding(6).glass(Capsule(), live: true)
                    if Tool.dock[1...3].joined().contains(model.tool) {
                        HStack(spacing: 6) {
                            ForEach(Self.inks, id: \.0) { n, c in
                                Button { model.color = c } label: { Circle().fill(c).frame(width: 18, height: 18).overlay(Circle().stroke(.primary.opacity(0.2))).padding(4).overlay(Circle().stroke(model.color == c ? Color.primary : .clear, lineWidth: 2)) }.buttonStyle(.plain).help(n).accessibilityLabel(n)
                            }
                            ColorPicker("Other color", selection: $model.color, supportsOpacity: false).labelsHidden().help("Other color")
                            if ![Tool.highlight, .note, .text].contains(model.tool) {
                                Menu { Picker("Line width", selection: $model.lineWidth) { ForEach([1.0, 2, 4, 8], id: \.self) { Text("\(Int($0)) pt").tag($0) } }.pickerStyle(.inline) } label: { Image(systemName: "lineweight") }.menuStyle(.borderlessButton).fixedSize().help("Line width")
                            }
                        }.padding(.horizontal, 12).frame(height: 46).glass(Capsule(), live: true).transition(calm ? .opacity : .opacity.combined(with: .scale(scale: 0.95, anchor: .leading)))
                    }
                }
            }.animation(.spring(duration: 0.22, bounce: 0), value: Tool.dock[1...3].joined().contains(model.tool))
        }
    }
    private static let inks: [(String, Color)] = [("Yellow", Color(red: 1, green: 0.8, blue: 0.2)), ("Green", Color(red: 0.35, green: 0.78, blue: 0.45)), ("Blue", Color(red: 0.2, green: 0.55, blue: 0.95)), ("Red", Color(red: 0.92, green: 0.28, blue: 0.3)), ("Black", Color(red: 0.1, green: 0.1, blue: 0.12))]

    private var panel: some View {
        VStack(spacing: 0) {
            Picker("Panel", selection: $model.asking) { Text("Tools").tag(false); Text("Ask AI").tag(true) }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 12).padding(.vertical, 8)
            if model.asking { AskPanel(model: model, ask: model.ask) } else { tools }
        }
    }
    private var tools: some View {
        List {
            ForEach(Action.groups, id: \.0) { g in
                Section(g.0) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(g.1) { a in
                            let on = model.organizing && a == .organize
                            Button { model.run(a) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Badge(action: a)
                                    Text(a == .speak && model.speaking ? "Stop Reading" : a.short).font(.callout).lineLimit(1)
                                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(Soft(on: on, radius: 18)).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous)).help(a.rawValue)
                        }
                    }.listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 8, trailing: 4)).listRowSeparator(.hidden)
                }
            }
        }.listStyle(.sidebar).scrollContentBackground(.hidden)
    }

    private var outline: some View {
        let _ = model.revision; let rows = flatten(model.pdf.outlineRoot, 0)
        return Group {
            if rows.isEmpty { ContentUnavailableView("No outline", systemImage: "list.bullet.indent", description: Text("This PDF has no bookmarks.")) } else {
                List(rows.indices, id: \.self) { i in
                    Button(rows[i].0.label ?? "") { if let d = rows[i].0.destination { model.view.go(to: d) } }.buttonStyle(.plain).padding(.leading, CGFloat(rows[i].1) * 12)
                }
            }
        }.frame(maxHeight: .infinity)
    }
    private func flatten(_ o: PDFOutline?, _ d: Int) -> [(PDFOutline, Int)] {
        guard let o, d < 8 else { return [] }
        return (0..<o.numberOfChildren).compactMap { o.child(at: $0) }.flatMap { [($0, d)] + flatten($0, d + 1) }
    }
    private var comments: some View {
        let _ = model.revision; let rows = model.comments
        return Group {
            if rows.isEmpty { ContentUnavailableView("No comments", systemImage: "text.bubble", description: Text("Highlights and notes appear here.")) } else {
                List(rows.indices, id: \.self) { i in
                    let (a, p) = rows[i]
                    Button { model.organizing = false; model.view.go(to: a.bounds, on: p); model.view.selected = (a, p) } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(Color(nsColor: a.color.alphaComponent == 0 ? .labelColor : a.color)).frame(width: 8, height: 8).padding(.top, 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.contents?.isEmpty == false ? a.contents! : quoted(a, p) ?? a.type ?? "Markup").lineLimit(3)
                                Text("Page \(model.pdf.index(for: p) + 1)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.buttonStyle(.plain).contextMenu { Button("Delete") { model.remove([(a, p)], "Delete Markup") } }
                }
            }
        }.frame(maxHeight: .infinity)
    }
    private func quoted(_ a: PDFAnnotation, _ p: PDFPage) -> String? {
        guard ["Highlight", "Underline", "StrikeOut"].contains(a.type) else { return nil }
        return p.selection(for: a.bounds.insetBy(dx: 0, dy: a.bounds.height * 0.25))?.string
    }
    private var search: some View {
        VStack(spacing: 8) {
            TextField("Find in document", text: $query).textFieldStyle(.roundedBorder).padding(.horizontal, 12).onSubmit { model.search(query) }
            if model.results.isEmpty { ContentUnavailableView(query.isEmpty ? "Search this PDF" : "No matches yet", systemImage: "magnifyingglass", description: Text("Press Return to search. Scans need OCR first.")) } else {
                Text("\(model.results.count) matches").font(.caption).foregroundStyle(.secondary)
                List(model.results.indices, id: \.self) { i in
                    let s = model.results[i]
                    Button { model.view.go(to: s) } label: {
                        VStack(alignment: .leading) { Text(context(s)).lineLimit(2); Text("Page \((s.pages.first.map { model.pdf.index(for: $0) } ?? 0) + 1)").font(.caption).foregroundStyle(.secondary) }
                    }.buttonStyle(.plain)
                }
            }
        }.frame(maxHeight: .infinity)
    }
    private func context(_ s: PDFSelection) -> String { let c = s.copy() as! PDFSelection; c.extendForLineBoundaries(); return c.string ?? s.string ?? "" }
}

// MARK: Organize

struct Preview: View {
    let page: PDFPage, model: DocModel
    @State private var image: NSImage?
    var body: some View {
        Group { if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) } else { Color(nsColor: .textBackgroundColor).aspectRatio(0.77, contentMode: .fit) } }
            .clipShape(RoundedRectangle(cornerRadius: 4)).frame(width: 140, height: 180)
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
                Button("Blank Page", systemImage: "doc") { blank(after: sel.last ?? pages.count - 1) }
                Group {
                    Button("Rotate", systemImage: "rotate.right") { model.change("Rotate") { sel.forEach { pages[$0].rotation += 90 } } }.help("Rotate")
                    Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(sel) }.help("Duplicate")
                    Button("Extract", systemImage: "arrow.up.doc") { model.attempt { model.save(try Engine.copy(model.pdf, sel, password: model.password).dataRepresentation(), "\(model.name) pages", .pdf) } }.help("Save as a new PDF")
                    Button("Delete", systemImage: "trash") { model.change("Delete Pages") { model.setPages(pages.enumerated().filter { !sel.contains($0.offset) }.map(\.element)) }; picked = [] }.disabled(sel.count == pages.count).help("Delete")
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
                            guard let f = v.first.flatMap(Int.init), pages.indices.contains(f), f != i else { return false }
                            let moving = sel.contains(f) ? sel : [f]; guard !moving.contains(i) else { return false }
                            model.change("Move Pages") {
                                var l = pages.enumerated().filter { !moving.contains($0.offset) }.map(\.element)
                                let at = l.firstIndex { $0 === p }! + (f < i ? 1 : 0); l.insert(contentsOf: moving.map { pages[$0] }, at: at); model.setPages(l)
                            }
                            return true
                        }
                    }
                }.padding(24)
            }
        }.background(Color(nsColor: .underPageBackgroundColor))
    }
    private func blank(after i: Int) {
        let size = model.pages.indices.contains(i) ? Engine.displaySize(model.pages[i]) : CGSize(width: 612, height: 792)
        guard let p = Engine.makePage(CGRect(origin: .zero, size: size), { _ in }) else { return }
        model.change("Insert Page") { var l = model.pages; l.insert(p, at: i + 1); model.setPages(l) }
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
    @ObservedObject var model: DocModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var strokes: [[CGPoint]] = []
    @State private var typed = ""
    @State private var saved: [URL] = []
    static var dir: URL { URL.applicationSupportDirectory.appendingPathComponent("Foliwren/Signatures") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a signature").font(.title2.weight(.semibold))
            if !saved.isEmpty {
                ScrollView(.horizontal) { HStack { ForEach(saved, id: \.self) { u in
                    if let i = NSImage(contentsOf: u) {
                        Button { dismiss(); model.place(i) } label: { Image(nsImage: i).resizable().scaledToFit().frame(width: 110, height: 44).padding(8).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel("Saved signature")
                            .contextMenu { Button("Delete") { try? FileManager.default.removeItem(at: u); load() } }
                    } } } }
            }
            Picker("Method", selection: $mode) { Text("Draw").tag(0); Text("Type").tag(1); Text("Image").tag(2) }.pickerStyle(.segmented).labelsHidden()
            Group {
                switch mode {
                case 0:
                    InkPad(strokes: $strokes).accessibilityLabel("Signature drawing area")
                case 1: TextField("Your name", text: $typed).textFieldStyle(.plain).font(.custom("Snell Roundhand", size: 52)).foregroundStyle(.black).multilineTextAlignment(.center)
                default: Button("Choose Image…") { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK, let u = p.url, let i = NSImage(contentsOf: u) { use(i) } }
                }
            }.frame(width: 460, height: 170).background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator)).environment(\.colorScheme, .light)
            Text("Saved only on this Mac. This adds a visible signature, not a certificate.").font(.caption).foregroundStyle(.secondary)
            HStack { Button("Clear") { strokes = []; typed = "" }; Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Place on Page") { if let i = render() { use(i) } }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(mode == 2 || (mode == 0 ? strokes.isEmpty : typed.isEmpty)) }
        }.padding(24).onAppear(perform: load)
    }
    private func path(_ s: [CGPoint]) -> Path { Path { p in p.addLines(s); if s.count == 1 { p.addEllipse(in: CGRect(x: s[0].x, y: s[0].y, width: 1, height: 1)) } } }
    private func load() { saved = ((try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" } }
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
            try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true); try? d.write(to: Self.dir.appendingPathComponent("\(UUID().uuidString).png"))
        }
        dismiss(); model.place(i)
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

// MARK: Home and first run

struct HomeView: View {
    @AppStorage("onboarded") private var onboarded = false
    @State private var recents: [URL] = []; @State private var over = false
    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }
    private let quick: [(Action, String)] = [(.sign, "Draw, type or import"), (.ocr, "Make scans searchable"), (.organize, "Reorder, rotate, delete"), (.redact, "Remove for good"), (.compress, "Shrink big files"), (.ask, "Answers with page numbers")]

    var body: some View {
        Group { if onboarded { main } else { Tour { onboarded = true } } }.frame(minWidth: 820, minHeight: 560).tint(.wren)
            .dropDestination(for: URL.self) { u, _ in onboarded = true; app?.open(u); return true } isTargeted: { over = $0 }
            .overlay { if over { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.ember, lineWidth: 4).padding(6) } }
    }
    private var main: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) { Text("Foliwren").font(.system(size: 32, weight: .bold, design: .serif)); Text("Every page, in your hands.").font(.title3).foregroundStyle(.secondary) }
                    Spacer()
                    GlassGroup { HStack(spacing: 10) {
                        Button("Combine Files") { app?.combine(nil) }.glassButton()
                        Button("Open a PDF") { NSDocumentController.shared.openDocument(nil) }.glassButton(main: true)
                    } }.controlSize(.extraLarge)
                }
                GlassGroup { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(quick, id: \.0) { a, d in
                        Button { app?.start(a) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Badge(action: a, size: 44).padding(.bottom, 6)
                                Text(a.short).font(.headline); Text(d).font(.callout).foregroundStyle(.secondary)
                            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(Soft(radius: 24)).glass(RoundedRectangle(cornerRadius: 24, style: .continuous), live: true)
                    }
                } }
                Text(recents.isEmpty ? "Drop a PDF or an image anywhere to start" : "Recent").font(.headline).foregroundStyle(recents.isEmpty ? .secondary : .primary).frame(maxWidth: .infinity, alignment: recents.isEmpty ? .center : .leading).padding(.top, 8)
                VStack(spacing: 2) { ForEach(recents.prefix(6), id: \.self) { u in
                    Button { app?.open([u]) } label: { HStack(spacing: 10) { Image(systemName: "doc.text").foregroundStyle(Color.wren); Text(u.lastPathComponent).lineLimit(1); Spacer(); Text(u.deletingLastPathComponent().lastPathComponent).foregroundStyle(.secondary) }.padding(10) }.buttonStyle(Soft(radius: 14))
                } }
            }.padding(32).padding(.top, 16)
        }.background(Glow()).ignoresSafeArea().onAppear(perform: load).onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in load() }
    }
    private func load() { recents = NSDocumentController.shared.recentDocumentURLs }
}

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
        ("Mark up from the dock", "Highlight, draw, type and add notes from the bar under the page. Undo works for everything.", "highlighter"),
        ("Everything else is on the right", "Sign, organize, redact and export from Tools. Or ask the PDF a question and jump to the page with the answer.", "sparkles")]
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
