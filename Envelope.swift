// Deskjet Studio, GPL-2.0-or-later
import CoreImage
import PDFKit

/// Zones of the address side in millimetres, origin at the bottom left.
struct Zones {
  var stamp = CGRect.zero, sender = CGRect.zero, address = CGRect.zero, art = CGRect.zero
  /// Machine-read area that must stay clear of pictures.
  var code = CGRect.zero
}
struct Envelope: Codable, Equatable {
  static let kinds = ["DL", "C6", "C5", "COM10"]
  static let sizes = ["DL": "110 × 220", "C6": "114 × 162", "C5": "162 × 229", "COM10": "105 × 241"]
  /// German rules, Russian rules, or neither.
  static let posts = ["de", "ru", "free"]
  static let fonts = ["Arial", "Helvetica Neue", "PT Sans", "PT Serif", "Georgia", "Times New Roman"]
  var media = "DL", post = "de", from = Address(), to = Address()
  /// More recipients for a series.
  var more = [Address]()
  var font: String? = "Arial", size = 12.0, bold = false
  /// Printed captions, lines and the postcode stamp.
  var marks = true
  /// Sender on one line above the recipient (Deutsche Post).
  var line = false
  var airmail = false, flip = false, tray = false
  /// Paper colour of the preview: white, cream, kraft.
  var stock = 0
  var decor = Decor()

  enum Key: String, CodingKey {
    case media, post, from, to, more, font, size, bold, marks, line, airmail, flip, tray, stock, decor
    case sender, recipient, serif
  }
  init() {}
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Key.self)
    func v<T: Decodable>(_ k: Key, _ standard: T) -> T {
      ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? standard
    }
    media = v(.media, "DL")
    if !Self.kinds.contains(media) { media = "DL" }
    // 0.11.0 stored two plain texts and drew no postal marks.
    let old = c.contains(.recipient)
    post = v(.post, "de")
    if !Self.posts.contains(post) { post = "de" }
    from = old ? .parse(v(.sender, "")) : v(.from, Address())
    to = old ? .parse(v(.recipient, "")) : v(.to, Address())
    more = Array(v(.more, [Address]()).prefix(50))
    font = old ? (v(.serif, false) ? "Georgia" : "Arial") : v(.font, "Arial")
    size = min(24, max(8, v(.size, 12.0)))
    bold = v(.bold, false)
    marks = v(.marks, true)
    line = v(.line, false)
    airmail = v(.airmail, false)
    flip = v(.flip, false)
    tray = v(.tray, false)
    stock = min(2, max(0, v(.stock, 0)))
    decor = v(.decor, Decor())
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: Key.self)
    try c.encode(media, forKey: .media)
    try c.encode(post, forKey: .post)
    try c.encode(from, forKey: .from)
    try c.encode(to, forKey: .to)
    try c.encode(more, forKey: .more)
    try c.encode(font, forKey: .font)
    try c.encode(size, forKey: .size)
    try c.encode(bold, forKey: .bold)
    try c.encode(marks, forKey: .marks)
    try c.encode(line, forKey: .line)
    try c.encode(airmail, forKey: .airmail)
    try c.encode(flip, forKey: .flip)
    try c.encode(tray, forKey: .tray)
    try c.encode(stock, forKey: .stock)
    try c.encode(decor, forKey: .decor)
  }
  var all: [Address] { ([to] + more).filter { !$0.empty } }
  var coloured: Bool { !decor.id.isEmpty && !decor.gray || airmail }

  /// Portrait media size in points; the address face is this turned by 90 degrees.
  var paper: CGSize? {
    guard let s = driver.sizes[media], s.count == 2 else { return nil }
    return CGSize(width: s[0], height: s[1])
  }
  /// What the driver can reach on the face, in millimetres.
  var reach: CGRect? {
    guard let p = paper, let a = driver.areas[media], a.count == 4 else { return nil }
    let mm = 72 / 25.4
    // The left end of the face is the top of the page, or the bottom after a turn.
    let left = flip ? a[1] : p.height - a[3]
    let bottom = flip ? p.width - a[2] : a[0]
    return CGRect(
      x: left / mm, y: bottom / mm, width: (a[3] - a[1]) / mm, height: (a[2] - a[0]) / mm)
  }
  func zones(_ to: Address) -> Zones {
    guard let p = paper, let reach else { return Zones() }
    let mm = 72 / 25.4
    let (w, h) = (p.height / mm, p.width / mm)
    let left = max(reach.minX + 0.4, 10)
    let right = reach.maxX - 0.4
    var z = Zones()
    if post == "ru" {
      // GOST R 51506-99, tables A.1 and V.1. No. 10 is not in the standard: distances of DL.
      let c6 = media == "C6"
      let c5 = media == "C5"
      let edge = c5 ? left : max(reach.minX + 0.4, 5)
      let at = w - (c6 ? 86 : c5 ? 119 : 115)
      let base = h - (c6 ? 30.5 : c5 ? 47 : 24.5)
      let rows = c6 || c5 ? 3.0 : 2
      let top = h - (c6 ? 14 : c5 ? 17 : 10)
      let corner = min(right, w - (c5 ? 15 : 10))
      z.stamp = CGRect(x: corner - 40, y: top - 25, width: 40, height: 25)
      z.sender = CGRect(x: edge, y: base, width: c6 ? 66 : c5 ? 85 : 80, height: rows * 6.5 + 5)
      z.address = CGRect(x: at, y: 25, width: c6 ? 70 : c5 ? 100 : 95, height: 5 * 6.5 + 5)
      let gap = c6 ? 5.0 : c5 ? 15 : 20
      let under = to.abroad(post) ? base - 1 : base - (c5 ? 8 : 6.5) - 1
      z.art = CGRect(x: edge, y: 30, width: at - gap - edge, height: under - 30)
      z.code = CGRect(x: 0, y: 0, width: 75, height: 27)
      if !marks {
        z.art = CGRect(x: edge, y: 8, width: at - gap - edge, height: base - 10)
        z.code = .zero
      }
      return z
    }
    let german = post == "de"
    // Deutsche Post, Automationsfähige Briefsendungen, 3.1-3.4: stamp 74 x 40 mm, address 40 mm
    // from the top and 15 mm from the other edges, coding strip 150 x 15 mm.
    let wide = media == "C6" ? 75.0 : 85
    let edge = min(right, w - 15)
    z.stamp = german ? CGRect(x: w - 74, y: h - 40, width: 74, height: 40) : CGRect(x: right - 32, y: h - 38, width: 32, height: 32)
    z.address = CGRect(x: edge - wide, y: 17, width: wide, height: h - 40 - 17 - 1)
    z.sender = CGRect(x: left, y: h - 38, width: min(w - 74 - left - 3, 80), height: 31)
    let low = german ? 16.0 : reach.minY + 1
    let high = from.empty || line ? h - 9 : h - 41
    z.art = CGRect(
      x: max(reach.minX + 0.4, 6), y: low, width: edge - wide - (german ? 14 : 6) - max(reach.minX + 0.4, 6),
      height: high - low)
    if german { z.code = CGRect(x: max(0, w - 150), y: 0, width: min(150, w), height: 15) }
    return z
  }
}
/// Text on the face, in points.
private struct Hand {
  let c: CGContext
  var fits = true
  static func line(_ s: String, _ font: NSFont, _ gray: Double = 0) -> CTLine {
    CTLineCreateWithAttributedString(
      NSAttributedString(
        string: s, attributes: [.font: font, .foregroundColor: NSColor(white: gray, alpha: 1)]))
  }
  static func width(_ s: String, _ font: NSFont) -> Double {
    CTLineGetTypographicBounds(line(s, font), nil, nil, nil)
  }
  static func wrap(_ s: String, _ font: NSFont, _ width: Double, indent: Double = 0) -> [String] {
    var rows = [String]()
    let text = s as NSString
    let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
    var at = 0
    while at < text.length {
      let n = max(1, CTTypesetterSuggestLineBreak(setter, at, width - (rows.isEmpty ? indent : 0)))
      rows.append(text.substring(with: NSRange(location: at, length: n)).trimmingCharacters(in: .whitespaces))
      at += n
    }
    return rows
  }
  mutating func put(_ s: String, _ font: NSFont, _ x: Double, _ y: Double, gray: Double = 0, max: Double? = nil) {
    guard !s.isEmpty else { return }
    let l = Self.line(s, font, gray)
    if let max, CTLineGetTypographicBounds(l, nil, nil, nil) > max + 0.5 { fits = false }
    c.textMatrix = .identity
    c.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(l, c)
  }
}
extension Envelope {
  /// Strokes of the postcode digits on a 1 x 2 grid: GOST R 51506-99, figure Ye.1.
  static let digits: [[(Double, Double)]] = [
    [(0, 0), (0, 2), (1, 2), (1, 0), (0, 0)], [(0, 1), (1, 2), (1, 0)], [(0, 2), (1, 2), (1, 1), (0, 0), (1, 0)],
    [(0, 2), (1, 2), (0, 1), (1, 1), (0, 0)], [(0, 2), (0, 1), (1, 1), (1, 2), (1, 0)],
    [(1, 2), (0, 2), (0, 1), (1, 1), (1, 0), (0, 0)], [(1, 2), (0, 1), (0, 0), (1, 0), (1, 1), (0, 1)],
    [(1, 2), (0, 2), (1, 2), (0, 1), (0, 0)], [(0, 1), (0, 2), (1, 2), (1, 0), (0, 0), (0, 1), (1, 1)],
    [(0, 0), (1, 1), (1, 2), (0, 2), (0, 1), (1, 1)],
  ]
  /// White where a background may print, soft towards the holes.
  private static func mask(_ w: Double, _ h: Double, _ holes: [CGRect]) -> CGImage? {
    let k = 3.0
    guard
      let c = CGContext(
        data: nil, width: Int(w * k), height: Int(h * k), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    let page = CGRect(x: 0, y: 0, width: c.width, height: c.height)
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(page)
    c.setFillColor(gray: 0, alpha: 1)
    // The blur reaches about 6 mm, so the holes are widened by as much.
    for r in holes { c.fill(CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k).insetBy(dx: -6 * k, dy: -6 * k)) }
    guard let hard = c.makeImage() else { return nil }
    let soft = CIImage(cgImage: hard).clampedToExtent().applyingGaussianBlur(sigma: 2.4 * k)
    guard let rgb = Adjustments.context.createCGImage(soft, from: page) else { return hard }
    c.draw(rgb, in: page)
    return c.makeImage()
  }
  /// Draws the landscape face. Returns false when text does not fit.
  private func face(_ c: CGContext, _ w: Double, _ h: Double, _ to: Address, proof: Bool) -> Bool {
    let mm = 72 / 25.4
    let z = zones(to)
    func pt(_ r: CGRect) -> CGRect {
      CGRect(x: r.minX * mm, y: r.minY * mm, width: r.width * mm, height: r.height * mm)
    }
    let page = CGRect(x: 0, y: 0, width: w, height: h)
    var hand = Hand(c: c)
    let family = self.font
    func type(_ size: Double, _ bold: Bool) -> NSFont { Block.face(family, size, bold) }
    // 7 and 8 pt captions as in the standard.
    func caption(_ size: Double) -> NSFont {
      NSFontManager.shared.convert(NSFont(name: "Times New Roman", size: size) ?? .systemFont(ofSize: size), toHaveTrait: .italicFontMask)
    }
    if !decor.id.isEmpty, let reach {
      c.saveGState()
      let sender = from.empty || line ? CGRect.zero : z.sender.insetBy(dx: -2, dy: -2)
      let holes = [z.stamp, z.code, z.address.insetBy(dx: -4, dy: -3), sender].filter { $0.width > 0 }
      let whole = decor.frame || decor.place == 1
      if whole && !decor.frame {
        // A background fades out before the zones instead of ending with a hard edge.
        if let mask = Self.mask(w / mm, h / mm, holes) { c.clip(to: page, mask: mask) }
      } else {
        for hole in holes {
          c.addRect(page)
          c.addRect(pt(hole).intersection(page))
          c.clip(using: .evenOdd)
        }
      }
      Art.paint(decor, c, pt(whole ? reach.insetBy(dx: 0.6, dy: 0.6) : z.art), mm: mm)
      c.restoreGState()
    }
    if airmail {
      // Next to the stamp there is room only on long envelopes; otherwise above the address.
      let f = NSFont(name: "Arial-BoldMT", size: 10) ?? .boldSystemFont(ofSize: 10)
      let text = post == "ru" ? "PAR AVION (АВИА)" : "PAR AVION"
      let wide = Hand.width(text, f) + 10
      let x = min(z.stamp.minX * mm - wide - 6, z.address.minX * mm)
      let y = post == "ru" ? h - 15 * mm : (z.stamp.minY - 0.5) * mm + 3
      if x > z.sender.maxX * mm || post != "ru" || from.empty {
        let box = CGRect(x: x, y: y - 5, width: wide, height: 17)
        c.setFillColor(CGColor(srgbRed: 0.15, green: 0.33, blue: 0.65, alpha: 1))
        c.addPath(CGPath(roundedRect: box, cornerWidth: 3, cornerHeight: 3, transform: nil))
        c.fillPath()
        hand.put(text, f, x + 5, y, gray: 1)
      } else {
        hand.fits = false
      }
    }
    if post == "ru" { russian(&hand, z, to, type, caption) } else { plain(&hand, z, to, type) }
    if proof {
      c.setStrokeColor(gray: 0.6, alpha: 1)
      c.setLineWidth(0.6)
      c.setLineDash(phase: 0, lengths: [3, 3])
      c.stroke(pt(z.stamp).insetBy(dx: 1, dy: 1))
      let f = NSFont.systemFont(ofSize: 8)
      let text = t("Stamp")
      let box = pt(z.stamp)
      let fits = hand.fits
      hand.put(text, f, box.midX - Hand.width(text, f) / 2, box.midY - 3, gray: 0.6)
      if z.code.width > 0 && post == "de" {
        let box = pt(z.code)
        c.stroke(box.insetBy(dx: 1, dy: 1))
        let text = t("Code strip")
        hand.put(text, f, box.midX - Hand.width(text, f) / 2, box.midY - 3, gray: 0.6)
      }
      c.setLineDash(phase: 0, lengths: [])
      hand.fits = fits
    }
    return hand.fits
  }
  private func plain(_ hand: inout Hand, _ z: Zones, _ to: Address, _ font: (Double, Bool) -> NSFont) {
    let mm = 72 / 25.4
    if !from.empty && !line {
      let f = font(max(8, min(10, size - 3)), false)
      let step = Double(f.pointSize) * 1.3
      let rows = from.lines(post == "ru" ? "ru" : "de").flatMap { Hand.wrap($0, f, z.sender.width * mm) }
      for (i, s) in rows.enumerated() {
        let y = z.sender.maxY * mm - Double(f.pointSize) - Double(i) * step
        if y < z.sender.minY * mm - 1 { hand.fits = false }
        hand.put(s, f, z.sender.minX * mm, y, max: z.sender.width * mm)
      }
    }
    let width = z.address.width * mm
    let head = line && !from.empty ? 16.0 : 0
    var s = size
    var rows = [String]()
    repeat {
      rows = to.lines(post == "ru" ? "ru" : "de").flatMap { Hand.wrap($0, font(s, bold), width) }
      if Double(rows.count) * s * 1.32 + head <= z.address.height * mm { break }
      s -= 0.5
    } while s >= 8
    let height = Double(rows.count) * s * 1.32 + head
    if height > z.address.height * mm + 1 { hand.fits = false }
    var y = z.address.midY * mm + height / 2
    if head > 0 {
      let f = font(7, false)
      y -= 8
      hand.put(from.short, f, z.address.minX * mm, y, max: width)
      hand.c.setFillColor(gray: 0, alpha: 1)
      hand.c.fill(CGRect(x: z.address.minX * mm, y: y - 3, width: min(width, Hand.width(from.short, f)), height: 0.4))
      y -= 8
    }
    for row in rows {
      y -= s * 1.32
      hand.put(row, font(s, bold), z.address.minX * mm, y + s * 0.28, max: width)
    }
  }
  private func russian(
    _ hand: inout Hand, _ z: Zones, _ to: Address, _ font: (Double, Bool) -> NSFont, _ caption: (Double) -> NSFont
  ) {
    let mm = 72 / 25.4
    let far = to.abroad("ru")
    let small = media != "C5"
    let label = caption(small ? 8 : 12)
    let c = hand.c
    /// Dotted guide line: allowed in any colour, so black ink is enough.
    func guide(_ x: Double, _ y: Double, _ width: Double) {
      guard marks else { return }
      c.setFillColor(gray: 0, alpha: 1)
      for i in 0...Int(width / 1.25) {
        c.fillEllipse(in: CGRect(x: (x + Double(i) * 1.25 - 0.13) * mm, y: (y - 0.13) * mm, width: 0.26 * mm, height: 0.26 * mm))
      }
    }
    /// Text rows over the guides. `parts`: caption, first row, rows it may take, text.
    func rows(_ area: CGRect, _ count: Int, _ parts: [(String, Int, Int, String)], _ size: Double, _ bold: Bool) {
      for i in 0..<count {
        let y = area.minY + Double(count - 1 - i) * 6.5
        let tag = marks ? parts.first { $0.1 == i }.map { t2($0.0) } ?? "" : ""
        let skip = tag.isEmpty ? 0 : Hand.width(tag, label) / mm + 2
        hand.put(tag, label, area.minX * mm, y * mm + 1.5, gray: 0.35)
        guide(area.minX + skip, y, area.width - skip)
      }
      for (tag, first, limit, text) in parts where !text.isEmpty {
        let skip = marks && !tag.isEmpty ? Hand.width(t2(tag), label) + 2 * mm : 0
        // Smaller type first, then rows joined with commas.
        var s = size
        var lines = [String]()
        search: for joined in [false, true] {
          s = size
          while s >= (joined ? 7.5 : min(size, 10)) {
            let f = font(s, bold)
            lines = (joined ? [text.replacingOccurrences(of: "\n", with: ", ")] : text.components(separatedBy: "\n"))
              .enumerated().flatMap { i, row in Hand.wrap(row, f, area.width * mm, indent: i == 0 ? skip : 0) }
            if lines.count <= limit { break search }
            s -= 0.5
          }
        }
        if lines.count > limit { hand.fits = false }
        for (i, row) in lines.prefix(limit).enumerated() {
          let y = area.minY + Double(count - 1 - first - i) * 6.5
          hand.put(row, font(max(s, 7.5), bold), area.minX * mm + (i == 0 ? skip : 0), y * mm + 2.6)
        }
      }
    }
    func box(_ r: CGRect, _ title: String, _ text: String, _ size: Double, _ bold: Bool) {
      if marks {
        c.setStrokeColor(gray: 0, alpha: 1)
        c.setLineWidth(0.25 * mm)
        c.stroke(CGRect(x: r.minX * mm, y: r.minY * mm, width: r.width * mm, height: r.height * mm))
        hand.put(title, caption(small ? 6 : 8), r.minX * mm + 2, r.maxY * mm + 1.5, gray: 0.35)
      }
      let f = font(size, bold)
      hand.put(text, f, r.midX * mm - Hand.width(text, f) / 2, r.midY * mm - size * 0.36)
    }
    let note = max(8, min(10, size - 2))
    let count = small && media != "C6" ? 3 : 4
    let sender = CGRect(x: z.sender.minX, y: z.sender.minY, width: z.sender.width, height: 0)
    if far {
      rows(sender, count, [("Адрес отправителя", 0, count, from.lines("free").joined(separator: "\n"))], note, false)
      rows(CGRect(x: z.address.minX, y: 25, width: z.address.width, height: 0), 6,
        [("", 0, 6, to.lines("ru").joined(separator: "\n"))], size, bold)
    } else {
      func place(_ a: Address) -> String {
        [a.street, a.city, a.region].filter { !$0.isEmpty }.joined(separator: "\n")
      }
      func person(_ a: Address) -> String { [a.name, a.extra].filter { !$0.isEmpty }.joined(separator: "\n") }
      rows(sender, count, [("От кого", 0, 1, person(from)), ("Откуда", 1, count - 1, place(from))], note, false)
      let tall = media == "C5" ? 8.0 : 6.5
      let wide = media == "C5" ? 35.0 : 30
      let index = CGRect(x: z.sender.maxX - wide, y: z.sender.minY - tall, width: wide, height: tall)
      // The caption goes inside the sender's box, as in figure A.1.
      box(index, "", from.zip, note, false)
      if marks { hand.put("Индекс места отправления", caption(small ? 6 : 8), index.minX * mm - Hand.width("Индекс места отправления", caption(small ? 6 : 8)) - 3, index.minY * mm + 4, gray: 0.35) }
      let area = CGRect(x: z.address.minX, y: 31.5, width: z.address.width, height: 0)
      rows(area, 5, [("Кому", 0, 2, person(to)), ("Куда", 2, 3, place(to))], size, bold)
      box(CGRect(x: z.address.minX, y: 17, width: media == "C5" ? 40 : 35, height: 8), "Индекс места назначения", to.zip, size, true)
    }
    guard marks else { return }
    // Corner mark of the stamp.
    c.setFillColor(gray: 0, alpha: 1)
    c.fill(CGRect(x: (z.stamp.maxX - 15) * mm, y: z.stamp.maxY * mm, width: 15 * mm, height: 0.25 * mm))
    c.fill(CGRect(x: z.stamp.maxX * mm, y: (z.stamp.maxY - 15) * mm, width: 0.25 * mm, height: 15 * mm + 0.25 * mm))
    // Code stamp, figures D.1 and D.2: marks 7 x 2 mm every 9 mm, digits 5 x 10 mm, 4 mm lower.
    let left = flip ? 12.0 : 10
    let code = far ? "555" : to.zip.filter { $0.isASCII && $0.isNumber }
    let cells = far ? 3 : 6
    for i in 0...cells {
      c.fill(CGRect(x: (left + Double(i) * 9) * mm, y: 23 * mm, width: 7 * mm, height: 2 * mm))
    }
    c.fill(CGRect(x: left * mm, y: 21 * mm, width: 7 * mm, height: mm))
    for i in 0..<cells {
      let x = left + 10 + Double(i) * 9
      if !far {
        for row in 0...10 {
          for col in 0...5 {
            // Frame, middle line and two diagonals.
            let on = row % 5 == 0 || col == 0 || col == 5 || row % 5 == col
            if on {
              c.fillEllipse(in: CGRect(x: (x + Double(col) - 0.13) * mm, y: (11 + Double(row) - 0.13) * mm, width: 0.26 * mm, height: 0.26 * mm))
            }
          }
        }
      }
      guard code.count == cells, let n = Array(code)[i].wholeNumberValue else { continue }
      let path = CGMutablePath()
      path.addLines(between: Self.digits[n].map { CGPoint(x: (x + $0.0 * 5) * mm, y: (11 + $0.1 * 5) * mm) })
      c.addPath(path)
      c.setStrokeColor(gray: 0, alpha: 1)
      c.setLineWidth((far ? 1 : 0.8) * mm)
      c.setLineCap(.square)
      c.setLineJoin(.miter)
      c.strokePath()
    }
  }
  /// Captions on a Russian envelope stay Russian in every interface language.
  private func t2(_ s: String) -> String { s }

  func proof(_ i: Int = 0) throws -> (PDFDocument, Bool) {
    guard let p = paper else { throw Failure("Check PPD") }
    var ok = true
    let doc = try makePDF(p.height, p.width) { c in
      c.beginPDFPage(nil)
      ok = face(c, p.height, p.width, all.indices.contains(i) ? all[i] : to, proof: true)
      c.endPDFPage()
    }
    return (doc, ok)
  }
  /// Flap to the left and up, as in HP's guide: the flap edge is then the right side of the page.
  /// One page for every recipient.
  func pdf() throws -> PDFDocument {
    guard let p = paper else { throw Failure("Check PPD") }
    guard !all.isEmpty else { throw Failure("No recipient") }
    return try makePDF(p.width, p.height) { c in
      for person in all {
        c.beginPDFPage(nil)
        if flip {
          c.translateBy(x: p.width, y: 0)
          c.rotate(by: .pi / 2)
        } else {
          c.translateBy(x: 0, y: p.height)
          c.rotate(by: -.pi / 2)
        }
        guard face(c, p.height, p.width, person, proof: false) else { throw Failure("Text overflow") }
        c.endPDFPage()
      }
    }
  }
  /// The envelope drawn at true size on plain A4, to check the address without using one.
  func outline() throws -> PDFDocument {
    guard let p = paper, let page = try pdf().page(at: 0)?.pageRef else { throw Failure("Check PPD") }
    return try makePDF(595, 842) { c in
      c.beginPDFPage(nil)
      let x = (595 - p.width) / 2
      let y = max(40, 842 - 40 - p.height)
      c.setLineDash(phase: 0, lengths: [5, 4])
      c.stroke(CGRect(x: x, y: y, width: p.width, height: p.height), width: 0.7)
      c.translateBy(x: x, y: y)
      c.drawPDFPage(page)
      c.endPDFPage()
    }
  }
}
