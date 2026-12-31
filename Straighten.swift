// Deskjet Studio, GPL-2.0-or-later
import CoreImage
import Vision

extension Sample {
  /// Finds the printed frame and removes the perspective of a hand-held photo.
  func straightened() -> Sample? {
    let input = crop
    let request = VNDetectRectanglesRequest()
    request.minimumConfidence = 0.5
    request.minimumSize = 0.3
    // The frame is 500 x 650.
    request.minimumAspectRatio = 0.55
    request.maximumAspectRatio = 1
    request.maximumObservations = 8
    try? VNImageRequestHandler(cgImage: input).perform([request])
    guard
      let r = request.results?.max(by: {
        $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
      })
    else { return nil }
    let w = CGFloat(input.width)
    let h = CGFloat(input.height)
    func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: p.y * h) }
    let flat = CIImage(cgImage: input).applyingFilter(
      "CIPerspectiveCorrection",
      parameters: [
        "inputTopLeft": v(r.topLeft), "inputTopRight": v(r.topRight),
        "inputBottomLeft": v(r.bottomLeft), "inputBottomRight": v(r.bottomRight),
      ])
    guard flat.extent.width > 200, flat.extent.height > flat.extent.width,
      let cg = CIContext().createCGImage(flat, from: flat.extent)
    else { return nil }
    return Sample(cg)
  }
  /// Brightness of the unprinted side strips. This is the error floor of the measurement.
  func unevenness() -> Double? {
    let w = 500
    let h = 650
    guard
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
    else { return nil }
    c.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var spots = [Double]()
    for xs in [4..<10, 484..<494] {
      for top in stride(from: 60, to: 600, by: 90) {
        var sum = 0.0
        for y in top..<(top + 30) { for x in xs { sum += Double(p[y * w + x]) } }
        spots.append(sum / Double(30 * xs.count))
      }
    }
    guard let high = spots.max(), let low = spots.min(), high > 60 else { return nil }
    return (high - low) / high * 100
  }
  func lighting() -> String {
    guard let u = unevenness() else { return t("No frame") }
    return t("Lighting") + String(format: " ± %.0f %%", u) + (u > 15 ? " · " + t("Uneven light") : "")
  }
}
