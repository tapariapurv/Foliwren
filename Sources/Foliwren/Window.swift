import AppKit
import PDFKit
import SwiftUI

extension Color { static let panel = Color(nsColor: .controlBackgroundColor) }

struct DocView: View {
    @ObservedObject var model: DocModel
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var query = ""
    private var slide: Animation? { calm ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.22) }

    var body: some View {
        VStack(spacing: 0) {
            bar; Divider()
            HStack(spacing: 0) {
                if let t = model.tab { ToolPanel(model: model, tab: t, query: $query).frame(width: 290).background(Color.panel).transition(.move(edge: .leading)); Divider() }
                centre.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                if let s = model.side { Divider(); SidePanel(model: model, side: s, query: $query).frame(width: 310).background(Color.panel).transition(.move(edge: .trailing)) }
                Divider(); Rail(model: model, pager: model.pager)
            }.animation(slide, value: model.tab == nil).animation(slide, value: model.side == nil).clipped()
        }
        .onChange(of: query) { _, q in if !q.isEmpty, model.side != .search { model.tab = .all } }
        .sheet(item: $model.sheet) { s in
            Group { switch s { case .sign: SignSheet(model: model); case .initials: SignSheet(model: model, initials: true); case .pageText: PageTextSheet(model: model); case .protect: ProtectSheet(model: model); case .split: SplitSheet(model: model); case .request: RequestSheet(model: model) } }.tint(.wren)
        }
    }

    private var bar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases) { t in
                let on = model.tab == t
                Button { model.tab = on ? nil : t } label: {
                    HStack(spacing: 6) { if t == .all { Image(systemName: "square.grid.2x2") }; Text(t.rawValue) }.font(.system(size: 13, weight: on ? .semibold : .regular)).padding(.horizontal, 12).frame(height: 30)
                }.buttonStyle(Soft(radius: 7)).overlay(alignment: .bottom) { if on { Capsule().fill(Color.wren).frame(height: 2).padding(.horizontal, 10).offset(y: 7) } }.accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find text or tools", text: $query).textFieldStyle(.plain).onSubmit { model.search(query); model.side = .search }
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear") }
            }.padding(.horizontal, 10).frame(width: 210, height: 28).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7)).padding(.trailing, 6)
            icon("Undo (⌘Z)", "arrow.uturn.backward") { model.undo?.undo() }; icon("Save (⌘S)", "square.and.arrow.down") { model.owner?.save(nil) }; icon("Print (⌘P)", "printer") { model.owner?.printDocument(nil) }
            Button { model.run(.share) } label: { Text("Share").padding(.horizontal, 14).frame(height: 28).foregroundStyle(Color(nsColor: .windowBackgroundColor)).background(.primary, in: Capsule()) }.buttonStyle(.plain).padding(.leading, 6)
            Button { model.run(.ask) } label: { Label("Ask AI", systemImage: "sparkles").padding(.horizontal, 14).frame(height: 28).foregroundStyle(.white).background(LinearGradient(colors: [.wren, Color(red: 0.25, green: 0.35, blue: 0.85)], startPoint: .leading, endPoint: .trailing), in: Capsule()) }.buttonStyle(.plain).padding(.leading, 4).help("Ask AI (⌘J)")
        }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 44).background(Color.panel)
    }
    private func icon(_ t: String, _ s: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: s).font(.system(size: 14)).frame(width: 30, height: 30) }.buttonStyle(Soft(radius: 7)).help(t).accessibilityLabel(t) }

    private var centre: some View {
        ZStack(alignment: .bottom) {
            if model.organizing { Organizer(model: model) } else {
                Canvas_(view: model.view)
                Strip(model: model).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                redaction.padding(.bottom, 20)
            }
            if let t = model.toast {
                Text(t).font(.callout.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10).glass(Capsule()).padding(.bottom, 76).transition(calm ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
            if let p = model.progress {
                VStack(spacing: 12) { ProgressView(value: p.value) { Text(p.label) }; Button("Stop") { model.cancelled = true } }.padding(20).frame(width: 300).glass(RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.bottom, 76)
            }
        }.animation(slide, value: model.toast)
    }
    @ViewBuilder private var redaction: some View {
        let marks = model.redactions
        if model.tool == .redact || !marks.isEmpty {
            HStack(spacing: 12) {
                Label(marks.isEmpty ? "Drag over anything to remove" : "\(marks.reduce(0) { $0 + $1.1.count }) marked, not removed yet", systemImage: "rectangle.fill.badge.xmark")
                Button("Apply") { model.applyRedactions() }.buttonStyle(.borderedProminent).tint(.red).disabled(marks.isEmpty); Button("Done") { model.tool = .select }
            }.padding(.horizontal, 18).padding(.vertical, 10).glass(Capsule())
        }
    }
}

/// The floating markup tools. Related tools, colours and widths open beside the one in use.
struct Strip: View {
    @ObservedObject var model: DocModel
    @State private var last: [Int: Tool] = [:]
    private static let sets: [[Tool]] = [[.select], [.note], [.highlight, .underline, .strike], [.ink, .rect, .oval, .line, .arrow], [.text], [.erase]]
    private static let inks: [(String, Color)] = [("Yellow", Color(red: 1, green: 0.8, blue: 0.2)), ("Green", Color(red: 0.35, green: 0.78, blue: 0.45)), ("Blue", Color(red: 0.2, green: 0.55, blue: 0.95)), ("Red", Color(red: 0.92, green: 0.28, blue: 0.3)), ("Black", Color(red: 0.1, green: 0.1, blue: 0.12))]
    var body: some View {
        let open = Self.sets.firstIndex { $0.contains(model.tool) } ?? 0
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 2) {
                ForEach(Self.sets.indices, id: \.self) { i in
                    let s = Self.sets[i], t = s.contains(model.tool) ? model.tool : last[i] ?? s[0]
                    button(t).overlay(alignment: .bottomTrailing) { if s.count > 1 { Image(systemName: "arrowtriangle.right.fill").font(.system(size: 4)).rotationEffect(.degrees(45)).padding(4).opacity(0.6) } }
                }
                Divider().frame(width: 22)
                Button { model.run(.sign) } label: { Image(systemName: "signature").font(.system(size: 15)).frame(width: 34, height: 34) }.buttonStyle(Soft(radius: 7)).help("Sign").accessibilityLabel("Sign")
            }.padding(5).modifier(Card())
            if open > 0, open < 5 {
                HStack(spacing: 4) {
                    if Self.sets[open].count > 1 { ForEach(Self.sets[open]) { t in button(t) }; Divider().frame(height: 20) }
                    ForEach(Self.inks, id: \.0) { n, c in
                        Button { model.color = c } label: { Circle().fill(c).frame(width: 16, height: 16).padding(4).overlay(Circle().stroke(model.color == c ? Color.primary : .clear, lineWidth: 1.5)) }.buttonStyle(.plain).help(n).accessibilityLabel(n)
                    }
                    ColorPicker("Other color", selection: $model.color, supportsOpacity: false).labelsHidden().help("Other color")
                    if open == 3 { Menu { Picker("Line width", selection: $model.lineWidth) { ForEach([1.0, 2, 4, 8], id: \.self) { Text("\(Int($0)) pt").tag($0) } }.pickerStyle(.inline) } label: { Image(systemName: "lineweight") }.menuStyle(.borderlessButton).fixedSize().help("Line width") }
                }.padding(5).frame(height: 44).modifier(Card()).offset(y: CGFloat(open) * 36)
            }
        }
    }
    private func button(_ t: Tool) -> some View {
        Button { model.tool = t; if let i = Self.sets.firstIndex(where: { $0.contains(t) }) { last[i] = t } } label: { Image(systemName: t.symbol).font(.system(size: 15)).frame(width: 34, height: 34) }
            .buttonStyle(Soft(on: model.tool == t, radius: 7)).help(t.rawValue).accessibilityLabel(t.rawValue).accessibilityAddTraits(model.tool == t ? .isSelected : [])
    }
}
struct Card: ViewModifier {
    func body(content: Content) -> some View { let s = RoundedRectangle(cornerRadius: 10, style: .continuous); content.background(Color.panel, in: s).overlay(s.strokeBorder(.separator)).shadow(color: .black.opacity(0.14), radius: 6, y: 2) }
}

// MARK: Left panel

struct ToolPanel: View {
    @ObservedObject var model: DocModel
    let tab: Tab; @Binding var query: String
    @State private var options = false; @State private var kind = Action.word
    private var here: [Int] { [model.pageIndex] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tab.rawValue).font(.title3.weight(.semibold)); Spacer()
                if tab == .edit { Button { options.toggle() } label: { Image(systemName: "gearshape").frame(width: 26, height: 26) }.buttonStyle(Soft(radius: 6)).help("Editing options").accessibilityLabel("Editing options").popover(isPresented: $options, arrowEdge: .bottom) { settings } }
                Button { model.tab = nil } label: { Image(systemName: "xmark").frame(width: 26, height: 26) }.buttonStyle(Soft(radius: 6)).help("Close panel").accessibilityLabel("Close panel")
            }.padding(.leading, 18).padding(.trailing, 10).frame(height: 48)
            ScrollView { VStack(alignment: .leading, spacing: 1) { switch tab { case .all: all; case .edit: edit; case .convert: convert; case .sign: sign } }.padding(.horizontal, 8).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
    private func head(_ s: String) -> some View { Text(s).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4) }
    private func row(_ t: String, _ icon: String, _ c: Color = .primary, on: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { HStack(spacing: 12) { Image(systemName: icon).font(.system(size: 15)).foregroundStyle(c).frame(width: 22); Text(t); Spacer(minLength: 0) }.padding(.horizontal, 10).frame(height: 34) }
            .buttonStyle(Soft(radius: 7)).background(on ? Color.wren.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 7)).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func act(_ a: Action, _ t: String? = nil) -> some View { row(a == .speak && model.speaking ? "Stop Reading" : t ?? a.rawValue, a.symbol, a.hue, on: a == .organize && model.organizing) { model.run(a) } }

    @ViewBuilder private var all: some View {
        if query.isEmpty {
            row("Edit a PDF", "square.and.pencil", Action.insert.hue) { model.tab = .edit }; row("Convert a PDF", "arrow.triangle.2.circlepath", Action.word.hue) { model.tab = .convert }
            row("Add comments", "text.bubble", Action.stamp.hue) { model.organizing = false; model.side = .comments }; row("Fill and sign", "signature", Action.sign.hue) { model.tab = .sign }
            ForEach(Action.groups.dropFirst(), id: \.0) { g in head(g.0); ForEach(g.1) { act($0) } }
            head("Add"); act(.pageText); act(.stamp); act(.request); act(.ask)
        } else {
            let hits = Action.allCases.filter { $0.rawValue.localizedCaseInsensitiveContains(query) }
            row("Find “\(query)” in this PDF", "magnifyingglass") { model.search(query); model.side = .search }
            ForEach(hits) { act($0) }; ForEach(Tool.allCases.filter { ![.place, .redact, .crop, .link].contains($0) && $0.rawValue.localizedCaseInsensitiveContains(query) }) { t in row(t.rawValue, t.symbol) { model.organizing = false; model.tool = t } }
        }
    }
    @ViewBuilder private var edit: some View {
        head("Modify page")
        HStack(spacing: 4) {
            tile("Rotate left", "rotate.left") { model.rotate(here, -90) }; tile("Rotate right", "rotate.right") { model.rotate(here) }; tile("Crop", "crop") { model.run(.crop) }
            tile("Delete page", "trash") { model.delete(here) }; tile("Extract page", "arrow.up.doc") { model.extract(here) }
        }.padding(.horizontal, 6)
        act(.organize)
        head("Add content"); row("Text", "character.textbox", Action.word.hue, on: model.tool == .text) { model.organizing = false; model.tool = .text }
        act(.image, "Image"); act(.pageText, "Header, footer and watermark"); act(.link, "Link"); act(.stamp)
        head("Other"); act(.insert); act(.ocr); act(.redact); act(.flatten)
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Recognize Text in Scans") { options = false; model.run(.ocr) }
            Toggle("Show bounding boxes", isOn: $model.boxes); Toggle("Show spelling errors", isOn: $model.spelling); Toggle("Restrict editing", isOn: $model.locked).help("Blocks changes until you turn this off")
        }.toggleStyle(.switch).controlSize(.small).padding(16)
    }
    @ViewBuilder private var convert: some View {
        head("Convert this PDF to")
        ForEach([(Action.word, "Microsoft Word", "Editable text (.docx)"), (.text, "Plain text", "Just the words (.txt)"), (.images, "Images", "One picture for each page")], id: \.0) { a, t, d in
            Button { kind = a } label: {
                HStack(spacing: 12) { Badge(action: a); VStack(alignment: .leading) { Text(t).fontWeight(.medium); Text(d).font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: kind == a ? "largecircle.fill.circle" : "circle").foregroundStyle(kind == a ? AnyShapeStyle(Color.wren) : AnyShapeStyle(.tertiary)) }.padding(10)
            }.buttonStyle(Soft(radius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(kind == a ? AnyShapeStyle(Color.wren) : AnyShapeStyle(.separator))).padding(.horizontal, 6).padding(.vertical, 3).accessibilityAddTraits(kind == a ? .isSelected : [])
        }
        Button { model.run(kind) } label: { Text("Convert").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large).padding(.horizontal, 6).padding(.top, 8)
        head("Other"); row("Combine or convert to PDF", "doc.on.doc", Action.insert.hue) { (NSApp.delegate as? AppDelegate)?.combine(nil) }; act(.compress); act(.ocr); act(.split)
    }
    @ViewBuilder private var sign: some View {
        head("Fill and sign yourself")
        HStack(spacing: 4) {
            tile("Text", "character.textbox") { model.organizing = false; model.tool = .text }
            tile("Cross", "xmark") { model.organizing = false; model.mark("✗") }; tile("Check mark", "checkmark") { model.organizing = false; model.mark("✓") }; tile("Dot", "circle.fill") { model.organizing = false; model.mark("●") }
            tile("Box", "rectangle") { model.organizing = false; model.tool = .rect }; tile("Line", "line.diagonal") { model.organizing = false; model.tool = .line }
        }.padding(.horizontal, 6)
        act(.sign, "Add your signature"); act(.initials, "Add your initials"); row("Save a flattened copy", "square.stack.3d.down.right", Action.flatten.hue) { model.run(.flatten) }
        head("Get it signed by others")
        VStack(alignment: .leading, spacing: 10) {
            Text("Email this PDF and ask for a signature. The other person signs in any PDF app and sends it back.").font(.callout).foregroundStyle(.secondary)
            Button { model.run(.request) } label: { Text("Request Signatures").frame(maxWidth: .infinity) }.controlSize(.large)
        }.padding(12).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)).padding(.horizontal, 6)
    }
    private func tile(_ t: String, _ icon: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: icon).font(.system(size: 15)).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(Soft(radius: 7)).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7)).help(t).accessibilityLabel(t) }
}

// MARK: Right rail and its panels

struct Rail: View {
    @ObservedObject var model: DocModel; @ObservedObject var pager: Pager
    @State private var page = ""
    var body: some View {
        VStack(spacing: 4) {
            ForEach([Side.ask, .comments, .bookmarks, .pages]) { s in
                Button { if s == .ask { model.run(.ask) } else { model.side = model.side == s ? nil : s } } label: { Image(systemName: s.symbol).font(.system(size: 16)).frame(width: 34, height: 34) }.buttonStyle(Soft(on: model.side == s, radius: 8)).help(s.rawValue).accessibilityLabel(s.rawValue).accessibilityAddTraits(model.side == s ? .isSelected : [])
            }
            Spacer()
            let _ = model.revision
            TextField("Page", text: $page).textFieldStyle(.plain).multilineTextAlignment(.center).frame(width: 36, height: 26).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator)).onSubmit { if let n = Int(page) { model.go(n - 1) }; page = "\(pager.index + 1)" }.accessibilityLabel("Go to page")
                .onChange(of: pager.index, initial: true) { page = "\(pager.index + 1)" }
            Text("\(model.pdf.pageCount)").font(.callout).foregroundStyle(.secondary).monospacedDigit().accessibilityLabel("\(model.pdf.pageCount) pages")
            icon("Previous page", "chevron.up") { model.go(pager.index - 1) }.disabled(pager.index == 0); icon("Next page", "chevron.down") { model.go(pager.index + 1) }.disabled(pager.index >= model.pdf.pageCount - 1)
            Divider().frame(width: 24)
            icon("Rotate page", "rotate.right") { model.rotate([pager.index]) }; icon("Fit page in window", "arrow.up.left.and.arrow.down.right", fit)
            icon("Zoom in (⌘+)", "plus.magnifyingglass") { model.view.zoomIn(nil) }; icon("Zoom out (⌘−)", "minus.magnifyingglass") { model.view.zoomOut(nil) }
            Menu { Button("Continuous") { model.view.displayMode = .singlePageContinuous }; Button("Single Page") { model.view.displayMode = .singlePage }; Button("Two Pages") { model.view.displayMode = .twoUpContinuous } } label: { Image(systemName: "book.pages").font(.system(size: 14)) }.menuStyle(.button).buttonStyle(Tabby(on: false, pad: 8)).menuIndicator(.hidden).fixedSize().help("Page layout").accessibilityLabel("Page layout")
        }.padding(.vertical, 10).frame(width: 50).background(Color.panel)
    }
    private func fit() {
        let v = model.view; guard let p = v.currentPage else { return }
        var s = p.bounds(for: v.displayBox).size; if p.rotation % 180 != 0 { s = CGSize(width: s.height, height: s.width) }
        if v.displayMode == .twoUpContinuous { s.width *= 2 }
        v.scaleFactor = min((v.bounds.width - 24) / s.width, (v.bounds.height - 24) / s.height); v.go(to: p)
    }
    private func icon(_ t: String, _ s: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: s).font(.system(size: 14)).frame(width: 32, height: 28) }.buttonStyle(Soft(radius: 7)).help(t).accessibilityLabel(t) }
}

struct SidePanel: View {
    @ObservedObject var model: DocModel
    let side: Side; @Binding var query: String
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(side.rawValue).font(.title3.weight(.semibold)); Spacer(); Button { model.side = nil } label: { Image(systemName: "xmark").frame(width: 26, height: 26) }.buttonStyle(Soft(radius: 6)).help("Close panel").accessibilityLabel("Close panel") }.padding(.leading, 16).padding(.trailing, 10).frame(height: 48)
            switch side { case .ask: AskPanel(model: model, ask: model.ask); case .comments: Comments(model: model); case .bookmarks: Bookmarks(model: model); case .pages: Pages(model: model, pager: model.pager); case .search: search }
        }.frame(maxHeight: .infinity, alignment: .top)
    }
    private var search: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                TextField("Find in document", text: $query).textFieldStyle(.roundedBorder).focused($typing).onSubmit { model.search(query) }
                Button("Previous", systemImage: "chevron.up") { model.step(-1) }.help("Previous (⇧⌘G)"); Button("Next", systemImage: "chevron.down") { model.step(1) }.help("Next (⌘G)")
            }.labelStyle(.iconOnly).padding(.horizontal, 12).onAppear { typing = true }
            if model.results.isEmpty { ContentUnavailableView("No matches", systemImage: "magnifyingglass", description: Text("Press Return to search. Scans need Recognize Text first.")) } else {
                Text("\(model.hit + 1) of \(model.results.count)").font(.caption).foregroundStyle(.secondary)
                ScrollView { LazyVStack(spacing: 2) { ForEach(model.results.indices, id: \.self) { i in
                    let s = model.results[i]
                    Button { model.step(i - model.hit) } label: { VStack(alignment: .leading, spacing: 2) { Text(context(s)).lineLimit(2); Text("Page \((s.pages.first.map { model.pdf.index(for: $0) } ?? 0) + 1)").font(.caption).foregroundStyle(.secondary) }.padding(8).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(Soft(radius: 7)).background(model.hit == i ? Color.wren.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 7))
                } }.padding(.horizontal, 8) }
            }
        }.frame(maxHeight: .infinity, alignment: .top)
    }
    private func context(_ s: PDFSelection) -> String { let c = s.copy() as! PDFSelection; c.extendForLineBoundaries(); return c.string ?? s.string ?? "" }
}

struct Comments: View {
    @ObservedObject var model: DocModel
    @State private var text = ""; @State private var open: ObjectIdentifier?
    var body: some View {
        let _ = model.revision; let rows = model.comments
        VStack(spacing: 0) {
            if rows.isEmpty { ContentUnavailableView("No comments", systemImage: "text.bubble", description: Text("Select text and write below, or use the Note tool.")).frame(maxHeight: .infinity) } else {
                ScrollView { LazyVStack(spacing: 8) { ForEach(rows, id: \.0) { a, p in CommentCard(model: model, a: a, page: p, open: $open) } }.padding(12) }
            }
            Divider()
            HStack(alignment: .bottom) { TextField("Add a comment", text: $text, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...5).onSubmit(send); Button("Post", action: send).disabled(text.isEmpty) }.padding(12)
        }
    }
    private func send() { guard !text.isEmpty, model.editable() else { return }; model.organizing = false; model.comment(text); text = "" }
}
struct CommentCard: View {
    @ObservedObject var model: DocModel; let a: PDFAnnotation, page: PDFPage; @Binding var open: ObjectIdentifier?
    @State private var reply = ""; @State private var draft: String?
    var body: some View {
        let parts = (a.contents ?? "").components(separatedBy: DocModel.replyMark), on = open == ObjectIdentifier(a), s = RoundedRectangle(cornerRadius: 8)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(Color(nsColor: a.color.alphaComponent == 0 ? .labelColor : a.color)).frame(width: 10, height: 10)
                Text(a.userName ?? "Comment").font(.callout.weight(.semibold)).lineLimit(1); Spacer()
                Text("Page \(model.pdf.index(for: page) + 1)").font(.caption).foregroundStyle(.secondary)
                Menu { Button("Edit") { open = ObjectIdentifier(a); draft = parts[0] }; Button("Delete", role: .destructive) { model.remove([(a, page)], "Delete Comment") } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Comment actions")
            }
            if let d = draft {
                TextField("Comment", text: Binding { d } set: { draft = $0 }, axis: .vertical).textFieldStyle(.roundedBorder)
                HStack { Spacer(); Button("Cancel") { draft = nil }; Button("Save") { if model.editable() { model.edit(a, bounds: a.bounds, contents: ([d] + parts.dropFirst()).joined(separator: DocModel.replyMark)) }; draft = nil }.buttonStyle(.borderedProminent) }.controlSize(.small)
            } else { Text(parts[0].isEmpty ? quoted ?? a.type ?? "Markup" : parts[0]).lineLimit(on ? nil : 3).foregroundStyle(parts[0].isEmpty ? .secondary : .primary) }
            ForEach(Array(parts.dropFirst().enumerated()), id: \.offset) { Text($1).font(.callout).padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(.separator).frame(width: 2) } }
            if on, draft == nil, a.type != "FreeText" { HStack { TextField("Reply", text: $reply).textFieldStyle(.roundedBorder).onSubmit(send); Button("Reply", action: send).disabled(reply.isEmpty) }.controlSize(.small) }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(on ? Color.wren.opacity(0.08) : .clear, in: s).overlay(s.strokeBorder(on ? AnyShapeStyle(Color.wren) : AnyShapeStyle(.separator))).contentShape(s)
            .onTapGesture { open = ObjectIdentifier(a); model.organizing = false; model.view.go(to: a.bounds, on: page); model.view.selected = (a, page) }
    }
    private func send() { guard !reply.isEmpty, model.editable() else { return }; model.reply(a, reply); reply = "" }
    private var quoted: String? { ["Highlight", "Underline", "StrikeOut"].contains(a.type) ? page.selection(for: a.bounds.insetBy(dx: 0, dy: a.bounds.height * 0.25))?.string : nil }
}

struct Bookmarks: View {
    @ObservedObject var model: DocModel
    @State private var editing: ObjectIdentifier?; @State private var name = ""
    @FocusState private var typing: Bool
    var body: some View {
        let _ = model.revision; let rows = flatten(model.pdf.outlineRoot, 0)
        VStack(spacing: 0) {
            if rows.isEmpty { ContentUnavailableView("No bookmarks", systemImage: "bookmark", description: Text("Add one to jump back to this page.")).frame(maxHeight: .infinity) } else {
                ScrollView { LazyVStack(spacing: 1) { ForEach(rows, id: \.0) { o, d in
                    HStack(spacing: 4) {
                        if editing == ObjectIdentifier(o) { TextField("Name", text: $name).textFieldStyle(.roundedBorder).focused($typing).onSubmit { model.rename(o, name); editing = nil }.onExitCommand { editing = nil } } else {
                            Button { if let d = o.destination { model.organizing = false; model.view.go(to: d) } } label: { HStack { Image(systemName: "bookmark").foregroundStyle(Color.wren); Text(o.label ?? "").lineLimit(2); Spacer(minLength: 0) }.padding(8) }.buttonStyle(Soft(radius: 7))
                            Menu { Button("Rename") { name = o.label ?? ""; editing = ObjectIdentifier(o); typing = true }; Button("Delete", role: .destructive) { model.removeBookmark(o) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Bookmark actions")
                        }
                    }.padding(.leading, CGFloat(d) * 14)
                } }.padding(.horizontal, 10) }
            }
            Divider(); Button { model.addBookmark() } label: { Label("Add Bookmark", systemImage: "plus").frame(maxWidth: .infinity) }.controlSize(.large).padding(12).help("Bookmark this page or the selected text (⌘B)")
        }
    }
    private func flatten(_ o: PDFOutline?, _ d: Int) -> [(PDFOutline, Int)] {
        guard let o, d < 8 else { return [] }
        return (0..<o.numberOfChildren).compactMap { o.child(at: $0) }.flatMap { [($0, d)] + flatten($0, d + 1) }
    }
}

struct Pages: View {
    @ObservedObject var model: DocModel; @ObservedObject var pager: Pager
    var body: some View {
        let _ = model.revision; let pages = model.pages
        ScrollViewReader { r in
            ScrollView { LazyVStack(spacing: 0) {
                plus(-1)
                ForEach(Array(pages.enumerated()), id: \.element) { i, p in
                    let on = pager.index == i
                    VStack(spacing: 6) {
                        Button { model.go(i) } label: { Preview(page: p, model: model, size: CGSize(width: 150, height: 200)).padding(3).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? AnyShapeStyle(Color.wren) : AnyShapeStyle(.separator), lineWidth: on ? 2.5 : 1)) }.buttonStyle(.plain).accessibilityLabel("Page \(i + 1)")
                            .draggable(String(i)).dropDestination(for: String.self) { s, _ in guard let f = s.first.flatMap(Int.init) else { return false }; model.move([f], onto: i); return true }
                        HStack(spacing: 6) {
                            Text("\(i + 1)").monospacedDigit().foregroundStyle(on ? .primary : .secondary)
                            small("Rotate page \(i + 1)", "rotate.right") { model.rotate([i]) }; small("Delete page \(i + 1)", "trash") { model.delete([i]) }
                        }.font(.caption)
                    }
                    plus(i)
                }
            }.padding(.horizontal, 16).padding(.bottom, 12) }
            .onAppear { if pages.indices.contains(pager.index) { r.scrollTo(pages[pager.index], anchor: .center) } }
        }
    }
    private func small(_ t: String, _ s: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: s).frame(width: 22, height: 20) }.buttonStyle(Soft(radius: 5)).help(t).accessibilityLabel(t) }
    /// Sits between every two pages.
    private func plus(_ i: Int) -> some View {
        HStack(spacing: 6) {
            VStack { Divider() }
            Menu { Button("Blank Page") { model.blank(after: i) }; Button("From File…") { model.insertFiles(at: i + 1) } } label: { Image(systemName: "plus.circle.fill").foregroundStyle(Color.wren) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Insert here").accessibilityLabel(i < 0 ? "Insert before page 1" : "Insert after page \(i + 1)")
            VStack { Divider() }
        }.frame(height: 26)
    }
}
