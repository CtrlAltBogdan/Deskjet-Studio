import Foundation
import PDFKit

struct Ink {
  var dots = [0, 0, 0, 0]
  var dpi = 0
  var pixels = 0
  var blank: Bool { dots.allSatisfy { $0 == 0 } }
  var fraction: [Double] { dots.map { Double($0) / Double(max(1, pixels)) } }
  /// Coarse picture of the first page: one pixel per 8 x 8 dots, all planes together.
  var thumb = [Int](), columns = 0
  func image() -> CGImage? {
    guard columns > 0, !thumb.isEmpty else { return nil }
    let gray = thumb.map { UInt8(255 - min(255, $0 * 255 / 64)) }
    guard let p = CGDataProvider(data: Data(gray) as CFData) else { return nil }
    return CGImage(
      width: columns, height: gray.count / columns, bitsPerComponent: 8, bitsPerPixel: 8,
      bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)
  }
  /// `each` receives plane, row, byte column and the number of dots in that byte.
  static func decode(_ data: Data, picture: Bool = false, each: ((Int, Int, Int, Int) -> Void)? = nil) throws -> Ink {
    let bad = Failure("Unknown raster")
    guard let start = data.range(of: Data("\u{1b}*r1A".utf8)), start.lowerBound < 1024 else {
      throw bad
    }
    let header = String(decoding: data.prefix(start.lowerBound), as: UTF8.self)
    guard header.contains("\u{1b}*b2M") else { throw bad }
    // Duplex jobs describe the raster with a descriptor: format 2, plane count, then
    // horizontal dpi, vertical dpi and levels for every plane.
    var described: (planes: Int, dpi: Int)?
    if let mark = header.range(of: "\u{1b}\\*g[0-9]+W", options: .regularExpression),
      let at = data.range(of: Data(header[mark].utf8))?.upperBound,
      let size = Int(header[mark].dropFirst(3).dropLast())
    {
      let d = [UInt8](data[at..<min(at + size, start.lowerBound)])
      guard d.count == size, size >= 8, d[0] == 2, size == 2 + 6 * Int(d[1]) else { throw bad }
      let parts = (0..<Int(d[1])).map { Array(d[(2 + 6 * $0)..<(8 + 6 * $0)]) }
      guard [1, 4].contains(parts.count), parts.allSatisfy({ $0 == parts[0] }),
        parts[0][0...1] == parts[0][2...3], parts[0][4] == 0, parts[0][5] == 2
      else { throw bad }
      described = (parts.count, Int(parts[0][0]) * 256 + Int(parts[0][1]))
    }
    let planes = described?.planes ?? (header.contains("\u{1b}*r-4U") ? 4 : 1)
    func integer(_ mark: String, _ terminator: Character) throws -> Int {
      for part in header.components(separatedBy: mark).dropFirst() {
        let digits = part.prefix(while: { $0.isNumber })
        if part.dropFirst(digits.count).first == terminator, let n = Int(digits), n > 0, n < 100000
        {
          return n
        }
      }
      throw bad
    }
    let width = try integer("\u{1b}*r", "S")
    let height = try integer("\u{1b}*r", "T")
    var ink = Ink()
    ink.pixels = width * height
    ink.dpi = try described?.dpi ?? integer("\u{1b}*t", "R")
    if picture && width <= 10000 && height <= 17000 {
      ink.columns = (width + 7) / 8
      ink.thumb = Array(repeating: 0, count: ink.columns * (height / 8 + 1))
    }
    func plot(_ column: Int, _ row: Int, _ bits: Int) {
      let i = row / 8 * ink.columns + column
      if column < ink.columns && i < ink.thumb.count { ink.thumb[i] += bits }
    }
    var pos = start.upperBound
    var plane = 0
    var rows = 0
    let bytes = [UInt8](data)
    while pos + 4 <= bytes.count {
      guard bytes[pos] == 27, bytes[pos + 1] == 42 else { throw bad }
      if bytes[pos + 2] == 114 && bytes[pos + 3] == 67 {
        guard plane == 0, rows <= height + 1 else { throw bad }
        return ink
      }
      guard bytes[pos + 2] == 98 else { throw bad }
      pos += 3
      var count = 0
      while pos < bytes.count && (48...57).contains(bytes[pos]) {
        count = count * 10 + Int(bytes[pos]) - 48
        pos += 1
        if count > 1_000_000 { throw bad }
      }
      guard pos < bytes.count else { throw bad }
      let op = bytes[pos]
      pos += 1
      if op == 89 && plane == 0 {
        rows += count
        continue
      }
      guard op == (plane == planes - 1 ? 87 : 86), pos + count <= bytes.count else { throw bad }
      let end = pos + count
      var decoded = 0
      while pos < end {
        let code = Int(bytes[pos])
        pos += 1
        if code < 128 {
          let n = code + 1
          guard pos + n <= end else { throw bad }
          for j in pos..<(pos + n) {
            let bits = bytes[j].nonzeroBitCount
            ink.dots[plane] += bits
            if picture { plot(decoded + j - pos, rows, bits) }
            each?(plane, rows, decoded + j - pos, bits)
          }
          pos += n
          decoded += n
        } else if code > 128 {
          guard pos < end else { throw bad }
          let bits = bytes[pos].nonzeroBitCount
          ink.dots[plane] += (257 - code) * bits
          if picture && bits > 0 { for j in 0..<(257 - code) { plot(decoded + j, rows, bits) } }
          if let each, bits > 0 { for j in 0..<(257 - code) { each(plane, rows, decoded + j, bits) } }
          pos += 1
          decoded += 257 - code
        }
      }
      guard decoded <= (width + 7) / 8 else { throw bad }
      plane = (plane + 1) % planes
      if plane == 0 { rows += 1 }
    }
    throw bad
  }
  static func filter(_ pdf: Data, _ prefs: Settings) throws -> Ink {
    try decode(pcl(pdf, prefs))
  }
  static func pcl(_ pdf: Data, _ prefs: Settings) throws -> Data {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 448])
    defer { try? FileManager.default.removeItem(at: dir) }
    let input = dir.appendingPathComponent("page.pdf")
    try pdf.write(to: input)
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/cupsfilter")
    var args = [
      "-p", "/etc/cups/ppd/" + queueName + ".ppd", "-m", "printer/" + queueName, "-e", "-o",
      "print-scaling=none", "-o", "number-up=1",
    ]
    for (key, value) in prefs.output { args += ["-o", key + "=" + value] }
    proc.arguments = args + [input.path]
    proc.standardError = FileHandle.nullDevice
    proc.standardOutput = pipe
    try proc.run()
    let raster = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else { throw Failure("Check PPD") }
    return raster
  }
}
func bandPeriod(_ values: [Double]) -> Int? {
  guard values.count >= 18 else { return nil }
  let mean = values.reduce(0, +) / Double(values.count)
  let a = values.map { $0 - mean }
  let energy = a.reduce(0) { $0 + $1 * $1 }
  guard energy > Double(values.count) * 16 else { return nil }
  var best = 0.48
  var period: Int?
  for lag in 2...(values.count / 3) {
    var corr = 0.0
    var half = 0.0
    for i in lag..<a.count {
      corr += a[i] * a[i - lag]
      half += a[i] * a[i - lag / 2]
    }
    if corr / energy > best && half / energy < 0.25 {
      best = corr / energy
      period = lag
    }
  }
  return period
}
