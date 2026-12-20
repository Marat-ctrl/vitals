import AppKit

let side = 512
let image = NSImage(size: .init(width: 1024, height: 1024), flipped: false) { _ in
    let body = NSBezierPath(roundedRect: NSRect(x: 86, y: 86, width: 852, height: 852), xRadius: 208, yRadius: 208)
    NSColor(srgbRed: 0.055, green: 0.055, blue: 0.055, alpha: 1).setFill()
    body.fill()
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 221, y: 490))
    for (x, y) in [(361,490),(419,599),(492,340),(569,697),(626,490),(802,490)] {
        line.line(to: NSPoint(x: x, y: y))
    }
    line.lineWidth = 40
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1).setStroke()
    line.stroke()
    return true
}
let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
NSGraphicsContext.restoreGraphicsState()
try pixels.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
