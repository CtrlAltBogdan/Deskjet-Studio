import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum Formats {
  static let inputs = (CGImageSourceCopyTypeIdentifiers() as? [String] ?? []).compactMap {
    UTType($0)
  }.filter { $0.conforms(to: .image) }
  static let extensions = Set(inputs.compactMap { $0.preferredFilenameExtension?.uppercased() })
    .sorted().joined(separator: "  ·  ")
  static let outputs = [
    "public.png", "public.jpeg", "public.tiff", "public.heic", "public.avif", "public.jpeg-2000",
    "com.microsoft.bmp",
  ].filter { (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).contains($0) }.compactMap
  { UTType($0) }
  static func decode(_ file: URL, frame: Int) throws -> (CGImage, Int, String) {
    guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
      let uti = CGImageSourceGetType(src) as String?
    else {
      throw Failure("Cannot open file")
    }
    let count = CGImageSourceGetCount(src)
    let name =
      UTType(uti)?.preferredFilenameExtension?.uppercased() ?? file.pathExtension.uppercased()
    let multi = [
      "public.tiff", "com.compuserve.gif", "public.png", "org.webmproject.webp", "public.heics",
      "public.avis", "public.jpeg-xl", "public.mpo-image",
    ].contains(uti)
    let i = multi ? frame : CGImageSourceGetPrimaryImageIndex(src)
    guard i >= 0, i < count else { throw Failure("Cannot open file") }
    let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [String: Any]
    let orientation = (props?[kCGImagePropertyOrientation as String] as? NSNumber)?.int32Value ?? 1
    let opts = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
    var image = CGImageSourceCreateImageAtIndex(src, i, opts)
    if uti == "public.svg-image" {
      image =
        CGImageSourceCreateThumbnailAtIndex(
          src, i,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
          ] as CFDictionary) ?? image
    }
    if image == nil, !multi, let ns = NSImage(contentsOf: file) {
      image = ns.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    guard var cg = image else { throw Failure("Cannot open file") }
    if (2...8).contains(orientation) {
      let ci = CIImage(cgImage: cg).oriented(forExifOrientation: orientation)
      guard let oriented = Adjustments.context.createCGImage(ci, from: ci.extent) else {
        throw Failure("Cannot open file")
      }
      cg = oriented
    }
    return (cg, multi ? count : 1, name)
  }
  static func data(_ cg: CGImage, type: UTType) throws -> Data {
    let bytes = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)
    else { throw Failure("Image export failed") }
    CGImageDestinationAddImage(
      dest, cg,
      [
        kCGImageDestinationLossyCompressionQuality: 0.96,
        kCGImageDestinationBackgroundColor: NSColor.white.cgColor,
      ] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw Failure("Image export failed") }
    return bytes as Data
  }
}
