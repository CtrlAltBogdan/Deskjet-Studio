import AppKit
import PDFKit
import UniformTypeIdentifiers

let mmUnit = 72.0 / 25.4
struct Block: Identifiable, Codable, Equatable {
  var id = UUID()
  var x: Double, y: Double, w: Double, h: Double
  var text = "", size = 12.0, bold = false, align = 0
  var photo: Data?
  var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
  mutating func limit() {
    w = min(200, max(8, w))
    h = min(281, max(6, h))
    x = max(5, min(205 - w, x))
    y = max(4, min(285 - h, y))
    size = min(96, max(6, size))
  }
  var image: CGImage? {
    guard let photo, let src = CGImageSourceCreateWithData(photo as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
  }
  func draw(_ c: CGContext) throws -> Bool {
    c.saveGState()
    defer { c.restoreGState() }
    let box = CGRect(
      x: x * mmUnit, y: 842 - (y + h) * mmUnit, width: w * mmUnit, height: h * mmUnit)
    c.clip(to: box)
    if photo != nil {
      guard let cg = image else { throw Failure("Cannot open file") }
      let f = max(box.width / CGFloat(cg.width), box.height / CGFloat(cg.height))
      let width = CGFloat(cg.width) * f
      let height = CGFloat(cg.height) * f
      c.interpolationQuality = .high
      c.draw(
        cg,
        in: CGRect(x: box.midX - width / 2, y: box.midY - height / 2, width: width, height: height))
      return true
    }
    let style = NSMutableParagraphStyle()
    style.alignment = align == 1 ? .center : (align == 2 ? .right : .left)
    style.lineSpacing = 2
    let str = NSAttributedString(
      string: text,
      attributes: [
        .paragraphStyle: style,
        .font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular),
        .foregroundColor: NSColor.black,
      ])
    if str.length == 0 { return true }
    let frame = CTFramesetterCreateFrame(
      CTFramesetterCreateWithAttributedString(str), CFRange(location: 0, length: 0),
      CGPath(rect: box, transform: nil), nil)
    c.textMatrix = .identity
    CTFrameDraw(frame, c)
    return CTFrameGetVisibleStringRange(frame).length == str.length
  }
}
struct Paper: Codable, Equatable {
  var pages: [[Block]] = [[]]
  var marks = false
  static func letter() -> [Block] {
    [
      Block(x: 20, y: 16, w: 90, h: 30, text: t("Sender"), size: 10),
      Block(x: 110, y: 47, w: 80, h: 34, text: t("Recipient")),
      Block(
        x: 20, y: 82, w: 170, h: 10, text: Date().formatted(date: .long, time: .omitted), size: 11,
        align: 2),
      Block(x: 20, y: 98, w: 170, h: 14, text: t("Subject"), size: 16, bold: true),
      Block(x: 20, y: 118, w: 170, h: 120, text: t("Letter body")),
      Block(x: 20, y: 244, w: 170, h: 30, text: t("Signature")),
    ]
  }
  mutating func validate() throws {
    guard !pages.isEmpty, pages.count <= 300 else { throw Failure("Cannot open file") }
    for i in pages.indices {
      guard pages[i].count <= 500, Set(pages[i].map(\.id)).count == pages[i].count else {
        throw Failure("Cannot open file")
      }
      for j in pages[i].indices { pages[i][j].limit() }
    }
  }
  func pdf(_ only: Int? = nil) throws -> (PDFDocument, Set<UUID>) {
    var clipped = Set<UUID>()
    let doc = try makePDF(595, 842) { c in
      for (i, page) in pages.enumerated() where only == nil || only == i {
        c.beginPDFPage(nil)
        for b in page {
          if try !b.draw(c) { clipped.insert(b.id) }
          if marks && b.photo != nil {
            c.setStrokeColor(gray: 0.35, alpha: 1)
            c.setLineWidth(0.35)
            for dx in [-1.0, 1.0] {
              for dy in [-1.0, 1.0] {
                let x = (b.x + (dx > 0 ? b.w : 0)) * mmUnit
                let y = 842 - (b.y + (dy > 0 ? b.h : 0)) * mmUnit
                c.move(to: CGPoint(x: x + dx, y: y))
                c.addLine(to: CGPoint(x: x + dx * 5, y: y))
                c.move(to: CGPoint(x: x, y: y - dy))
                c.addLine(to: CGPoint(x: x, y: y - dy * 5))
              }
            }
            c.strokePath()
          }
        }
        c.endPDFPage()
      }
    }
    return (doc, clipped)
  }
  mutating func pack(_ pictures: [Data], width: Double, height: Double) {
    let cols = max(1, Int(198 / (width + 3)))
    let rows = max(1, Int(279 / (height + 3)))
    for (n, data) in pictures.enumerated() {
      let i = n % (rows * cols)
      if i == 0 && !pages[pages.count - 1].isEmpty { pages.append([]) }
      let x = 105 - (Double(cols) * (width + 3) - 3) / 2 + Double(i % cols) * (width + 3)
      pages[pages.count - 1].append(
        Block(x: x, y: 6 + Double(i / cols) * (height + 3), w: width, h: height, photo: data))
    }
  }
}

func poster(_ cg: CGImage, cols: Int, rows: Int) throws -> PDFDocument {
  guard (1...6).contains(cols), (1...6).contains(rows) else { throw Failure("Check page range") }
  let w = 190 * mmUnit
  let h = 270 * mmUnit
  let scale = min(w * Double(cols) / Double(cg.width), h * Double(rows) / Double(cg.height))
  let iw = scale * Double(cg.width)
  let ih = scale * Double(cg.height)
  return try makePDF(595, 842) { c in
    for row in 0..<rows {
      for col in 0..<cols {
        c.beginPDFPage(nil)
        c.translateBy(x: 10 * mmUnit, y: 14 * mmUnit)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        c.setStrokeColor(gray: 0.6, alpha: 1)
        c.setLineWidth(0.35)
        c.stroke(rect)
        c.clip(to: rect)
        c.draw(
          cg,
          in: CGRect(
            x: (w * Double(cols) - iw) / 2 - Double(col) * w,
            y: (h * Double(rows) - ih) / 2 - Double(rows - 1 - row) * h, width: iw, height: ih))
        c.endPDFPage()
      }
    }
  }
}
func swatch(_ k: Int) throws -> PDFDocument {
  try makePDF(500, 700) { c in
    c.beginPDFPage(nil)
    for n in 1...5 {
      var ink = [CGFloat](repeating: 0, count: 4)
      ink[k] = CGFloat(n) / 5
      c.setFillColor(cyan: ink[0], magenta: ink[1], yellow: ink[2], black: ink[3], alpha: 1)
      c.fill(CGRect(x: 40 + (n - 1) * 84, y: 580, width: 78, height: 64))
    }
    for i in 0..<60 { c.fill(CGRect(x: 40, y: 560 - 2 * i, width: 414, height: 1)) }
    c.endPDFPage()
  }
}
