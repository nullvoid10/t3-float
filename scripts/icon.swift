// Draws the app icon: swift scripts/icon.swift <output.iconset>
import AppKit

let output = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let unit = CGFloat(pixels) / 1024
    let plate = NSBezierPath(
        roundedRect: NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit),
        xRadius: 186 * unit, yRadius: 186 * unit)
    NSColor(white: 0.07, alpha: 1).setFill()
    plate.fill()
    let blue = NSColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 1)
    let center = NSPoint(x: 512 * unit, y: 512 * unit)
    for (start, end, alpha) in [(0.0, 360.0, 0.25), (20.0, 140.0, 1.0)] {
        let ring = NSBezierPath()
        ring.appendArc(withCenter: center, radius: 250 * unit, startAngle: start, endAngle: end)
        ring.lineWidth = 64 * unit
        ring.lineCapStyle = .round
        blue.withAlphaComponent(alpha).setStroke()
        ring.stroke()
    }
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 408 * unit, y: 508 * unit))
    check.line(to: NSPoint(x: 484 * unit, y: 432 * unit))
    check.line(to: NSPoint(x: 624 * unit, y: 588 * unit))
    check.lineWidth = 64 * unit
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor(red: 0.43, green: 0.91, blue: 0.72, alpha: 1).setStroke()
    check.stroke()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: output.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: output.appending(path: "icon_\(size)x\(size)@2x.png"))
}
