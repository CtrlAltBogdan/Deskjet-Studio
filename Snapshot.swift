// Deskjet Studio, GPL-2.0-or-later
import CoreImage
import PDFKit
import Vision

/// Plane projection from sheet points to photo pixels.
struct Projection {
  var h: [Double]
  /// Pairs of sheet point and photo pixel. Needs four or more.
  init?(_ pairs: [(CGPoint, CGPoint)], _ weights: [Double]? = nil) {
    guard pairs.count >= 4 else { return nil }
    // Scaled to about 1, otherwise the system is badly conditioned.
    let s = 842.0
    let g = max(1, pairs.map { max(abs($0.1.x), abs($0.1.y)) }.max() ?? 1)
    var rows = [[Double]]()
    var values = [Double]()
    var w = [Double]()
    for (i, (a, b)) in pairs.enumerated() {
      let (x, y, u, v) = (a.x / s, a.y / s, b.x / g, b.y / g)
      rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
      rows.append([0, 0, 0, x, y, 1, -v * x, -v * y])
      values += [u, v]
      w += [weights?[i] ?? 1, weights?[i] ?? 1]
    }
    guard let r = fit(rows, values, w) else { return nil }
    h = [r[0] * g / s, r[1] * g / s, r[2] * g, r[3] * g / s, r[4] * g / s, r[5] * g, r[6] / s, r[7] / s]
  }
  func callAsFunction(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
    let d = h[6] * x + h[7] * y + 1
    return ((h[0] * x + h[1] * y + h[2]) / d, (h[3] * x + h[4] * y + h[5]) / d)
  }
}
/// One grey layer used for finding the sheet.
struct Layer {
  let w: Int, h: Int
  var p: [Float]
  func at(_ x: Double, _ y: Double) -> Float {
    guard x >= 0, y >= 0, x < Double(w - 1), y < Double(h - 1) else { return 0.5 }
    let i = Int(x)
    let j = Int(y)
    let a = Float(x - Double(i))
    let b = Float(y - Double(j))
    let k = j * w + i
    return (p[k] * (1 - a) + p[k + 1] * a) * (1 - b) + (p[k + w] * (1 - a) + p[k + w + 1] * a) * b
  }
  func half() -> Layer {
    var out = Layer(w: w / 2, h: h / 2, p: [Float](repeating: 0, count: (w / 2) * (h / 2)))
    for y in 0..<out.h {
      for x in 0..<out.w {
        let k = 2 * y * w + 2 * x
        out.p[y * out.w + x] = (p[k] + p[k + 1] + p[k + w] + p[k + w + 1]) / 4
      }
    }
    return out
  }
}
/// Photo of the colour sheet, turned into colours of its patches.
struct Snapshot {
  /// Patch colours relative to the bare paper around them, linear light.
  let light: [V3]
  /// The sheet cut out of the photo.
  let flat: CGImage
  /// Agreement with the original, 1 is perfect. Brightest paper over darkest paper. Share of overexposed paper.
  let match: Double, shade: Double, burnt: Double
  var notes: [String] {
    var n = [String]()
    if shade > 1.7 { n.append("Photo shade") }
    if burnt > 0.25 { n.append("Photo burnt") }
    if match < 0.75 { n.append("Photo soft") }
    return n
  }
  private static let wide = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
  /// Linear pixels, top row first.
  private static func pixels(_ cg: CGImage, _ w: Int, _ h: Int) -> [Float]? {
    var out = [Float](repeating: 0, count: w * h * 4)
    let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    let ok = out.withUnsafeMutableBytes { raw -> Bool in
      guard
        let c = CGContext(
          data: raw.baseAddress, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16, space: wide, bitmapInfo: info)
      else { return false }
      c.interpolationQuality = .high
      c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    return ok ? out : nil
  }
  /// Darkest channel: every ink is dark there, bare paper is bright.
  private static func layer(_ px: [Float], _ w: Int, _ h: Int) -> Layer {
    Layer(w: w, h: h, p: (0..<(w * h)).map { sqrt(max(0, min(px[$0 * 4], px[$0 * 4 + 1], px[$0 * 4 + 2]))) })
  }
  private static let reference: Layer? = {
    guard let doc = try? ColourSheet.draw(""), let page = doc.page(at: 0) else { return nil }
    let image = page.thumbnail(of: CGSize(width: 595, height: 842), for: .mediaBox)
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), let px = pixels(cg, 595, 842)
    else { return nil }
    return withExtendedLifetime(doc) { layer(px, 595, 842) }
  }()
  /// Agreement of a block of the sheet with the photo, moved by dx and dy.
  private static func agree(_ a: Layer, _ b: Layer, _ x0: Int, _ y0: Int, _ n: Int, _ dx: Int, _ dy: Int) -> Float {
    guard x0 + dx >= 0, y0 + dy >= 0, x0 + dx + n <= b.w, y0 + dy + n <= b.h else { return -1 }
    var (sa, sb, aa, bb, ab) = (Float(0), Float(0), Float(0), Float(0), Float(0))
    for y in 0..<n {
      let i = (y0 + y) * a.w + x0
      let j = (y0 + dy + y) * b.w + x0 + dx
      for x in 0..<n {
        let u = a.p[i + x]
        let v = b.p[j + x]
        sa += u
        sb += v
        aa += u * u
        bb += v * v
        ab += u * v
      }
    }
    let m = Float(n * n)
    let va = aa - sa * sa / m
    let vb = bb - sb * sb / m
    guard va > 0.002 * m, vb > 0.0002 * m else { return -1 }
    return (ab - sa * sb / m) / sqrt(va * vb)
  }
  private static func warp(_ photo: Layer, _ p: Projection, _ w: Int, _ h: Int, _ step: Double) -> Layer {
    var out = Layer(w: w, h: h, p: [Float](repeating: 0, count: w * h))
    for y in 0..<h {
      for x in 0..<w {
        let q = p((Double(x) + 0.5) * step, (Double(y) + 0.5) * step)
        out.p[y * w + x] = photo.at(q.x - 0.5, q.y - 0.5)
      }
    }
    return out
  }
  /// Moves blocks of the sheet over the photo and corrects the projection.
  private static func refine(
    _ ref: Layer, _ photo: Layer, _ start: Projection, step: Double, block n: Int, reach: Int
  ) -> (Projection, Double)? {
    let view = warp(photo, start, ref.w, ref.h, step)
    var pairs = [(CGPoint, CGPoint)]()
    var weights = [Double]()
    var total = 0.0
    var count = 0.0
    for y in stride(from: 0, through: ref.h - n, by: n / 2) {
      for x in stride(from: 0, through: ref.w - n, by: n / 2) {
        var best = (score: Float(-1), dx: 0, dy: 0)
        for dy in -reach...reach {
          for dx in -reach...reach {
            let s = agree(ref, view, x, y, n, dx, dy)
            if s > best.score { best = (s, dx, dy) }
          }
        }
        guard best.score > -1 else { continue }
        count += 1
        total += Double(max(0, best.score))
        // A match on the border of the search area is not a match.
        guard best.score > 0.45, abs(best.dx) < reach, abs(best.dy) < reach else { continue }
        // Peak between pixels.
        func peak(_ a: Float, _ b: Float, _ c: Float) -> Double {
          let d = a - 2 * b + c
          return a > -1 && c > -1 && d < -1e-6 ? Double(min(0.5, max(-0.5, (a - c) / (2 * d)))) : 0
        }
        let fx = peak(
          agree(ref, view, x, y, n, best.dx - 1, best.dy), best.score, agree(ref, view, x, y, n, best.dx + 1, best.dy))
        let fy = peak(
          agree(ref, view, x, y, n, best.dx, best.dy - 1), best.score, agree(ref, view, x, y, n, best.dx, best.dy + 1))
        let c = CGPoint(x: (Double(x) + Double(n) / 2) * step, y: (Double(y) + Double(n) / 2) * step)
        let q = start(c.x + (Double(best.dx) + fx) * step, c.y + (Double(best.dy) + fy) * step)
        pairs.append((c, CGPoint(x: q.x, y: q.y)))
        weights.append(Double(best.score * best.score))
      }
    }
    guard count > 0, pairs.count >= 6, var p = Projection(pairs, weights) else { return nil }
    for _ in 0..<4 {
      let miss = pairs.map { a, b -> Double in
        let q = p(a.x, a.y)
        return hypot(q.x - b.x, q.y - b.y)
      }
      let middle = max(0.3, miss.sorted()[miss.count / 2])
      let w = zip(weights, miss).map { $0 / (1 + pow($1 / (2 * middle), 4)) }
      guard let next = Projection(pairs, w) else { break }
      p = next
    }
    return (p, total / count)
  }
  private static func corners(_ cg: CGImage) -> [[CGPoint]] {
    var out = [[CGPoint]]()
    let paper = VNDetectDocumentSegmentationRequest()
    let boxes = VNDetectRectanglesRequest()
    boxes.minimumConfidence = 0.3
    boxes.minimumSize = 0.3
    boxes.minimumAspectRatio = 0.5
    boxes.maximumAspectRatio = 1
    boxes.maximumObservations = 4
    for r in [paper, boxes] as [VNRequest] { try? VNImageRequestHandler(cgImage: cg).perform([r]) }
    for r in (paper.results ?? []) + (boxes.results ?? []) {
      let quad = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]
      out.append(quad.map { CGPoint(x: $0.x, y: 1 - $0.y) })
    }
    out.append([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)])
    return out
  }
  init(_ cg: CGImage) throws {
    guard let ref = Self.reference, cg.width > 500, cg.height > 500 else { throw Failure("Photo small") }
    let scale = min(1, 3000 / Double(max(cg.width, cg.height)))
    let w = Int(Double(cg.width) * scale)
    let h = Int(Double(cg.height) * scale)
    guard let px = Self.pixels(cg, w, h) else { throw Failure("Cannot open file") }
    // Layers with about 1, 1/2 and 1/4 pixel per point.
    var fine = Self.layer(px, w, h)
    var zoom = 1.0
    while max(fine.w, fine.h) > 1900 {
      fine = fine.half()
      zoom *= 2
    }
    let middle = fine.half()
    let coarse = middle.half()
    let refMiddle = ref.half()
    let refCoarse = refMiddle.half()
    let sheet = [CGPoint(x: 0, y: 0), CGPoint(x: 595, y: 0), CGPoint(x: 595, y: 842), CGPoint(x: 0, y: 842)]
    func scaled(_ p: Projection, _ f: Double) -> Projection {
      var q = p
      for i in 0..<6 { q.h[i] *= f }
      return q
    }
    var best: (Projection, Double)?
    for quad in Self.corners(cg) {
      for turn in 0..<4 {
        let pairs = (0..<4).map { i -> (CGPoint, CGPoint) in
          let c = quad[(i + turn) % 4]
          return (sheet[i], CGPoint(x: c.x * Double(coarse.w), y: c.y * Double(coarse.h)))
        }
        guard var p = Projection(pairs) else { continue }
        var score = 0.0
        for _ in 0..<3 {
          guard let (q, s) = Self.refine(refCoarse, coarse, p, step: 4, block: 24, reach: 9) else { break }
          (p, score) = (q, s)
        }
        if score > best?.1 ?? 0 { best = (p, score) }
      }
      if best?.1 ?? 0 > 0.8 { break }
    }
    guard var (p, score) = best, score > 0.4 else { throw Failure("Photo no sheet") }
    p = scaled(p, 2)
    for _ in 0..<2 { if let r = Self.refine(refMiddle, middle, p, step: 2, block: 32, reach: 5) { (p, score) = r } }
    p = scaled(p, 2)
    for _ in 0..<2 { if let r = Self.refine(ref, fine, p, step: 1, block: 48, reach: 4) { (p, score) = r } }
    guard score > 0.55 else { throw Failure("Photo no sheet") }
    match = score
    p = scaled(p, zoom)

    // Mean light in a box of the sheet, sampled four times per point.
    func mean(_ box: CGRect) -> V3? {
      var sum = V3()
      var n = 0.0
      let nx = max(4, Int(box.width * 4))
      let ny = max(4, Int(box.height * 4))
      for j in 0..<ny {
        for i in 0..<nx {
          let q = p(box.minX + (Double(i) + 0.5) * box.width / Double(nx), box.minY + (Double(j) + 0.5) * box.height / Double(ny))
          let x = Int(q.x)
          let y = Int(q.y)
          guard x >= 0, y >= 0, x < w, y < h else { return nil }
          let k = (y * w + x) * 4
          sum += V3(Double(px[k]), Double(px[k + 1]), Double(px[k + 2]))
          n += 1
        }
      }
      return sum / n
    }
    // Bare paper between the patches shows light and white balance at every place.
    var blank = [(CGPoint, V3)]()
    for top in stride(from: 24, to: 815, by: 7) {
      for x in stride(from: 24, to: 565, by: 7) {
        var clean = true
        for j in (top - 3)..<(top + 10) where clean {
          for i in (x - 3)..<(x + 10) where ref.p[j * ref.w + i] < 0.985 {
            clean = false
            break
          }
        }
        if clean, let v = mean(CGRect(x: x + 1, y: top + 1, width: 5, height: 5)), v.min() > 0.02 {
          blank.append((CGPoint(x: Double(x) + 3.5, y: Double(top) + 3.5), v))
        }
      }
    }
    guard blank.count > 60 else { throw Failure("Photo no sheet") }
    func terms(_ c: CGPoint) -> [Double] {
      let x = c.x / 297.5 - 1
      let y = c.y / 421 - 1
      return [1, x, y, x * x, x * y, y * y, x * x * x, x * x * y, x * y * y, y * y * y]
    }
    let rows = blank.map { terms($0.0) }
    var surface = [[Double]]()
    for k in 0..<3 {
      let values = blank.map { log($0.1[k]) }
      var weights = [Double](repeating: 1, count: values.count)
      var s = [Double]()
      for _ in 0..<6 {
        guard let r = fit(rows, values, weights, pull: [Double](repeating: 0.01, count: 10)) else { throw Failure("Photo no sheet") }
        s = r
        // Dust, folds and text are darker than paper: trust the bright side.
        weights = zip(rows, values).map { row, v in
          let d = v - zip(row, s).reduce(0) { $0 + $1.0 * $1.1 }
          return 1 / (1 + pow(d / (d < 0 ? 0.02 : 0.05), 2))
        }
      }
      surface.append(s)
    }
    func paper(_ c: CGPoint) -> V3 {
      let t = terms(c)
      func f(_ k: Int) -> Double { exp(zip(t, surface[k]).reduce(0) { $0 + $1.0 * $1.1 }) }
      return V3(f(0), f(1), f(2))
    }
    let whites = blank.map { paper($0.0) }
    let sums = whites.map { $0.sum() }
    shade = (sums.max() ?? 1) / max(1e-6, sums.min() ?? 1)
    burnt = Double(blank.filter { $0.1.max() > 0.985 }.count) / Double(blank.count)
    light = try ColourSheet.patches.map { patch in
      let b = patch.box.insetBy(dx: patch.kind == .ramp || patch.box.width > 60 ? 2 : patch.box.width * 0.2, dy: patch.box.height * 0.2)
      guard let v = mean(b) else { throw Failure("Photo cut") }
      return v / paper(CGPoint(x: b.midX, y: b.midY))
    }
    // Picture for the screen, evenly lit.
    var bytes = [UInt8](repeating: 255, count: 595 * 842 * 4)
    for y in 0..<842 {
      for x in 0..<595 {
        let q = p(Double(x) + 0.5, Double(y) + 0.5)
        let i = Int(q.x)
        let j = Int(q.y)
        guard i >= 0, j >= 0, i < w, j < h else { continue }
        let k = (j * w + i) * 4
        let v = encoded(V3(Double(px[k]), Double(px[k + 1]), Double(px[k + 2])) / paper(CGPoint(x: x, y: y)))
        for n in 0..<3 { bytes[(y * 595 + x) * 4 + n] = UInt8(v[n] * 255) }
      }
    }
    guard let data = CGDataProvider(data: Data(bytes) as CFData),
      let image = CGImage(
        width: 595, height: 842, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 595 * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)
    else { throw Failure("Cannot open file") }
    flat = image
  }
}
