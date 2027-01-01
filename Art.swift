// Deskjet Studio, GPL-2.0-or-later
// Pictures for envelopes and letters. All of them are drawn by this file.
import AppKit
import UniformTypeIdentifiers

struct Decor: Codable, Equatable {
  /// Empty for none, a name from Art.scenes or Art.frames, or "file:" and a picture name.
  var id = ""
  /// 0 picture in its zone, 1 pale background.
  var place = 0
  var scale = 1.0, dx = 0.0, dy = 0.0, fade = 0.22, gray = false, fill = false
  var frame: Bool { Art.frames.contains(id) }
  var file: String? { id.hasPrefix("file:") ? String(id.dropFirst(5)) : nil }
}
/// The user's own pictures, copied so that moving the original does no harm.
enum Pictures {
  static var folder: URL { Store.folder.appendingPathComponent("Pictures") }
  private static let cache = NSCache<NSString, CGImage>()
  static func add(_ url: URL) throws -> String {
    let source = try Formats.decode(url, frame: 0).0
    let k = min(1, 2000 / Double(max(source.width, source.height)))
    let w = max(1, Int(Double(source.width) * k))
    let h = max(1, Int(Double(source.height) * k))
    guard
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Failure("Cannot open file") }
    c.interpolationQuality = .high
    c.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let small = c.makeImage() else { throw Failure("Cannot open file") }
    let name = UUID().uuidString + ".png"
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Formats.data(small, type: .png).write(to: folder.appendingPathComponent(name))
    return "file:" + name
  }
  static var all: [String] {
    let keys: [URLResourceKey] = [.contentModificationDateKey]
    let files =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
    func date(_ u: URL) -> Date {
      (try? u.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast
    }
    return files.filter { $0.pathExtension == "png" }.sorted { date($0) > date($1) }.map {
      "file:" + $0.lastPathComponent
    }
  }
  static func remove(_ id: String) {
    guard id.hasPrefix("file:") else { return }
    let name = URL(fileURLWithPath: String(id.dropFirst(5))).lastPathComponent
    try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
  }
  static func image(_ name: String, gray: Bool) -> CGImage? {
    let key = (name + (gray ? "·g" : "")) as NSString
    if let hit = cache.object(forKey: key) { return hit }
    // The name comes from a saved file: never let it leave the folder.
    let file = folder.appendingPathComponent(URL(fileURLWithPath: name).lastPathComponent)
    guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
      var im = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { return nil }
    if gray,
      let c = CGContext(
        data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    {
      let box = CGRect(x: 0, y: 0, width: im.width, height: im.height)
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(box)
      c.draw(im, in: box)
      im = c.makeImage() ?? im
    }
    cache.setObject(im, forKey: key)
    return im
  }
}
/// Draws in a 100 x 70 box with y up.
struct Brush {
  let c: CGContext, gray: Bool
  func ink(_ hex: Int, _ a: Double = 1) -> CGColor {
    let r = Double(hex >> 16 & 255) / 255
    let g = Double(hex >> 8 & 255) / 255
    let b = Double(hex & 255) / 255
    return gray
      ? CGColor(gray: 0.3 * r + 0.59 * g + 0.11 * b, alpha: a) : CGColor(srgbRed: r, green: g, blue: b, alpha: a)
  }
  func fill(_ path: CGPath, _ hex: Int, _ a: Double = 1) {
    c.addPath(path)
    c.setFillColor(ink(hex, a))
    c.fillPath()
  }
  func stroke(_ path: CGPath, _ width: Double, _ hex: Int, _ a: Double = 1) {
    c.addPath(path)
    c.setStrokeColor(ink(hex, a))
    c.setLineWidth(width)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.strokePath()
  }
  func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double? = nil, _ hex: Int, _ a: Double = 1) {
    let ry = ry ?? rx
    fill(CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil), hex, a)
  }
  func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ hex: Int, _ r: Double = 0) {
    fill(
      CGPath(
        roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil), hex)
  }
  func poly(_ p: [(Double, Double)], _ hex: Int, _ a: Double = 1) { fill(path(p, true), hex, a) }
  func line(_ p: [(Double, Double)], _ width: Double, _ hex: Int) { stroke(path(p, false), width, hex) }
  func path(_ p: [(Double, Double)], _ close: Bool) -> CGPath {
    let out = CGMutablePath()
    out.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
    if close { out.closeSubpath() }
    return out
  }
  /// Smooth line through the points.
  func curve(_ p: [(Double, Double)], _ close: Bool = false) -> CGPath {
    let out = CGMutablePath()
    let q = p.map { CGPoint(x: $0.0, y: $0.1) }
    guard q.count > 2 else { return path(p, close) }
    func at(_ i: Int) -> CGPoint {
      close ? q[(i + q.count) % q.count] : q[min(max(i, 0), q.count - 1)]
    }
    out.move(to: q[0])
    for i in 0..<(close ? q.count : q.count - 1) {
      let (a, b, d, e) = (at(i - 1), at(i), at(i + 1), at(i + 2))
      out.addCurve(
        to: d, control1: CGPoint(x: b.x + (d.x - a.x) / 6, y: b.y + (d.y - a.y) / 6),
        control2: CGPoint(x: d.x - (e.x - b.x) / 6, y: d.y - (e.y - b.y) / 6))
    }
    if close { out.closeSubpath() }
    return out
  }
  func turned(_ x: Double, _ y: Double, _ degrees: Double, _ draw: () -> Void) {
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.rotate(by: degrees * .pi / 180)
    draw()
    c.restoreGState()
  }
  /// Leaf from (x, y) along the angle.
  func leaf(_ x: Double, _ y: Double, _ len: Double, _ angle: Double, _ hex: Int, _ fat: Double = 0.3, vein: Int? = nil) {
    turned(x, y, angle) {
      let p = CGMutablePath()
      p.move(to: .zero)
      p.addQuadCurve(to: CGPoint(x: len, y: 0), control: CGPoint(x: len * 0.45, y: len * fat * 1.6))
      p.addQuadCurve(to: .zero, control: CGPoint(x: len * 0.45, y: -len * fat * 1.6))
      fill(p, hex)
      if let vein { line([(0, 0), (len * 0.82, 0)], len * 0.03, vein) }
    }
  }
  func heart(_ x: Double, _ y: Double, _ s: Double, _ hex: Int, _ angle: Double = 0) {
    turned(x, y, angle) {
      let p = CGMutablePath()
      p.move(to: CGPoint(x: 0, y: -s))
      p.addCurve(
        to: CGPoint(x: 0, y: s * 0.55), control1: CGPoint(x: -s * 1.9, y: s * 0.25),
        control2: CGPoint(x: -s * 0.75, y: s * 1.5))
      p.addCurve(
        to: CGPoint(x: 0, y: -s), control1: CGPoint(x: s * 0.75, y: s * 1.5),
        control2: CGPoint(x: s * 1.9, y: s * 0.25))
      fill(p, hex)
    }
  }
  func star(_ x: Double, _ y: Double, _ r: Double, _ hex: Int, _ points: Int = 4, _ inner: Double = 0.32) {
    poly(
      (0..<points * 2).map { i in
        let a = Double(i) * .pi / Double(points) + .pi / 2
        let q = i % 2 == 0 ? r : r * inner
        return (x + cos(a) * q, y + sin(a) * q)
      }, hex)
  }
  func flake(_ x: Double, _ y: Double, _ r: Double, _ hex: Int) {
    for k in 0..<6 {
      turned(x, y, Double(k) * 60) {
        line([(0, 0), (0, r)], r * 0.13, hex)
        line([(-r * 0.26, r * 0.88), (0, r * 0.6), (r * 0.26, r * 0.88)], r * 0.11, hex)
      }
    }
  }
  func fir(_ x: Double, _ y: Double, _ h: Double, _ hex: Int, _ snow: Bool) {
    rect(x - h * 0.035, y, h * 0.07, h * 0.16, 0x7A5A45)
    for (i, w) in [0.29, 0.235, 0.165].enumerated() {
      let base = y + h * (0.13 + Double(i) * 0.245)
      let top = base + h * (0.42 - Double(i) * 0.03)
      poly([(x - h * w, base), (x, top), (x + h * w, base)], hex)
      if snow {
        let k = 0.3
        poly(
          [
            (x - h * w * k, top - (top - base) * k), (x, top), (x + h * w * k, top - (top - base) * k),
            (x + h * w * k * 0.35, top - (top - base) * k * 0.72), (x, top - (top - base) * k * 1.15),
            (x - h * w * k * 0.4, top - (top - base) * k * 0.7),
          ], 0xF4FAFD)
      }
    }
  }
}
enum Art {
  static let scenes = [
    "flowers", "lavender", "autumn", "winter", "hearts", "birthday", "cat", "seal", "mountains", "sea",
    "night", "berlin", "domes", "bauhaus",
  ]
  static let frames = ["airmail", "sprigs", "double", "snow"]
  static let aspect = 100.0 / 70

  static func scene(_ id: String, _ c: CGContext, _ r: CGRect, gray: Bool) {
    let k = min(r.width / 100, r.height / 70)
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: r.midX - 50 * k, y: r.midY - 35 * k)
    c.scaleBy(x: k, y: k)
    c.clip(to: CGRect(x: 0, y: 0, width: 100, height: 70))
    let b = Brush(c: c, gray: gray)
    switch id {
    case "flowers":
      let stem = 0x5C7F5B
      for (x, y, m) in [(27.0, 43.0, 36.0), (50, 52, 49), (73, 41, 64), (38, 27, 44), (62, 25, 57)] {
        b.stroke(b.curve([(50, 1), (m, (y + 1) * 0.45), (x, y)]), 0.9, stem)
      }
      for (x, y, l, a) in [
        (45.0, 12.0, 17.0, 150.0), (55, 12, 17, 28), (43, 20, 14, 118), (58, 18, 15, 62), (48.5, 25, 13, 60),
        (49, 31, 12, 125), (66, 28, 11, 10), (34, 29, 11, 172),
      ] { b.leaf(x, y, l, a, 0x7FA37C, 0.26, vein: stem) }
      func poppy(_ x: Double, _ y: Double, _ s: Double) {
        for (dx, dy, tone) in [(-0.5, 0.25, 0xC93F35), (0.5, 0.25, 0xC93F35), (0, -0.35, 0xE05A4B), (0, 0.6, 0xD84C40)] {
          b.oval(x + dx * s, y + dy * s, s * 0.78, s * 0.66, tone)
        }
        b.oval(x, y + s * 0.1, s * 0.3, nil, 0x2F2A33)
        for i in 0..<9 {
          let a = Double(i) * .pi * 2 / 9
          b.oval(x + cos(a) * s * 0.46, y + s * 0.1 + sin(a) * s * 0.46, s * 0.055, nil, 0x2F2A33)
        }
      }
      func daisy(_ x: Double, _ y: Double, _ s: Double) {
        for i in 0..<12 { b.leaf(x, y, s, Double(i) * 30, 0xB9CBE8, 0.17) }
        b.oval(x, y, s * 0.3, nil, 0xF0B53C)
      }
      daisy(38, 28, 8)
      daisy(62, 26, 8)
      poppy(27, 45, 10)
      poppy(73, 43, 10)
      poppy(50, 54, 11.5)
      for (x, y) in [(13.0, 28.0), (87, 27), (84, 58), (17, 62)] { b.oval(x, y, 1, nil, 0xF0B53C) }
    case "lavender":
      for (x, y, m) in [(22.0, 58.0, 42.0), (36, 65, 46), (50, 62, 50), (64, 66, 54), (78, 57, 58)] {
        let bottom = (50 + (50 - x) * 0.35, 3.0)
        b.stroke(b.curve([bottom, (m, 20), (x, y)]), 0.7, 0x7B9A78)
        let dx = x - m
        let dy = y - 20
        let len = (dx * dx + dy * dy).squareRoot()
        let angle = atan2(dy, dx) * 180 / .pi
        for i in 0..<9 {
          let f = 0.42 + Double(i) * 0.068
          let px = m + dx * f + (x - m) * 0.02
          let py = 20 + dy * f
          let s = (1 - Double(i) * 0.07) * len * 0.115
          b.leaf(px, py, s, angle + 42, 0x8E79B8, 0.34)
          b.leaf(px, py, s, angle - 42, 0x7561A5, 0.34)
        }
        b.leaf(x - dx * 0.02, y - dy * 0.02, len * 0.09, angle, 0xA795CC, 0.34)
      }
      b.leaf(48, 21, 13, 150, 0x8FAD8B, 0.18)
      b.leaf(52, 21, 13, 30, 0x8FAD8B, 0.18)
      b.poly([(50, 17), (38, 23), (37, 13)], 0xD88C9A)
      b.poly([(50, 17), (62, 23), (63, 13)], 0xD88C9A)
      b.stroke(b.curve([(49, 16), (45, 9), (41, 6)]), 1.8, 0xC97485)
      b.stroke(b.curve([(51, 16), (55, 9), (59, 6)]), 1.8, 0xC97485)
      b.oval(50, 17, 3, 2.6, 0xB85F72)
    case "autumn":
      func maple(_ x: Double, _ y: Double, _ s: Double, _ a: Double, _ hex: Int, _ vein: Int) {
        b.turned(x, y, a) {
          let half: [(Double, Double)] = [
            (0, 1), (0.14, 0.66), (0.3, 0.74), (0.27, 0.42), (0.62, 0.62), (0.6, 0.42), (0.92, 0.36), (0.68, 0.14),
            (0.76, 0.0), (0.42, -0.06), (0.46, -0.28), (0.08, -0.22),
          ]
          b.poly(half.map { ($0.0 * s, $0.1 * s) } + half.reversed().map { (-$0.0 * s, $0.1 * s) }, hex)
          b.line([(0, -s * 0.7), (0, s * 0.72)], s * 0.045, vein)
          for (px, py) in [(0.55, 0.42), (-0.55, 0.42), (0.6, 0.05), (-0.6, 0.05)] {
            b.line([(0, -s * 0.15), (px * s, py * s)], s * 0.03, vein)
          }
        }
      }
      maple(27, 40, 21, 18, 0xD9682B, 0xA9481A)
      maple(71, 45, 18, -24, 0xC6422F, 0x8F2A1E)
      maple(52, 17, 13, 40, 0xE8A93A, 0xB87C1C)
      b.leaf(80, 8, 19, 118, 0xA9772F, 0.24, vein: 0x7A531C)
      b.leaf(13, 5, 17, 52, 0xC98B2D, 0.24, vein: 0x8E5F19)
      b.stroke(b.curve([(47, 68), (50, 57), (46, 46)]), 0.7, 0x7A4B32)
      for (x, y) in [(43.5, 47.0), (48, 43), (50.5, 49), (45, 53), (52, 55)] {
        b.oval(x, y, 2.4, nil, 0xB3262E)
        b.oval(x - 0.7, y + 0.8, 0.6, nil, 0xF3C9C5)
      }
    case "winter":
      b.oval(77, 54, 9, nil, 0xF6DC97)
      b.fill(b.curve([(-5, -5), (-5, 22), (18, 27), (42, 19), (68, 27), (105, 20), (105, -5)], true), 0xD5E7F0)
      b.fir(20, 19, 32, 0x7FB0A8, false)
      b.fir(83, 18, 29, 0x7FB0A8, false)
      b.fill(b.curve([(-5, -8), (-5, 12), (28, 17), (55, 10), (80, 15), (105, 9), (105, -8)], true), 0xEAF4F9)
      b.fir(35, 11, 48, 0x2F6F68, true)
      b.fir(62, 9, 37, 0x3D8279, true)
      for (x, y, r) in [(10.0, 60.0, 4.5), (52, 62, 3.6), (93, 36, 3.6), (8, 40, 2.8)] { b.flake(x, y, r, 0x86B5CE) }
      for (x, y) in [(22.0, 63.0), (49, 48), (66, 62), (90, 65), (74, 38), (15, 51), (97, 51)] {
        b.oval(x, y, 0.9, nil, 0xA9CCDD)
      }
    case "hearts":
      let all: [(Double, Double, Double, Int, Double)] = [
        (50, 49, 12, 0xD23B4E, 0), (31, 45, 9.5, 0xE8707C, 14), (69, 45, 9.5, 0xE8707C, -14),
        (40, 60, 6.5, 0xF2A3A8, 10), (61, 61, 6.5, 0xB92A40, -10), (18, 55, 5.5, 0xF2A3A8, 20),
        (82, 55, 5.5, 0xD23B4E, -20),
      ]
      for (x, y, s, _, _) in all { b.stroke(b.curve([(x, y - s), ((x + 50) / 2, 20), (50, 6)]), 0.45, 0x9A8B8D) }
      for (x, y, s, hex, a) in all {
        b.heart(x, y, s, hex, a)
        b.turned(x, y, a) { b.oval(-s * 0.48, s * 0.42, s * 0.2, s * 0.13, 0xFFFFFF, 0.55) }
      }
      b.poly([(50, 8), (43, 12), (43, 4)], 0xD23B4E)
      b.poly([(50, 8), (57, 12), (57, 4)], 0xD23B4E)
      b.oval(50, 8, 1.8, nil, 0xB92A40)
    case "birthday":
      for (x, y, r, hex) in [(17.0, 50.0, 9.5, 0x4C9AC0), (30, 58, 8, 0xF0B53C), (84, 52, 9.5, 0xD9566A)] {
        b.stroke(b.curve([(x, y - r), (x + 2.5, y - 23), (x - 1, y - 37)]), 0.45, 0x9A9A9A)
        b.oval(x, y, r * 0.86, r, hex)
        b.poly([(x, y - r + 0.6), (x - 1.4, y - r - 1.4), (x + 1.4, y - r - 1.4)], hex)
        b.oval(x - r * 0.32, y + r * 0.42, r * 0.15, r * 0.25, 0xFFFFFF, 0.6)
      }
      b.oval(55, 5, 25, 3, 0xDCE3E8)
      b.rect(35, 6, 40, 16, 0xF3C6CF, 2)
      b.rect(41, 21, 28, 13, 0xFBE6C6, 2)
      let drip = { (x: Double, y: Double, w: Double, n: Int, hex: Int) in
        b.rect(x, y, w, 3, hex, 1.4)
        let s = w / Double(n)
        for i in 0..<n { b.oval(x + s * (Double(i) + 0.5), y + 0.4, s * 0.44, i % 2 == 0 ? 3.4 : 2.2, hex) }
      }
      drip(35, 20, 40, 8, 0xD9566A)
      drip(41, 32, 28, 6, 0x8B5A44)
      for (i, x) in [47.0, 55, 63].enumerated() {
        b.rect(x - 0.9, 35, 1.8, 9, [0x4C9AC0, 0xF0B53C, 0x6FAF7C][i], 0.5)
        b.leaf(x, 44.5, 5.5, 90, 0xF0953C, 0.3)
        b.leaf(x, 45, 3, 90, 0xFBDD84, 0.3)
      }
      for (i, p) in [(42.0, 60.0), (50, 55), (60, 62), (71, 57), (68, 66), (45, 67), (93, 66), (7, 63), (8, 30), (93, 28)].enumerated() {
        b.turned(p.0, p.1, Double(i) * 37) { b.rect(-1.3, -0.6, 2.6, 1.2, [0x4C9AC0, 0xD9566A, 0xF0B53C, 0x6FAF7C][i % 4], 0.3) }
      }
    case "cat":
      let fur = 0x55606E
      b.oval(50, 6, 34, 3, 0xE3E8EC)
      b.stroke(b.curve([(62, 9), (80, 11), (84, 25), (76, 33), (81, 40)]), 5, fur)
      b.fill(b.curve([(32, 6), (31, 24), (40, 40), (54, 40), (65, 24), (66, 6), (49, 5)], true), fur)
      b.poly([(33, 50), (32, 68), (45, 59)], fur)
      b.poly([(63, 50), (64, 68), (51, 59)], fur)
      b.poly([(35.4, 55), (34.7, 64), (41, 59)], 0xE6A9A6)
      b.poly([(60.6, 55), (61.3, 64), (55, 59)], 0xE6A9A6)
      b.oval(48, 48, 16.5, 13.5, fur)
      for x in [41.5, 54.5] {
        b.oval(x, 49.5, 3.2, 3.6, 0xF3DE8A)
        b.oval(x, 49.5, 1.2, 3.1, 0x20242A)
        b.oval(x + 0.7, 51, 0.6, nil, 0xFFFFFF)
      }
      b.oval(48, 42.5, 6, 4, 0xEEF1F3)
      b.poly([(46.4, 45), (49.6, 45), (48, 43.2)], 0xD98C8C)
      b.line([(48, 43.2), (48, 41.6), (46.3, 40.7)], 0.5, 0x3B424C)
      b.line([(48, 41.6), (49.7, 40.7)], 0.5, 0x3B424C)
      for s in [-1.0, 1] {
        for d in [0.0, 1.7, 3.4] { b.line([(48 + s * 8, 42 + d * 0.6), (48 + s * 19, 40 + d * 1.6)], 0.32, 0x8B95A1) }
      }
      b.rect(33, 6, 31, 20, 0xFFFFFF, 1)
      b.stroke(CGPath(roundedRect: CGRect(x: 33, y: 6, width: 31, height: 20), cornerWidth: 1, cornerHeight: 1, transform: nil), 0.7, 0xB08A62)
      b.line([(33.6, 25.4), (48.5, 14), (63.4, 25.4)], 0.7, 0xB08A62)
      b.heart(48.5, 14.4, 3.1, 0xD23B4E)
      b.oval(38, 27, 4.4, 3.2, 0xEEF1F3)
      b.oval(59, 27, 4.4, 3.2, 0xEEF1F3)
    case "seal":
      b.poly([(40, 40), (27, 4), (38, 9), (44, 1), (52, 36)], 0x9E2A33)
      b.poly([(60, 40), (73, 4), (62, 9), (56, 1), (48, 36)], 0xB8343E)
      for s in [-1.0, 1] {
        b.stroke(b.curve([(50 + s * 22, 24), (50 + s * 33, 38), (50 + s * 33, 57)]), 0.7, 0x7C9474)
        for i in 0..<5 {
          let y = 28 + Double(i) * 7.2
          let x = 50 + s * (25.5 + 8.5 * sin(Double(i) * 0.42))
          b.leaf(x, y, 9, s > 0 ? 38 : 142, 0x93AB89, 0.27)
          b.leaf(x, y + 1, 8, s > 0 ? 112 : 68, 0x7C9474, 0.27)
        }
      }
      let edge = (0..<14).map { i -> (Double, Double) in
        let a = Double(i) * .pi / 7
        let r = 22 + [0.6, -0.8, 1.2, -0.3, 0.2, -1.1, 0.9][i % 7]
        return (50 + cos(a) * r, 41 + sin(a) * r)
      }
      b.fill(b.curve(edge, true), 0xC23B45)
      b.oval(50, 41, 17, nil, 0xA42B35)
      b.oval(50.6, 40.4, 16, nil, 0xB8343E)
      b.heart(50.5, 40, 8, 0x8E222B)
      b.heart(50, 40.6, 8, 0xD9626A)
      b.stroke(b.curve([(35, 50), (40, 56.5), (47, 59.5)]), 1.3, 0xE79AA0)
    case "mountains":
      b.oval(68, 50, 9.5, nil, 0xF3B65B)
      b.poly([(0, 16), (0, 34), (13, 46), (25, 35), (40, 58), (56, 36), (66, 44), (83, 29), (100, 42), (100, 16)], 0xB5CBD8)
      b.poly([(40, 58), (34, 48.8), (38, 50), (41, 46.5), (44.6, 51.7)], 0xFFFFFF)
      b.poly([(13, 46), (8.7, 42), (12, 42.6), (14, 40.5), (16.8, 42.5)], 0xFFFFFF)
      b.poly([(0, 12), (0, 25), (18, 35), (34, 23), (52, 34), (72, 20), (88, 30), (100, 23), (100, 12)], 0x7FA3B5)
      b.poly([(0, 6), (0, 17), (24, 22), (46, 14), (74, 20), (100, 13), (100, 6)], 0x4F7D83)
      for (x, h) in [(8.0, 17.0), (15, 21), (22, 15), (79, 15), (86, 21), (94, 17)] { b.fir(x, 7, h, 0x2F5D62, false) }
      b.fill(b.curve([(-5, 9), (30, 11), (65, 8), (105, 10), (105, -6), (-5, -6)], true), 0xCFE3EA)
      for (x, y, w) in [(30.0, 6.0, 16.0), (52, 4, 20), (42, 2, 9)] { b.line([(x, y), (x + w, y)], 0.6, 0x8DB4C2) }
      for (x, y) in [(20.0, 59.0), (27, 63)] { b.stroke(b.curve([(x - 3, y + 1), (x - 1.3, y + 1.8), (x, y), (x + 1.3, y + 1.8), (x + 3, y + 1)]), 0.5, 0x5C6F78) }
    case "sea":
      b.oval(26, 50, 9, nil, 0xF3B65B)
      b.poly([(55, 21), (55, 63), (31, 25)], 0xF7F1E3)
      b.stroke(b.path([(55, 21), (55, 63), (31, 25)], true), 0.6, 0x8A6B4D)
      b.poly([(58, 24), (58, 58), (77, 25)], 0xD9604F)
      b.rect(55.4, 19, 1.4, 46, 0x8A6B4D, 0.5)
      b.poly([(56.8, 65), (66, 62.5), (56.8, 60)], 0xD9604F)
      b.fill(b.curve([(27, 20), (80, 20), (73, 10), (50, 7), (35, 10)], true), 0x8A6B4D)
      b.line([(30, 17), (77, 17)], 1.1, 0xF7F1E3)
      for (i, hex) in [0x9CCADB, 0x5FA5C0, 0x2F7698].enumerated() {
        let y = 13 - Double(i) * 4.6
        var p = [(-8.0, -9.0)]
        for k in 0...20 { p.append((Double(k) * 5.6 - 6 + Double(i) * 2, y + (k % 2 == 0 ? 1.7 : -1.1))) }
        p.append((112, -9))
        b.fill(b.curve(p, true), hex)
      }
      for (x, y) in [(82.0, 53.0), (90, 46), (13, 63)] { b.stroke(b.curve([(x - 4, y + 1), (x - 1.6, y + 2.4), (x, y), (x + 1.6, y + 2.4), (x + 4, y + 1)]), 0.65, 0x5C6F78) }
    case "night":
      c.saveGState()
      c.addRect(CGRect(x: 0, y: 0, width: 100, height: 70))
      c.addEllipse(in: CGRect(x: 39, y: 26.5, width: 37, height: 37))
      c.clip(using: .evenOdd)
      b.oval(46, 39, 22, nil, 0xF2C75C)
      c.restoreGState()
      for (x, y, r) in [(33.0, 45.0, 2.4), (37, 31, 1.7), (30, 36, 1.2)] { b.oval(x, y, r, nil, 0xE0AF3F) }
      for (x, y, r) in [(66.0, 45.0, 7.0), (83, 61, 4.4), (12, 58, 5), (88, 36, 3.4), (75, 24, 3.4), (10, 27, 3), (60, 64, 3)] { b.star(x, y, r, 0x4E6CA8) }
      for (x, y) in [(74.0, 56.0), (22, 65), (92, 50), (5, 43), (63, 31), (96, 66)] { b.oval(x, y, 0.8, nil, 0x8FA5D1) }
      for (x, y, s, hex) in [(24.0, 10.0, 1.0, 0xC9D6EC), (72, 8, 1.15, 0xB6C6E3)] {
        for (dx, dy, r) in [(-9.0, 0.0, 5.0), (-2, 3, 7), (7, 1, 5.6), (13, -1, 3.8)] { b.oval(x + dx * s, y + dy * s, r * s, nil, hex) }
        b.rect(x - 14 * s, y - 5 * s, 31 * s, 6 * s, hex, 3 * s)
      }
    case "berlin":
      let stone = 0xC9A46B
      let dark = 0x9C7741
      b.oval(83, 53, 7.5, nil, 0xF3B65B)
      b.rect(84.2, 10, 2.6, 33, 0x9FB2BE, 1)
      b.rect(85, 45, 1, 20, 0x7E929F, 0.4)
      b.oval(85.5, 43, 5, nil, 0x7E929F)
      b.line([(81, 43), (90, 43)], 0.7, 0xDCE6EB)
      b.rect(8, 6, 66, 3.4, dark)
      for i in 0..<6 {
        let x = 12 + Double(i) * 10.9
        b.rect(x, 9.4, 4.6, 24, stone)
        b.line([(x + 1.5, 11), (x + 1.5, 32)], 0.4, dark)
        b.line([(x + 3.1, 11), (x + 3.1, 32)], 0.4, dark)
        b.rect(x - 0.8, 32.4, 6.2, 1.8, dark)
      }
      b.rect(9, 34, 64, 6, stone)
      for i in 0..<11 { b.rect(12.4 + Double(i) * 5.4, 35.2, 2.4, 3.4, dark) }
      b.rect(7.6, 40, 67, 1.8, dark)
      b.rect(23, 41.8, 36, 6, stone)
      b.rect(21.6, 47.6, 39, 1.5, dark)
      let green = 0x4F8377
      for i in 0..<4 {
        let x = 32 + Double(i) * 4.6
        b.oval(x + 1.4, 53, 2.2, 1.6, green)
        b.line([(x, 49.3), (x + 0.6, 52.5)], 0.7, green)
        b.line([(x + 2.8, 49.3), (x + 2.6, 52.5)], 0.7, green)
        b.line([(x - 0.2, 53.8), (x - 1.4, 57)], 1.5, green)
      }
      b.rect(50, 51, 4.6, 4.4, green, 1)
      b.oval(52.3, 59, 1.4, nil, green)
      b.line([(52.3, 55), (52.3, 58)], 2, green)
      b.line([(52.3, 57), (47.4, 62.5)], 0.6, green)
      b.oval(47.4, 63.4, 1.5, nil, green)
      b.oval(12, 9, 9, 5, 0x86A878)
      b.oval(72, 9, 11, 5.5, 0x86A878)
      b.rect(0, 3.4, 100, 3, 0xD9DEE1)
    case "domes":
      func dome(_ x: Double, _ y: Double, _ s: Double, _ a: Int, _ d: Int) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x - s * 0.62, y: y))
        p.addCurve(to: CGPoint(x: x, y: y + s * 2.3), control1: CGPoint(x: x - s * 1.75, y: y + s * 1.15), control2: CGPoint(x: x - s * 0.14, y: y + s * 1.35))
        p.addCurve(to: CGPoint(x: x + s * 0.62, y: y), control1: CGPoint(x: x + s * 0.14, y: y + s * 1.35), control2: CGPoint(x: x + s * 1.75, y: y + s * 1.15))
        p.closeSubpath()
        b.fill(p, a)
        b.c.saveGState()
        b.c.addPath(p)
        b.c.clip()
        for i in -3...3 { b.stroke(b.curve([(x + Double(i) * s * 0.42 - s * 0.35, y - 1), (x + Double(i) * s * 0.44, y + s * 0.9), (x + Double(i) * s * 0.12 + s * 0.2, y + s * 2.2)]), s * 0.17, d) }
        b.c.restoreGState()
        b.line([(x, y + s * 2.25), (x, y + s * 3.1)], 0.6, 0xC79A34)
        b.line([(x - s * 0.2, y + s * 2.78), (x + s * 0.2, y + s * 2.78)], 0.6, 0xC79A34)
      }
      let brick = 0xBE5A47
      let cream = 0xF2E3CB
      func tower(_ x: Double, _ w: Double, _ h: Double) {
        b.rect(x - w / 2, 5, w, h - 5, brick)
        b.rect(x - w * 0.6, h - 1, w * 1.2, 2, cream)
        b.rect(x - w * 0.6, h * 0.55, w * 1.2, 1.3, cream)
        for dx in [-0.22, 0.22] {
          b.rect(x + dx * w - w * 0.09, h * 0.62, w * 0.18, h * 0.2, 0x6E2E27, w * 0.09)
          b.rect(x + dx * w - w * 0.09, h * 0.24, w * 0.18, h * 0.2, 0x6E2E27, w * 0.09)
        }
      }
      tower(17, 10, 25)
      tower(83, 10, 25)
      tower(33, 12, 32)
      tower(67, 12, 32)
      b.rect(42.5, 5, 15, 36, brick)
      b.poly([(41, 41), (59, 41), (52.2, 57), (47.8, 57)], cream)
      for y in [43.5, 47.5, 51.5] { b.line([(43 + (y - 41) * 0.42, y), (57 - (y - 41) * 0.42, y)], 0.9, brick) }
      dome(50, 57, 2.6, 0xE0B24A, 0xC79A34)
      dome(17, 27, 6, 0x4C8E77, 0xEAD9A6)
      dome(83, 27, 6, 0x4A78B0, 0xE9EEF4)
      dome(33, 34, 7, 0x4A78B0, 0xE0B24A)
      dome(67, 34, 7, 0xB9473B, 0x5FA083)
      b.rect(43.6, 38, 12.8, 1.6, cream)
      b.rect(46.6, 5, 6.8, 13, 0x6E2E27, 3.4)
      b.rect(5, 3, 90, 3, 0xD9DEE1)
    default:
      // "bauhaus"
      let tones = [0xD84B3A, 0x2F5DA0, 0xF0B53C, 0x2E2E33, 0xE9E2D3]
      let plan = [0, 5, 2, 7, 3, 1, 6, 4, 3, 0, 5, 2, 7, 1, 6]
      for i in 0..<15 {
        let x = Double(i % 5) * 19 + 2.5
        let y = Double(i / 5) * 21 + 4
        let s = 19.0
        let a = tones[(i * 2 + 1) % 5]
        let d = tones[(i * 3 + 2) % 5 == (i * 2 + 1) % 5 ? (i * 3 + 3) % 5 : (i * 3 + 2) % 5]
        c.saveGState()
        c.clip(to: CGRect(x: x, y: y, width: s, height: s + 2))
        c.translateBy(x: x, y: y)
        c.scaleBy(x: 1, y: (s + 2) / s)
        b.rect(0, 0, s, s, plan[i] % 2 == 0 ? 0xF4EFE4 : a)
        let on = plan[i] % 2 == 0 ? a : d
        switch plan[i] {
        case 0: b.oval(s / 2, s / 2, s * 0.42, nil, on)
        case 1: b.oval(0, 0, s, nil, on)
        case 2: b.poly([(0, 0), (s, 0), (0, s)], on)
        case 3:
          b.oval(s, s, s, nil, on)
          b.oval(s, s, s * 0.5, nil, 0xF4EFE4)
        case 4: for k in 0..<4 { b.rect(0, Double(k) * s / 4, s, s / 8, on) }
        case 5:
          b.oval(0, s / 2, s / 2, nil, on)
          b.oval(s, s / 2, s / 2, nil, on)
        case 6: for k in 0..<9 { b.oval(s * (Double(k % 3) + 0.5) / 3, s * (Double(k / 3) + 0.5) / 3, s * 0.09, nil, on) }
        default: b.rect(s * 0.25, s * 0.25, s * 0.5, s * 0.5, on)
        }
        c.restoreGState()
      }
    }
  }
  /// Border inside `r`; `mm` is one millimetre in the units of the context.
  static func border(_ id: String, _ c: CGContext, _ r: CGRect, mm: Double, gray: Bool) {
    c.saveGState()
    defer { c.restoreGState() }
    let b = Brush(c: c, gray: gray)
    let (w, h) = (r.width / mm, r.height / mm)
    c.translateBy(x: r.minX, y: r.minY)
    c.scaleBy(x: mm, y: mm)
    c.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
    switch id {
    case "airmail":
      // GOST R 51506-99, figure Zh.1: 5 mm stripes, 15 mm step, 45 degrees, red and blue.
      let t = 4.0
      c.addRect(CGRect(x: 0, y: 0, width: w, height: h))
      c.addRect(CGRect(x: t, y: t, width: w - 2 * t, height: h - 2 * t))
      c.clip(using: .evenOdd)
      for i in 0..<Int((w + 2 * h) / 15) + 2 {
        let s = Double(i) * 15 - h
        b.poly([(s, 0), (s + 5, 0), (s + 5 + h, h), (s + h, h)], i % 2 == 0 ? 0xC8323C : 0x2B57A5)
      }
    case "double":
      b.stroke(CGPath(roundedRect: CGRect(x: 1, y: 1, width: w - 2, height: h - 2), cornerWidth: 3, cornerHeight: 3, transform: nil), 0.8, 0x8A6A3B)
      b.stroke(CGPath(roundedRect: CGRect(x: 2.6, y: 2.6, width: w - 5.2, height: h - 5.2), cornerWidth: 2, cornerHeight: 2, transform: nil), 0.25, 0x8A6A3B)
    case "snow":
      let n = max(6, Int((w + h) / 11))
      for i in 0..<n * 2 {
        // Walk along a rectangle 4 mm inside the edge.
        let (u, v) = (w - 8, h - 8)
        let f = Double(i) / Double(n * 2) * 2 * (u + v)
        let (x, y) =
          f < u ? (f + 4, 4.0) : f < u + v ? (w - 4, f - u + 4) : f < 2 * u + v ? (2 * u + v - f + 4, h - 4)
          : (4, 2 * (u + v) - f + 4)
        if i % 2 == 0 { b.flake(x, y, i % 4 == 0 ? 3.4 : 2.4, 0x6FA6C4) } else { b.oval(x, y, 0.55, nil, 0xA9CCDD) }
      }
    default:
      // "sprigs": a twig in every corner, joined by a hairline.
      b.stroke(CGPath(rect: CGRect(x: 2, y: 2, width: w - 4, height: h - 4), transform: nil), 0.25, 0x9DB295)
      for (x, y, sx, sy) in [(2.0, 2.0, 1.0, 1.0), (w - 2, 2, -1, 1), (2, h - 2, 1, -1), (w - 2, h - 2, -1, -1)] {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: sx, y: sy)
        for (turn, tone) in [(0.0, 0x7C9474), (90, 0x93AB89)] {
          b.turned(0, 0, turn) {
            b.rect(-1.5, -1.5, 20, 3, 0xFFFFFF)
            b.stroke(b.curve([(0, 0), (9, 1.2), (18, 0)]), 0.4, 0x5C7F5B)
            for i in 0..<5 {
              b.leaf(2 + Double(i) * 3.3, 0.8, 4.6 - Double(i) * 0.4, 48, tone, 0.27)
              b.leaf(2.6 + Double(i) * 3.3, 0.8, 4.2 - Double(i) * 0.4, -40, 0x5C7F5B, 0.27)
            }
          }
        }
        b.oval(0.4, 0.4, 1.6, nil, 0xC8505A)
        b.oval(3, 2.6, 1.1, nil, 0xC8505A)
        c.restoreGState()
      }
    }
  }
  /// Picture inside `r`, or all over it when `decor.place` is 1.
  static func paint(_ decor: Decor, _ c: CGContext, _ r: CGRect, mm: Double) {
    c.saveGState()
    defer { c.restoreGState() }
    if decor.frame { return border(decor.id, c, r, mm: mm, gray: decor.gray) }
    let wash = decor.place == 1
    var size = CGSize(width: aspect, height: 1)
    var picture: CGImage?
    if let file = decor.file {
      guard let im = Pictures.image(file, gray: decor.gray) else { return }
      picture = im
      size = CGSize(width: Double(im.width) / Double(im.height), height: 1)
    }
    let ratios = [r.width / size.width, r.height / size.height]
    let k = (wash || decor.fill ? ratios.max()! : ratios.min()!) * decor.scale
    let box = CGRect(
      x: r.midX - size.width * k / 2 + decor.dx * mm, y: r.midY - k / 2 + decor.dy * mm,
      width: size.width * k, height: k)
    c.clip(to: r)
    if wash { c.setAlpha(decor.fade) }
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    if let picture {
      c.interpolationQuality = .high
      c.draw(picture, in: box)
    } else {
      scene(decor.id, c, box, gray: decor.gray)
    }
    c.endTransparencyLayer()
  }
  /// White or transparent bitmap, for thumbnails and letter blocks.
  static func bitmap(_ decor: Decor, mm size: CGSize, dpi: Double, white: Bool = false) -> CGImage? {
    let k = dpi / 25.4
    guard
      let c = CGContext(
        data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let r = CGRect(x: 0, y: 0, width: c.width, height: c.height)
    if white {
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(r)
    }
    paint(decor, c, r, mm: k)
    return c.makeImage()
  }
}
