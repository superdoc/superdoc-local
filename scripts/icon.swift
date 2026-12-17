import AppKit
import Foundation

// Draw the source mark at each native icon size so small sizes stay sharp.
func icon(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 73, y: 73, width: 878, height: 878), xRadius: 204, yRadius: 204)
    let pine = NSColor(srgbRed: 0.10, green: 0.26, blue: 0.19, alpha: 1)
    let jade = NSColor(srgbRed: 0.25, green: 0.43, blue: 0.32, alpha: 1)
    NSGradient(starting: pine, ending: jade)?.draw(in: tile, angle: 55)
    let paper = NSBezierPath()
    paper.move(to: NSPoint(x: 343, y: 256))
    paper.line(to: NSPoint(x: 677, y: 256))
    paper.curve(to: NSPoint(x: 708, y: 287), controlPoint1: NSPoint(x: 694, y: 256), controlPoint2: NSPoint(x: 708, y: 270))
    paper.line(to: NSPoint(x: 708, y: 617))
    paper.line(to: NSPoint(x: 567, y: 760))
    paper.line(to: NSPoint(x: 343, y: 760))
    paper.curve(to: NSPoint(x: 312, y: 729), controlPoint1: NSPoint(x: 326, y: 760), controlPoint2: NSPoint(x: 312, y: 746))
    paper.line(to: NSPoint(x: 312, y: 287))
    paper.curve(to: NSPoint(x: 343, y: 256), controlPoint1: NSPoint(x: 312, y: 270), controlPoint2: NSPoint(x: 326, y: 256))
    paper.close()
    NSColor(srgbRed: 0.96, green: 0.97, blue: 0.91, alpha: 1).setFill()
    paper.fill()
    let fold = NSBezierPath()
    fold.move(to: NSPoint(x: 567, y: 760))
    fold.line(to: NSPoint(x: 708, y: 617))
    fold.line(to: NSPoint(x: 584, y: 617))
    fold.curve(to: NSPoint(x: 567, y: 635), controlPoint1: NSPoint(x: 575, y: 617), controlPoint2: NSPoint(x: 567, y: 625))
    fold.close()
    NSColor(srgbRed: 0.70, green: 0.83, blue: 0.72, alpha: 1).setFill()
    fold.fill()
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: 411, y: 477))
    mark.line(to: NSPoint(x: 486, y: 397))
    mark.line(to: NSPoint(x: 623, y: 540))
    mark.lineWidth = 37
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    pine.setStroke()
    mark.stroke()
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return data
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try icon(pixels: base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try icon(pixels: base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
