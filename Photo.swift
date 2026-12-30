import CoreImage
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct Adjustments: Codable, Equatable {
  var turns = 0, mirror = false
  var brightness = 0.0, contrast = 1.0, saturation = 1.0
  var zoom = 1.0, ratio = 0.0, x = 0.5, y = 0.5
  static let context = CIContext()
  func crop(_ size: CGSize) -> CGRect {
    let r = ratio > 0 ? ratio : size.width / size.height
    let w = min(size.width, size.height * r) / zoom
    let h = w / r
    return CGRect(x: (size.width - w) * x, y: (size.height - h) * y, width: w, height: h)
  }
  func render(_ input: CGImage, preview: Bool = false) throws -> CGImage {
    var im = CIImage(cgImage: input).oriented([.up, .right, .down, .left][turns])
    if mirror { im = im.oriented(.upMirrored) }
    if preview {
      let scale = min(1, 1200 / max(im.extent.width, im.extent.height))
      if scale < 1 {
        im = im.applyingFilter(
          "CILanczosScaleTransform", parameters: ["inputScale": scale, "inputAspectRatio": 1])
      }
    }
    let b = im.extent
    let rect = crop(b.size)
    let target =
      preview
      ? b
      : CGRect(x: b.minX + rect.minX, y: b.maxY - rect.maxY, width: rect.width, height: rect.height)
        .integral.intersection(b)
    if brightness != 0 || saturation != 1 || contrast != 1 {
      im = im.applyingFilter(
        "CIColorControls",
        parameters: [
          kCIInputBrightnessKey: brightness, kCIInputSaturationKey: saturation,
          kCIInputContrastKey: contrast,
        ])
    }
    guard let cg = Self.context.createCGImage(im, from: target) else {
      throw Failure("Cannot open file")
    }
    return cg
  }
}
extension Source {
  func edited(_ a: Adjustments) throws -> Source {
    guard let original else { throw Failure("Cannot open file") }
    let cg = try a == Adjustments() ? original : a.render(original)
    var copy = self
    copy.image = cg
    copy.adjustments = a
    copy.applied = a
    return copy
  }
}
