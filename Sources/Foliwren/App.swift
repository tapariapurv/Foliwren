import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@objc(FWDocument) final class FWDocument: NSDocument {
    var model: DocModel!
    override class var autosavesInPlace: Bool { false } // originals change only when the user saves
    override class var readableTypes: [String] { ["com.adobe.pdf"] }
    override class var writableTypes: [String] { ["com.adobe.pdf"] }
    override class func isNativeType(_ t: String) -> Bool { t == "com.adobe.pdf" }

    convenience init(pages: [PDFPage]) {
        self.init(); fileType = "com.adobe.pdf"; MainActor.assumeIsolated { attach(Engine.document(pages), nil) }
    }
    @MainActor private func attach(_ pdf: PDFDocument, _ pw: String?) { model = DocModel(pdf); model.password = pw; model.owner = self }

    /// Maps the file instead of copying it into memory, so big PDFs open at once.
    override func read(from url: URL, ofType typeName: String) throws { try read(from: Data(contentsOf: url, options: .mappedIfSafe), ofType: typeName) }
    override func read(from data: Data, ofType typeName: String) throws {
        guard let pdf = PDFDocument(data: data) else { throw FWError("This file is damaged or is not a PDF.") }
        try MainActor.assumeIsolated {
            var pw: String?
            while pdf.isLocked {
                let a = NSAlert(); a.messageText = pw == nil ? "This PDF needs a password" : "That password didn’t work"
                let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); a.accessoryView = f; a.window.initialFirstResponder = f
                a.addButton(withTitle: "Open"); a.addButton(withTitle: "Cancel")
                guard a.runModal() == .alertFirstButtonReturn else { throw CocoaError(.userCancelled) }
                pw = f.stringValue; pdf.unlock(withPassword: f.stringValue)
            }
            if model == nil { attach(pdf, pw) } else { model.password = pw; model.pdf = pdf }
        }
    }
    override func data(ofType typeName: String) throws -> Data {
        try MainActor.assumeIsolated {
            if model.restricted { throw FWError("The author of this PDF restricted changes, so it can’t be saved.") }
            let o: [PDFDocumentWriteOption: Any] = model.password.map { [.userPasswordOption: $0, .ownerPasswordOption: $0] } ?? [:]
            guard let d = model.pdf.dataRepresentation(options: o) else { throw FWError("The PDF could not be written.") }
            return d
        }
    }
    override func makeWindowControllers() { MainActor.assumeIsolated { Shell.shared.show(self) } }
    override func showWindows() { MainActor.assumeIsolated { Shell.shared.show(self) } }
    override func canClose(withDelegate d: Any, shouldClose s: Selector?, contextInfo c: UnsafeMutableRawPointer?) {
        if isDocumentEdited { MainActor.assumeIsolated { Shell.shared.show(self) } }; super.canClose(withDelegate: d, shouldClose: s, contextInfo: c)
    }
    override func updateChangeCount(_ t: NSDocument.ChangeType) { super.updateChangeCount(t); DispatchQueue.main.async { Shell.live?.objectWillChange.send() } }
    override func printOperation(withSettings s: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        try MainActor.assumeIsolated {
            guard let o = model.pdf.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: true) else { throw FWError("This PDF can’t be printed.") }
            return o
        }
    }
    override func close() { MainActor.assumeIsolated { model?.stopSpeaking(); Shell.live?.drop(self) }; super.close() }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var current: DocModel? { Shell.live?.doc?.model }

    func applicationWillFinishLaunching(_ n: Notification) {
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) } else { Look.apply() }; NSApp.mainMenu = menu() }
    func applicationDidFinishLaunching(_ n: Notification) { NSApp.activate(); Updates.auto(); if NSDocumentController.shared.documents.isEmpty { showHome(nil) } }
    func applicationShouldOpenUntitledFile(_ s: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { if !v { showHome(nil) }; return true }

    @objc func showHome(_ s: Any?) { Shell.shared.home() }
    @objc func closeTab(_ s: Any?) { if NSApp.keyWindow === Shell.live?.window, let d = Shell.live?.doc { Shell.shared.close(d) } else { NSApp.keyWindow?.performClose(s) } }
    @objc func settings(_ s: Any?) { SettingsView.open() }
    @objc func checkUpdates(_ s: Any?) { Task { await Updates.check(quiet: false) } }
    @objc func find(_ s: Any?) { current?.side = .search }
    @objc func findNext(_ s: Any?) { current?.step(1) }
    @objc func findBack(_ s: Any?) { current?.step(-1) }
    @objc func bookmark(_ s: Any?) { current?.addBookmark(); current?.side = .bookmarks }
    @objc func openSide(_ i: NSMenuItem) { if let m = current, let v = Side(rawValue: i.title) { m.side = m.side == v ? nil : v } }
    @objc func openTab(_ i: NSMenuItem) { if let m = current, let v = Tab(rawValue: i.title) { m.tab = m.tab == v ? nil : v } }
    @objc func combine(_ s: Any?) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.pdf, .image]; p.allowsMultipleSelection = true; p.prompt = "Combine"; p.message = "Choose PDFs and images. You can reorder the pages next."
        if p.runModal() == .OK { create(p.urls) }
    }
    func create(_ urls: [URL]) {
        do {
            let d = FWDocument(pages: try Engine.pages(from: urls)); d.model.organizing = true
            NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); d.updateChangeCount(.changeDone)
        } catch { NSAlert(error: error).runModal() }
    }
    func blank() {
        guard let p = Engine.makePage(CGRect(x: 0, y: 0, width: 612, height: 792), { _ in }) else { return }
        let d = FWDocument(pages: [p]); NSDocumentController.shared.addDocument(d); d.makeWindowControllers()
    }
    func open(_ urls: [URL]) {
        let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }, rest = urls.filter { $0.pathExtension.lowercased() != "pdf" }
        pdfs.forEach { NSDocumentController.shared.openDocument(withContentsOf: $0, display: true) { _, _, e in if let e, (e as? CocoaError)?.code != .userCancelled { NSAlert(error: e).runModal() } } }
        if !rest.isEmpty { create(rest) }
    }
    /// Home shortcut: pick a PDF, then start the tool on it.
    func start(_ a: Action) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.pdf]; p.message = a.rawValue
        guard p.runModal() == .OK, let u = p.url else { return }
        NSDocumentController.shared.openDocument(withContentsOf: u, display: true) { d, _, e in
            if let e { if (e as? CocoaError)?.code != .userCancelled { NSAlert(error: e).runModal() }; return }
            MainActor.assumeIsolated { (d as? FWDocument)?.model.run(a) }
        }
    }
    @objc func welcome(_ s: Any?) { UserDefaults.standard.set(false, forKey: "onboarded"); showHome(nil) }
    @objc func runAction(_ i: NSMenuItem) { if let a = Action(rawValue: i.title) { current?.run(a) } }
    @objc func pickTool(_ i: NSMenuItem) { if let t = Tool(rawValue: i.title) { current?.organizing = false; current?.tool = t } }
    @objc func zoomIn(_ s: Any?) { current?.view.zoomIn(s) }
    @objc func zoomOut(_ s: Any?) { current?.view.zoomOut(s) }
    @objc func fit(_ s: Any?) { current?.view.autoScales = true }
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(runAction), #selector(pickTool), #selector(zoomIn), #selector(zoomOut), #selector(fit), #selector(find), #selector(bookmark), #selector(openSide), #selector(openTab): current != nil
        case #selector(findNext), #selector(findBack): current?.results.isEmpty == false
        default: true
        }
    }

    private func menu() -> NSMenu {
        let bar = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), m = NSMenu(title: title); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
        func item(_ t: String, _ s: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, mine: Bool = false) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; if mine { i.target = self }; return i
        }
        let sep = NSMenuItem.separator
        sub("Foliwren", [item("About Foliwren", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), item("Check for Updates…", #selector(checkUpdates), mine: true), sep(), item("Settings…", #selector(settings), ",", mine: true), sep(),
            item("Hide Foliwren", #selector(NSApplication.hide(_:)), "h"), item("Quit Foliwren", #selector(NSApplication.terminate(_:)), "q")])
        sub("File", [item("Home", #selector(showHome), "0", [.command, .shift], mine: true), item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"), item("Combine Files…", #selector(combine), "n", mine: true), sep(),
            item("Close Tab", #selector(closeTab), "w", mine: true), item("Save", #selector(NSDocument.save(_:)), "s"), item("Save As…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
            item("Revert to Saved", #selector(NSDocument.revertToSaved(_:))), sep(), item("Print…", #selector(NSDocument.printDocument(_:)), "p")])
        sub("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), sep(), item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"), item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a"), sep(),
            item("Find…", #selector(find), "f", mine: true), item("Find Next", #selector(findNext), "g", mine: true), item("Find Previous", #selector(findBack), "g", [.command, .shift], mine: true)])
        sub("View", [item("Zoom In", #selector(zoomIn), "+", mine: true), item("Zoom Out", #selector(zoomOut), "-", mine: true), item("Fit to Window", #selector(fit), "0", mine: true), sep()]
            + Tab.allCases.enumerated().map { item($1.rawValue, #selector(openTab), "\($0 + 1)", [.command, .option], mine: true) } + [sep()]
            + [Side.comments, .bookmarks, .pages].map { item($0.rawValue, #selector(openSide), mine: true) } + [item("Add Bookmark", #selector(bookmark), "b", mine: true), sep(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        let keys: [Tool: String] = [.select: "1", .highlight: "2", .underline: "3", .note: "4", .text: "5", .ink: "6"]
        sub("Markup", Tool.dock.flatMap { $0 }.map { item($0.rawValue, #selector(pickTool), keys[$0] ?? "", mine: true) })
        sub("Tools", Action.allCases.map { item($0.rawValue, #selector(runAction), $0 == .ask ? "j" : "", mine: true) })
        let w = NSMenuItem(), wm = NSMenu(title: "Window"); wm.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")); w.submenu = wm; bar.addItem(w); NSApp.windowsMenu = wm
        sub("Help", [item("Welcome Tour", #selector(welcome), mine: true)])
        return bar
    }
}

@main enum Main {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            if CommandLine.arguments.contains("--selftest") { SelfTest.run(); exit(0) }
            let d = AppDelegate(); app.delegate = d; app.setActivationPolicy(.regular)
            withExtendedLifetime(d) { app.run() }
        }
    }
}
