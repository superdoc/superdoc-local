import AppKit
import Foundation

private func drawButterfly() {
    // Simplify the SuperDoc mark to four wings and a body for small Dock sizes.
    let left = NSBezierPath()
    left.move(to: NSPoint(x: 503, y: 496))
    left.curve(to: NSPoint(x: 337, y: 626), controlPoint1: NSPoint(x: 430, y: 478), controlPoint2: NSPoint(x: 337, y: 530))
    left.curve(to: NSPoint(x: 361, y: 650), controlPoint1: NSPoint(x: 337, y: 649), controlPoint2: NSPoint(x: 345, y: 657))
    left.curve(to: NSPoint(x: 503, y: 496), controlPoint1: NSPoint(x: 430, y: 632), controlPoint2: NSPoint(x: 492, y: 562))
    left.close()
    NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.67, blue: 0.75, alpha: 1),
               ending: NSColor(srgbRed: 0.12, green: 0.42, blue: 0.70, alpha: 1))?.draw(in: left, angle: -45)

    let right = NSBezierPath()
    right.move(to: NSPoint(x: 508, y: 492))
    right.curve(to: NSPoint(x: 662, y: 606), controlPoint1: NSPoint(x: 530, y: 548), controlPoint2: NSPoint(x: 600, y: 594))
    right.curve(to: NSPoint(x: 684, y: 589), controlPoint1: NSPoint(x: 678, y: 609), controlPoint2: NSPoint(x: 686, y: 601))
    right.curve(to: NSPoint(x: 508, y: 492), controlPoint1: NSPoint(x: 675, y: 537), controlPoint2: NSPoint(x: 580, y: 480))
    right.close()
    NSGradient(starting: NSColor(srgbRed: 0.40, green: 0.30, blue: 0.68, alpha: 1),
               ending: NSColor(srgbRed: 0.62, green: 0.36, blue: 0.64, alpha: 1))?.draw(in: right, angle: 43)

    let lower = NSBezierPath()
    lower.move(to: NSPoint(x: 504, y: 499))
    lower.curve(to: NSPoint(x: 389, y: 411), controlPoint1: NSPoint(x: 456, y: 500), controlPoint2: NSPoint(x: 390, y: 456))
    lower.curve(to: NSPoint(x: 505, y: 464), controlPoint1: NSPoint(x: 383, y: 371), controlPoint2: NSPoint(x: 467, y: 382))
    lower.curve(to: NSPoint(x: 601, y: 420), controlPoint1: NSPoint(x: 533, y: 423), controlPoint2: NSPoint(x: 588, y: 391))
    lower.curve(to: NSPoint(x: 504, y: 499), controlPoint1: NSPoint(x: 615, y: 450), controlPoint2: NSPoint(x: 563, y: 494))
    lower.close()
    NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.42, blue: 0.70, alpha: 1),
               ending: NSColor(srgbRed: 0.46, green: 0.30, blue: 0.65, alpha: 1))?.draw(in: lower, angle: 0)

    let body = NSBezierPath()
    body.move(to: NSPoint(x: 487, y: 413))
    body.curve(to: NSPoint(x: 516, y: 516), controlPoint1: NSPoint(x: 499, y: 442), controlPoint2: NSPoint(x: 511, y: 485))
    body.lineWidth = 15
    body.lineCapStyle = .round
    NSColor(srgbRed: 0.13, green: 0.29, blue: 0.48, alpha: 1).set()
    body.stroke()
    NSBezierPath(ovalIn: NSRect(x: 505, y: 513, width: 24, height: 24)).fill()
}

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
    // Center the butterfly on a transparent canvas with padding for the Dock.
    context.cgContext.translateBy(x: 512, y: 512)
    context.cgContext.scaleBy(x: 2.12, y: 2.12)
    context.cgContext.translateBy(x: -510, y: -522)
    drawButterfly()
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return data
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try icon(pixels: base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try icon(pixels: base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
