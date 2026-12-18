import AppKit
import Foundation

private let pine = NSColor(srgbRed: 0.16, green: 0.29, blue: 0.23, alpha: 1)

private func drawButterfly(in context: CGContext) {
    let upperWing = NSBezierPath()
    upperWing.move(to: NSPoint(x: 49, y: 51))
    upperWing.curve(to: NSPoint(x: 12, y: 88), controlPoint1: NSPoint(x: 42, y: 73), controlPoint2: NSPoint(x: 21, y: 91))
    upperWing.curve(to: NSPoint(x: 22, y: 54), controlPoint1: NSPoint(x: 5, y: 87), controlPoint2: NSPoint(x: 8, y: 65))
    upperWing.curve(to: NSPoint(x: 49, y: 51), controlPoint1: NSPoint(x: 31, y: 48), controlPoint2: NSPoint(x: 38, y: 47))
    upperWing.close()

    let lowerWing = NSBezierPath()
    lowerWing.move(to: NSPoint(x: 49, y: 51))
    lowerWing.curve(to: NSPoint(x: 22, y: 53), controlPoint1: NSPoint(x: 38, y: 54), controlPoint2: NSPoint(x: 29, y: 55))
    lowerWing.curve(to: NSPoint(x: 17, y: 34), controlPoint1: NSPoint(x: 16, y: 49), controlPoint2: NSPoint(x: 13, y: 41))
    lowerWing.curve(to: NSPoint(x: 30, y: 27), controlPoint1: NSPoint(x: 20, y: 29), controlPoint2: NSPoint(x: 24, y: 27))
    lowerWing.curve(to: NSPoint(x: 49, y: 47), controlPoint1: NSPoint(x: 39, y: 28), controlPoint2: NSPoint(x: 46, y: 38))
    lowerWing.close()

    let teal = NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.67, blue: 0.75, alpha: 1),
                          ending: NSColor(srgbRed: 0.12, green: 0.42, blue: 0.70, alpha: 1))
    let purple = NSGradient(starting: NSColor(srgbRed: 0.62, green: 0.36, blue: 0.64, alpha: 1),
                            ending: NSColor(srgbRed: 0.40, green: 0.30, blue: 0.68, alpha: 1))
    let blue = NSGradient(starting: NSColor(srgbRed: 0.22, green: 0.51, blue: 0.76, alpha: 1),
                          ending: NSColor(srgbRed: 0.12, green: 0.35, blue: 0.65, alpha: 1))
    let violet = NSGradient(starting: NSColor(srgbRed: 0.49, green: 0.36, blue: 0.72, alpha: 1),
                            ending: NSColor(srgbRed: 0.37, green: 0.26, blue: 0.62, alpha: 1))
    for mirror in [false, true] {
        context.saveGState()
        if mirror {
            context.translateBy(x: 100, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        (mirror ? violet : blue)?.draw(in: lowerWing, angle: 48)
        (mirror ? purple : teal)?.draw(in: upperWing, angle: -48)
        context.restoreGState()
    }

    let ink = NSColor(srgbRed: 0.09, green: 0.20, blue: 0.36, alpha: 1)
    let body = NSBezierPath()
    body.move(to: NSPoint(x: 47.2, y: 60))
    body.curve(to: NSPoint(x: 50, y: 30), controlPoint1: NSPoint(x: 45.6, y: 50), controlPoint2: NSPoint(x: 47, y: 37))
    body.curve(to: NSPoint(x: 52.8, y: 60), controlPoint1: NSPoint(x: 53, y: 37), controlPoint2: NSPoint(x: 54.4, y: 50))
    body.close()
    ink.setFill()
    body.fill()
    NSBezierPath(ovalIn: NSRect(x: 46, y: 59, width: 8, height: 8)).fill()

    let antennae = NSBezierPath()
    antennae.move(to: NSPoint(x: 48, y: 65))
    antennae.curve(to: NSPoint(x: 42, y: 77), controlPoint1: NSPoint(x: 48, y: 70), controlPoint2: NSPoint(x: 45, y: 74))
    antennae.move(to: NSPoint(x: 52, y: 65))
    antennae.curve(to: NSPoint(x: 58, y: 77), controlPoint1: NSPoint(x: 52, y: 70), controlPoint2: NSPoint(x: 55, y: 74))
    antennae.lineWidth = 2.3
    antennae.lineCapStyle = .round
    ink.setStroke()
    antennae.stroke()
}

// Draw the artwork at each native icon size so small sizes stay sharp.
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
    // Match the Monarch tile's inset and corner radius at the 1024-point size.
    let tile = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896),
        xRadius: 198, yRadius: 198)
    let white = NSColor(srgbRed: 0.984, green: 0.984, blue: 0.984, alpha: 1)
    white.setFill()
    tile.fill()

    // Center the butterfly above the small status badge.
    NSGraphicsContext.saveGraphicsState()
    context.cgContext.translateBy(x: 514, y: 548)
    context.cgContext.rotate(by: -.pi / 24)
    context.cgContext.scaleBy(x: 7.15, y: 8.05)
    context.cgContext.translateBy(x: -50, y: -56)
    drawButterfly(in: context.cgContext)
    NSGraphicsContext.restoreGraphicsState()

    context.cgContext.translateBy(x: 758, y: 287)
    context.cgContext.scaleBy(x: 1.12, y: 1.12)
    context.cgContext.translateBy(x: -675, y: -311)

    // A separate pine seal keeps the local-file cue visible without covering the wings.
    let seal = NSBezierPath(ovalIn: NSRect(x: 580, y: 216, width: 190, height: 190))
    pine.setFill()
    seal.fill()
    seal.lineWidth = 14
    white.setStroke()
    seal.stroke()
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: 629, y: 310))
    mark.line(to: NSPoint(x: 661, y: 278))
    mark.line(to: NSPoint(x: 722, y: 345))
    mark.lineWidth = 23
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    NSColor.white.setStroke()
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
