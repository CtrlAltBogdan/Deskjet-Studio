// Colour setting: a made-up printer and phone around the real driver output. Nothing is printed.
import AppKit
import PDFKit

private struct Dice {
  var s: UInt64
  mutating func even() -> Double {
    s ^= s << 13
    s ^= s >> 7
    s ^= s << 17
    return Double(s % 1_000_000) / 1_000_000
  }
  mutating func bell() -> Double { sqrt(-2 * log(max(1e-9, even()))) * cos(2 * .pi * even()) }
}
private struct Print {
  var px: [V3]
  let w = 620, h = 877
  /// `amount` is the drop size of K C M Y. The ink physics differ from the model in the app.
  init(_ t: Tone, _ amount: [Double]) throws {
    var s = Settings()
    s.options = ["PageSize": "A4"]
    s.preset(3)
    s.options.merge(t.options) { $1 }
    s.raw = true
    let raw = try Ink.pcl(try ColourSheet.draw("test").dataRepresentation()!, s)
    var cover = [[Float]](repeating: [Float](repeating: 0, count: w * h), count: 4)
    let (w, h) = (w, h)
    _ = try Ink.decode(raw) { p, y, x, bits in
      let j = (y + 21) / 4
      for q in 0..<2 {
        let i = x * 2 + q + 10
        if i < w && j < h { cover[p][j * w + i] += Float(bits) / 32 }
      }
    }
    let dark = [V3(2.9, 2.8, 2.6), V3(1.7, 0.42, 0.22), V3(0.25, 1.5, 0.62), V3(0.03, 0.13, 1.45)]
    px = (0..<(w * h)).map { k in
      var d = V3()
      for i in 0..<4 { d += dark[i] * (1 - exp(-1.9 * Double(cover[i][k]) * amount[i])) * 1.25 }
      return V3(exp(-d.x), exp(-d.y), exp(-d.z)) * 0.97 + V3(repeating: 0.03)
    }
  }
  /// Hand-held photo: perspective, bent paper, uneven coloured light, tone curve, noise.
  func photo(_ seed: UInt64, turn: Int = 0) -> CGImage {
    var r = Dice(s: seed)
    let width = 1500
    let height = 2000
    func j() -> Double { r.bell() * 38 }
    let m = 130.0
    var c = [
      CGPoint(x: m + j(), y: m + j()), CGPoint(x: Double(width) - m + j(), y: m + j()),
      CGPoint(x: Double(width) - m + j(), y: Double(height) - m + j()), CGPoint(x: m + j(), y: Double(height) - m + j()),
    ]
    c = (0..<4).map { c[($0 + turn) % 4] }
    let s = [CGPoint(x: 0, y: 0), CGPoint(x: 595, y: 0), CGPoint(x: 595, y: 842), CGPoint(x: 0, y: 842)]
    let back = Projection((0..<4).map { (c[$0], s[$0]) })!
    let cast = V3(1 + 0.12 * r.bell(), 1, 1 + 0.15 * r.bell())
    let (gx, gy, curve) = (0.25 * r.bell(), 0.25 * r.bell(), 1 + 0.08 * r.bell())
    var out = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        let q = back(Double(x), Double(y))
        var v = V3(0.18, 0.12, 0.08)
        if q.x >= 0, q.y >= 0, q.x < 595, q.y < 842 {
          let bent = q.y + 2.2 * sin(q.x / 595 * .pi)
          v = px[min(h - 1, Int(bent * Double(h) / 841.9)) * w + min(w - 1, Int(q.x * Double(w) / 595.2))]
        }
        let light = 0.72 * exp(gx * (Double(x) / Double(width) - 0.5) + gy * (Double(y) / Double(height) - 0.5))
        v = v * cast * light
        let e = encoded(V3(pow(v.x, curve), pow(v.y, curve), pow(v.z, curve)))
        for n in 0..<3 { out[(y * width + x) * 4 + n] = UInt8(min(255, max(0, e[n] * 255 + r.bell() * 2.5))) }
      }
    }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: CGDataProvider(data: Data(out) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
  }
}
private func cast(_ light: [V3]) -> Double {
  let ids = ColourSheet.patches.indices.filter { ColourSheet.patches[$0].kind == .grey }
  return ids.map { i in
    let v = oklab(light[i])
    return hypot(v.y, v.z)
  }.reduce(0, +) / Double(ids.count)
}
func colours(_ part: String) throws {
  if part == "setting" {
    // Driver options.
    var t = Tone()
    precondition(t.options.isEmpty && t.neutral && t.valid)
    t.density = [1.155, 0.9, 1, 1]
    t.balance[2] = 0.985
    let want = [
      "StpCyanDensity": "1100", "StpFineCyanDensity": "55", "StpMagentaDensity": "900", "StpYellowBalance": "900",
      "StpFineYellowBalance": "85",
    ]
    precondition(t.options == want && driver.valid(t.options) == want)
    precondition(!Tone(density: [3, 1, 1, 1]).valid && !Tone(density: [1]).valid && Tone(density: [.nan, 1, 1, 1]).clamped().neutral)
    // Which jobs use it.
    var s = Settings()
    s.options["PageSize"] = "A4"
    s.preset(3)
    let plain = s.output
    Tones.current.media["Plain"] = t
    precondition(s.output["StpCyanDensity"] == "1100" && s.output["StpQuality"] == "Standard")
    s.options["StpCyanDensity"] = "700"
    precondition(s.output["StpCyanDensity"] == "700")
    s.preset(3)
    s.raw = true
    precondition(s.output == plain)
    s.preset(3)
    precondition(s.raw == nil && s.tone == t)
    s.options["ColorModel"] = "Gray"
    precondition(s.tone == nil)
    s.preset(3)
    s.engine = 1
    precondition(s.tone == nil)
    s.preset(5)
    precondition(s.tone == nil)
    s.preset(3)
    Tones.current.on = false
    precondition(s.tone == nil)
    Tones.current.on = true
    try Tones.current.save()
    let saved: Tones? = Store.load(Tones.file)
    precondition(saved == Tones.current)
    Tones.current = Tones()
    let old = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(Settings()))
    precondition(old.raw == nil)
    // Weak magenta: more magenta, and the next print is really closer to the original.
    let amount = [1, 1, 0.65, 1.0]
    let first = try Snapshot(Print(Tone(), amount).photo(77, turn: 1))
    let tuning = try Tuning(light: first.light, base: Tone(), media: "Plain")
    let found = try tuning.search()
    precondition(found.valid && found.density[1] > 1.1 && found.density[1] > found.density[0] && tuning.weak.isEmpty)
    let next = try Snapshot(Print(found, amount).photo(4242))
    print(String(format: "weak magenta: M %.2f, distance %.2f -> %.2f, grey cast %.3f -> %.3f", found.density[1],
      tuning.distance(first.light), tuning.distance(next.light), cast(first.light), cast(next.light)))
    precondition(tuning.distance(next.light) < tuning.distance(first.light) * 0.97 && cast(next.light) < cast(first.light))
    // The check sheet starts from the setting it was printed with and does not run away.
    let again = try Tuning(light: next.light, base: found, media: "Plain").search()
    let drift = zip(found.density + found.gamma, again.density + again.gamma).map { abs($0 - $1) }.max()!
    print(String(format: "second photo: largest change %.2f", drift))
    precondition(drift < 0.1)
  } else {
    // The sheet is found in every orientation, with shadows and a colour cast.
    let sheet = try Print(Tone(), [1, 1, 1, 1])
    let exact = try Snapshot(sheet.photo(5)).light
    for (i, seed) in [1071, 90210, 424242].enumerated() {
      let s = try Snapshot(sheet.photo(UInt64(seed), turn: i + 1))
      let miss = zip(s.light, exact).map { a, b -> Double in
        let d = oklab(a) - oklab(b)
        return sqrt((d * d).sum())
      }.sorted()
      print(String(format: "photo %d: match %.2f, shade %.2f, middle error %.3f, worst %.3f", i + 1, s.match, s.shade, miss[miss.count / 2], miss.last!))
      precondition(s.match > 0.8 && miss[miss.count / 2] < 0.02 && miss.last! < 0.08)
    }
    // Clogged yellow is reported instead of tuned.
    let clogged = try Snapshot(Print(Tone(), [1, 1, 1, 0.03]).photo(31))
    let weak = try Tuning(light: clogged.light, base: Tone(), media: "Plain").weak
    precondition(weak == [2])
    print("clogged yellow: reported")
    // Other pictures are refused.
    let doc = try chart()
    let wrong = withExtendedLifetime(doc) {
      doc.page(at: 0)!.thumbnail(of: CGSize(width: 1040, height: 1340), for: .mediaBox)
        .cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }
    let c = CGContext(
      data: nil, width: 900, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(gray: 0.9, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 900, height: 1200))
    for cg in [wrong, c.makeImage()!] {
      var refused = false
      do { _ = try Snapshot(cg) } catch { refused = true }
      precondition(refused)
    }
    print("other pictures: refused")
  }
}
