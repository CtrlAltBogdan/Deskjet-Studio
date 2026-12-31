// Deskjet Studio, GPL-2.0-or-later
import AppKit

extension Block {
  /// Number of UTF-16 units of `text` that fit into the box.
  func fitting(_ string: String) -> Int {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 2
    let str = NSAttributedString(
      string: string, attributes: [.paragraphStyle: style, .font: Self.face(font, size, bold)])
    let box = CGRect(x: 0, y: 0, width: w * mmUnit, height: h * mmUnit)
    let frame = CTFramesetterCreateFrame(
      CTFramesetterCreateWithAttributedString(str), CFRange(), CGPath(rect: box, transform: nil), nil)
    return CTFrameGetVisibleStringRange(frame).length
  }
}
extension Paper {
  /// Moves text that does not fit in the letter body to following pages.
  /// Blocks below the body, such as the signature, move to the last page.
  mutating func flow(_ page: Int) {
    guard pages.indices.contains(page),
      let i = pages[page].lastIndex(where: { $0.photo == nil && $0.role == 3 })
        ?? pages[page].lastIndex(where: { $0.photo == nil && $0.rule != true && $0.h > 60 })
    else { return }
    let body = pages[page][i]
    var rest = body.text as NSString
    let first = body.fitting(body.text)
    guard first > 0, first < rest.length else { return }
    let tail = pages[page].filter { $0.y >= body.y + body.h && $0.rule != true }
    pages[page].removeAll { b in tail.contains { $0.id == b.id } }
    pages[page][i].text = rest.substring(to: first).trimmingCharacters(in: .newlines)
    rest = rest.substring(from: first) as NSString
    var at = page + 1
    while rest.length > 0 && pages.count < 300 {
      var next = body
      next.id = UUID()
      next.y = 25
      next.h = 215
      let n = next.fitting(rest as String)
      guard n > 0 else { break }
      next.text = rest.substring(to: n).trimmingCharacters(in: .newlines)
      rest = rest.substring(from: n) as NSString
      pages.insert([next], at: at)
      at += 1
    }
    pages[at - 1] += tail
  }
}
