// Offline protocol tests. Nothing here opens a printer.
import AppKit
import PDFKit

func check(_ ok: Bool, _ name: String) {
  print(ok ? "ok  " : "FAIL", name)
  if !ok { exit(1) }
}
/// A mark in PDF points, origin at the bottom left of the page.
struct Mark {
  let x: Double, y: Double, w: Double, h: Double
  func box(_ page: CGSize, turned: Bool) -> CGRect {
    // Expected place on the physical sheet, in 1/75 in pixels from the top left.
    let k = 75.0 / 72
    let r = CGRect(x: x, y: page.height - y - h, width: w, height: h)
    let q = turned
      ? CGRect(x: page.width - r.maxX, y: page.height - r.maxY, width: w, height: h) : r
    return CGRect(x: q.minX * k, y: q.minY * k, width: w * k, height: h * k)
  }
}
let papers = ["A4": CGSize(width: 595.28, height: 841.89), "Letter": CGSize(width: 612, height: 792)]
func marks(_ s: CGSize) -> [Mark] {
  // Four different sizes, so that a mirrored or turned page cannot pass.
  [
    Mark(x: 30, y: s.height - 80, w: 24, h: 36), Mark(x: s.width - 80, y: s.height - 60, w: 48, h: 18),
    Mark(x: 30, y: 45, w: 60, h: 24), Mark(x: s.width - 60, y: 50, w: 30, h: 60),
  ]
}
func pdf(_ size: CGSize, _ pages: Int, blank: Set<Int> = [], draw: ((CGContext, Int) -> Void)? = nil)
  -> Data
{
  let d = NSMutableData()
  var box = CGRect(origin: .zero, size: size)
  let c = CGContext(consumer: CGDataConsumer(data: d)!, mediaBox: &box, nil)!
  for n in 0..<pages {
    c.beginPDFPage(nil)
    if let draw {
      draw(c, n)
    } else if !blank.contains(n) {
      for m in marks(size) { c.fill(CGRect(x: m.x, y: m.y, width: m.w, height: m.h)) }
    }
    c.endPDFPage()
  }
  c.closePDF()
  return d as Data
}
/// Compares every dark pixel of the decoded sheet with the reference marks.
func deviation(_ image: CGImage?, _ size: CGSize, turned: Bool) -> String? {
  guard let image, let data = image.dataProvider?.data as Data? else { return "no image" }
  let w = image.width
  let h = image.height
  let expected = [Int((size.width / 72 * 75).rounded()), Int((size.height / 72 * 75).rounded())]
  if abs(w - expected[0]) > 1 || abs(h - expected[1]) > 1 { return "sheet \(w)x\(h)" }
  let boxes = marks(size).map { $0.box(size, turned: turned) }
  var seen = [CGRect?](repeating: nil, count: boxes.count)
  for y in 0..<h {
    for x in 0..<w where data[y * w + x] < 128 {
      let p = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
      guard let i = boxes.firstIndex(where: { $0.insetBy(dx: -2, dy: -2).contains(p) }) else {
        return "stray ink at \(x),\(y)"
      }
      let r = CGRect(x: x, y: y, width: 1, height: 1)
      seen[i] = seen[i]?.union(r) ?? r
    }
  }
  for (i, b) in boxes.enumerated() {
    guard let s = seen[i] else { return "mark \(i) missing" }
    let off = max(
      abs(s.minX - b.minX), abs(s.minY - b.minY), abs(s.maxX - b.maxX), abs(s.maxY - b.maxY))
    // 1.6 px at 75 dpi = 0.54 mm.
    if off > 1.6 { return String(format: "mark %d off by %.1f px", i, off) }
  }
  return nil
}
struct Fixed: RandomNumberGenerator {
  var s: UInt64
  mutating func next() -> UInt64 {
    s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return s ^ (s >> 29)
  }
}
@main struct ProtocolTest {
  static func main() throws {
    Hplip.folder = URL(fileURLWithPath: "Native/build")
    Hplip.ppd = URL(fileURLWithPath: "Native/hp-deskjet_980c.ppd")
    let part = CommandLine.arguments.dropFirst().first ?? "all"
    if part != "content" { try geometry() }
    if part != "geometry" {
      status()
      try content()
      try damage()
      try gutenprint()
    }
    print("PASS")
  }
  static func status() {
    let now = Device("MDL:DESKJET 980C;SN:ABC;S:00808080800210092C1100063C2080063;P:0800,FL,B0;")
    check(now.code == 1009 && now.duplexer == true, "live 980C status: duplexer reported, 1009")
    check(now.pens[1]?.level == 99 && now.pens[2]?.level == 99, "pen levels")
    check(!now.masked.contains("ABC"), "serial masked")
    check(Device("S:00800080800010002C110004EC2080041;").duplexer == false, "duplexer absent")
    check(Device("").duplexer == nil && Device("").decoded.isEmpty, "no data is not a result")
    let bad = Device("S:00808080800210112C110C04EC2080041;")
    check(bad.code == 1017 && bad.suspects == [1], "1017 located to HP 45")
    let vague = Device("S:00808080800210112C110004EC2080041;")
    check(vague.suspects.isEmpty, "1017 without location stays unknown")
    check(vague.penReport(1) == "Unconfirmed", "1017 unlocated is reported as unconfirmed")
    check(vague.penOnlyFault && !now.penOnlyFault, "override limited to pen faults")
    check(!Device("S:00908080800210112C110004EC2080041;").penOnlyFault, "no override, cover open")
  }
  static func geometry() throws {
    struct Case {
      let paper: String, dpi: Int, gray: Int, duplex: String, pages: Int
      var name: String { "\(paper) \(dpi) dpi gray=\(gray) \(duplex) \(pages) p" }
    }
    var cases = [Case]()
    for paper in ["A4", "Letter"] {
      for duplex in ["none", "long", "short"] {
        for dpi in [300, 600] {
          for gray in [2, 0] {
            cases.append(Case(paper: paper, dpi: dpi, gray: gray, duplex: duplex, pages: 2))
          }
        }
        for n in [1, 3, 4, 5] {
          cases.append(Case(paper: paper, dpi: 300, gray: 2, duplex: duplex, pages: n))
        }
      }
    }
    var results = [String?](repeating: nil, count: cases.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: cases.count) { i in
      let c = cases[i]
      let size = papers[c.paper]!
      var o = HplipOptions()
      o.dpi = c.dpi
      o.gray = c.gray
      o.duplex = c.duplex
      var issue: String?
      do {
        let job = try Hplip.checked(pdf(size, c.pages), o, pages: c.pages).1
        for (n, p) in job.pages.enumerated() {
          if n >= c.pages {
            if p.inked != 0 { issue = "padding page has ink" }
            continue
          }
          if let e = deviation(p.image, size, turned: c.duplex == "long" && n % 2 == 1) {
            issue = "page \(n + 1): " + e
          }
        }
      } catch { issue = error.localizedDescription }
      lock.lock()
      results[i] = issue
      lock.unlock()
    }
    for (c, r) in zip(cases, results) { check(r == nil, c.name + (r.map { " · " + $0 } ?? "")) }
  }
  static func content() throws {
    let a4 = papers["A4"]!
    var o = HplipOptions()
    // First and last printable rows, and nothing between them.
    for (duplex, top, bottom) in [("none", 9.0, 36.0), ("long", 36.0, 36.0)] {
      o.duplex = duplex
      let lines = pdf(a4, 1) { c, _ in
        c.fill(CGRect(x: 100, y: a4.height - top - 2, width: 300, height: 2))
        c.fill(CGRect(x: 100, y: bottom, width: 300, height: 2))
      }
      let p = try Hplip.checked(lines, o, pages: 1).1.pages[0]
      let firstRow = p.top * 300 + Double(p.first ?? -999)
      let lastRow = p.top * 300 + Double(p.last ?? -999)
      check(abs(firstRow - top / 72 * 300) <= 3, "\(duplex): first printable row (\(firstRow))")
      check(
        abs(lastRow - (a4.height - bottom) / 72 * 300) <= 4, "\(duplex): last printable row (\(lastRow))")
      check(p.inked < 300 / 72 * 300 * 40, "\(duplex): blank rows stay blank")
    }
    o.duplex = "long"
    let blank = try Hplip.checked(pdf(a4, 2, blank: [0, 1]), o, pages: 2).1
    check(blank.pages.count == 2 && blank.pages.allSatisfy { $0.inked == 0 }, "blank sheet")
    let front = try Hplip.checked(pdf(a4, 2, blank: [0]), o, pages: 2).1
    check(front.pages[0].inked == 0 && front.pages[1].inked > 0, "blank front, printed back")
    o.duplex = "none"
    let red = pdf(a4, 1) { c, _ in
      c.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
      c.fill(CGRect(x: 100, y: 300, width: 200, height: 200))
    }
    for (gray, neutral) in [(0, false), (1, true), (2, true)] {
      o.gray = gray
      let p = try Hplip.checked(red, o, pages: 1).1.pages[0]
      check(p.inked > 100000 && (p.chroma == 0) == neutral, "gray=\(gray): red area, neutral=\(neutral)")
    }
    for dpi in [300, 600] {
      o.dpi = dpi
      o.gray = 0
      var g = Fixed(s: 7)
      let noise = pdf(a4, 1) { c, _ in
        for y in 0..<90 {
          for x in 0..<90 {
            c.setFillColor(
              red: .random(in: 0...1, using: &g), green: .random(in: 0...1, using: &g),
              blue: .random(in: 0...1, using: &g), alpha: 1)
            c.fill(CGRect(x: 150 + Double(x) * 1.3, y: 200 + Double(y) * 1.7, width: 1.3, height: 1.7))
          }
        }
      }
      let p = try Hplip.checked(noise, o, pages: 1).1.pages[0]
      check(p.inked > 10000 && p.chroma > 10000, "Mode 10 colour noise at \(dpi) dpi")
    }
    let wide = PDFDocument(data: pdf(a4, 1) { c, _ in c.fill(CGRect(x: 5, y: 5, width: 40, height: 40)) })!
    check(Hplip.clipped(wide, duplex: true) == [0], "content outside the printable area is found")
    let fitted = PDFDocument(data: try Hplip.fitted(wide, duplex: true))!
    check(Hplip.clipped(fitted, duplex: true).isEmpty, "fit moves it inside")
    let sheet = try Hplip.checked(Hplip.duplexSheet(), HplipOptions(), pages: 2).1
    check(sheet.pages.count == 2 && sheet.duplexIssues.isEmpty, "01/02 test sheet: 2 sides, 1 sheet")
    check(
      Hplip.clipped(PDFDocument(data: try Hplip.duplexSheet())!, duplex: true).isEmpty,
      "01/02 test sheet fits the printable area")
  }
  static func damage() throws {
    let good = try Hplip.make(pdf(papers["A4"]!, 2), HplipOptions())
    var cut = good
    cut.removeLast(min(4000, good.count / 2))
    check((try? PCLJob(cut)) == nil, "truncated job rejected")
    var g = Fixed(s: 42)
    var rejected = 0
    let start = Date()
    for _ in 0..<150 {
      var bad = good
      for _ in 0..<3 { bad[Int.random(in: 0..<bad.count, using: &g)] = UInt8.random(in: 0...255, using: &g) }
      if (try? PCLJob(bad)) == nil { rejected += 1 }
    }
    let time = Date().timeIntervalSince(start)
    check(time < 60, String(format: "150 damaged jobs: no crash, %d rejected, %.1f s", rejected, time))
    let head = "\u{1b}%-12345X@PJL ENTER LANGUAGE=PCL3GUI\n"
    let crd: [UInt8] = [6, 31, 0, 2, 1, 44, 1, 44, 9, 0, 1, 1, 1, 44, 1, 44, 10, 1, 32, 1]
    let bomb =
      Data((head + "\u{1b}*g20W").utf8) + Data(crd)
      + Data("\u{1b}*r2329S\u{1b}*r1A\u{1b}*b99999999999Y\u{c}\u{1b}E".utf8)
    check((try? PCLJob(bomb, preview: true)) == nil, "endless page rejected")
    check((try? PCLJob(Data(repeating: 27, count: 5000))) == nil, "garbage rejected")
  }
  static func gutenprint() throws {
    // Control bytes in Gutenprint's order, without raster. Tests/Main.swift checks real jobs.
    for (n, issues) in [(1, 3), (2, 2)] {
      let head = "\u{1b}*g8W\u{2}\u{1}\u{1},\u{1},\0\u{2}\u{1b}*r2395S\u{1b}*r1A\u{1b}*rC"
      let j = try PCLJob(
        Data(
          ("\u{1b}E\u{1b}&l26A\u{1b}&l\(n)S\u{1b}&l-2H" + head + "\u{c}\u{1b}&a2G\u{1b}&l-2H" + head
            + "\u{1b}&l0H\u{1b}E").utf8))
      check(j.language == "PCL3" && j.bidiSide, "Gutenprint \(n)S is plain PCL3")
      check(j.duplexIssues.count == issues, "Gutenprint \(n)S: \(j.duplexIssues)")
    }
  }
}
