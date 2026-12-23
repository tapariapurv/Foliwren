import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One window for everything: Home plus a tab for each open PDF. The controller moves between documents, so Save, Undo and Print always reach the tab in front.
@MainActor final class Shell: NSWindowController, NSWindowDelegate, ObservableObject {
    static private(set) var live: Shell?
    static var shared: Shell { live ?? { let s = Shell(); live = s; return s }() }
    @Published var docs: [FWDocument] = []
    @Published var doc: FWDocument?

    private init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: w)
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.tabbingMode = .disallowed; w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 960, height: 600)
        w.title = "Foliwren"; w.contentView = NSHostingView(rootView: ShellView(shell: self)); w.delegate = self; shouldCascadeWindows = false
        w.center(); w.setFrameAutosaveName("Foliwren")
    }
    required init?(coder: NSCoder) { nil }

    private func detach() { (document as? NSDocument)?.removeWindowController(self); document = nil }
    func show(_ d: FWDocument) {
        if !docs.contains(where: { $0 === d }) { docs.append(d) }
        if document as? FWDocument !== d { detach(); d.addWindowController(self) }
        doc = d; window?.makeKeyAndOrderFront(nil)
    }
    func home() { detach(); doc = nil; window?.title = "Foliwren"; window?.isDocumentEdited = false; window?.makeKeyAndOrderFront(nil) }
    /// Called as a document closes. The window stays and shows the neighbouring tab.
    func drop(_ d: FWDocument) {
        guard let i = docs.firstIndex(where: { $0 === d }) else { return }
        if document as? FWDocument === d { detach() }
        docs.remove(at: i)
        if doc === d { doc = nil; if window?.isVisible == true { if docs.isEmpty { home() } else { show(docs[min(i, docs.count - 1)]) } } }
    }
    func close(_ d: FWDocument) { d.canClose(withDelegate: self, shouldClose: #selector(document(_:shouldClose:contextInfo:)), contextInfo: nil) }
    @objc private func document(_ d: NSDocument, shouldClose ok: Bool, contextInfo: UnsafeMutableRawPointer?) { if ok { d.close() } }

    func windowShouldClose(_ w: NSWindow) -> Bool {
        if docs.isEmpty { return true }
        NSDocumentController.shared.closeAllDocuments(withDelegate: self, didCloseAllSelector: #selector(controller(_:didCloseAll:contextInfo:)), contextInfo: nil); return false
    }
    @objc private func controller(_ c: NSDocumentController, didCloseAll ok: Bool, contextInfo: UnsafeMutableRawPointer?) { if ok { window?.close() } }
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { doc?.undoManager }
}

struct ShellView: View {
    @ObservedObject var shell: Shell
    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }
    var body: some View {
        VStack(spacing: 0) {
            strip
            if let m = shell.doc?.model { DocView(model: m).id(ObjectIdentifier(m)) } else { HomeView() }
        }.ignoresSafeArea().tint(.wren)
    }
    private var strip: some View {
        HStack(spacing: 4) {
            Button { shell.home() } label: { Label("Home", systemImage: "house").padding(.horizontal, 10).frame(height: 26) }.buttonStyle(Tabby(on: shell.doc == nil))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(shell.docs, id: \.self) { d in
                        HStack(spacing: 0) {
                            Button { shell.show(d) } label: {
                                HStack(spacing: 6) { Text(d.displayName).lineLimit(1).truncationMode(.middle).frame(maxWidth: 180); if d.isDocumentEdited { Circle().fill(Color.ember).frame(width: 6, height: 6).accessibilityLabel("Edited") } }.padding(.leading, 12).padding(.trailing, 28).frame(height: 26)
                            }.buttonStyle(Tabby(on: shell.doc === d)).help(d.fileURL?.path ?? d.displayName)
                                .overlay(alignment: .trailing) { Button { shell.close(d) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18) }.buttonStyle(Soft(radius: 5)).padding(.trailing, 5).help("Close Tab (⌘W)").accessibilityLabel("Close \(d.displayName ?? "tab")") }
                        }
                    }
                    Menu { Button("Open…") { NSDocumentController.shared.openDocument(nil) }; Button("Combine Files…") { app?.combine(nil) }; Button("Blank PDF") { app?.blank() } } label: { Label("Create", systemImage: "plus") }
                        .menuStyle(.button).buttonStyle(Tabby(on: false, pad: 10)).menuIndicator(.hidden).fixedSize().help("Open or create a PDF")
                }
            }
            Menu {
                Button("Welcome Tour") { app?.welcome(nil) }
                Link("Questions and Answers", destination: URL(string: "https://tapariapurv.github.io/Foliwren/#faq")!)
                Link("Report a Problem", destination: URL(string: "https://github.com/tapariapurv/Foliwren/issues")!)
            } label: { Image(systemName: "questionmark.circle").font(.system(size: 15)) }.menuStyle(.button).buttonStyle(Tabby(on: false, pad: 7)).menuIndicator(.hidden).fixedSize().help("Help").accessibilityLabel("Help")
            Button { SettingsView.open() } label: { Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 28, height: 26) }.buttonStyle(Soft(radius: 7)).help("Settings (⌘,)").accessibilityLabel("Settings")
        }
        .labelStyle(.titleAndIcon).font(.system(size: 12.5, weight: .medium)).padding(.leading, 80).padding(.trailing, 10).frame(height: 36)
        .background(Color.primary.opacity(0.07)).background(Color(nsColor: .windowBackgroundColor))
    }
}
struct Tabby: ButtonStyle {
    let on: Bool; var pad: CGFloat = 0
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.padding(.horizontal, pad).frame(minHeight: 26).contentShape(Rectangle()).foregroundStyle(on ? .primary : .secondary)
            .background(on ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.primary.opacity(hover ? 0.07 : 0)), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: .black.opacity(on ? 0.12 : 0), radius: 1, y: 0.5).onHover { hover = $0 }
    }
}

// MARK: Home

struct HomeView: View {
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("starred") private var starred = ""
    @State private var recents: [URL] = []; @State private var over = false; @State private var stars = false
    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }
    private let cards: [(Action, String, String)] = [(.organize, "Organize pages", "Reorder, rotate or delete"), (.sign, "Fill and sign", "Draw, type or import a signature"), (.ocr, "Recognize text", "Make scans searchable"),
        (.redact, "Redact", "Remove text for good"), (.compress, "Compress", "Shrink a big file"), (.word, "Convert to Word", "Get text you can edit")]
    /// Google Drive, OneDrive and Dropbox show up here when their Mac apps are installed.
    private let clouds: [URL] = ((try? FileManager.default.contentsOfDirectory(at: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage"), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])

    var body: some View {
        Group { if onboarded { main } else { Tour { onboarded = true } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .dropDestination(for: URL.self) { u, _ in onboarded = true; app?.open(u); return true } isTargeted: { over = $0 }
            .overlay { if over { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.wren, lineWidth: 3).padding(6) } }
    }
    private var starSet: Set<String> { Set(starred.split(separator: "\n").map(String.init)) }
    private var main: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                side("Recent", "clock", !stars) { stars = false }; side("Starred", "star", stars) { stars = true }
                Text("Files").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 4)
                side("Your Mac", "laptopcomputer", false) { NSDocumentController.shared.openDocument(nil) }
                ForEach(clouds, id: \.self) { u in side(Self.cloud(u), "cloud", false) { pick(in: u) } }
                Spacer()
            }.padding(12).frame(width: 210).background(Color(nsColor: .windowBackgroundColor))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Recommended tools").font(.title2.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                        ForEach(cards, id: \.0) { a, t, d in
                            Button { app?.start(a) } label: {
                                HStack(spacing: 12) { Badge(action: a, size: 36); VStack(alignment: .leading, spacing: 2) { Text(t).font(.headline); Text(d).font(.callout).foregroundStyle(.secondary).lineLimit(1) }; Spacer(minLength: 0) }.padding(14)
                            }.buttonStyle(Soft(radius: 10)).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
                        }
                    }
                    HStack(spacing: 14) {
                        Image(systemName: "arrow.down.doc").font(.title2).foregroundStyle(Color.wren)
                        Text("Drop a PDF or an image here").foregroundStyle(.secondary); Spacer()
                        Button("Combine Files") { app?.combine(nil) }; Button("Open File") { NSDocumentController.shared.openDocument(nil) }.buttonStyle(.borderedProminent)
                    }.controlSize(.large).padding(16).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [5])))
                    Text(stars ? "Starred" : "Recent").font(.title2.weight(.semibold)).padding(.top, 6)
                    table
                }.padding(28).frame(maxWidth: 1100).frame(maxWidth: .infinity)
            }.background(Color(nsColor: .controlBackgroundColor))
        }.onAppear(perform: load).onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in load() }
    }
    @ViewBuilder private var table: some View {
        let rows = stars ? starSet.sorted().map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } : recents
        if rows.isEmpty { Text(stars ? "Star a file in Recent to keep it here." : "Files you open appear here.").foregroundStyle(.secondary) } else {
            VStack(spacing: 0) {
                HStack { Text("Name"); Spacer(); Text("Modified").frame(width: 130, alignment: .leading); Text("Size").frame(width: 80, alignment: .trailing) }.font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.leading, 26).padding(.bottom, 6)
                ForEach(rows, id: \.self) { u in
                    let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), on = starSet.contains(u.path)
                    Divider()
                    HStack(spacing: 8) {
                        Button { var s = starSet; if on { s.remove(u.path) } else { s.insert(u.path) }; starred = s.joined(separator: "\n") } label: { Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? AnyShapeStyle(Color.ember) : AnyShapeStyle(.tertiary)).frame(width: 24, height: 24) }.buttonStyle(.plain).accessibilityLabel(on ? "Remove star" : "Add star")
                        Button { app?.open([u]) } label: {
                            HStack { Image(systemName: "doc.richtext").foregroundStyle(.red); Text(u.lastPathComponent).lineLimit(1); Spacer()
                                Text(v?.contentModificationDate?.formatted(date: .abbreviated, time: .omitted) ?? "").foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                                Text(v?.fileSize.map(DocModel.size) ?? "").foregroundStyle(.secondary).frame(width: 80, alignment: .trailing) }.padding(.vertical, 10)
                        }.buttonStyle(Soft(radius: 6))
                    }.padding(.horizontal, 12)
                }
            }
        }
    }
    private func side(_ t: String, _ icon: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(t, systemImage: icon).lineLimit(1).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading) }.buttonStyle(Soft(radius: 7)).background(on ? Color.wren.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 7))
    }
    static func cloud(_ u: URL) -> String { let n = String(u.lastPathComponent.split(separator: "-")[0]); return n == "GoogleDrive" ? "Google Drive" : n }
    private func pick(in u: URL) { let p = NSOpenPanel(); p.directoryURL = u; p.allowedContentTypes = [.pdf, .image]; p.allowsMultipleSelection = true; if p.runModal() == .OK { app?.open(p.urls) } }
    private func load() { recents = NSDocumentController.shared.recentDocumentURLs }
}

// MARK: Settings and updates

@MainActor enum Look {
    static func apply() { NSApp.appearance = switch UserDefaults.standard.string(forKey: "look") { case "Light": NSAppearance(named: .aqua); case "Dark": NSAppearance(named: .darkAqua); default: nil } }
}
struct SettingsView: View {
    @MainActor private static var window: NSWindow?
    @MainActor static func open() {
        if window == nil { let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView())); w.title = "Settings"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.center(); window = w }
        window?.makeKeyAndOrderFront(nil)
    }
    @AppStorage("look") private var look = "System"
    @AppStorage("author") private var author = ""
    @AppStorage("updates") private var updates = true
    @AppStorage("ai.provider") private var provider = Provider.appleReady ? Provider.apple : .ollama
    @State private var setup = false; @State private var checking = false
    var body: some View {
        Form {
            Section("Look and feel") { Picker("Appearance", selection: $look) { ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) } }.pickerStyle(.segmented).onChange(of: look) { Look.apply() } }
            Section("Comments") { TextField("Your name", text: $author, prompt: Text(NSFullUserName())) }
            Section("Ask AI") { LabeledContent("Model from", value: provider.rawValue); Button("Set Up…") { setup = true } }
            Section("Updates") {
                Toggle("Check for updates once a day", isOn: $updates)
                LabeledContent("Version \(Updates.version)") { Button(checking ? "Checking…" : "Check Now") { checking = true; Task { await Updates.check(quiet: false); checking = false } }.disabled(checking) }
            }
        }.formStyle(.grouped).frame(width: 460).fixedSize(horizontal: false, vertical: true).tint(.wren).sheet(isPresented: $setup) { AskSetup(provider: $provider) { setup = false }.frame(width: 380).padding() }
    }
}

/// Asks GitHub for the newest release. Sends nothing about the user or their files.
@MainActor enum Updates {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    struct Release: Decodable { struct Asset: Decodable { let name: String, browser_download_url: URL }; let tag_name: String, assets: [Asset] }
    nonisolated static func newer(_ tag: String, than v: String) -> Bool { tag.trimmingCharacters(in: CharacterSet(charactersIn: "v")).compare(v, options: .numeric) == .orderedDescending }
    static func auto() {
        let d = UserDefaults.standard; guard d.object(forKey: "updates") as? Bool ?? true, Date().timeIntervalSince1970 - d.double(forKey: "checked") > 86400 else { return }
        Task { await check(quiet: true) }
    }
    static func check(quiet: Bool) async {
        func tell(_ t: String, _ s: String) { if !quiet { let a = NSAlert(); a.messageText = t; a.informativeText = s; a.runModal() } }
        do {
            let (data, r) = try await URLSession.shared.data(from: URL(string: "https://api.github.com/repos/tapariapurv/Foliwren/releases/latest")!)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "checked")
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { return tell("No update found", "There is no published release yet.") }
            let rel = try JSONDecoder().decode(Release.self, from: data)
            guard newer(rel.tag_name, than: version), let dmg = rel.assets.first(where: { $0.name.hasSuffix(".dmg") })?.browser_download_url, dmg.scheme == "https", dmg.host == "github.com" else { return tell("You’re up to date", "Foliwren \(version) is the newest version for Mac.") }
            let a = NSAlert(); a.messageText = "Foliwren \(rel.tag_name) is ready"; a.informativeText = "It downloads now and opens. Drag it to Applications to replace this version."; a.addButton(withTitle: "Download"); a.addButton(withTitle: "Later")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let (tmp, _) = try await URLSession.shared.download(from: dmg), to = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".dmg")
            try FileManager.default.moveItem(at: tmp, to: to); NSWorkspace.shared.open(to)
        } catch { tell("Couldn’t check for updates", error.localizedDescription) }
    }
}
