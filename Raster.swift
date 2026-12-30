import Foundation
import PDFKit

struct Ink {
  var dots = [0, 0, 0, 0]
  var dpi = 0
  var pixels = 0
  var blank: Bool { dots.allSatisfy { $0 == 0 } }
  var fraction: [Double] { dots.map { Double($0) / Double(max(1, pixels)) } }
  static func decode(_ data: Data) throws -> Ink {
    let bad = Failure("Unknown raster")
    guard let start = data.range(of: Data("\u{1b}*r1A".utf8)), start.lowerBound < 1024 else {
      throw bad
    }
    let header = String(decoding: data.prefix(start.lowerBound), as: UTF8.self)
    guard header.contains("\u{1b}*b2M") else { throw bad }
    let planes = header.contains("\u{1b}*r-4U") ? 4 : 1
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
    ink.dpi = try integer("\u{1b}*t", "R")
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
          for j in pos..<(pos + n) { ink.dots[plane] += bytes[j].nonzeroBitCount }
          pos += n
          decoded += n
        } else if code > 128 {
          guard pos < end else { throw bad }
          ink.dots[plane] += (257 - code) * bytes[pos].nonzeroBitCount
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
    for (key, value) in driver.valid(prefs.options) { args += ["-o", key + "=" + value] }
    proc.arguments = args + [input.path]
    proc.standardError = FileHandle.nullDevice
    proc.standardOutput = pipe
    try proc.run()
    let raster = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else { throw Failure("Check PPD") }
    return try decode(raster)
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
