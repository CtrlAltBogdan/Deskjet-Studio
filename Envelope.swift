// Deskjet Studio, GPL-2.0-or-later
import PDFKit
import SwiftUI

struct Envelope: Codable, Equatable {
  static let kinds = ["DL", "C6", "C5", "COM10"]
  static let sizes = ["DL": "110 × 220", "C6": "114 × 162", "C5": "162 × 229", "COM10": "105 × 241"]
  var media = "DL", sender = "", recipient = "", labels = false, serif = false, bold = true
  var size = 13.0, flip = false

  /// Portrait media size in points; the address face is this turned by 90 degrees.
  var paper: CGSize? {
    guard let s = driver.sizes[media], s.count == 2 else { return nil }
    return CGSize(width: s[0], height: s[1])
  }
  private func text(_ s: String, _ size: Double, _ bold: Bool) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = size * 0.18
    let name = serif ? (bold ? "Georgia-Bold" : "Georgia") : ""
    let font =
      NSFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    return NSAttributedString(
      string: s, attributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: style])
  }
  /// Draws the landscape face. Returns false when text does not fit.
  private func face(_ c: CGContext, _ w: Double, _ h: Double, proof: Bool) -> Bool {
    let mm = 72 / 25.4
    var fits = true
    func put(_ s: NSAttributedString, _ box: CGRect) {
      guard s.length > 0 else { return }
      let f = CTFramesetterCreateFrame(
        CTFramesetterCreateWithAttributedString(s), CFRange(), CGPath(rect: box, transform: nil), nil)
      c.textMatrix = .identity
      CTFrameDraw(f, c)
      fits = fits && CTFrameGetVisibleStringRange(f).length == s.length
    }
    func block(_ label: String, _ body: String, _ size: Double, _ bold: Bool) -> NSAttributedString {
      let out = NSMutableAttributedString()
      if labels && !body.isEmpty { out.append(text(t(label) + "\n", 8, false)) }
      out.append(text(body, size, bold))
      return out
    }
    let top = h - 10 * mm
    put(
      block("From", sender, max(8, size - 4), false),
      CGRect(x: 12 * mm, y: top - 26 * mm, width: w * 0.45 - 12 * mm, height: 26 * mm))
    // Postal services sort from the bottom right: keep 15 mm free below and beside it.
    put(
      block("To", recipient, size, bold),
      CGRect(x: w * 0.5, y: 16 * mm, width: w * 0.5 - 15 * mm, height: h - 56 * mm))
    if proof {
      c.setStrokeColor(gray: 0.65, alpha: 1)
      c.setLineDash(phase: 0, lengths: [3, 3])
      c.stroke(CGRect(x: w - 35 * mm, y: h - 35 * mm, width: 24 * mm, height: 27 * mm))
    }
    return fits
  }
  func proof() throws -> (PDFDocument, Bool) {
    guard let p = paper else { throw Failure("Check PPD") }
    var ok = true
    let doc = try makePDF(p.height, p.width) { c in
      c.beginPDFPage(nil)
      ok = face(c, p.height, p.width, proof: true)
      c.endPDFPage()
    }
    return (doc, ok)
  }
  /// Flap to the left and up, as in HP's guide: the flap edge is then the right side of the page.
  func pdf() throws -> PDFDocument {
    guard let p = paper else { throw Failure("Check PPD") }
    guard !recipient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw Failure("No recipient")
    }
    return try makePDF(p.width, p.height) { c in
      c.beginPDFPage(nil)
      if flip {
        c.translateBy(x: p.width, y: 0)
        c.rotate(by: .pi / 2)
      } else {
        c.translateBy(x: 0, y: p.height)
        c.rotate(by: -.pi / 2)
      }
      guard face(c, p.height, p.width, proof: false) else { throw Failure("Text overflow") }
      c.endPDFPage()
    }
  }
}
extension Envelope {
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
