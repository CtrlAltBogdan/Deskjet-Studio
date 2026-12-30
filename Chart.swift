import AppKit
import PDFKit

// The frame bounds define a 500 x 650 coordinate system shared by the scanner.
func chart(_ black: Bool = false) throws -> PDFDocument {
  try makePDF(520, 670) { c in
    c.beginPDFPage(nil)
    c.translateBy(x: 10, y: 10)
    func fill(
      _ x: Double, _ top: Double, _ w: Double, _ h: Double, _ color: Int = 3, _ amount: Double = 1
    ) {
      var ink = [CGFloat](repeating: 0, count: 4)
      ink[color] = amount
      c.setFillColor(cyan: ink[0], magenta: ink[1], yellow: ink[2], black: ink[3], alpha: 1)
      c.fill(CGRect(x: x, y: 650 - top - h, width: w, height: h))
    }
    fill(0, 0, 500, 1)
    fill(0, 649, 500, 1)
    fill(0, 0, 1, 650)
    fill(499, 0, 1, 650)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    func label(_ text: String, _ x: Double, _ y: Double) {
      (text as NSString).draw(
        at: NSPoint(x: x, y: 650 - y),
        withAttributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium),
          .foregroundColor: NSColor.black,
        ])
    }
    label("980C    /    " + (black ? "K" : "C M Y K") + "    /    01     ↑", 20, 29)
    for i in 0..<4 {
      let top = 45 + Double(i) * 140
      let k = black ? 3 : i
      label(black ? "K" : ["C", "M", "Y", "K"][i], 12, top + 20)
      fill(32, top, 270, 72, k)
      for j in 0..<32 {
        fill(318, top + Double(j) * 2.2, 68, 0.65, k)
        fill(400 + Double(j) * 2.4, top, 0.65, 70, k)
      }
      var ramp: [CGFloat] = [0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
      ramp[5 + k] = 1
      if let gradient = CGGradient(
        colorSpace: CGColorSpaceCreateDeviceCMYK(), colorComponents: ramp, locations: [0, 1],
        count: 2)
      {
        c.saveGState()
        c.clip(to: CGRect(x: 32, y: 650 - top - 112, width: 445, height: 30))
        c.drawLinearGradient(
          gradient, start: CGPoint(x: 32, y: 0), end: CGPoint(x: 477, y: 0), options: [])
        c.restoreGState()
      }
    }
    for i in 0..<4 {
      let x = 70 + Double(i) * 120
      fill(x - 1, 610, 2, 15)
      fill(x - 1, 625, 2, 15, black ? 3 : i)
      fill(x - 28, 624, 28, 2)
      fill(x, 624, 28, 2, black ? 3 : i)
    }
    NSGraphicsContext.restoreGraphicsState()
    c.endPDFPage()
  }
}
struct Sample {
  var image: CGImage
  var box = CGRect(x: 0, y: 0, width: 1, height: 1)
  init(_ cg: CGImage) { image = cg }
  var crop: CGImage {
    image.cropping(
      to: CGRect(
        x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
        width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)))
      ?? image
  }
  func analyze() -> String {
    let w = 1000
    let h = 1300
    var buf = [UInt8](repeating: 255, count: w * h * 4)
    return buf.withUnsafeMutableBytes { raw in
      guard
        let c = CGContext(
          data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return "—" }
      c.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
      let pix = raw.bindMemory(to: UInt8.self)
      func strength(_ x: Int, _ y: Int, _ k: Int) -> Double {
        let p = (y * w + x) * 4
        let r = Double(pix[p])
        let g = Double(pix[p + 1])
        let b = Double(pix[p + 2])
        switch k {
        case 0: return (g + b) / 2 - r
        case 1: return (r + b) / 2 - g
        case 2: return (r + g) / 2 - b
        default: return 255 - (r + g + b) / 3
        }
      }
      func spread(_ a: [Double], _ avg: Double) -> Double {
        sqrt(a.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(a.count))
      }
      var lines = [String]()
      var weak = false
      var bands = false
      var shift = false
      for i in 0..<4 {
        let y0 = 110 + i * 280
        var xs = [Double](repeating: 0, count: 500)
        var ys = [Double](repeating: 0, count: 104)
        for y in 0..<104 {
          for x in 0..<500 {
            let v = strength(x + 84, y + y0, i)
            xs[x] += v / 104
            ys[y] += v / 500
          }
        }
        let avg = ys.reduce(0, +) / 104
        let hor = spread(ys, avg)
        let vert = spread(xs, avg)
        var notes = [String]()
        if avg < 22 {
          notes.append(t("Weak or missing"))
          weak = true
        } else {
          let uniformity = max(0, 100 * (1 - max(hor, vert) / avg))
          notes.append(t("Evenness") + String(format: " %.1f%%", uniformity))
          if let lag = bandPeriod(ys) { notes.append(t("Period") + " \(lag) px / 1300") }
          if hor > 9 {
            notes.append(t("Horizontal bands"))
            bands = true
          }
          if vert > 9 {
            notes.append(t("Vertical bands"))
            bands = true
          }
          if i < 3 {
            let x0 = 140 + i * 240
            func center(_ y: Int, _ k: Int, _ horizontal: Bool) -> Double? {
              var sum = 0.0
              var total = 0.0
              for j in -16...16 {
                for a in -6...6 {
                  let v = max(
                    0,
                    (horizontal ? strength(x0 + j, y + a, k) : strength(x0 + y + a, 1250 + j, k))
                      - 30)
                  sum += v * Double(j)
                  total += v
                }
              }
              return total > 1200 ? sum / total : nil
            }
            if let u = center(1234, 3, true), let v = center(1266, i, true),
              let l = center(-30, 3, false), let r = center(30, i, false)
            {
              if abs(u - v) > 3 || abs(l - r) > 3 {
                notes.append(t("Possible offset"))
                shift = true
              }
            } else {
              notes.append(t("Check crosses"))
            }
          }
        }
        lines.append(
          ["C", "M", "Y", "K"][i] + String(format: "   %.0f   σH %.1f   σV %.1f   ", avg, hor, vert)
            + notes.joined(separator: ", "))
      }
      if weak || bands { lines.append(t("Check nozzles")) }
      if bands { lines.append(t("Try profile")) }
      if shift { lines.append(t("Align cartridges")) }
      return lines.joined(separator: "\n")
    }
  }
}

// Short single-channel target. The two solid areas share the same feed coordinates.
func blackTarget() throws -> PDFDocument {
  try makePDF(595, 842) { c in
    c.beginPDFPage(nil)
    func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ gray: Double = 0) {
      c.setFillColor(gray: gray, alpha: 1)
      c.fill(CGRect(x: x, y: y, width: w, height: h))
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    ("HP 45     /     K     •     100%                  80%             60%" as NSString).draw(
      at: CGPoint(x: 38, y: 794),
      withAttributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.black,
      ])
    NSGraphicsContext.restoreGraphicsState()
    bar(38, 712, 230, 70)
    bar(278, 712, 134, 70, 0.2)
    bar(422, 712, 134, 70, 0.4)
    for i in 0..<18 {
      bar(38, 663 + Double(i) * 2, 245, 0.55)
      bar(296 + Double(i) * 14, 663, 0.55, 36)
    }
    for i in 0..<10 { bar(38 + Double(i) * 52, 634, 50, 17, Double(i) / 10) }
    c.endPDFPage()
  }
}

func myTarget() throws -> PDFDocument {
  try makePDF(595, 842) { c in
    c.beginPDFPage(nil)
    for row in 0...1 {
      for index in 0..<4 {
        let x = 40 + Double(index) * 130
        let y = 748 - Double(row) * 65
        let amount = 1 - Double(index) * 0.20
        c.setFillColor(
          cyan: 0, magenta: row == 0 ? amount : 0, yellow: row == 1 ? amount : 0, black: 0, alpha: 1
        )
        c.fill(CGRect(x: x, y: y, width: 110, height: 27))
        for i in 0..<7 { c.fill(CGRect(x: x, y: y - 3 - Double(i) * 2, width: 110, height: 0.8)) }
      }
    }
    c.endPDFPage()
  }
}
