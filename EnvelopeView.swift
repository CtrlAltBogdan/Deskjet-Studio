// Deskjet Studio, GPL-2.0-or-later
import PDFKit
import SwiftUI

extension Center {
  func stage(outline e: Envelope) {
    do { stage(try e.outline(), t("Outline on A4")) } catch { alert(error.localizedDescription) }
  }
  func stage(_ e: Envelope) {
    do {
      let doc = try e.pdf()
      stage(doc, t("Envelopes") + " " + e.media)
      prefs.options["PageSize"] = e.media
      prefs.options["ColorModel"] = e.coloured ? "RGB" : "Gray"
      prefs.options["MediaType"] = "Plain"
      prefs.feed = e.tray ? 0 : 2
      staged = e
      render()
    } catch { alert(error.localizedDescription) }
  }
  /// The staged envelope, as long as it is still what will be printed.
  var envelope: Envelope? {
    guard let e = staged, files.count == 1, files[0].fixed, prefs.get("PageSize") == e.media, !prefs.native else {
      return nil
    }
    return e
  }
  /// Envelopes first show how to load them; everything else prints at once.
  func requestPrint() {
    guard envelope != nil else { return printNow() }
    printing = true
    guide = true
  }
  /// The envelope is in the printer.
  func loaded(_ e: Envelope) {
    if pending.isEmpty {
      printNow()
      if e.tray {
        if tracked > 0 || busy { guide = false }
        return
      }
    }
    guard ready, !pending.isEmpty else { return }
    if pending.count == 1 { guide = false }
    sendNext()
  }
}
struct EnvelopeView: View {
  @ObservedObject var m: Center
  @ObservedObject var desk: Desk
  @LocalState var image: NSImage?
  @LocalState var fits = true
  @LocalState var replace = false
  @LocalState var trial = false
  @LocalState var shown = 0
  @LocalState var start: CGSize?
  var e: Envelope { desk.envelope }
  func go() { trial ? m.stage(outline: e) : m.stage(e) }
  func press(_ outline: Bool) {
    trial = outline
    if m.files.isEmpty { go() } else { replace = true }
  }
  func update() {
    shown = min(shown, max(0, e.all.count - 1))
    guard let (doc, ok) = try? e.proof(shown), let page = doc.page(at: 0) else {
      image = nil
      return
    }
    // Every envelope of a series has to fit, not only the visible one.
    fits = ok && e.all.indices.allSatisfy { $0 == shown || (try? e.proof($0).1) == true }
    let s = page.bounds(for: .mediaBox).size
    image = page.thumbnail(of: CGSize(width: s.width * 2.4, height: s.height * 2.4), for: .mediaBox)
  }
  var stock: Color {
    [Color.white, Color(red: 0.965, green: 0.92, blue: 0.82), Color(red: 0.79, green: 0.65, blue: 0.49)][e.stock]
  }
  var preview: some View {
    GeometryReader { g in
      if let image {
        let k = min(g.size.width / image.size.width, g.size.height / image.size.height, 1.4)
        let size = CGSize(width: image.size.width * k, height: image.size.height * k)
        // Millimetres of the face per point on screen.
        let mm = (e.paper.map { $0.height / 72 * 25.4 } ?? 220) / size.width
        ZStack {
          stock
          Image(nsImage: image).resizable().interpolation(.high).blendMode(.multiply)
        }.frame(width: size.width, height: size.height)
          .clipShape(RoundedRectangle(cornerRadius: 3))
          .shadow(color: .black.opacity(0.22), radius: 9, y: 4)
          .gesture(
            DragGesture().onChanged { v in
              guard !e.decor.id.isEmpty, !e.decor.frame else { return }
              let from = start ?? CGSize(width: e.decor.dx, height: e.decor.dy)
              start = from
              desk.envelope.decor.dx = min(120, max(-120, from.width + v.translation.width * mm))
              desk.envelope.decor.dy = min(90, max(-90, from.height - v.translation.height * mm))
            }.onEnded { _ in start = nil })
          .position(x: g.size.width / 2, y: g.size.height / 2)
          .accessibilityLabel(t("Envelopes") + " " + e.media)
      } else {
        Text(t("Check PPD")).foregroundStyle(.orange).position(x: g.size.width / 2, y: g.size.height / 2)
      }
    }
  }
  var body: some View {
    HSplitView {
      VStack(spacing: 12) {
        HStack {
          Picker(t("Size"), selection: $desk.envelope.media) {
            ForEach(Envelope.kinds.filter { driver.sizes[$0] != nil }, id: \.self) { Text($0 == "COM10" ? "No. 10" : $0).tag($0) }
          }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
          Text((Envelope.sizes[e.media] ?? "") + " mm").font(.caption).foregroundStyle(.secondary)
          HelpMark("envsize")
          Spacer()
          if e.all.count > 1 {
            Button { shown -= 1 } label: { Image(systemName: "chevron.left") }.disabled(shown == 0)
            Text("\(shown + 1) / \(e.all.count)").monospacedDigit()
            Button { shown += 1 } label: { Image(systemName: "chevron.right") }.disabled(shown + 1 >= e.all.count)
          }
        }
        preview
        if !e.decor.id.isEmpty && !e.decor.frame {
          Text(t("Drag picture")).font(.caption).foregroundStyle(.secondary)
        }
        if e.media == "C5" { Label(t("C5 note"), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
        if !fits { Label(t("Text overflow"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        Button {
          m.printing = false
          m.guide = true
        } label: {
          HStack(spacing: 12) {
            Image(systemName: "play.circle.fill").font(.system(size: 30))
            VStack(alignment: .leading, spacing: 2) {
              Text(t("Show loading")).font(.headline)
              Text(t("Show loading note")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
          }.padding(12).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
          .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        Text(t("Envelope trial")).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(20).frame(minWidth: 380, maxWidth: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
          guard let url = urls.first, let id = try? Pictures.add(url) else { return false }
          desk.envelope.decor = Decor(id: id)
          return true
        }
      VStack {
        Form {
          Section {
            Picker(t("Postal rules"), selection: $desk.envelope.post) {
              Text(t("post de")).tag("de")
              Text(t("post ru")).tag("ru")
              Text(t("post free")).tag("free")
            }.pickerStyle(.segmented).labelsHidden()
            Text(t("post " + e.post + " note")).font(.caption).foregroundStyle(.secondary)
            if e.post == "ru" { Toggle(t("Postal marks"), isOn: $desk.envelope.marks) }
            if e.post == "de" { Toggle(t("Sender line above"), isOn: $desk.envelope.line) }
            if e.to.abroad(e.post) { Label(t("Abroad note"), systemImage: "globe").font(.caption) }
            Toggle("Par avion", isOn: $desk.envelope.airmail)
          } header: {
            HStack {
              Text(t("Postal rules"))
              HelpMark("post")
              Spacer()
              Button(t("Take from letter")) {
                desk.envelope.from = desk.letter.from
                desk.envelope.to = desk.letter.to
                desk.envelope.post = desk.letter.post
              }.controlSize(.small)
            }
          }
          AddressForm(title: "To", address: $desk.envelope.to, contacts: desk.contacts, post: e.post)
          Section {
            ForEach(e.more.indices, id: \.self) { i in
              HStack {
                Text(e.more[i].title).lineLimit(1)
                Spacer()
                Button { desk.envelope.more.remove(at: i) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
              }
            }
            Menu(t("Add recipient")) {
              ForEach(desk.contacts.list) { c in Button(c.address.title) { desk.envelope.more.append(c.address) } }
              if desk.contacts.list.isEmpty { Text(t("Book empty")) }
            }.disabled(e.more.count >= 14)
          } header: {
            HStack {
              Text(t("Series"))
              HelpMark("series")
            }
          }
          AddressForm(title: "From", address: $desk.envelope.from, contacts: desk.contacts, post: e.post, own: true)
          Section {
            DecorPicker(decor: $desk.envelope.decor)
            if e.coloured { Text(t("Colour pen note")).font(.caption).foregroundStyle(.secondary) }
          } header: {
            HStack {
              Text(t("Picture"))
              HelpMark("decor")
            }
          }
          Section(t("Style")) {
            Picker(t("Font"), selection: $desk.envelope.font) {
              ForEach(Envelope.fonts, id: \.self) { Text($0).tag(Optional($0)) }
            }
            Stepper(String(format: "%.0f pt", e.size), value: $desk.envelope.size, in: 9...24)
            Toggle(t("Bold"), isOn: $desk.envelope.bold)
            Picker(t("Paper colour"), selection: $desk.envelope.stock) {
              Text(t("White")).tag(0)
              Text(t("Cream")).tag(1)
              Text(t("Kraft")).tag(2)
            }
          }
          Section {
            Picker(t("Load into"), selection: $desk.envelope.tray) {
              Text(t("Envelope slot")).tag(false)
              Text(t("In tray")).tag(true)
            }.pickerStyle(.segmented)
            Toggle(t("Turn 180"), isOn: $desk.envelope.flip)
          } header: {
            HStack {
              Text(t("Feed"))
              HelpMark("tray")
            }
          }
        }.formStyle(.grouped)
        if !desk.issue.isEmpty { Text(desk.issue).font(.caption).foregroundStyle(.orange) }
        HStack {
          Button(t("Outline on A4")) { press(true) }.controlSize(.large)
          Button(t("To print")) { press(false) }.buttonStyle(.borderedProminent).controlSize(.large)
        }.padding(.bottom).disabled(!fits || e.all.isEmpty || !m.free)
      }.frame(minWidth: 330, idealWidth: 370, maxWidth: 430)
    }.onAppear { update() }
      .onChange(of: e) { _, _ in update() }.onChange(of: shown) { _, _ in update() }
      .confirmationDialog(t("Replace list"), isPresented: $replace) { Button(t("Continue")) { go() } }
  }
}
/// Draw a signature with the trackpad; it becomes a transparent image block.
struct SignaturePad: View {
  let done: (Data) -> Void
  @Environment(\.dismiss) var dismiss
  @LocalState var strokes = [[CGPoint]]()
  @LocalState var open = false
  static let size = CGSize(width: 480, height: 180)
  static func png(_ strokes: [[CGPoint]]) -> Data? {
    let k = 4.0
    guard
      let c = CGContext(
        data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.scaleBy(x: k, y: k)
    c.setLineWidth(2.6)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    for s in strokes where !s.isEmpty {
      let p = s.map { CGPoint(x: $0.x, y: size.height - $0.y) }
      c.move(to: p[0])
      if p.count == 1 { c.addLine(to: p[0]) }
      for i in 1..<max(1, p.count) {
        c.addQuadCurve(
          to: CGPoint(x: (p[i - 1].x + p[i].x) / 2, y: (p[i - 1].y + p[i].y) / 2), control: p[i - 1])
      }
      c.strokePath()
    }
    return c.makeImage().flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
  }
  var body: some View {
    VStack(spacing: 12) {
      Text(t("Draw signature")).font(.headline)
      Canvas { g, _ in
        for s in strokes {
          var path = Path()
          path.addLines(s)
          g.stroke(
            path, with: .color(.black), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }
      }.frame(width: Self.size.width, height: Self.size.height).background(Color.white)
        .border(.secondary)
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { v in
            if !open {
              strokes.append([])
              open = true
            }
            strokes[strokes.count - 1].append(v.location)
          }.onEnded { _ in open = false })
      HStack {
        Button(t("Clear")) { strokes = [] }
        Spacer()
        Button(t("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(t("Insert")) {
          if let data = Self.png(strokes) { done(data) }
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(strokes.isEmpty)
      }
    }.padding(20)
  }
}
