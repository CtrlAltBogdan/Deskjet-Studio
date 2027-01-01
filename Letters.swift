// Deskjet Studio, GPL-2.0-or-later
import AppKit

extension Block {
  /// Number of UTF-16 units of `text` that fit into the box.
  func fitting(_ string: String) -> Int {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lead ?? 2
    style.paragraphSpacing = (lead ?? 0) / 2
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
extension Block {
  /// Height in millimetres that `string` needs at this width.
  func height(_ string: String) -> Double {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = lead ?? 2
    style.paragraphSpacing = (lead ?? 0) / 2
    let str = NSAttributedString(
      string: string.isEmpty ? " " : string,
      attributes: [.paragraphStyle: style, .font: Self.face(font, size, bold)])
    let size = CTFramesetterSuggestFrameSizeWithConstraints(
      CTFramesetterCreateWithAttributedString(str), CFRange(), nil,
      CGSize(width: w * mmUnit, height: .greatestFiniteMagnitude), nil)
    return (size.height + 3) / mmUnit
  }
}
/// Sample letters from letters.json.
struct Specimen: Decodable, Identifiable {
  struct Text: Decodable { let s: String, g: String, b: String, c: String }
  let id: String, icon: String, group: String, title: [String: String], text: [String: Text]
  /// Deadlines and formal requirements.
  let note: [String: String]?
  func name(_ lang: String) -> String { title[lang] ?? title["en"] ?? id }
}
struct Samples: Decodable {
  let groups: [String], greetings: [String: [String]], closings: [String: [String]], kinds: [Specimen]
  static let shared: Samples =
    Library.load("letters.json") ?? Samples(groups: [], greetings: [:], closings: [:], kinds: [])
  subscript(_ id: String) -> Specimen? { kinds.first { $0.id == id } }
}
struct Letter: Codable, Equatable {
  static let languages = ["de", "ru", "en", "uk"]
  static let styles = ["DIN 5008 B", "DIN 5008 A", "Modern", "Classic", "Personal"]
  var kind = "", lang = "de", style = 0
  var from = Address(), to = Address()
  var place = "", date = Date(), subject = "", greeting = "", body = "", closing = "", extras = ""
  var font: String? = "Arial", size = 11.0
  /// Values for the [placeholders] of the sample.
  var fields = [String: String]()
  var sign: Data?
  var decor = Decor()
  var folds = true
  /// Print as a form: open fields and an empty text become lines to write on.
  var hand = false
  var name = ""

  static let captions = [
    "de": ["Absender", "Empfänger", "Unterschrift"], "ru": ["Отправитель", "Получатель", "Подпись"],
    "en": ["Sender", "Recipient", "Signature"], "uk": ["Відправник", "Одержувач", "Підпис"],
  ]
  mutating func fill(_ sample: Specimen, _ language: String) {
    guard let text = sample.text[language] else { return }
    kind = sample.id
    lang = language
    (subject, greeting, body, closing) = (text.s, text.g, text.b, text.c)
  }
  /// Placeholders in reading order, without duplicates.
  var blanks: [String] {
    let text = [subject, greeting, body, closing, extras].joined(separator: "\n")
    var seen = [String]()
    var rest = text[...]
    while let a = rest.firstIndex(of: "["), let b = rest[a...].firstIndex(of: "]") {
      let key = String(rest[rest.index(after: a)..<b])
      if !key.isEmpty, key.count < 60, !key.contains("\n"), !seen.contains(key) { seen.append(key) }
      rest = rest[rest.index(after: b)...]
    }
    return seen
  }
  var missing: [String] { blanks.filter { (fields[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty } }
  func filled(_ text: String) -> String {
    blanks.reduce(text) { out, key in
      let v = (fields[key] ?? "").trimmingCharacters(in: .whitespaces)
      let line = String(repeating: "_", count: min(34, max(14, key.count + 6)))
      return v.isEmpty && !hand ? out : out.replacingOccurrences(of: "[" + key + "]", with: v.isEmpty ? line : v)
    }
  }
  var day: String {
    let id = ["de": "de_DE", "ru": "ru_RU", "en": "en_GB", "uk": "uk_UA"][lang] ?? "de_DE"
    return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: id)))
  }
  var post: String { lang == "ru" ? "ru" : lang == "de" ? "de" : "free" }

  /// Lays the letter out as ordinary blocks, so that the layout editor can open it.
  func paper() -> Paper {
    let din = style < 2
    // DIN 5008: form A starts 18 mm higher. Text 25 mm from the left, 20 mm from the right edge.
    let up = style == 1 ? 18.0 : 0
    let x = style == 2 || style == 3 ? 22.0 : 25
    let width = 190 - x
    var out = [Block]()
    func block(_ y: Double, _ h: Double, _ text: String, _ size: Double, x at: Double? = nil, w: Double? = nil, bold: Bool = false, align: Int = 0, role: Int? = nil) -> Block {
      Block(x: at ?? x, y: y, w: w ?? width, h: h, text: text, size: size, bold: bold, align: align, font: font, role: role)
    }
    func rule(_ x: Double, _ y: Double, _ w: Double, _ h: Double = 0.3) { out.append(Block(x: x, y: y, w: w, h: h, rule: true)) }
    func picture(_ d: Decor, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ dpi: Double) {
      guard let im = Art.bitmap(d, mm: CGSize(width: w, height: h), dpi: dpi, white: !d.frame && d.place == 1),
        let png = NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])
      else { return }
      out.append(Block(x: x, y: y, w: w, h: h, photo: png, role: 5))
    }
    if !decor.id.isEmpty {
      if decor.frame || decor.place == 1 {
        picture(decor, 7, 7, 196, 277, decor.frame ? 200 : 120)
      } else if style == 1 {
        picture(decor, 166, 8, 24, 17, 400)
      } else {
        picture(decor, 148, 9, 42, 29, 400)
      }
    }
    let line = [day, place].filter { !$0.isEmpty }
    let dateline = lang == "de" && !place.isEmpty ? place + ", " + day : line.reversed().joined(separator: ", ")
    let receiver = to.lines(self.post).joined(separator: "\n")
    let details = [from.street, [from.zip, from.city].filter { !$0.isEmpty }.joined(separator: " "), from.country]
      .filter { !$0.isEmpty }
    var y: Double
    let head = decor.id.isEmpty || decor.frame || decor.place == 1 ? width : 118
    switch style {
    case 0, 1:
      if !from.empty {
        out.append(block(style == 1 ? 10 : 14, 8, from.name, 14, w: head, bold: true))
        out.append(block(62.7 - up - 5.4, 5.2, from.short, 7, w: 80, role: 1))
        rule(25, 62.4 - up, 80, 0.15)
      }
      let small = to.lines(self.post).count > 5
      out.append(block(62.7 - up, 27.3, receiver, small ? 9 : 10.5, w: 80, role: 2))
      out.append(
        block(50 - up, 34, (details + [from.contact, ""].filter { $0 != "" || !details.isEmpty } + [dateline]).joined(separator: "\n"), 9.5, x: 125, w: 65))
      y = 98.5 - up
    case 2:
      out.append(block(14, 12, from.name, 22, w: head, bold: true))
      out.append(block(27, 7, (details + [from.contact]).filter { !$0.isEmpty }.joined(separator: " · "), 9, w: head, role: 1))
      rule(x, 41, width, 0.7)
      out.append(block(52, 32, receiver, 11, w: 95, role: 2))
      out.append(block(52, 8, dateline, 10, x: 120, w: 70, align: 2))
      y = 94
    case 3:
      out.append(block(16, 27, ([from.name] + details + [from.contact]).filter { !$0.isEmpty }.joined(separator: "\n"), 10, w: 90, role: 1))
      out.append(block(47, 32, receiver, 11, x: 110, w: 80, role: 2))
      out.append(block(84, 8, dateline, 10.5, align: 2))
      y = 98
    default:
      out.append(block(18, 8, dateline, size, w: head, align: 0))
      y = decor.id.isEmpty || decor.frame || decor.place == 1 ? 36 : 46
    }
    if folds && din {
      // Fold marks at 105 and 210 mm (form A: 87 and 192), punch mark at 148.5 mm.
      rule(7, 105 - up, 5)
      rule(7, 148.5, 7)
      rule(7, 210 - up, 5)
    }
    let bottom = 270.0
    /// A caption with writing lines under it.
    func form(_ x: Double, _ y: Double, _ w: Double, _ rows: Int, _ label: String) {
      out.append(block(y - 1, 6, label, 7, x: x, w: w))
      for i in 0..<rows { rule(x, y + 9 + Double(i) * 7, w, 0.2) }
    }
    if hand && style != 4 {
      let words = Self.captions[lang] ?? Self.captions["de"]!
      if to.empty {
        out.removeAll { $0.role == 2 }
        form(din ? 25 : style == 2 ? x : 110, din ? 62.7 - up : style == 2 ? 52 : 47, 80, 3, words[1])
      }
      if from.empty { form(x, 9, style == 3 ? 80 : 85, din ? 2 : 3, words[0]) }
    }
    let title = filled(subject)
    if !title.isEmpty && style != 4 {
      var b = block(y, 8, title, size + (style > 1 ? 2 : 0), bold: true)
      b.h = max(7, b.height(title))
      out.append(b)
      y += b.h + (din ? 7 : 5)
    }
    // An empty sample as a form: greeting, then ruled lines down to the signature.
    if hand, kind == "empty", body.hasPrefix("["), body.hasSuffix("]"), missing.contains(String(body.dropFirst().dropLast())) {
      let hello = filled(greeting)
      if !hello.isEmpty { out.append(block(y, 7, hello, size)) }
      y += 16
      while y < 232 {
        rule(x, y, width, 0.2)
        y += 8.5
      }
      out.append(block(238, 7, filled(closing), size))
      rule(x, 262, 70, 0.2)
      out.append(block(262.5, 6, (Self.captions[lang] ?? Self.captions["de"]!)[2], 7))
      return Paper(pages: [out])
    }
    var body = body
    if hand {
      for key in missing {
        // A field that ends its line is an open question: give it two full lines.
        for end in ["[" + key + "]\n", "[" + key + "]"] where end.hasSuffix("\n") || body.hasSuffix(end) {
          body = body.replacingOccurrences(
            of: end, with: String(repeating: "_", count: 44) + "\n" + String(repeating: "_", count: 72) + (end.hasSuffix("\n") ? "\n" : ""))
        }
      }
    }
    var text = [filled(greeting), filled(body)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    // Writing by hand needs about 8 mm per line.
    let open = hand && !missing.isEmpty
    if open { text = text.replacingOccurrences(of: "\n\n", with: "\n") }
    var pages = [[Block]]()
    let closingText = filled(closing)
    let extra = filled(extras)
    let plain = block(0, 8, "", size)
    var probe = plain
    if open { probe.lead = 9 }
    func prose(_ h: Double, _ text: String) -> Block {
      var b = block(y, h, text, size, role: 3)
      b.lead = probe.lead
      return b
    }
    let signed = sign == nil ? 14.0 : 18
    let tail =
      (closingText.isEmpty ? 0 : plain.height(closingText)) + signed + (from.name.isEmpty ? 0 : 7)
      + (extra.isEmpty ? 0 : plain.height(extra) + 5)
    // Pages of body text; the closing moves on together with at least its own height.
    while true {
      probe.h = bottom - y
      let n = text.isEmpty ? 0 : probe.fitting(text)
      let whole = text as NSString
      if n >= whole.length || pages.count > 40 {
        let h = text.isEmpty ? 0 : max(6, probe.height(text))
        if !text.isEmpty { out.append(prose(min(h, bottom - y), text)) }
        y += h + 4
        if y + tail > bottom + 6 {
          pages.append(out)
          out = []
          y = 25
        }
        break
      }
      var cut = max(1, n)
      // Prefer to break between paragraphs when the page stays mostly full.
      let gap = whole.range(of: "\n\n", options: .backwards, range: NSRange(location: 0, length: cut))
      if gap.location != NSNotFound && Double(gap.location) > Double(cut) * 0.7 { cut = gap.location }
      out.append(prose(bottom - y, whole.substring(to: cut).trimmingCharacters(in: .newlines)))
      text = whole.substring(from: cut).trimmingCharacters(in: .newlines)
      pages.append(out)
      out = []
      y = 25
    }
    if !closingText.isEmpty {
      let h = max(6, plain.height(closingText))
      out.append(block(y, h, closingText, size))
      y += h
    }
    if let sign { out.append(Block(x: x, y: y + 1, w: 50, h: 16, photo: sign, role: 5)) }
    y += signed
    if hand && sign == nil && style != 4 {
      rule(x, y - 0.5, 70, 0.2)
      if from.name.isEmpty { out.append(block(y, 6, (Self.captions[lang] ?? Self.captions["de"]!)[2], 7)) }
    }
    if !from.name.isEmpty {
      out.append(block(y, 7, from.name, size))
      y += 7
    }
    if !extra.isEmpty {
      y += 5
      out.append(block(y, max(6, plain.height(extra)), extra, max(8, size - 1)))
    }
    pages.append(out)
    return Paper(pages: pages, numbered: pages.count > 1 ? true : nil)
  }
}
