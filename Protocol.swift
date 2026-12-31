// Deskjet Studio, GPL-2.0-or-later
// IEEE 1284 status fields: HPLIP base/status.py. Mode 9/10: prnt/hpcups/Mode{9,10}.cpp.
import CoreGraphics
import Foundation

struct StatusField: Identifiable, Equatable {
  let id: String, raw: String, value: String
  var known = true
}
extension Device {
  private var nibbles: [Int] { (fields["S"] ?? "").compactMap { $0.hexDigitValue } }
  /// nil when the device did not report a usable S field.
  var duplexer: Bool? {
    let a = nibbles
    guard code != nil, a.count > 4 else { return nil }
    return a[4] & 0xC != 0
  }
  var decoded: [StatusField] {
    let a = nibbles
    guard let code, a.count > 16 else { return [] }
    func hex(_ i: Int) -> String { String(a[i], radix: 16, uppercase: true) }
    func sensor(_ i: Int, _ on: String, _ off: String) -> String {
      a[i] & 0xC == 0 ? t("Not present") : t(a[i] & 1 == 1 ? on : off)
    }
    var out = [
      StatusField(id: "Status revision", raw: hex(1), value: "S:0\(a[1])"),
      StatusField(id: "Top cover", raw: hex(2), value: sensor(2, "Cover open", "Closed")),
      StatusField(id: "Supply door", raw: hex(3), value: sensor(3, "Cover open", "Closed")),
      StatusField(id: "Duplexer", raw: hex(4), value: sensor(4, "Cover open", "Installed")),
      StatusField(id: "Photo tray", raw: hex(5), value: sensor(5, "Engaged", "Installed")),
      StatusField(id: "Tray 1", raw: hex(6), value: sensor(6, "Installed", "Installed")),
      StatusField(id: "Tray 2", raw: hex(7), value: sensor(7, "Installed", "Installed")),
      StatusField(id: "Media path", raw: hex(8), value: sensor(8, "Installed", "Installed")),
      StatusField(id: "Status code", raw: String(code - 1000, radix: 16), value: status),
    ]
    let end = [16, 16, 16, 18, 22][a[1]] - 2
    out.append(
      StatusField(
        id: "Flags", raw: a[9..<end].map { String($0, radix: 16) }.joined(), value: t("Undocumented"),
        known: false))
    for i in pens.keys.sorted() {
      out.append(StatusField(id: penName(i), raw: "\(pens[i]!.level)", value: penReport(i)))
    }
    for key in ["CMD", "P", "J", "Z", "VSTATUS"] {
      if let v = fields[key] {
        let known = key == "CMD"
        out.append(
          StatusField(id: key, raw: v, value: known ? v : t("Undocumented"), known: known))
      }
    }
    return out
  }
  func penName(_ i: Int) -> String { i == 1 ? "HP 45" : i == 2 ? "HP 78" : "Pen \(i)" }
  /// Only what the printer reported. An unlocated 1017 stays unlocated.
  func penReport(_ i: Int) -> String {
    guard let p = pens[i] else { return t("Missing pen") }
    if p.health == 1 { return t("Check installation") }
    if p.health == 2 { return t("Wrong cartridge") }
    if p.health == 3 { return t("Failed") }
    if penError { return t("Unconfirmed") }
    return p.trigger >= 5 ? t("Low ink") : "OK"
  }
  var suspects: [Int] { [1, 2].filter { pens[$0] == nil || pens[$0]!.health != 0 } }
  /// The other pen, when exactly one is reported bad or missing.
  var survivor: Int? { code == nil || suspects.count != 1 ? nil : 3 - suspects[0] }
  /// Cover closed, paper path fine, and the only complaint is about a pen or ink.
  var penOnlyFault: Bool {
    guard let code else { return false }
    return [1017, 1026, 1047, 1048].contains(code) && !coverOpen
  }
  var masked: String {
    raw.replacingOccurrences(of: "(SN|SERN):[^;]*", with: "$1:***", options: .regularExpression)
  }
}

struct PCLCommand: Equatable {
  let offset: Int, name: String, payload: [UInt8]
  var text: String {
    payload.isEmpty
      ? name
      : name + " ["
        + payload.prefix(26).map { String(format: "%02x", $0) }.joined(separator: " ") + "]"
  }
}
struct PCLPage {
  var width = 0, dpi = 0, startRow = 0, rows = 0, inked = 0, duplex = 0, blackOnly = false
  var bytes = 0, topOffset = 0, decoded = false, image: CGImage?
  /// `sent` counts transmitted rows, `first`/`last` are inked rows, `top` is in inches.
  var paper = 0, chroma = 0, tint = 0, sent = 0, first: Int?, last: Int?, top = 0.0
  /// ESC&l#A codes used by the HPLIP PPD, physical inches.
  static let sheets = [26: CGSize(width: 210 / 25.4, height: 297 / 25.4), 2: CGSize(width: 8.5, height: 11)]
}
struct PCLError: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = "PCL: " + s }
}
struct PCLJob {
  var commands = [PCLCommand](), pages = [PCLPage](), language = "PCL3", ended = false, size = 0
  var bidiSide = false

  /// Reasons why this job cannot drive the DJ9xxVIP duplexer the way HP's drivers do.
  var duplexIssues: [String] {
    var out = [String]()
    if !pages.contains(where: { $0.duplex > 0 }) { return ["Duplex not requested"] }
    if language != "PCL3GUI" { out.append("Issue language") }
    if pages.contains(where: { $0.duplex == 1 }) { out.append("Issue 1S") }
    if bidiSide { out.append("Issue a2G") }
    if pages.contains(where: { $0.duplex == 0 }) { out.append("Issue page S") }
    if pages.count % 2 == 1 { out.append("Issue odd") }
    if !ended { out.append("Issue end") }
    return out
  }
  init(_ data: Data, preview: Bool = false) throws {
    let b = [UInt8](data)
    size = b.count
    var i = 0
    var page: PCLPage?
    var next = PCLPage()
    var canvas: RowDecoder?
    var twoPart = false
    var sticky = 0
    func add(_ offset: Int, _ name: String, _ payload: ArraySlice<UInt8> = []) {
      if commands.count < 20000 {
        commands.append(PCLCommand(offset: offset, name: name, payload: Array(payload.prefix(64))))
      }
    }
    func finish() {
      if var p = page {
        if let c = canvas {
          p.inked = c.inked
          p.chroma = c.chroma
          p.tint = c.tint
          p.sent = c.row
          p.first = c.first
          p.last = c.last
          if let sheet = PCLPage.sheets[p.paper], p.dpi > 0 {
            // HPLIP PPD: HPMechOffset 70 mil, left margin 18 pt.
            p.top = Double(p.topOffset) / Double(p.dpi) + 0.07
            p.image = c.image(sheet: sheet, left: 0.25, top: p.top, dpi: p.dpi)
          }
        }
        pages.append(p)
      }
      page = nil
      canvas = nil
    }
    guard b.count <= 96 << 20 else { throw PCLError("file is larger than 96 MB") }
    let deadline = Date().addingTimeInterval(60)
    while i < b.count {
      if pages.count > 400 { throw PCLError("more than 400 pages") }
      if Date() > deadline { throw PCLError("analysis took longer than 60 s") }
      let at = i
      if b[i] != 27 {
        while i < b.count && b[i] != 27 { i += 1 }
        let run = b[at..<i]
        let text = String(decoding: run, as: UTF8.self)
        if run.contains(12) {
          add(at, "FF")
          finish()
        } else if text.contains("@PJL") {
          add(at, "PJL")
          if let r = text.range(of: "ENTER LANGUAGE=") {
            language = String(text[r.upperBound...].prefix { $0.isLetter || $0.isNumber })
          }
        }
        continue
      }
      guard i + 1 < b.count else { throw PCLError("truncated escape") }
      if b[i + 1] == 69 {
        add(at, "ESC E")
        ended = page == nil && !pages.isEmpty
        if page != nil { throw PCLError("reset inside a page") }
        // Gutenprint simplex emits a second ESC E before each page: reset the header state.
        next = PCLPage()
        sticky = 0
        i += 2
        continue
      }
      if b.count - i >= 9, b[(i + 1)..<(i + 9)].elementsEqual("%-12345X".utf8) {
        add(at, "UEL")
        i += 9
        continue
      }
      var prefix = "ESC "
      i += 1
      guard [37, 38, 40, 41, 42].contains(b[i]) else { throw PCLError("unknown escape at \(at)") }
      prefix.append(Character(UnicodeScalar(b[i])))
      i += 1
      if i < b.count, (97...122).contains(b[i]) {
        prefix.append(Character(UnicodeScalar(b[i])))
        i += 1
      }
      var more = true
      while more {
        let from = i
        while i < b.count, [43, 45, 46].contains(b[i]) || (48...57).contains(b[i]) { i += 1 }
        guard i < b.count, i - from < 12, (64...126).contains(b[i]) else {
          throw PCLError("bad parameter at \(at)")
        }
        let digits = String(decoding: b[from..<i], as: UTF8.self)
        let n = Int(digits) ?? 0
        let final = Character(UnicodeScalar(b[i]))
        more = (97...122).contains(b[i])
        i += 1
        let key = prefix.dropFirst(4) + final.uppercased()
        var payload = b[0..<0]
        if final == "W" || final == "w" || (key == "*bV") {
          guard n >= 0, i + n <= b.count else { throw PCLError("payload overruns at \(at)") }
          payload = b[i..<(i + n)]
          i += n
        }
        switch key {
        case "&lS":
          next.duplex = n
          sticky = n
        case "&aG": bidiSide = true
        case "&lH":
          // Gutenprint ejects the last page with ESC&l0H instead of a form feed.
          if n == 0 && language != "PCL3GUI" && page != nil { finish() }
        case "&lA": next.paper = n
        case "*tR": next.dpi = n
        case "*rS": next.width = n
        case "*pY": if page != nil { page!.topOffset = n } else { next.topOffset = n }
        case "*oW": if payload.elementsEqual([11, 1, 0, 0, 2]) { next.blackOnly = true }
        case "*gW":
          let p = Array(payload)
          twoPart = p.count == 20 && p[0] == 6 && p[3] == 2
          if p.count >= 6 {
            next.dpi = p[0] == 6 ? Int(p[4]) << 8 | Int(p[5]) : Int(p[2]) << 8 | Int(p[3])
          }
        case "*rA":
          guard page == nil else { throw PCLError("nested page") }
          if next.duplex == 0 && language != "PCL3GUI" { next.duplex = sticky }
          page = next
          next = PCLPage()
          if twoPart, page!.width > 0, page!.width <= 5200, [300, 600].contains(page!.dpi) {
            page!.decoded = true
            canvas = RowDecoder(width: page!.width, dpi: page!.dpi, preview: preview)
          }
        case "*bY":
          page?.rows += n
          try canvas?.skip(n)
        case "*bV":
          page?.bytes += n
          try canvas?.black(payload)
        case "*bW":
          guard page != nil else { throw PCLError("raster outside a page") }
          page!.rows += 1
          page!.bytes += n
          try canvas?.colour(payload)
        default: break
        }
        if !key.hasPrefix("*b") { add(at, prefix + digits + final.uppercased(), payload) }
      }
    }
    if page != nil { throw PCLError("page has no form feed") }
  }
}
/// Independent decoder for the K (Mode 9) and RGB (Mode 10) rows of PCL3GUI.
final class RowDecoder {
  let width: Int, preview: Bool, step: Int, limit: Int
  var seed: [UInt32], k: [UInt8], inked = 0, thumb = [UInt8](), row = 0
  /// Pixels of the RGB plane whose channels differ: must be zero in both gray modes.
  var chroma = 0, tint = 0, first: Int?, last: Int?
  static let white: UInt32 = 0xFFFFFE
  init(width: Int, dpi: Int, preview: Bool) {
    self.width = width
    self.preview = preview
    step = max(1, dpi / 75)
    // No sheet of this printer is longer than 14 in.
    limit = 14 * max(dpi, 75)
    seed = Array(repeating: Self.white, count: width)
    k = Array(repeating: 0, count: (width + 7) / 8)
  }
  func skip(_ n: Int) throws {
    guard n >= 0, row + n <= limit else { throw PCLError("page longer than 14 in") }
    for i in 0..<width { seed[i] = Self.white }
    for i in k.indices { k[i] = 0 }
    for _ in 0..<n { emit(blank: true) }
  }
  func emit(blank: Bool) {
    if !blank {
      let before = inked
      for i in 0..<width {
        let p = seed[i]
        if p != Self.white {
          inked += 1
          let r = p >> 16 & 255
          let g = p >> 8 & 255
          let b = p & 255
          let spread = Int(max(r, g, b) - min(r, g, b))
          if spread > tint { tint = spread }
          // Mode 10 stores blue in steps of 2 and small deltas: neutral pixels measured up to 3 apart.
          if spread > 4 { chroma += 1 }
        } else if k[i >> 3] & (0x80 >> UInt8(i & 7)) != 0 {
          inked += 1
        }
      }
      if inked > before {
        if first == nil { first = row }
        last = row
      }
    }
    if preview && row % step == 0 {
      for x in stride(from: 0, to: width - step + 1, by: step) {
        if blank {
          thumb.append(255)
          continue
        }
        var sum = 0
        for j in x..<(x + step) {
          let p = seed[j]
          sum +=
            k[j >> 3] & (0x80 >> UInt8(j & 7)) != 0
            ? 0 : Int((p >> 16 & 255) * 3 + (p >> 8 & 255) * 6 + (p & 255)) / 10
        }
        thumb.append(UInt8(min(255, sum / step)))
      }
    }
    row += 1
  }
  func black(_ d: ArraySlice<UInt8>) throws {
    var i = d.startIndex
    var x = 0
    func byte() throws -> Int {
      guard i < d.endIndex else { throw PCLError("Mode 9 underrun") }
      defer { i += 1 }
      return Int(d[i])
    }
    func extend(_ base: Int) throws -> Int {
      var total = base
      while true {
        let v = try byte()
        total += v
        if v != 255 { return total }
      }
    }
    while i < d.endIndex {
      let c = try byte()
      let rle = c & 0x80 != 0
      var off = rle ? c >> 5 & 3 : c >> 3 & 15
      var count = rle ? c & 31 : c & 7
      if off == (rle ? 3 : 15) { off = try extend(off) }
      if count == (rle ? 31 : 7) { count = try extend(count) }
      count += rle ? 2 : 1
      x += off
      guard x + count <= k.count else { throw PCLError("Mode 9 overrun") }
      if rle {
        let v = UInt8(try byte())
        for j in x..<(x + count) { k[j] = v }
      } else {
        for j in x..<(x + count) { k[j] = UInt8(try byte()) }
      }
      x += count
    }
  }
  func colour(_ d: ArraySlice<UInt8>) throws {
    var i = d.startIndex
    var x = 0
    var cached = Self.white
    func byte() throws -> Int {
      guard i < d.endIndex else { throw PCLError("Mode 10 underrun") }
      defer { i += 1 }
      return Int(d[i])
    }
    func extend(_ base: Int) throws -> Int {
      var total = base
      while true {
        let v = try byte()
        total += v
        if v != 255 { return total }
      }
    }
    func pixel(_ at: Int) throws -> UInt32 {
      let a = try byte()
      let b = try byte()
      if a & 0x80 != 0 {
        let v = a << 8 | b
        func signed(_ n: Int) -> Int { n & 16 != 0 ? n - 32 : n }
        let s = seed[at]
        let r = Int(s >> 16 & 255) + signed(v >> 10 & 31)
        let g = Int(s >> 8 & 255) + signed(v >> 5 & 31)
        let bl = Int(s & 255) + signed(v & 31) * 2
        guard (0...255).contains(r), (0...255).contains(g), (0...255).contains(bl) else {
          throw PCLError("Mode 10 delta range")
        }
        return UInt32(r << 16 | g << 8 | bl) & Self.white
      }
      let c = try byte()
      return UInt32((a << 16 | b << 8 | c) << 1) & Self.white
    }
    while i < d.endIndex {
      let c = try byte()
      let rle = c & 0x80 != 0
      let source = c >> 5 & 3
      var off = c >> 3 & 3
      var count = c & 7
      if off == 3 { off = try extend(3) }
      x += off
      guard x < width else { throw PCLError("Mode 10 overrun") }
      func origin() throws -> UInt32 {
        switch source {
        case 1:
          guard x > 0 else { throw PCLError("Mode 10 west") }
          return seed[x - 1]
        case 2:
          guard x + 1 < width else { throw PCLError("Mode 10 north-east") }
          return seed[x + 1]
        case 3: return cached
        default:
          cached = try pixel(x)
          return cached
        }
      }
      if rle {
        let value = try origin()
        if count == 7 { count = try extend(7) }
        count += 2
        guard x + count <= width else { throw PCLError("Mode 10 overrun") }
        for j in x..<(x + count) { seed[j] = value }
        x += count
      } else {
        // Literal: the first pixel may come from a neighbour, the rest are coded.
        var total = count + 1
        var done = 0
        var open = count == 7
        while done < total {
          guard x < width else { throw PCLError("Mode 10 overrun") }
          seed[x] = done == 0 ? try origin() : try pixel(x)
          x += 1
          done += 1
          if open && done >= 8 && (done - 8) % 255 == 0 {
            let v = try byte()
            total += v
            if v < 255 { open = false }
          }
        }
      }
    }
    emit(blank: false)
  }
  /// Puts the transmitted rows back on the physical sheet. hpcups omits trailing blank rows,
  /// so the raster alone has neither the height nor the margins of the page.
  func image(sheet: CGSize, left: Double, top: Double, dpi: Int) -> CGImage? {
    let w = width / step
    let sw = Int(sheet.width * Double(dpi)) / step
    let sh = Int(sheet.height * Double(dpi)) / step
    let x0 = Int((left * Double(dpi) / Double(step)).rounded())
    let y0 = Int((top * Double(dpi) / Double(step)).rounded())
    guard preview, w > 0, sw > 0, sh > 0, x0 >= 0, y0 >= 0 else { return nil }
    var out = [UInt8](repeating: 255, count: sw * sh)
    for y in 0..<(thumb.count / w) where y + y0 < sh {
      for x in 0..<min(w, sw - x0) { out[(y + y0) * sw + x + x0] = thumb[y * w + x] }
    }
    guard let p = CGDataProvider(data: Data(out) as CFData) else { return nil }
    return CGImage(
      width: sw, height: sh, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: sw,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p,
      decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
