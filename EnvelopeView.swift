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
      prefs.options["ColorModel"] = "Gray"
      prefs.options["MediaType"] = "Plain"
      prefs.feed = 2
      render()
    } catch { alert(error.localizedDescription) }
  }
}
struct EnvelopeView: View {
  @ObservedObject var m: Center
  @AppStorage("envelope") var stored = Data()
  @AppStorage("addresses") var book = Data()
  @LocalState var e = Envelope()
  @LocalState var image: NSImage?
  @LocalState var fits = true
  @LocalState var replace = false
  @LocalState var trial = false
  func go() { trial ? m.stage(outline: e) : m.stage(e) }
  var addresses: [String] { (try? JSONDecoder().decode([String].self, from: book)) ?? [] }
  func keep(_ s: String) {
    let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !v.isEmpty, !addresses.contains(v) else { return }
    book = (try? JSONEncoder().encode(Array(([v] + addresses).prefix(100)))) ?? book
  }
  func update() {
    stored = (try? JSONEncoder().encode(e)) ?? stored
    guard let (doc, ok) = try? e.proof(), let page = doc.page(at: 0) else {
      image = nil
      return
    }
    fits = ok
    let s = page.bounds(for: .mediaBox).size
    image = page.thumbnail(of: CGSize(width: s.width * 2, height: s.height * 2), for: .mediaBox)
  }
  func fromLetter() {
    for b in m.draft.paper.pages.flatMap({ $0 }) {
      if b.role == 1 { e.sender = b.text }
      if b.role == 2 { e.recipient = b.text }
    }
  }
  @ViewBuilder func address(_ title: String, _ text: Binding<String>) -> some View {
    Section(t(title)) {
      TextEditor(text: text).font(.body).frame(minHeight: 84)
      HStack {
        Menu(t("Address book")) {
          ForEach(addresses, id: \.self) { a in
            Button(a.replacingOccurrences(of: "\n", with: ", ")) { text.wrappedValue = a }
          }
          if !addresses.isEmpty {
            Divider()
            Menu(t("Delete")) {
              ForEach(addresses, id: \.self) { a in
                Button(a.replacingOccurrences(of: "\n", with: ", ")) {
                  book = (try? JSONEncoder().encode(addresses.filter { $0 != a })) ?? book
                }
              }
            }
          }
        }.fixedSize()
        Spacer()
        Button(t("Save")) { keep(text.wrappedValue) }.disabled(text.wrappedValue.isEmpty)
      }
    }
  }
  var body: some View {
    HSplitView {
      VStack(spacing: 14) {
        Spacer()
        if let image {
          Image(nsImage: image).resizable().scaledToFit().background(Color.white)
            .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
        } else {
          Text(t("Check PPD")).foregroundStyle(.orange)
        }
        Text(e.media + " · " + (Envelope.sizes[e.media] ?? "") + " mm").font(.caption)
          .foregroundStyle(.secondary)
        if e.media == "C5" { Text(t("C5 note")).font(.caption).foregroundStyle(.orange) }
        if !fits { Text(t("Text overflow")).foregroundStyle(.orange) }
        Spacer()
        Label(t("Envelope load"), systemImage: "envelope.open").font(.callout)
          .fixedSize(horizontal: false, vertical: true)
        Text(t("Envelope trial")).font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }.padding(24).frame(minWidth: 340, maxWidth: .infinity)
      VStack {
        Form {
          Section(t("Envelopes")) {
            Picker(t("Size"), selection: $e.media) {
              ForEach(Envelope.kinds.filter { driver.sizes[$0] != nil }, id: \.self) {
                Text($0 + "  ·  " + (Envelope.sizes[$0] ?? "")).tag($0)
              }
            }
            Button(t("Take from letter"), action: fromLetter)
          }
          address("To", $e.recipient)
          address("From", $e.sender)
          Section(t("Style")) {
            Stepper("\(Int(e.size)) pt", value: $e.size, in: 9...24)
            Toggle(t("Serif"), isOn: $e.serif)
            Toggle(t("Bold"), isOn: $e.bold)
            Toggle(t("Field labels"), isOn: $e.labels)
            Toggle(t("Turn 180"), isOn: $e.flip)
          }
        }.formStyle(.grouped)
        Button(t("Outline on A4")) {
          trial = true
          if m.files.isEmpty { go() } else { replace = true }
        }.disabled(!fits || e.recipient.isEmpty || !m.free)
        Button(t("To print")) {
          trial = false
          if m.files.isEmpty { go() } else { replace = true }
        }
          .buttonStyle(.borderedProminent).controlSize(.large).padding(.bottom)
          .disabled(!fits || e.recipient.isEmpty || !m.free)
      }.frame(minWidth: 308, idealWidth: 340, maxWidth: 400)
    }.onAppear {
      if let saved = try? JSONDecoder().decode(Envelope.self, from: stored) { e = saved }
      update()
    }.onChange(of: e) { _, _ in update() }
      .confirmationDialog(t("Replace list"), isPresented: $replace) {
        Button(t("Continue")) { go() }
      }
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
