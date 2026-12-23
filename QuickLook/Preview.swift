import PDFKit
import QuickLookUI

/// Press Space on a PDF: the pages, plus the facts you would otherwise open the file for.
@objc(FoliwrenPreview) final class FoliwrenPreview: NSViewController, QLPreviewingController {
    private let pages = PDFView(), facts = NSTextField(labelWithString: "")

    override func loadView() {
        pages.autoScales = true; pages.displayMode = .singlePageContinuous; pages.backgroundColor = .underPageBackgroundColor
        facts.font = .systemFont(ofSize: 12, weight: .medium); facts.textColor = .secondaryLabelColor; facts.lineBreakMode = .byTruncatingTail
        facts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [facts]); bar.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        let all = NSStackView(views: [bar, pages]); all.orientation = .vertical; all.spacing = 0; all.alignment = .leading
        all.frame = NSRect(x: 0, y: 0, width: 760, height: 900)
        NSLayoutConstraint.activate([pages.widthAnchor.constraint(equalTo: all.widthAnchor), bar.widthAnchor.constraint(equalTo: all.widthAnchor)])
        view = all
    }

    func preparePreviewOfFile(at url: URL) async throws {
        guard let pdf = PDFDocument(data: try Data(contentsOf: url, options: .mappedIfSafe)) else { throw CocoaError(.fileReadCorruptFile) }
        pages.document = pdf; facts.stringValue = Self.describe(pdf, bytes: (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    static func describe(_ pdf: PDFDocument, bytes: Int) -> String {
        var f = [ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)]
        if pdf.isLocked { return (["Password needed"] + f).joined(separator: "  ·  ") }
        f.insert("\(pdf.pageCount) page\(pdf.pageCount == 1 ? "" : "s")", at: 0)
        // The first pages are enough to tell, and keep a 1,000-page file instant.
        let first = (0..<min(5, pdf.pageCount)).compactMap { pdf.page(at: $0) }
        f.append(first.contains { !($0.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ? "Searchable text" : "No text yet, needs OCR")
        let marks = first.flatMap(\.annotations)
        if marks.contains(where: { $0.type == "Widget" }) { f.append("Fillable form") }
        if marks.contains(where: { ["Highlight", "Underline", "Text", "FreeText", "Ink"].contains($0.type) }) { f.append("Has comments") }
        return f.joined(separator: "  ·  ")
    }
}
