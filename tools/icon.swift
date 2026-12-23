// Renders site/icon.svg into an iconset, so the app and website share one logo.
import AppKit
let out = CommandLine.arguments[1], svg = NSImage(contentsOfFile: "site/icon.svg")!
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let px = s * k, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png"))
} }
