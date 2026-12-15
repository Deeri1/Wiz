import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = points * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let plate = NSBezierPath(
      roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
    NSGradient(colors: [
      NSColor(srgbRed: 0.02, green: 0.12, blue: 0.25, alpha: 1),
      NSColor(srgbRed: 0.04, green: 0.31, blue: 0.42, alpha: 1),
      NSColor(srgbRed: 0.23, green: 0.78, blue: 0.74, alpha: 1),
    ])!.draw(in: plate, angle: 62)
    NSColor.white.withAlphaComponent(0.4).setStroke()
    plate.lineWidth = 6
    plate.stroke()
    for (i, h) in [150, 352, 208, 454, 208, 352, 150].enumerated() {
      let bar = NSBezierPath(
        roundedRect: NSRect(x: 210 + i * 90, y: 512 - h / 2, width: 64, height: h), xRadius: 32,
        yRadius: 32)
      NSGradient(starting: NSColor(srgbRed: 0.46, green: 1, blue: 0.89, alpha: 1), ending: .white)!
        .draw(in: bar, angle: 90)
    }
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: directory.appendingPathComponent(name))
  }
}
