import AppKit
import PDFKit

struct Failure: LocalizedError {
  var errorDescription: String?
  init(_ s: String) { errorDescription = t(s) }
}
struct Source: Identifiable {
  let id = UUID(), url: URL?
  var pdf: PDFDocument, image: CGImage?, original: CGImage?, adjustments = Adjustments(),
    applied = Adjustments()
  var frameIndex = 0, frameCount = 1, format = ""
  var fixed = false
  /// Test sheet of the app, replaced as soon as a document is opened.
  var test = false
  var testName = "CMYK • 980C"
  var name: String { url?.lastPathComponent ?? testName }
  init(chart: PDFDocument, black: Bool = false) {
    if black { testName = "K • 980C" }
    url = nil
    pdf = chart
    image = nil
  }
  init(_ file: URL, frame: Int = 0) throws {
    url = file
    if file.pathExtension.lowercased() == "pdf", let doc = PDFDocument(url: file), !doc.isLocked,
      doc.allowsPrinting, doc.pageCount > 0
    {
      pdf = doc
      image = nil
      return
    }
    if ["txt", "rtf"].contains(file.pathExtension.lowercased()) {
      let str = try NSAttributedString(url: file, options: [:], documentAttributes: nil)
      let frame = CTFramesetterCreateWithAttributedString(str)
      var start = 0
      pdf = try makePDF(595, 842) { c in
        while start < str.length {
          c.beginPDFPage(nil)
          let f = CTFramesetterCreateFrame(
            frame, CFRange(location: start, length: 0),
            CGPath(rect: CGRect(x: 36, y: 36, width: 523, height: 770), transform: nil), nil)
          CTFrameDraw(f, c)
          c.endPDFPage()
          let count = CTFrameGetVisibleStringRange(f).length
          if count == 0 { break }
          start += count
        }
      }
      image = nil
      return
    }
    let (cg, count, kind) = try Formats.decode(file, frame: frame)
    image = cg
    original = cg
    frameIndex = frame
    frameCount = count
    format = kind
    pdf = PDFDocument()
    pdf.insert(PDFPage(), at: 0)
    pdf.page(at: 0)?.setBounds(
      CGRect(x: 0, y: 0, width: cg.width, height: cg.height), for: .mediaBox)
  }
}
func makePDF(_ w: CGFloat, _ h: CGFloat, _ draw: (CGContext) throws -> Void) throws -> PDFDocument {
  let d = NSMutableData()
  var box = CGRect(x: 0, y: 0, width: w, height: h)
  guard let dest = CGDataConsumer(data: d), let c = CGContext(consumer: dest, mediaBox: &box, nil)
  else { throw Failure("PDF error") }
  try draw(c)
  c.closePDF()
  guard let pdf = PDFDocument(data: d as Data), pdf.pageCount > 0 else {
    throw Failure("PDF error")
  }
  return pdf
}
func selection(_ count: Int, _ range: String, _ parity: Int, _ reverse: Bool) throws -> [Int] {
  var ids = IndexSet()
  let text = range.trimmingCharacters(in: .whitespaces)
  if text.isEmpty {
    ids = IndexSet(integersIn: 1..<(count + 1))
  } else {
    for term in text.split(separator: ",", omittingEmptySubsequences: false) {
      let parts = term.split(separator: "-", omittingEmptySubsequences: false).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      guard parts.count <= 2, let a = Int(parts.first ?? ""), let b = Int(parts.last ?? ""), a > 0,
        b >= a, b <= count
      else { throw Failure("Check page range") }
      ids.insert(integersIn: a...b)
    }
  }
  let result = ids.filter { parity == 0 || $0 % 2 == parity % 2 }
  guard !result.isEmpty else { throw Failure("Check page range") }
  return reverse ? Array(result.reversed()) : Array(result)
}
/// Printable rectangle of the driver that will really be used.
func printable(_ s: Settings) -> [Double]? {
  let media = s.get("PageSize")
  guard s.native, let d = driver.sizes[media], d.count == 2 else { return driver.areas[media] }
  let r = Hplip.area(CGSize(width: d[0], height: d[1]), duplex: s.get("Duplex").hasPrefix("Duplex"))
  return [r.minX, r.minY, r.maxX, r.maxY]
}
func photoBox(_ s: Settings) -> (Double, Double) {
  s.photo == 5
    ? (min(600, max(10, s.photoW ?? 100)), min(600, max(10, s.photoH ?? 150)))
    : [(0.0, 0.0), (90, 130), (100, 150), (130, 180), (150, 200)][s.photo]
}
/// Pixels per printed inch of an image source, for one page per sheet.
func resolution(_ f: Source, _ s: Settings) -> Double? {
  guard let im = f.image, s.nup == 1, let d = driver.sizes[s.get("PageSize")], d.count == 2,
    let a = printable(s), a.count == 4
  else { return nil }
  let m = s.margin * 72 / 25.4
  var w = min(a[2], d[0] - m) - max(a[0], m)
  var h = min(a[3], d[1] - m) - max(a[1], m)
  if s.landscape { swap(&w, &h) }
  let pw = Double(im.width)
  let ph = Double(im.height)
  if s.auto && f.adjustments.turns == 0 && (pw > ph) != (w > h) { swap(&w, &h) }
  if s.photo > 0 {
    let box = photoBox(s)
    w = min(w, (pw > ph ? box.1 : box.0) * 72 / 25.4)
    h = min(h, (pw > ph ? box.0 : box.1) * 72 / 25.4)
  }
  let factor = (s.fit || s.photo > 0 ? min(w / pw, h / ph) : 1) * s.scale / 100
  return factor > 0 ? 72 / factor : nil
}
func layout(_ files: [Source], _ s: Settings, _ range: String = "", _ parity: Int = 0) throws
  -> PDFDocument
{
  let media = s.get("PageSize")
  guard let dim = driver.sizes[media], dim.count == 2, let a = printable(s), a.count == 4
  else { throw Failure("Check PPD") }
  let w = dim[0]
  let h = dim[1]
  let mm = 72 / 25.4
  let m = s.margin * mm
  let area = CGRect(x: a[0], y: a[1], width: a[2] - a[0], height: a[3] - a[1])
  let rect = area.intersection(CGRect(x: m, y: m, width: w - 2 * m, height: h - 2 * m))
  guard w > 2 * m, h > 2 * m, rect.width > 10, rect.height > 10 else {
    throw Failure("Margins too large")
  }
  let sheets = files.flatMap { f in (0..<f.pdf.pageCount).map { (f, $0) } }
  let ids = try selection(sheets.count, range, parity, s.reverse)
  let cols = [1: 1, 2: 1, 4: 2, 6: 2, 9: 3][s.nup] ?? 1
  let rows = s.nup / cols
  let cw = (s.landscape ? rect.height : rect.width) / Double(cols)
  let ch = (s.landscape ? rect.width : rect.height) / Double(rows)
  return try makePDF(w, h) { c in
    for (i, num) in ids.enumerated() {
      let j = i % s.nup
      if j == 0 { c.beginPDFPage(nil) }
      c.saveGState()
      c.translateBy(x: rect.minX, y: rect.minY)
      if s.landscape {
        c.translateBy(x: rect.width, y: 0)
        c.rotate(by: .pi / 2)
      }
      c.translateBy(x: (Double(j % cols) + 0.5) * cw, y: (Double(rows - 1 - j / cols) + 0.5) * ch)
      c.clip(to: CGRect(x: -cw / 2, y: -ch / 2, width: cw, height: ch))
      let (f, index) = sheets[num - 1]
      guard let page = f.pdf.page(at: index) else {
        throw Failure("PDF error")
      }
      let b =
        f.image.map { CGRect(x: 0, y: 0, width: $0.width, height: $0.height) }
        ?? page.bounds(for: .cropBox)
      var pw = b.width
      var ph = b.height
      if page.rotation % 180 != 0 { swap(&pw, &ph) }
      let rotated = s.auto && f.adjustments.turns == 0 && (pw > ph) != (cw > ch)
      if rotated { c.rotate(by: .pi / 2) }
      var tw = rotated ? ch : cw
      var th = rotated ? cw : ch
      if s.photo > 0 {
        let size = photoBox(s)
        tw = min(tw, (pw > ph ? size.1 : size.0) * mm)
        th = min(th, (pw > ph ? size.0 : size.1) * mm)
      }
      let factor = (s.fit || s.photo > 0 ? min(tw / pw, th / ph) : 1) * s.scale / 100
      if f.fixed && !s.fit && s.nup == 1 && !s.landscape && abs(pw - w) < 2 && abs(ph - h) < 2 {
        c.translateBy(x: w / 2 - rect.midX, y: h / 2 - rect.midY)
      }
      let target = CGRect(
        x: -pw * factor / 2, y: -ph * factor / 2, width: pw * factor, height: ph * factor)
      if let image = f.image, !s.icc.isEmpty {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: s.icc)),
          let space = CGColorSpace(iccData: data as CFData), space.model == .rgb,
          let ctx = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure("RGB ICC error") }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let output = ctx.makeImage() else { throw Failure("RGB ICC error") }
        c.draw(output, in: target)
      } else if let image = f.image {
        c.interpolationQuality = .high
        c.draw(image, in: target)
      } else {
        guard let ref = page.pageRef else { throw Failure("PDF error") }
        c.clip(to: target)
        c.concatenate(
          ref.getDrawingTransform(.cropBox, rect: target, rotate: 0, preserveAspectRatio: true))
        c.drawPDFPage(ref)
      }
      c.restoreGState()
      if j == s.nup - 1 || i == ids.count - 1 { c.endPDFPage() }
    }
  }
}
func single(_ doc: PDFDocument, _ i: Int) throws -> Data {
  guard let page = doc.page(at: i)?.copy() as? PDFPage else { throw Failure("PDF error") }
  let pdf = PDFDocument()
  pdf.insert(page, at: 0)
  guard let d = pdf.dataRepresentation() else { throw Failure("PDF error") }
  return d
}

enum Sides: Int, CaseIterable {
  case one, auto, hand
  var name: String { t(["One side", "Auto sides", "Hand sides"][rawValue]) }
  var note: String { t(["One side note", "Auto sides note", "Hand sides note"][rawValue]) }
}
/// Pages (0-based) on the front and back of every sheet.
func sheetPlan(_ pages: Int, _ sides: Sides) -> [(front: Int, back: Int?)] {
  sides == .one
    ? (0..<max(0, pages)).map { ($0, nil) }
    : stride(from: 0, to: max(0, pages), by: 2).map { ($0, $0 + 1 < pages ? $0 + 1 : nil) }
}
extension Settings {
  var sides: Sides {
    if feed == 3 { return .hand }
    return feed == 0 && get("Duplex").hasPrefix("Duplex") ? .auto : .one
  }
  /// Automatic two-sided printing works only through HPLIP; everything else goes back to `usual`.
  mutating func choose(_ s: Sides, usual: Int?) {
    if s == sides { return }
    options["Duplex"] = s == .auto ? "DuplexNoTumble" : "None"
    engine = s == .auto ? 1 : usual
    if s == .hand { feed = 3 } else if s == .auto || feed == 3 { feed = 0 }
  }
  /// The top edge of the content lies on the long edge of the sheet.
  var sideways: Bool { landscape }
  var shortEdge: Bool { sides == .auto && get("Duplex") == "DuplexTumble" }
}
