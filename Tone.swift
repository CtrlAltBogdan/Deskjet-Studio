// Deskjet Studio, GPL-2.0-or-later
import AppKit
import PDFKit

typealias V3 = SIMD3<Double>

/// Strength of every ink. 1 is the factory value of Gutenprint.
struct Tone: Codable, Equatable {
  /// C M Y K: amount of ink. C M Y: middle tones. C M Y: share in mixed grey, never above 1.
  var density = [1.0, 1, 1, 1], gamma = [1.0, 1, 1], balance = [1.0, 1, 1]
  static let inks = ["Cyan", "Magenta", "Yellow", "Black"]
  static let limits = (density: 0.6...1.25, gamma: 0.7...1.4, balance: 0.7...1.0)
  var neutral: Bool { self == Tone() }
  /// Coarse value plus "Fine": the driver adds them, so the step is 0.005.
  var options: [String: String] {
    var out = [String: String]()
    func put(_ key: String, _ value: Double) {
      let n = Int((value * 200).rounded()) * 5
      guard n != 1000 else { return }
      out["Stp" + key] = String(n / 100 * 100)
      if n % 100 != 0 { out["StpFine" + key] = String(n % 100) }
    }
    for (i, ink) in Self.inks.enumerated() {
      put(ink + "Density", density[i])
      if i < 3 {
        put(ink + "Gamma", gamma[i])
        put(ink + "Balance", balance[i])
      }
    }
    return out
  }
  func clamped() -> Tone {
    func fit(_ a: [Double], _ r: ClosedRange<Double>) -> [Double] {
      a.map { $0.isFinite ? min(r.upperBound, max(r.lowerBound, $0)) : 1 }
    }
    return Tone(
      density: fit(density, Self.limits.density), gamma: fit(gamma, Self.limits.gamma),
      balance: fit(balance, Self.limits.balance))
  }
  var valid: Bool {
    density.count == 4 && gamma.count == 3 && balance.count == 3 && self == clamped()
  }
}
/// Saved colour setting for every paper type.
struct Tones: Codable, Equatable {
  var media = [String: Tone](), on = true
  /// Setting used on the last check sheet.
  var printed = [String: Tone]()
  static let file = "Colour.json"
  static var current: Tones = {
    guard var saved: Tones = Store.load(file) else { return Tones() }
    saved.media = saved.media.filter(\.value.valid)
    saved.printed = saved.printed.filter(\.value.valid)
    return saved
  }()
  func save() throws { try Store.save(self, Self.file) }
}
extension Settings {
  /// Colour setting that this job will use.
  var tone: Tone? {
    guard raw != true, !native, get("ColorModel") == "RGB", Tones.current.on else { return nil }
    return Tones.current.media[get("MediaType")]
  }
  /// Options for the driver. Values chosen by hand outrank the saved colour setting.
  var output: [String: String] {
    driver.valid((tone?.options ?? [:]).merging(options) { $1 })
  }
}

// MARK: - Colour arithmetic

/// Oklab from linear sRGB.
func oklab(_ c: V3) -> V3 {
  let l = cbrt(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
  let m = cbrt(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
  let s = cbrt(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
  return V3(
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
}
func linear(_ c: V3) -> V3 {
  func f(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
  return V3(f(c.x), f(c.y), f(c.z))
}
func encoded(_ c: V3) -> V3 {
  func f(_ v: Double) -> Double {
    let x = min(1, max(0, v))
    return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055
  }
  return V3(f(c.x), f(c.y), f(c.z))
}
/// Solves a symmetric system. Returns nil if it has no stable answer.
func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
  let n = b.count
  var m = (0..<n).map { a[$0] + [b[$0]] }
  for i in 0..<n {
    guard let p = (i..<n).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-12 else { return nil }
    m.swapAt(i, p)
    for r in 0..<n where r != i {
      let f = m[r][i] / m[i][i]
      if f != 0 { for c in i...n { m[r][c] -= f * m[i][c] } }
    }
  }
  return (0..<n).map { m[$0][n] / m[$0][$0] }
}
/// Least squares for `rows` x = `values` with weights and a pull towards zero.
func fit(_ rows: [[Double]], _ values: [Double], _ weights: [Double]? = nil, pull: [Double]? = nil) -> [Double]? {
  guard let n = rows.first?.count else { return nil }
  var a = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
  var b = [Double](repeating: 0, count: n)
  for (i, r) in rows.enumerated() {
    let w = weights?[i] ?? 1
    for j in 0..<n where r[j] != 0 {
      b[j] += w * r[j] * values[i]
      for k in 0..<n { a[j][k] += w * r[j] * r[k] }
    }
  }
  if let pull { for j in 0..<n { a[j][j] += pull[j] } }
  return solve(a, b)
}

// MARK: - Sheet

struct Patch {
  enum Kind { case solid, mix, ramp, grey, soft }
  /// Points from the top left corner of A4, and the sRGB colour that was asked for.
  let box: CGRect, rgb: V3, kind: Kind
}
/// The full colour page: inks, mixes, wheel, ramps, skin, pastel, grey.
enum ColourSheet {
  static let size = CGSize(width: 595, height: 842)
  static let patches: [Patch] = {
    var list = [Patch]()
    _ = try? draw("") { list.append($0) }
    return list
  }()
  static func draw(_ footer: String, _ found: (Patch) -> Void = { _ in }) throws -> PDFDocument {
    try makePDF(size.width, size.height) { c in
      c.beginPDFPage(nil)
      let space = CGColorSpaceCreateDeviceRGB()
      func colour(_ k: V3) -> CGColor { CGColor(colorSpace: space, components: [k.x, k.y, k.z, 1])! }
      func fill(_ x: Double, _ top: Double, _ w: Double, _ h: Double, _ k: V3) {
        c.setFillColor(colour(k))
        c.fill(CGRect(x: x, y: 842 - top - h, width: w, height: h))
      }
      func patch(_ x: Double, _ top: Double, _ w: Double, _ h: Double, _ k: V3, _ kind: Patch.Kind) {
        fill(x, top, w, h, k)
        found(Patch(box: CGRect(x: x, y: top, width: w, height: h), rgb: k, kind: kind))
      }
      func hue(_ h: Double, _ s: Double) -> V3 {
        let k = NSColor(deviceHue: h, saturation: s, brightness: 1, alpha: 1)
        return V3(k.redComponent, k.greenComponent, k.blueComponent)
      }
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      func text(_ s: String, _ x: Double, _ top: Double, _ size: Double = 9, bold: Bool = false, centre: Double? = nil) {
        let a = NSAttributedString(
          string: s,
          attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular),
            .foregroundColor: NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1),
          ])
        a.draw(at: NSPoint(x: centre.map { x + ($0 - a.size().width) / 2 } ?? x, y: 842 - top - a.size().height))
      }
      let left = 36.0
      let width = 523.0
      text("HP Deskjet 980C · " + t("Colour sheet"), left, 30, 14, bold: true)
      let arrow = NSAttributedString(string: "↑ " + t("Top"), attributes: [.font: NSFont.systemFont(ofSize: 9)])
      text("↑ " + t("Top"), left + width - arrow.size().width, 33)
      // Inks and their overprints.
      let solids: [(String, V3)] = [
        ("C", V3(0, 1, 1)), ("M", V3(1, 0, 1)), ("Y", V3(1, 1, 0)), ("K", V3(0, 0, 0)), ("M+Y", V3(1, 0, 0)),
        ("C+Y", V3(0, 1, 0)), ("C+M", V3(0, 0, 1)), ("C+M+Y", V3(0.33, 0.33, 0.33)),
      ]
      let sw = (width - 42) / 8
      for (i, s) in solids.enumerated() {
        let x = left + Double(i) * (sw + 6)
        patch(x, 56, sw, 46, s.1, i == 7 ? .grey : .solid)
        text(s.0, x, 104, centre: sw)
      }
      // Wheel: hue around, saturation outwards. It is for the eye, the analysis skips it.
      let middle = CGPoint(x: left + 126, y: 842 - 258)
      for r in 0..<6 {
        for p in 0..<72 {
          let a0 = Double(p) / 36 * .pi
          let a1 = Double(p + 1) / 36 * .pi + 0.004
          c.setFillColor(colour(hue(Double(p) / 72, Double(r + 1) / 6)))
          c.beginPath()
          c.addArc(center: middle, radius: 122 * Double(r + 1) / 6, startAngle: a0, endAngle: a1, clockwise: false)
          c.addArc(center: middle, radius: 122 * Double(r) / 6, startAngle: a1, endAngle: a0, clockwise: true)
          c.closePath()
          c.fillPath()
        }
      }
      func grid(_ x: Double, _ top: Double, _ name: String, _ f: (Double, Double) -> V3) {
        text(name, x, top - 14)
        for i in 0..<5 {
          for j in 0..<5 {
            patch(x + Double(i) * 23, top + Double(j) * 23, 22, 22, f(Double(i) / 4, Double(j) / 4), .mix)
          }
        }
      }
      let gx = left + 278
      grid(gx, 142, "M →   Y ↓") { V3(1, 1 - $0, 1 - $1) }
      grid(gx + 128, 142, "C →   M ↓") { V3(1 - $0, 1 - $1, 1) }
      grid(gx, 278, "C →   Y ↓") { V3(1 - $0, 1, 1 - $1) }
      text(t("Mixed colours"), gx + 128, 264)
      let mix = [
        V3(1, 0.5, 0), V3(0.5, 1, 0), V3(0, 1, 0.5), V3(0, 0.5, 1), V3(0.5, 0, 1), V3(1, 0, 0.5),
        V3(0.55, 0.27, 0.07), V3(0, 0.4, 0.2), V3(0.1, 0.15, 0.4), V3(0.5, 0, 0.13), V3(0.5, 0.5, 0), V3(0, 0.5, 0.5),
      ]
      for (i, k) in mix.enumerated() {
        patch(gx + 128 + Double(i % 3) * 38.6, 278 + Double(i / 3) * 28.75, 37.6, 27.75, k, .mix)
      }
      let ramps: [(String, V3)] = [
        ("C", V3(1, 0, 0)), ("M", V3(0, 1, 0)), ("Y", V3(0, 0, 1)), ("R", V3(0, 1, 1)), ("G", V3(1, 0, 1)),
        ("B", V3(1, 1, 0)), ("K", V3(1, 1, 1)),
      ]
      for (i, r) in ramps.enumerated() {
        let top = 420 + Double(i) * 23
        text(r.0, left, top + 3, bold: true)
        let w = (width - 18) / 128
        for j in 0..<128 { fill(left + 18 + Double(j) * w, top, w + 0.3, 18, V3(repeating: 1) - r.1 * (Double(j) / 127)) }
        for j in stride(from: 14, through: 122, by: 12) {
          // Steps j-2 ... j+2, centred on j.
          found(
            Patch(
              box: CGRect(x: left + 18 + Double(j - 2) * w, y: top, width: 5 * w, height: 18),
              rgb: V3(repeating: 1) - r.1 * (Double(j) / 127), kind: i == 6 ? .grey : .ramp))
        }
      }
      text(t("Rainbow"), left, 586)
      for j in 0..<180 { fill(left + Double(j) * width / 180, 600, width / 180 + 0.3, 24, hue(Double(j) / 180, 1)) }
      func row(_ name: String, _ top: Double, _ kind: Patch.Kind, _ ks: [V3]) {
        text(name, left, top)
        let w = (width - Double(ks.count - 1) * 4) / Double(ks.count)
        for (i, k) in ks.enumerated() { patch(left + Double(i) * (w + 4), top + 14, w, 24, k, kind) }
      }
      row(
        t("Skin tones"), 632, .soft,
        [
          V3(1, 0.88, 0.78), V3(0.96, 0.8, 0.68), V3(0.9, 0.71, 0.56), V3(0.8, 0.58, 0.42), V3(0.65, 0.44, 0.3),
          V3(0.47, 0.31, 0.2), V3(0.32, 0.2, 0.13), V3(0.22, 0.14, 0.1),
        ])
      row(
        t("Pastel"), 676, .soft,
        [
          V3(1, 0.8, 0.8), V3(1, 0.9, 0.75), V3(1, 1, 0.75), V3(0.8, 1, 0.8), V3(0.75, 1, 1), V3(0.8, 0.88, 1),
          V3(0.88, 0.8, 1), V3(1, 0.8, 0.95),
        ])
      row(t("Grey scale"), 720, .grey, (0..<11).map { V3(repeating: 1 - Double($0) / 10) })
      for (i, k) in [V3(0, 1, 1), V3(1, 0, 1), V3(1, 1, 0), V3(0, 0, 0)].enumerated() {
        for j in 0..<8 { fill(left + Double(i) * 134, 768 + Double(j) * 2.4, 121, 0.8, k) }
      }
      text(footer, left, 790, 8)
      c.endPDFPage()
    }
  }
  /// How much of every patch the driver covers with K C M Y dots.
  static func coverage(_ tone: Tone, media: String) throws -> [[Double]] {
    var s = Settings()
    s.options = ["PageSize": "A4"]
    s.preset(3)
    s.options["MediaType"] = media
    s.options.merge(tone.options) { $1 }
    s.raw = true
    guard let a = driver.areas["A4"], a.count == 4 else { throw Failure("Check PPD") }
    let pdf = try draw("").dataRepresentation() ?? Data()
    return try Ink.cells(Ink.pcl(pdf, s), patches.map(\.box), CGPoint(x: a[0], y: size.height - a[3]))
  }
}
extension Ink {
  /// Dot coverage inside boxes given in points, `origin` is the first printed dot.
  static func cells(_ data: Data, _ boxes: [CGRect], _ origin: CGPoint) throws -> [[Double]] {
    let dpi = Double(try decode(data).dpi)
    let f = dpi / 72
    struct Cell { let left: Int, right: Int, top: Int, bottom: Int }
    let cells = boxes.map { b -> Cell in
      // Whole bytes inside the box, away from its edges.
      let x = b.insetBy(dx: min(2, b.width / 8), dy: min(2, b.height / 8)).offsetBy(dx: -origin.x, dy: -origin.y)
      let left = Int((x.minX * f / 8).rounded(.up))
      return Cell(
        left: left, right: max(left + 1, Int(x.maxX * f / 8)), top: Int(x.minY * f), bottom: Int(x.maxY * f))
    }
    var byRow = [Int: [Int]]()
    for (i, c) in cells.enumerated() { for y in c.top..<c.bottom { byRow[y, default: []].append(i) } }
    var sum = [[Int]](repeating: [0, 0, 0, 0], count: boxes.count)
    _ = try decode(data) { plane, row, column, bits in
      guard bits != 0, let list = byRow[row] else { return }
      for i in list where column >= cells[i].left && column < cells[i].right { sum[i][plane] += bits }
    }
    return cells.indices.map { i in
      let n = Double((cells[i].right - cells[i].left) * 8 * max(1, cells[i].bottom - cells[i].top))
      return sum[i].map { Double($0) / n }
    }
  }
}

// MARK: - Ink model

/// Colour of the sheet as a function of dot coverage, learned from the photo itself.
struct InkModel {
  /// K C M Y: dot spread and absorbance for red, green and blue light.
  var spread = [Double](repeating: 2.2, count: 4), dark = [V3](repeating: V3(repeating: 1), count: 4)
  func colour(_ c: [Double]) -> V3 {
    var out = V3(repeating: 1)
    for i in 0..<4 {
      let e = 1 - exp(-spread[i] * c[i])
      for k in 0..<3 { out[k] *= 1 - e + e * exp(-dark[i][k] / 2) }
    }
    return out * out
  }
  private var vector: [Double] { spread.map(log) + dark.flatMap { [log($0.x), log($0.y), log($0.z)] } }
  private init(vector v: [Double]) {
    spread = v[0..<4].map { exp(min(2.3, max(-0.7, $0))) }
    dark = (0..<4).map { i in V3(exp(min(2.2, v[4 + i * 3])), exp(min(2.2, v[5 + i * 3])), exp(min(2.2, v[6 + i * 3]))) }
  }
  /// Mean error of the square root of light, about 0.01 per visible step.
  private(set) var error = 0.0
  init?(_ cover: [[Double]], _ light: [V3]) {
    let start: [V3] = [V3(3, 3, 3), V3(2, 0.5, 0.2), V3(0.3, 2, 0.6), V3(0.05, 0.2, 2)]
    var x = [Double](repeating: log(2.2), count: 4) + start.flatMap { [log($0.x), log($0.y), log($0.z)] }
    let first = x
    let goal = light.flatMap { v in (0..<3).map { sqrt(max(0, v[$0])) } }
    func values(_ x: [Double]) -> [Double] {
      let m = InkModel(vector: x)
      return cover.flatMap { c -> [Double] in
        let v = m.colour(c)
        return [sqrt(v.x), sqrt(v.y), sqrt(v.z)]
      }
    }
    func cost(_ v: [Double], _ x: [Double]) -> Double {
      zip(v, goal).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
        + zip(x, first).reduce(0) { $0 + 0.002 * ($1.0 - $1.1) * ($1.0 - $1.1) }
    }
    var now = values(x)
    var best = cost(now, x)
    var damp = 0.05
    for _ in 0..<60 {
      let columns = x.indices.map { i -> [Double] in
        var y = x
        y[i] += 0.01
        return zip(values(y), now).map { ($0 - $1) / 0.01 }
      }
      let rows = now.indices.map { r in columns.map { $0[r] } } + x.indices.map { i in x.indices.map { $0 == i ? sqrt(0.002) : 0 } }
      let miss = zip(goal, now).map { $0 - $1 } + zip(first, x).map { sqrt(0.002) * ($0 - $1) }
      guard let step = fit(rows, miss, pull: [Double](repeating: damp, count: x.count)) else { return nil }
      let y = zip(x, step).map { $0 + min(0.6, max(-0.6, $1)) }
      let v = values(y)
      let c = cost(v, y)
      if c < best {
        let done = best - c < 1e-7
        (x, now, best) = (y, v, c)
        damp = max(1e-5, damp / 3)
        if done { break }
      } else {
        damp *= 4
        if damp > 1e5 { break }
      }
    }
    self.init(vector: x)
    error = sqrt(zip(now, goal).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } / Double(goal.count))
  }
}

// MARK: - Search for the setting

struct Tuning {
  let patches = ColourSheet.patches
  let media: String, base: Tone, cover: [[Double]], light: [V3], model: InkModel, goal: [V3], weight: [V3]
  /// Share of the usual ink strength, C M Y K. A clogged pen gives a small number.
  let strength: [Double]
  /// Inks that hardly print, C M Y K. A setting cannot replace a clogged nozzle.
  var weak: [Int] {
    let usual = strength[0..<3].sorted()[1]
    return (0..<3).filter { strength[$0] < max(0.12, usual * 0.4) } + (strength[3] < 0.5 ? [3] : [])
  }
  /// `light` is the photo relative to bare paper, `base` the setting the sheet was printed with.
  init(light: [V3], base: Tone, media: String, vivid: Double = 1) throws {
    self.base = base
    self.media = media
    self.light = light
    cover = try ColourSheet.coverage(base, media: media)
    guard cover.count == light.count, let model = InkModel(cover, light) else { throw Failure("Photo unclear") }
    self.model = model
    let patches = ColourSheet.patches
    let solids = patches.indices.filter { patches[$0].kind == .solid }
    let black = light[solids[3]].sum() / 3
    func polar(_ v: V3) -> (chroma: Double, hue: Double) { (hypot(v.y, v.z), atan2(v.z, v.y)) }
    // What the same six colours reach in ordinary printing, from the CMYK profile of macOS.
    let press: [[CGFloat]] = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 1, 1, 0], [1, 0, 1, 0], [1, 1, 0, 0]]
    let order = [0, 1, 2, 4, 5, 6].map { solids[$0] }
    var usual = [(hue: Double, full: Double, share: Double, seen: Double)]()
    for (n, i) in order.enumerated() {
      let screen = polar(oklab(linear(patches[i].rgb)))
      var share = 0.6
      if let space = CGColorSpace(name: CGColorSpace.genericCMYK),
        let wide = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
        let c = CGColor(colorSpace: space, components: press[n] + [1])?.converted(
          to: wide, intent: .relativeColorimetric, options: nil)?.components, c.count >= 3
      {
        share = min(1, polar(oklab(V3(c[0], c[1], c[2]))).chroma / screen.chroma)
      }
      usual.append((screen.hue, screen.chroma, share, polar(oklab(light[i])).chroma / screen.chroma / share))
    }
    let reach = min(1.1, max(0.4, usual.map(\.seen).sorted()[2...3].reduce(0, +) / 2))
    strength = usual.prefix(3).map { $0.seen } + [(1 - black) / 0.94]
    func around(_ hue: Double) -> (full: Double, share: Double) {
      let s = usual.sorted { $0.hue < $1.hue }
      let next = s.firstIndex { $0.hue > hue } ?? 0
      let a = s[(next + s.count - 1) % s.count]
      let b = s[next]
      let gap = (b.hue - a.hue + 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
      let f = (hue - a.hue + 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi) / max(1e-6, gap)
      return (a.full + (b.full - a.full) * f, a.share + (b.share - a.share) * f)
    }
    var goal = [V3]()
    var weight = [V3]()
    for p in patches {
      // Paper is the brightest colour and black ink the darkest one.
      let v = oklab(V3(repeating: black) + (1 - black) * linear(p.rgb))
      let pole = polar(v)
      let edge = around(pole.hue)
      let depth = min(1, pole.chroma / edge.full)
      // Pale colours stay exact, strong ones are squeezed into what the ink can reach.
      let limit = min(1, edge.share * reach * vivid)
      let k = 1 / (1 + (1 / limit - 1) * depth)
      goal.append(V3(v.x, v.y * k, v.z * k))
      let grey = p.kind == .grey
      // A phone shifts brightness more than it shifts colour balance.
      weight.append(V3(grey ? 0.5 : 0.35 * (1 - depth), grey ? 1.6 : 1, grey ? 1.6 : 1))
    }
    self.goal = goal
    self.weight = weight
  }
  /// Expected colours with another setting: the photo times the change given by the model.
  func expect(_ c: [[Double]]) -> [V3] {
    light.indices.map { i in
      let a = model.colour(cover[i])
      let b = model.colour(c[i])
      let seen = V3(max(0.002, light[i].x), max(0.002, light[i].y), max(0.002, light[i].z))
      return seen * b / a
    }
  }
  /// Mean colour difference in Oklab, times 100.
  func distance(_ seen: [V3]) -> Double {
    var sum = 0.0
    var n = 0.0
    for i in seen.indices {
      let d = (oklab(seen[i]) - goal[i]) * weight[i]
      sum += sqrt((d * d).sum())
      n += 1
    }
    return sum / n * 100
  }
  private static func vector(_ t: Tone) -> [Double] { (t.density + t.gamma + t.balance).map(log) }
  private static func tone(_ v: [Double]) -> Tone {
    let e = v.map(exp)
    var b = Array(e[7..<10])
    // Only the relation matters: the driver cannot raise a share above 1.
    let top = b.max() ?? 1
    b = b.map { $0 / top }
    return Tone(density: Array(e[0..<4]), gamma: Array(e[4..<7]), balance: b).clamped()
  }
  /// Distrust in a change of each value: paper photos are not a measuring device.
  private static let sigma = [0.14, 0.14, 0.14, 0.1, 0.14, 0.14, 0.14, 0.1, 0.1, 0.1]
  /// Tries settings in the real driver, without printing.
  func search(_ rounds: Int = 2, _ progress: @escaping (Double) -> Void = { _ in }) throws -> Tone {
    func misses(_ c: [[Double]]) -> [Double] {
      let seen = expect(c)
      return seen.indices.flatMap { i -> [Double] in
        var d = (oklab(seen[i]) - goal[i]) * weight[i]
        // One smeared or misread patch must not lead the result.
        let size = sqrt((d * d).sum())
        if size > 0.08 { d *= sqrt(0.08 / size) }
        return [d.x, d.y, d.z]
      }
    }
    // Patches are not independent: count them as about 30 readings of 0.02 each.
    let gain = 30 / Double(patches.count) / (0.02 * 0.02)
    func cost(_ m: [Double], _ x: [Double]) -> Double {
      gain * m.reduce(0) { $0 + $1 * $1 } + zip(x, Self.sigma).reduce(0) { $0 + ($1.0 / $1.1) * ($1.0 / $1.1) }
    }
    var x = Self.vector(base)
    var now = misses(cover)
    var best = cost(now, x)
    let total = Double(rounds * 13)
    var done = 0.0
    let lock = NSLock()
    func tick() {
      lock.lock()
      done += 1
      let share = min(1, done / total)
      lock.unlock()
      progress(share)
    }
    func run(_ list: [Tone]) throws -> [[[Double]]] {
      var out = [[[Double]]?](repeating: nil, count: list.count)
      let queue = OperationQueue()
      queue.maxConcurrentOperationCount = 4
      for (i, t) in list.enumerated() {
        queue.addOperation {
          let c = try? ColourSheet.coverage(t, media: media)
          lock.lock()
          out[i] = c
          lock.unlock()
          tick()
        }
      }
      queue.waitUntilAllOperationsAreFinished()
      guard out.allSatisfy({ $0 != nil }) else { throw Failure("Check PPD") }
      return out.compactMap { $0 }
    }
    for _ in 0..<rounds {
      let h = x.indices.map { i -> Double in
        // Step into the allowed range. Shares in grey can only go down.
        i >= 7 ? -0.08 : x[i] > 0.12 ? -0.08 : 0.08
      }
      let trials = x.indices.map { i -> Tone in
        var y = x
        y[i] += h[i]
        let e = y.map(exp)
        return Tone(density: Array(e[0..<4]), gamma: Array(e[4..<7]), balance: e[7..<10].map { min(1, $0) })
      }
      let columns = zip(try run(trials), h).map { c, h in zip(misses(c), now).map { ($0 - $1) / h } }
      let rows = now.indices.map { r in columns.map { $0[r] } }
      let pull = Self.sigma.map { 1 / ($0 * $0 * gain) }
      // (J'J + pull) step = -J'r - pull x
      var a = [[Double]](repeating: [Double](repeating: 0, count: 10), count: 10)
      var b = [Double](repeating: 0, count: 10)
      for (r, row) in rows.enumerated() {
        for j in 0..<10 {
          b[j] -= row[j] * now[r]
          for k in 0..<10 { a[j][k] += row[j] * row[k] }
        }
      }
      for j in 0..<10 {
        a[j][j] += pull[j]
        b[j] -= pull[j] * x[j]
      }
      guard let step = solve(a, b) else { break }
      let sizes = [1, 0.5, 0.25]
      let tries = sizes.map { s in Self.vector(Self.tone(zip(x, step).map { $0 + s * min(0.3, max(-0.3, $1)) })) }
      let covers = try run(tries.map { Self.tone($0) })
      let results = zip(covers, tries).map { c, y -> ([Double], Double) in
        let m = misses(c)
        return (m, cost(m, y))
      }
      guard let pick = results.indices.min(by: { results[$0].1 < results[$1].1 }), results[pick].1 < best - 0.02 else { break }
      (x, now, best) = (tries[pick], results[pick].0, results[pick].1)
    }
    progress(1)
    return Self.tone(x)
  }
}
