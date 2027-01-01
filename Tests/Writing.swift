import AppKit
import PDFKit

/// Letters, envelopes, pictures, addresses, sheets and help texts.
func writing() throws {
  // Addresses typed by people.
  let a = Address.parse("Erika Mustermann\nMusterstraße 12a\n12345 Musterstadt")
  precondition(a.name == "Erika Mustermann" && a.zip == "12345" && a.city == "Musterstadt" && a.street == "Musterstraße 12a")
  precondition(a.zipIssue("de") == nil && a.zipIssue("ru") != nil)
  // Storage round trip and contacts.
  let book = Contacts()
  book.keep(a, mine: true)
  precondition(Contacts().me == a)

  // Every sample in every language and style: same questions, nothing cut off.
  let samples = Samples.shared
  precondition(samples.kinds.count >= 46 && samples.groups.contains("jobcenter") && samples.groups.contains("office"))
  var sheets = 0
  for s in samples.kinds {
    var counts = Set<Int>()
    for lang in Letter.languages {
      var l = Letter()
      l.fill(s, lang)
      counts.insert(l.blanks.count)
      l.from = a
      l.to = a
      for style in Letter.styles.indices where lang == "de" || style == 0 || style == 4 {
        for hand in [false, true] {
          l.style = style
          l.hand = hand
          let (doc, clipped) = try l.paper().pdf()
          precondition(clipped.isEmpty, "\(s.id) \(lang) \(style) \(hand)")
          sheets += doc.pageCount
          let text = doc.string ?? ""
          precondition(hand != text.contains("[") || l.missing.isEmpty, "\(s.id) \(lang) \(hand)")
        }
      }
      for key in l.blanks { l.fields[key] = "Wert" }
      precondition(l.missing.isEmpty && !l.filled(l.body).contains("["))
    }
    precondition(counts.count == 1, s.id)
  }
  // DIN 5008 form B: the address starts inside the window, 45 to 90 mm from the top.
  var din = Letter()
  din.fill(samples["jc-objection"]!, "de")
  din.to = a
  let window = din.paper().pages[0].first { $0.role == 2 }!
  precondition(window.x == 25 && window.y >= 45 && window.y + window.h <= 90.01)
  din.style = 1
  let high = din.paper().pages[0].first { $0.role == 2 }!
  precondition(high.y >= 27 && high.y + high.h <= 72.01)
  // A long letter moves on to more pages and keeps every paragraph.
  din.body = (1...90).map { "Absatz Nummer \($0) mit etwas Text." }.joined(separator: "\n\n")
  let long = try din.paper().pdf()
  precondition(long.0.pageCount > 2 && long.1.isEmpty && long.0.string!.contains("Nummer 90 "))
  let copy = try JSONDecoder().decode(Letter.self, from: JSONEncoder().encode(din))
  precondition(copy == din)
  print("Letters:", samples.kinds.count, "samples,", sheets, "pages")

  // Envelopes of 0.11.0 still open.
  let old = Data(#"{"media":"C6","recipient":"Erika Mustermann\nMusterstraße 1\n12345 Musterstadt","sender":"Max\nWeg 2","serif":true,"size":13,"flip":true,"labels":false,"bold":true}"#.utf8)
  let was = try JSONDecoder().decode(Envelope.self, from: old)
  precondition(was.media == "C6" && was.to.zip == "12345" && was.font == "Georgia" && was.flip)
  // Pictures never cover the stamp, the sorting strip or the address.
  for post in Envelope.posts {
    for kind in Envelope.kinds {
      for place in 0...1 {
        var e = Envelope()
        e.media = kind
        e.post = post
        e.marks = false
        e.decor.id = place == 0 ? "flowers" : "mountains"
        e.decor.place = place
        e.decor.fade = 0.45
        e.decor.dx = 200
        e.decor.dy = 200
        e.to = a
        let page = try e.pdf().page(at: 0)!
        let z = e.zones(e.to)
        let box = page.bounds(for: .mediaBox).size
        // The page is the envelope standing on its short side; read it back as the address face.
        let k = 2.0
        let c = canvas(Int(box.height * k), Int(box.width * k))
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        var best = 1.0
        // Either reading direction may be the right one: take the one with the cleaner stamp.
        for turn in [1.0, -1.0] {
          c.setFillColor(gray: 1, alpha: 1)
          c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
          c.saveGState()
          c.translateBy(x: Double(c.width) / 2, y: Double(c.height) / 2)
          c.rotate(by: turn * .pi / 2)
          c.scaleBy(x: k, y: k)
          c.translateBy(x: -box.width / 2, y: -box.height / 2)
          c.drawPDFPage(page.pageRef!)
          c.restoreGState()
          let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
          var dark = 0
          var all = 0
          for hole in [z.stamp, z.code] where hole.width > 4 {
            let r = hole.insetBy(dx: 1, dy: 1)
            let m = 72 / 25.4 * k
            for y in stride(from: Int(r.minY * m), to: min(c.height, Int(r.maxY * m)), by: 3) where y >= 0 {
              for x in stride(from: Int(r.minX * m), to: min(c.width, Int(r.maxX * m)), by: 3) where x >= 0 {
                let p = (c.height - 1 - y) * c.bytesPerRow + x * 4
                all += 1
                if bytes[p] < 236 || bytes[p + 1] < 236 || bytes[p + 2] < 236 { dark += 1 }
              }
            }
          }
          best = min(best, Double(dark) / Double(max(1, all)))
        }
        precondition(best < 0.002, "\(post) \(kind) \(place) \(best)")
      }
    }
  }
  var series = Envelope()
  series.to = a
  series.more = [a, a]
  let three = try series.pdf().pageCount
  precondition(three == 3)
  for id in Art.scenes + Art.frames {
    precondition(Art.bitmap(Decor(id: id), mm: CGSize(width: 60, height: 42), dpi: 40, white: true) != nil, id)
  }
  print("Envelopes: zones stay clear")

  // Sheets of two-sided jobs.
  precondition(sheetPlan(5, .auto).map(\.front) == [0, 2, 4] && sheetPlan(5, .auto).last!.back == nil)
  precondition(sheetPlan(4, .hand).last!.back == 3 && sheetPlan(3, .one).count == 3 && sheetPlan(0, .auto).isEmpty)
  var p = Settings()
  p.choose(.auto, usual: nil)
  precondition(p.native && p.sides == .auto && p.feed == 0 && !p.shortEdge)
  p.choose(.hand, usual: nil)
  precondition(!p.native && p.sides == .hand && p.feed == 3)
  p.choose(.one, usual: nil)
  precondition(p == { var q = Settings(); q.options["Duplex"] = "None"; return q }())

  // Help: every topic complete in all four languages.
  let text = try String(contentsOfFile: "help.txt", encoding: .utf8)
  let all = ["ru", "en", "uk", "de"].map { Topic.parse(text, $0) }
  precondition(Set(all.map(\.count)).count == 1 && all[0].count > 20)
  for i in all[0].indices {
    let shapes = all.map { $0[i].rows.map(\.kind) }
    precondition(Set(shapes).count == 1, all[0][i].id)
    for x in all.map({ $0[i] }) { precondition(!x.title.isEmpty && !x.lead.isEmpty && NSImage(systemSymbolName: x.icon, accessibilityDescription: nil) != nil, x.id) }
  }
  for s in samples.kinds { precondition(NSImage(systemSymbolName: s.icon, accessibilityDescription: nil) != nil, s.icon) }
  print("Help:", all[0].count, "topics")
  print("PASS")
}
