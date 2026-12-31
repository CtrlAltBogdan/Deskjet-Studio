// Deskjet Studio, GPL-2.0-or-later
// Runs the bundled ARM64 build of HPLIP's hpcups. It only writes files.
import CoreText
import Foundation
import PDFKit

struct HplipOptions: Equatable {
  var dpi = 300, quality = 0, gray = 2, media = 0, duplex = "long", fit = false
  var valid: Bool {
    [300, 600].contains(dpi) && (-1...1).contains(quality) && (0...2).contains(gray)
      && [0, 3, 4].contains(media) && ["none", "long", "short"].contains(duplex)
  }
}
enum Hplip {
  /// Only the signed helpers inside the app. Tests point these at the build folder.
  static var folder = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
  static var ppd = Bundle.main.bundleURL.appendingPathComponent(
    "Contents/Resources/hp-deskjet_980c.ppd")
  static var available: Bool {
    ["hpcups", "djrender"].allSatisfy {
      FileManager.default.isExecutableFile(atPath: folder.appendingPathComponent($0).path)
    } && FileManager.default.fileExists(atPath: ppd.path)
  }
  /// Printable rectangle in points for the media boxes djrender accepts.
  static func area(_ size: CGSize, duplex: Bool) -> CGRect {
    // Same numbers as render.m: 18 pt sides; duplex keeps 0.5 in at both ends.
    let bottom = duplex ? 36.0 : 36.0
    let top = duplex ? 36.0 : 9.0
    return CGRect(
      x: 18, y: bottom, width: size.width - 36, height: size.height - bottom - top)
  }
  /// Pages with content outside the driver's printable rectangle.
  static func clipped(_ doc: PDFDocument, duplex: Bool) -> [Int] {
    (0..<min(doc.pageCount, 200)).filter { i in
      guard let page = doc.page(at: i)?.pageRef else { return false }
      let box = page.getBoxRect(.mediaBox)
      let w = Int(box.width)
      let h = Int(box.height)
      guard w > 0, h > 0, w < 2000, h < 2000,
        let c = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
      else { return false }
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(CGRect(x: 0, y: 0, width: w, height: h))
      c.drawPDFPage(page)
      let safe = area(box.size, duplex: duplex).insetBy(dx: -1, dy: -1)
      guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return false }
      for y in 0..<h {
        let fromBottom = Double(h - 1 - y) + 0.5
        for x in 0..<w where p[y * w + x] < 200 {
          if !safe.contains(CGPoint(x: Double(x) + 0.5, y: fromBottom)) { return true }
        }
      }
      return false
    }
  }
  /// Shrinks every page into the printable rectangle, keeping the page size.
  static func fitted(_ doc: PDFDocument, duplex: Bool) throws -> Data {
    let out = NSMutableData()
    guard let first = doc.page(at: 0)?.pageRef, let sink = CGDataConsumer(data: out) else {
      throw PCLError("PDF")
    }
    var box = first.getBoxRect(.mediaBox)
    guard let c = CGContext(consumer: sink, mediaBox: &box, nil) else { throw PCLError("PDF") }
    let safe = area(box.size, duplex: duplex)
    for i in 0..<doc.pageCount {
      guard let page = doc.page(at: i)?.pageRef else { throw PCLError("PDF") }
      c.beginPDFPage(nil)
      let k = min(safe.width / box.width, safe.height / box.height)
      c.translateBy(x: safe.midX - box.width * k / 2, y: safe.midY - box.height * k / 2)
      c.scaleBy(x: k, y: k)
      c.drawPDFPage(page)
      c.endPDFPage()
    }
    c.closePDF()
    return out as Data
  }
  /// One sheet: 01 on the front, 02 on the back, arrows to the top edge, one corner mark.
  static func duplexSheet() throws -> Data {
    let out = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    guard let sink = CGDataConsumer(data: out), let c = CGContext(consumer: sink, mediaBox: &box, nil)
    else { throw PCLError("PDF") }
    for (n, corner) in [("01", 0.0), ("02", 1.0)] {
      c.beginPDFPage(nil)
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: n,
          attributes: [
            .font: CTFontCreateWithName("Helvetica" as CFString, 150, nil),
            kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 0, alpha: 1),
          ]))
      c.textPosition = CGPoint(x: 210, y: 420)
      CTLineDraw(line, c)
      c.setFillColor(gray: 0, alpha: 1)
      c.move(to: CGPoint(x: 297, y: 780))
      c.addLine(to: CGPoint(x: 257, y: 710))
      c.addLine(to: CGPoint(x: 337, y: 710))
      c.fillPath()
      c.fill(CGRect(x: 288, y: 620, width: 18, height: 90))
      // Front: mark at the top left. Back: at the top right.
      c.fill(CGRect(x: 40 + corner * 475, y: 740, width: 40, height: 40))
      c.stroke(CGRect(x: 30, y: 45, width: 535, height: 745), width: 0.7)
      c.endPDFPage()
    }
    c.closePDF()
    return out as Data
  }
  private static func run(_ tool: String, _ args: [String], to output: URL?) throws {
    let p = Process()
    p.executableURL = folder.appendingPathComponent(tool)
    p.arguments = args
    p.environment = ["PPD": ppd.path, "TMPDIR": NSTemporaryDirectory()]
    let errors = Pipe()
    p.standardError = errors
    if let output {
      FileManager.default.createFile(
        atPath: output.path, contents: nil, attributes: [.posixPermissions: 384])
      p.standardOutput = try FileHandle(forWritingTo: output)
    } else {
      p.standardOutput = FileHandle.nullDevice
    }
    try p.run()
    // hpcups needs about a second per page. A hung helper is ours to stop.
    let watchdog = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 300, execute: watchdog)
    defer { watchdog.cancel() }
    let text = errors.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else {
      throw PCLError(tool + " · " + String(decoding: text.suffix(300), as: UTF8.self))
    }
  }
  static func make(_ pdf: Data, _ o: HplipOptions) throws -> Data {
    guard o.valid else { throw PCLError("options") }
    guard available else { throw PCLError("HPLIP helpers are missing from the app") }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 448])
    defer { try? FileManager.default.removeItem(at: dir) }
    let page = dir.appendingPathComponent("in.pdf")
    let raster = dir.appendingPathComponent("page.ras")
    let out = dir.appendingPathComponent("job.pcl")
    try pdf.write(to: page)
    try run(
      "djrender",
      [page.path, raster.path, "\(o.dpi)", "\(o.quality)", "\(o.gray)", "\(o.media)", o.duplex],
      to: nil)
    try run(
      "hpcups",
      ["1", "studio", "deskjet", "1", o.duplex == "none" ? "" : "Duplex=DuplexTumble", raster.path],
      to: out)
    return try Data(contentsOf: out)
  }
  /// Builds the job, decodes it again and refuses anything that is not a clean PCL3GUI job.
  static func checked(_ pdf: Data, _ o: HplipOptions, pages: Int) throws -> (Data, PCLJob) {
    var input = pdf
    if o.fit {
      guard let doc = PDFDocument(data: pdf) else { throw PCLError("PDF") }
      input = try fitted(doc, duplex: o.duplex != "none")
    }
    let data = try make(input, o)
    let job = try PCLJob(data, preview: true)
    let expected = o.duplex == "none" ? pages : pages + pages % 2
    guard job.language == "PCL3GUI", job.ended, job.pages.count == expected,
      job.pages.allSatisfy({ $0.decoded && $0.dpi == o.dpi && $0.blackOnly == (o.gray == 2)
          && (o.gray == 0 || $0.chroma == 0) && $0.image != nil
      }),
      o.duplex == "none"
        ? job.pages.allSatisfy({ $0.duplex == 0 }) : job.duplexIssues.isEmpty
    else {
      let p = job.pages.first
      throw PCLError(
        "self-check failed: \(job.language), \(job.pages.count)/\(expected) pages, \(p?.dpi ?? 0) dpi, paper \(p?.paper ?? 0), chroma \(p?.chroma ?? 0)/\(p?.tint ?? 0), "
          + (p?.image == nil ? "no sheet" : "sheet ok") + " " + job.duplexIssues.joined(separator: ", "))
    }
    return (data, job)
  }
}
