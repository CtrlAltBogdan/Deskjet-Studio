import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

@main struct Test {
  static func main() throws {
    let dev = Device("S:00808080800010002C110004EC2080041;")
    precondition(dev.code == 1000 && dev.pens[1]?.level == 78 && dev.pens[2]?.level == 65)
    precondition(Device("S:008080808000100E0;").code == 1014)
    precondition(Device("S:00;").code == nil)
    precondition(Device("S:00808080800210112C110004EC2080041;").penError)
    print(driver.name, driver.keys.count)
    precondition(driver.sizes["A4"] == [595, 842])
    let ids = try selection(7, "1,3-6", 1, true)
    precondition(ids == [5, 3, 1])
    precondition((try? selection(7, "3-1", 0, false)) == nil)
    for op in Service.allCases {
      try op.packet.write(to: URL(fileURLWithPath: "Tests/\(op.rawValue).prn"))
    }
    let original = try chart()
    let source = Source(chart: original)
    var p = Settings()
    p.options["PageSize"] = "A4"
    p.preset(7)
    print(p.options)
    let doc = try layout([source], p)
    precondition(doc.pageCount == 1)
    try doc.dataRepresentation()!.write(to: URL(fileURLWithPath: "Tests/Chart.pdf"))
    p.nup = 2
    let double = try layout([source, source, source], p)
    precondition(double.pageCount == 2)
    let part = try single(double, 1)
    precondition(PDFDocument(data: part)?.pageCount == 1)
    let c = CGContext(
      data: nil, width: 1040, height: 1340, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 1040, height: 1340))
    c.scaleBy(x: 2, y: 2)
    c.drawPDFPage(original.page(at: 0)!.pageRef!)
    func analyze() -> String {
      Sample(c.makeImage()!.cropping(to: CGRect(x: 20, y: 20, width: 1000, height: 1300))!)
        .analyze()
    }
    let result = analyze()
    print(result)
    precondition(!result.contains("Weak"))
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(CGRect(x: 40, y: 535, width: 280, height: 90))
    c.fill(CGRect(x: 43, y: 450, width: 270, height: 6))
    let bad = analyze()
    print(bad)
    precondition(bad.contains("Weak") && bad.contains("Horizontal"))
    c.fill(CGRect(x: 150, y: 260, width: 10, height: 100))
    precondition(analyze().contains("Vertical"))
    let file = URL(fileURLWithPath: "Tests/image.png")
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
      .write(to: file)
    let image = try Source(file)
    let pdf = try Source(URL(fileURLWithPath: "Clean.pdf"))
    let text = try Source(URL(fileURLWithPath: "NOTICE.txt"))
    let combined = try layout([image, pdf, text], p)
    precondition(combined.pageCount >= 2)
    p.icc = "/System/Library/ColorSync/Profiles/Display P3.icc"
    let photo = try layout([image], p)
    precondition(photo.pageCount == 1)
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(CGRect(x: 192, y: 18, width: 16, height: 15))
    c.setFillColor(cyan: 0, magenta: 1, yellow: 0, black: 0, alpha: 1)
    c.fill(CGRect(x: 203, y: 20, width: 2, height: 13))
    precondition(analyze().contains("Possible offset"))
    p.preset(9)
    precondition(
      p.get("ColorModel") == "Gray" && p.get("StpQuality") == "High"
        && p.get("StpDitherAlgorithm") == "EvenTone")
    var recovery = Recovery()
    func attempt(
      _ empty: Bool, _ idle: Bool, _ state: String = "5",
      _ msg: String = "Не удается отправить данные на принтер"
    ) -> Bool {
      recovery.shouldResume(enabled: true, state: state, reason: msg, empty: empty, idle: idle)
    }
    precondition(
      !attempt(false, true) && !attempt(true, false) && !attempt(true, true, "5", "paused"))
    precondition(
      !attempt(true, true) && attempt(true, true) && !attempt(true, true) && !attempt(true, true))
    precondition(Device("S:008080808000100E0;").paperFault)
    var a = Adjustments()
    a.turns = 1
    let rotated = try image.edited(a)
    precondition(
      rotated.image!.width == image.image!.height && rotated.image!.height == image.image!.width)
    a.ratio = 1
    a.zoom = 2
    a.x = 1
    a.y = 0
    a.mirror = true
    a.saturation = 0
    let cut = try rotated.edited(a)
    precondition(abs(cut.image!.width - cut.image!.height) <= 1)
    let restored = try cut.edited(Adjustments())
    precondition(restored.image === image.image)
    p.icc = ""
    let printPhoto = try layout([cut], p)
    precondition(printPhoto.pageCount == 1)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for type in Formats.outputs {
      let path = folder.appendingPathComponent("test." + type.preferredFilenameExtension!)
      try Formats.data(image.image!, type: type).write(to: path)
      let loaded = try Source(path)
      precondition(loaded.image!.width == image.image!.width)
      let printed = try layout([loaded], p)
      precondition(printed.pageCount == 1)
      print("Round trip", type.identifier)
    }
    for type in [UTType.tiff, .gif] {
      let path = folder.appendingPathComponent("frames." + type.preferredFilenameExtension!)
      let dest = CGImageDestinationCreateWithURL(
        path as CFURL, type.identifier as CFString, 2, nil)!
      CGImageDestinationAddImage(dest, image.image!, nil)
      CGImageDestinationAddImage(dest, image.image!, nil)
      precondition(CGImageDestinationFinalize(dest))
      let frame = try Source(path, frame: 1)
      precondition(frame.frameIndex == 1 && frame.frameCount == 2)
      precondition((try? Source(path, frame: 2)) == nil)
    }
    let exif = folder.appendingPathComponent("orientation.jpg")
    let jpg = CGImageDestinationCreateWithURL(
      exif as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(jpg, image.image!, [kCGImagePropertyOrientation: 6] as CFDictionary)
    precondition(CGImageDestinationFinalize(jpg))
    let fixed = try Source(exif)
    precondition(fixed.image!.width == image.image!.height)
    var paper = Paper(pages: [Paper.letter()])
    let letter = try paper.pdf()
    precondition(letter.1.isEmpty && letter.0.pageCount == 1)
    paper.pages[0][0].text = String(repeating: "Overflow ", count: 500)
    let clipped = try paper.pdf()
    precondition(!clipped.1.isEmpty)
    paper.pack(
      Array(repeating: try Formats.data(image.image!, type: .png), count: 3), width: 100,
      height: 150)
    precondition(paper.pages.count == 4)
    let archive = try JSONEncoder().encode(paper)
    let restoredPaper = try JSONDecoder().decode(Paper.self, from: archive)
    precondition(restoredPaper == paper)
    precondition(bandPeriod((0..<104).map { $0 % 8 == 0 ? 44.0 : 160.0 }) == 8)
    precondition(bandPeriod(Array(repeating: 34.0, count: 104)) == nil)
    precondition((try? Ink.decode(Data([0]))) == nil)
    for name in ["K", "MY", "High", "Standard"] {
      if let data = try? Data(contentsOf: URL(fileURLWithPath: "Tests/" + name + ".pcl")) {
        let ink = try Ink.decode(data)
        print(name, ink.dots)
        if name == "MY" {
          precondition(ink.dots[0] == 0 && ink.dots[1] == 0 && ink.dots[2] > 0 && ink.dots[3] > 0)
        }
      }
    }
    p.preset(9)
    let bw = try Ink.filter(try single(letter.0, 0), p)
    precondition(bw.dots[0] > 0 && bw.dots[1...].allSatisfy { $0 == 0 })
    let tile = try poster(image.image!, cols: 2, rows: 3)
    precondition(tile.pageCount == 6)
    for k in 0..<4 {
      p = Settings()
      p.options["PageSize"] = "A4"
      p.preset(k == 3 ? 9 : 3)
      if k < 3 {
        for j in 0..<4 where j != k {
          p.options["Stp" + ["Cyan", "Magenta", "Yellow", "Black"][j] + "Density"] = "0"
        }
      }
      let sw = try layout([Source(chart: swatch(k))], p)
      let result = try Ink.filter(try single(sw, 0), p)
      print("Plane", k, result.dots)
      precondition(result.dots[(k + 1) % 4] > 0 && result.dots.filter { $0 > 0 }.count == 1)
    }
    print("PASS")
  }
}
