import AppKit

let folder = "Studio.iconset"
try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let n = size * factor
    let img = NSImage(size: NSSize(width: n, height: n))
    img.lockFocus()
    let g = NSGraphicsContext.current!.cgContext
    g.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: Int, _ color: NSColor) {
      color.setFill()
      NSBezierPath(
        roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: CGFloat(r),
        yRadius: CGFloat(r)
      ).fill()
    }
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 84, y: 84, width: 856, height: 856), xRadius: 196, yRadius: 196)
    NSGradient(
      starting: NSColor(srgbRed: 0.11, green: 0.25, blue: 0.37, alpha: 1),
      ending: NSColor(srgbRed: 0.035, green: 0.07, blue: 0.14, alpha: 1))!.draw(in: bg, angle: 80)
    rect(317, 533, 390, 245, 30, .white)
    rect(200, 340, 624, 300, 72, NSColor(srgbRed: 0.65, green: 0.79, blue: 0.87, alpha: 1))
    rect(268, 388, 488, 90, 26, NSColor(srgbRed: 0.06, green: 0.11, blue: 0.19, alpha: 1))
    rect(315, 229, 394, 203, 23, .white)
    rect(701, 544, 54, 24, 12, .systemTeal)
    for (i, c) in [NSColor.systemCyan, .systemPink, .systemYellow, .black].enumerated() {
      rect(351 + 83 * i, 270, 71, 115, 8, c)
    }
    img.unlockFocus()
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(
        fileURLWithPath: folder + "/icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"))
  }
}
