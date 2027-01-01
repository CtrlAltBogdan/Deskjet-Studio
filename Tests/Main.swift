import CoreImage
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

@main struct Test {
  static func main() throws {
    Library.folder = URL(fileURLWithPath: ".")
    Store.folder = FileManager.default.temporaryDirectory.appendingPathComponent("deskjet-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: Store.folder) }
    if CommandLine.arguments.contains("letters") { return try writing() }
    if let i = CommandLine.arguments.firstIndex(of: "colour") { return try colours(CommandLine.arguments[i + 1]) }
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
    let shown = try Ink.decode(try Ink.pcl(try single(letter.0, 0), p), picture: true)
    precondition(shown.dots == bw.dots && shown.thumb.reduce(0, +) == bw.dots.reduce(0, +))
    precondition(shown.image() != nil)
    // Duplex jobs carry a raster descriptor instead of *t and *r-4U.
    // Gutenprint leaves duplex out of one-page jobs, so two pages are needed.
    let pair = PDFDocument(data: try single(letter.0, 0))!
    pair.insert(pair.page(at: 0)!.copy() as! PDFPage, at: 1)
    precondition(pair.pageCount == 2)
    for (color, quality) in [("Gray", "Standard"), ("RGB", "Standard"), ("Gray", "High")] {
      var plain = p
      plain.options["ColorModel"] = color
      plain.options["StpQuality"] = quality
      plain.options["Duplex"] = "None"
      let one = try Ink.filter(try single(letter.0, 0), plain)
      let simplex = try PCLJob(try Ink.pcl(pair.dataRepresentation()!, plain))
      precondition(simplex.pages.count == 2 && simplex.duplexIssues == ["Duplex not requested"])
      for (mode, command) in [("DuplexNoTumble", "\u{1b}&l1S"), ("DuplexTumble", "\u{1b}&l2S")] {
        var both = plain
        both.options["Duplex"] = mode
        let raw = try Ink.pcl(pair.dataRepresentation()!, both)
        precondition(raw.range(of: Data(command.utf8)) != nil)
        let side = try Ink.decode(raw, picture: true)
        precondition(side.dots == one.dots && side.dpi == one.dpi && side.image() != nil)
        let job = try PCLJob(raw)
        precondition(job.language == "PCL3" && job.bidiSide && job.ended && job.pages.count == 2)
        precondition(job.pages.allSatisfy { $0.duplex == (mode == "DuplexTumble" ? 2 : 1) })
        precondition(job.pages.allSatisfy { $0.dpi == side.dpi && $0.width > 2000 })
        print("Duplex raster", color, quality, side.dpi, "dpi")
      }
    }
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
    // Letters: overflow moves on, the signature follows, nothing is lost.
    for style in Paper.styles.indices {
      var long = Paper(pages: [Paper.letter(style)])
      let short = try long.pdf().1
      precondition(short.isEmpty)
      let body = long.pages[0].firstIndex { $0.role == 3 }!
      let words = (1...1500).map { "w\($0)" }
      long.pages[0][body].text = words.joined(separator: " ")
      let over = try long.pdf().1
      precondition(!over.isEmpty)
      let blocks = long.pages[0].count
      long.flow(0)
      long.numbered = true
      let after = try long.pdf().1
      precondition(after.isEmpty)
      let text = long.pages.compactMap { $0.first { $0.role == 3 }?.text }.joined(separator: " ")
      precondition(text.split(whereSeparator: \.isWhitespace).map(String.init) == words)
      precondition(long.pages.count > 1)
      precondition(long.pages.flatMap { $0 }.count == blocks + long.pages.count - 1)
      print("Letter", style, long.pages.count, "pages")
    }
    // Drafts and profiles of 0.10.0 have none of the new keys.
    let old = #"{"pages":[[]],"marks":false}"#
    precondition((try? JSONDecoder().decode(Paper.self, from: Data(old.utf8))) != nil)
    var profile = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]
    for k in ["engine", "photoW", "photoH"] { profile[k] = nil }
    let restoredProfile = try JSONDecoder().decode(
      Settings.self, from: JSONSerialization.data(withJSONObject: profile))
    precondition(!restoredProfile.native)
    // The printable area follows the chosen driver.
    p = Settings()
    p.options["PageSize"] = "A4"
    p.engine = 1
    p.options["Duplex"] = "DuplexNoTumble"
    precondition(printable(p)![1] == 36 && abs(printable(p)![3] - 806) < 1)
    p.photo = 5
    p.photoW = 254
    p.photoH = 254
    let dpi = resolution(image, p)!
    precondition(dpi > 0)
    // Envelopes: address inside the face, portrait sheet, true size.
    for kind in Envelope.kinds {
      var e = Envelope()
      e.media = kind
      e.to = .parse("Name\nStreet 1\n00000 City")
      e.from = .parse("Sender\nStreet 2")
      for flip in [false, true] {
        e.flip = flip
        let page = try e.pdf().page(at: 0)!.bounds(for: .mediaBox).size
        precondition(abs(page.width - driver.sizes[kind]![0]) < 1 && page.height > page.width)
        var s = Settings()
        s.options = ["PageSize": kind, "ColorModel": "Gray", "MediaType": "Plain"]
        s.fit = false
        s.auto = false
        var source = Source(chart: try e.pdf())
        source.fixed = true
        let ink = try Ink.filter(try layout([source], s).dataRepresentation()!, s)
        precondition(ink.dots[0] > 0)
      }
      let sheet = try e.outline().page(at: 0)!.bounds(for: .mediaBox).size
      precondition(sheet.width == 595)
      print("Envelope", kind)
    }
    // A photographed chart: tilted frame on a desk, light falling off to the right.
    let flat = Sample(render(try chart(), 1040, 1340))
    let tilted = tilt(flat.image)
    let fixedPhoto = Sample(tilted).straightened()
    precondition(fixedPhoto != nil)
    let report = fixedPhoto!.analyze()
    print("Straightened photo:\n" + report)
    precondition(!report.contains("Weak or missing"))
    precondition(flat.unevenness()! < 3)
    precondition(Sample(shade(flat.image)).unevenness()! > 15)
    print("PASS")
  }
}

func canvas(_ w: Int, _ h: Int) -> CGContext {
  CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}
func render(_ doc: PDFDocument, _ w: Int, _ h: Int) -> CGImage {
  let c = canvas(w, h)
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: w, height: h))
  let page = doc.page(at: 0)!.pageRef!
  // Crop to the 500 x 650 frame at (10, 10), as the scanner expects.
  c.scaleBy(x: Double(w) / 500, y: Double(h) / 650)
  c.translateBy(x: -10, y: -10)
  c.drawPDFPage(page)
  return c.makeImage()!
}
func tilt(_ im: CGImage) -> CGImage {
  let w = CGFloat(im.width)
  let h = CGFloat(im.height)
  let desk = CIImage(color: CIColor(red: 0.45, green: 0.36, blue: 0.3)).cropped(
    to: CGRect(x: 0, y: 0, width: w * 1.4, height: h * 1.4))
  let warped = CIImage(cgImage: im).applyingFilter(
    "CIPerspectiveTransform",
    parameters: [
      "inputTopLeft": CIVector(x: w * 0.25, y: h * 1.22),
      "inputTopRight": CIVector(x: w * 1.16, y: h * 1.17),
      "inputBottomLeft": CIVector(x: w * 0.14, y: h * 0.12),
      "inputBottomRight": CIVector(x: w * 1.26, y: h * 0.17),
    ])
  let out = warped.composited(over: desk)
  return CIContext().createCGImage(out, from: desk.extent)!
}
func shade(_ im: CGImage) -> CGImage {
  let c = canvas(im.width, im.height)
  let box = CGRect(x: 0, y: 0, width: im.width, height: im.height)
  c.draw(im, in: box)
  let g = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceGray(),
    colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.4)] as CFArray, locations: [0, 1])!
  c.drawLinearGradient(
    g, start: .zero, end: CGPoint(x: im.width, y: 0), options: [])
  return c.makeImage()!
}
