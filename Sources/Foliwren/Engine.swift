import AppKit
import PDFKit
import Vision

struct FWError: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

/// Pure PDF operations. No UI, no network.
enum Engine {
    static let redactMark = "foliwren.redact"

    // MARK: Geometry and rendering

    /// Maps upright "as displayed" coordinates (origin bottom-left) to page space for a box and clockwise rotation.
    static func displayToPage(_ b: CGRect, _ rotation: Int) -> CGAffineTransform {
        let t: CGAffineTransform
        switch ((rotation % 360) + 360) % 360 {
        case 90: t = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: b.width, ty: 0)
        case 180: t = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: b.width, ty: b.height)
        case 270: t = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: b.height)
        default: t = .identity
        }
        return t.concatenating(CGAffineTransform(translationX: b.minX, y: b.minY))
    }

    static func displaySize(_ page: PDFPage) -> CGSize {
        let b = page.bounds(for: .cropBox)
        return page.rotation % 180 == 0 ? b.size : CGSize(width: b.height, height: b.width)
    }

    /// Renders page content without annotations. `transform` maps page space to the output, in points.
    static func render(_ page: PDFPage, size: CGSize, transform: CGAffineTransform, dpi: CGFloat = 200, extra: (CGContext) -> Void = { _ in }) -> CGImage? {
        guard let ref = page.pageRef, size.width > 0, size.height > 0 else { return nil }
        let s = min(dpi / 72, 8000 / max(size.width, size.height))
        guard let c = CGContext(data: nil, width: max(1, Int(size.width * s)), height: max(1, Int(size.height * s)), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        c.scaleBy(x: s, y: s); c.concatenate(transform)
        c.drawPDFPage(ref); extra(c)
        return c.makeImage()
    }

    static func displayImage(_ page: PDFPage) -> CGImage? {
        render(page, size: displaySize(page), transform: displayToPage(page.bounds(for: .cropBox), page.rotation).inverted())
    }

    /// Makes a one-page PDF. The source document stays alive as long as its page.
    static func makePage(_ box: CGRect, _ draw: (CGContext) -> Void) -> PDFPage? {
        let data = NSMutableData(); var box = box
        guard let consumer = CGDataConsumer(data: data), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        c.beginPDFPage(nil); draw(c); c.endPDFPage(); c.closePDF()
        guard let doc = PDFDocument(data: data as Data), let page = doc.page(at: 0) else { return nil }
        objc_setAssociatedObject(page, &sourceKey, doc, .OBJC_ASSOCIATION_RETAIN)
        return page
    }
    static var sourceKey = 0

    /// Rebuilds a page, keeping its vector content, with `draw` painted on top in upright display coordinates.
    static func overlay(_ page: PDFPage, _ draw: (CGContext, CGSize) -> Void) -> PDFPage? {
        guard let ref = page.pageRef else { return nil }
        let crop = page.bounds(for: .cropBox)
        let new = makePage(page.bounds(for: .mediaBox)) { c in
            c.saveGState(); c.drawPDFPage(ref); c.restoreGState()
            c.concatenate(displayToPage(crop, page.rotation)); draw(c, displaySize(page))
        }
        new?.setBounds(crop, for: .cropBox); new?.rotation = page.rotation
        return new
    }

    // MARK: OCR (Apple Vision, on device)

    struct Line { let text: String; let box: CGRect } // box is normalized, origin bottom-left

    static func recognize(_ image: CGImage) throws -> [Line] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate; r.usesLanguageCorrection = true; r.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([r])
        return (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { Line(text: $0.string, box: o.boundingBox) } }
    }

    static func addTextLayer(_ page: PDFPage, _ lines: [Line]) -> PDFPage? {
        overlay(page) { c, size in
            c.setTextDrawingMode(.invisible)
            for l in lines {
                let h = l.box.height * size.height, w = l.box.width * size.width
                let font = CTFontCreateWithName("Helvetica" as CFString, max(1, h * 0.8), nil)
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: l.text, attributes: [.font: font]))
                let natural = CTLineGetTypographicBounds(line, nil, nil, nil)
                guard natural > 0 else { continue }
                c.textMatrix = CGAffineTransform(scaleX: w / natural, y: 1)
                c.textPosition = CGPoint(x: l.box.minX * size.width, y: l.box.minY * size.height + h * 0.2)
                CTLineDraw(line, c)
            }
        }
    }

    // MARK: Redaction

    /// Flattens the page to an image with the areas blacked out, so the covered content no longer exists.
    static func redact(_ page: PDFPage, _ rects: [CGRect]) -> PDFPage? {
        let box = page.bounds(for: .mediaBox)
        guard let img = render(page, size: box.size, transform: CGAffineTransform(translationX: -box.minX, y: -box.minY), extra: { c in
            c.setFillColor(.black); rects.forEach { c.fill($0) }
        }) else { return nil }
        let new = makePage(box) { $0.draw(img, in: box) }
        new?.setBounds(page.bounds(for: .cropBox), for: .cropBox); new?.rotation = page.rotation
        return new
    }

    // MARK: Text on pages (watermark, header, footer, numbering)

    enum Place: String, CaseIterable, Identifiable { case watermark = "Watermark", header = "Header", footer = "Footer"; var id: Self { self } }

    static func drawText(_ text: String, _ place: Place, _ fontSize: CGFloat, _ c: CGContext, _ size: CGSize) {
        let s = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: place == .watermark ? .bold : .regular),
            .foregroundColor: place == .watermark ? NSColor.gray.withAlphaComponent(0.25) : NSColor.darkGray])
        let m = s.size()
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        switch place {
        case .watermark:
            c.translateBy(x: size.width / 2, y: size.height / 2); c.rotate(by: atan2(size.height, size.width))
            s.draw(at: CGPoint(x: -m.width / 2, y: -m.height / 2))
        case .header: s.draw(at: CGPoint(x: (size.width - m.width) / 2, y: size.height - m.height - 22))
        case .footer: s.draw(at: CGPoint(x: (size.width - m.width) / 2, y: 22))
        }
    }

    // MARK: Files

    static func imagePage(_ url: URL) -> PDFPage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 6000] as CFDictionary
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        let k = min(1, 842 / CGFloat(max(img.width, img.height)))
        let box = CGRect(x: 0, y: 0, width: CGFloat(img.width) * k, height: CGFloat(img.height) * k)
        return makePage(box) { $0.draw(img, in: box) }
    }

    /// PDFs and images, in order, as loose pages.
    static func pages(from urls: [URL]) throws -> [PDFPage] {
        try urls.flatMap { url -> [PDFPage] in
            if let d = PDFDocument(url: url) {
                guard !d.isLocked, d.allowsDocumentAssembly || d.permissionsStatus == .owner else { throw FWError("“\(url.lastPathComponent)” is protected. Open it and remove its password first.") }
                return (0..<d.pageCount).compactMap { d.page(at: $0) }.map { objc_setAssociatedObject($0, &sourceKey, d, .OBJC_ASSOCIATION_RETAIN); return $0 }
            }
            guard let p = imagePage(url) else { throw FWError("“\(url.lastPathComponent)” is not a PDF or an image.") }
            return [p]
        }
    }

    static func document(_ pages: [PDFPage]) -> PDFDocument {
        let d = PDFDocument(); for (i, p) in pages.enumerated() { d.insert(p, at: i) }; return d
    }

    /// Independent copy of some pages. Goes through data, so the open document is never touched.
    static func copy(_ doc: PDFDocument, _ indexes: [Int]? = nil, password: String? = nil) throws -> PDFDocument {
        guard let data = doc.dataRepresentation(), let c = PDFDocument(data: data) else { throw FWError("The PDF could not be copied.") }
        if c.isLocked, !c.unlock(withPassword: password ?? "") { throw FWError("The PDF is locked.") }
        guard let indexes else { return c }
        for i in stride(from: c.pageCount - 1, through: 0, by: -1) where !indexes.contains(i) { c.removePage(at: i) }
        return c
    }

    static func attributed(_ doc: PDFDocument) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for i in 0..<doc.pageCount {
            if i > 0 { out.append(NSAttributedString(string: "\u{0C}")) }
            if let s = doc.page(at: i)?.attributedString { out.append(s) }
        }
        return out
    }

    static func docx(_ doc: PDFDocument) throws -> Data {
        let s = attributed(doc)
        return try s.data(from: NSRange(location: 0, length: s.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }
}

/// An image placed on a page: a signature, picture or rubber stamp.
final class ImageStamp: PDFAnnotation {
    let image: CGImage; let turn: Int
    init(_ image: CGImage, center: CGPoint, width: CGFloat, turn: Int) {
        self.image = image; self.turn = turn
        let h = width * CGFloat(image.height) / CGFloat(image.width)
        let s = turn % 180 == 0 ? CGSize(width: width, height: h) : CGSize(width: h, height: width)
        super.init(bounds: CGRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height), forType: .stamp, withProperties: nil)
    }
    required init?(coder: NSCoder) { nil }
    override func draw(with box: PDFDisplayBox, in c: CGContext) {
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: bounds.midX, y: bounds.midY); c.rotate(by: CGFloat(turn) * .pi / 180)
        let s = turn % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
        c.draw(image, in: CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height))
    }
}
