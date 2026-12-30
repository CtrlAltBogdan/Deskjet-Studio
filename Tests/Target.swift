import PDFKit

@main struct Target {
  static func main() throws {
    let doc = try blackTarget()
    try myTarget().dataRepresentation()!.write(to: URL(fileURLWithPath: "Release/HP78-MY.pdf"))
    precondition(doc.pageCount == 1)
    try doc.dataRepresentation()!.write(to: URL(fileURLWithPath: "Release/HP45-K.pdf"))
  }
}
