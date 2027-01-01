// Adapted from HPLIP base/{maint,pml,device,status}.py and prnt/pcl.py
// (c) Copyright 2003-2015 HP Development Company, L.P. GPL-2.0-or-later
import Foundation

let queueName = "HP_DESKJET_980C"
func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }
enum Service: Int, CaseIterable {
  case clean = 100
  case prime = 200
  case wipe = 300
  case align = 1100
  var title: String {
    t(
      ["Clean 1", "Deep clean 2", "Maximum clean 3", "Align cartridges"][
        Self.allCases.firstIndex(of: self)!])
  }
  var packet: Data {
    let oid: [UInt8] = self == .align ? [1, 1, 5, 2] : [1, 4, 1, 5, 1, 1]
    // HPLIP 3.26.6 Python 3 uses >i (four bytes).
    let payload =
      Data("PML ".utf8)
      + Data(
        [4, 0, UInt8(oid.count)] + oid + [4, 4, 0, 0, UInt8(rawValue >> 8), UInt8(rawValue & 255)])
    let reset = "\u{1b}E"
    let uel = "\u{1b}%-12345X"
    let lang = "@PJL ENTER LANGUAGE=PCL3GUI\n"
    let start = self == .align ? uel : reset + uel + "@PJL JOB NAME=\"unnamed\"\n"
    let end = self == .align ? reset + uel : reset + "@PJL EOJ\n" + reset + uel
    return Data((start + lang + reset + "\u{1b}&b\(payload.count)W").utf8) + payload
      + Data(end.utf8)
  }
}
struct Device {
  var fields = [String: String](), code: Int?,
    pens = [Int: (level: Int, health: Int, trigger: Int)]()
  var coverOpen = false
  var raw: String
  init(_ input: String) {
    raw = input
    for field in input.split(separator: ";") {
      let v = field.split(separator: ":", maxSplits: 1)
      if v.count == 2 { fields[String(v[0])] = String(v[1]) }
    }
    guard let s = fields["S"], s.allSatisfy({ $0.isHexDigit }) else { return }
    let a = s.compactMap { $0.hexDigitValue }
    guard a.count > 1, a[1] < 5 else { return }
    coverOpen = a.count > 2 && a[2] & 9 == 9
    let n = [16, 16, 16, 18, 22][a[1]]
    guard a.count > n else { return }
    code = 1000 + a[n - 2] * 16 + (a[n - 2] == 3 ? 0 : a[n - 1])
    guard a[1] != 2, a.count >= n + 1 + 8 * a[n] else { return }
    for i in 0..<a[n] {
      let p = n + 1 + i * 8
      let v = a[p..<p + 8].reduce(0) { $0 * 16 + $1 }
      if v >> 30 == 3 { pens[(v >> 24) & 63] = (v & 255, (v >> 14) & 3, (v >> 16) & 7) }
    }
  }
  var penError: Bool { [1017, 1032, 1047, 1048].contains(code ?? -1) }
  var fault: Bool {
    penError
      || [1006, 1009, 1013, 1014, 1015, 1016, 1018, 1023, 1026, 1030, 1036, 1037, 1058].contains(
        code ?? -1)
  }
  var status: String {
    guard let c = code else { return t("No device status") }
    return "\(c) · "
      + t(
        [
          1000: "Idle", 1001: "Busy", 1002: "Printing", 1006: "I/O stalled", 1007: "Drying",
          1008: "Pen change", 1009: "Load paper", 1014: "Paper jam", 1015: "Carriage stalled",
          1016: "Feed stalled", 1017: "Cartridge error", 1023: "Paper size mismatch",
          1026: "Out of ink", 1018: "Hardware error", 1032: "Latch", 1047: "Wrong cartridge",
          1048: "Missing pen", 1044: "Cleaning", 1045: "Checking", 1046: "Power save",
          1030: "Duplex missing", 1058: "Duplex missing",
        ][c] ?? "Device status") + (coverOpen ? " · " + t("Cover open") : "")
  }
  func matches(_ uri: String) -> Bool {
    guard fields["MDL"] == "DESKJET 980C", let serial = fields["SN"], !serial.isEmpty,
      uri.hasPrefix("usb://")
    else { return false }
    return URLComponents(string: uri)?.queryItems?.contains(where: {
      $0.name == "serial" && $0.value == serial
    }) == true
  }
}
struct Driver {
  var keys = [String](), names = [String: String](), values = [String: [String]](),
    defaults = [String: String](), labels = [String: String](), areas = [String: [Double]](),
    sizes = [String: [Double]](), name = ""
  init() {
    guard
      let data = try? String(
        contentsOfFile: "/etc/cups/ppd/" + queueName + ".ppd", encoding: .isoLatin1)
    else { return }
    for line in data.components(separatedBy: "\n") where line.hasPrefix("*") {
      let pair = line.dropFirst().split(separator: ":", maxSplits: 1)
      guard pair.count == 2 else { continue }
      let key = String(pair[0])
      let value = String(pair[1]).trimmingCharacters(in: CharacterSet(charactersIn: " \t\"\r"))
      if key == "NickName" { name = value }
      if key.hasPrefix("Default") { defaults[String(key.dropFirst(7))] = value }
      let bits = key.split(separator: " ", maxSplits: 1)
      guard bits.count == 2 else { continue }
      let k = String(bits[0])
      let fields = bits[1].split(separator: "/", maxSplits: 1)
      let v = String(fields.first ?? "")
      let label = String(fields.last ?? "")
      if k == "OpenUI" && v != "*PageRegion" {
        let id = String(v.dropFirst())
        keys.append(id)
        names[id] = label
      }
      if k == "PaperDimension" { sizes[v] = value.split(separator: " ").compactMap { Double($0) } }
      if k == "ImageableArea" { areas[v] = value.split(separator: " ").compactMap { Double($0) } }
      if names[k] != nil {
        values[k, default: []].append(v)
        labels[k + v] = label
      }
    }
  }
  func valid(_ opts: [String: String]) -> [String: String] {
    opts.filter { values[$0.key]?.contains($0.value) == true }
  }
}
let driver = Driver()
let presets = [
  "Economy", "Documents", "Black text", "Colour", "High quality", "Photos", "Nozzle check",
  "Anti-Banding", "Custom", "HP 45 · Anti-Banding BW",
]
struct Settings: Codable, Equatable {
  var options = [String: String](), landscape = false, auto = true, fit = true, reverse = false,
    scale = 100.0, margin = 0.0, photo = 0, nup = 1, weight = 80, feed = 0, icc = ""
  // Optional so that profiles saved by earlier versions still load.
  /// 1 = HPLIP PCL3GUI, otherwise Gutenprint.
  var engine: Int?, photoW: Double?, photoH: Double?
  /// Test sheets show the cartridges as they are, without the saved colour setting.
  var raw: Bool?
  var native: Bool { engine == 1 }
  func get(_ k: String) -> String { options[k] ?? driver.defaults[k] ?? "" }
  mutating func preset(_ i: Int) {
    let page = get("PageSize")
    var p = [
      "PageSize": page,
      "StpQuality": [
        "Draft", "Standard", "High", "Standard", "High", "High", "High", "High", "Standard", "High",
      ][i], "ColorModel": (i == 2 || i == 9) ? "Gray" : "RGB",
      "StpImageType": i == 2 ? "Text" : i == 5 ? "Photo" : "TextGraphics",
      "MediaType": i == 5 ? "Glossy" : "Plain", "Resolution": "301x300dpi", "Duplex": "None",
      "StpiShrinkOutput": "Crop",
    ]
    if i == 7 || i == 9 {
      p["StpDitherAlgorithm"] = "EvenTone"
      p["StpColorPrecision"] = "Best"
    }
    options = driver.valid(p)
    icc = ""
    engine = nil
    raw = nil
  }
}

extension Device {
  var paperFault: Bool { [1009, 1014, 1016, 1023].contains(code ?? -1) }
}
struct Recovery {
  var count = 0
  var attempted = false
  mutating func shouldResume(enabled: Bool, state: String, reason: String, empty: Bool, idle: Bool)
    -> Bool
  {
    if state == "3" || state == "4" { attempted = false }
    let failure = [
      "unable to send data to printer", "unable to send data to the printer",
      "не удается отправить данные на принтер", "не удаётся отправить данные на принтер",
      "не вдається надіслати дані на принтер", "daten konnten nicht an den drucker gesendet werden",
    ].contains { reason.lowercased().contains($0) }
    guard enabled, !attempted, state == "5", failure, empty, idle else {
      count = 0
      return false
    }
    count += 1
    if count < 2 { return false }
    attempted = true
    return true
  }
}
