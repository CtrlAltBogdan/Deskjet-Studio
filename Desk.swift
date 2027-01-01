// Deskjet Studio, GPL-2.0-or-later
import PDFKit
import SwiftUI

/// Everything about writing: the current letter and envelope, saved letters, contacts.
final class Desk: ObservableObject {
  @Published var letter: Letter { didSet { if letter != oldValue { later("Letter.json", letter) } } }
  @Published var envelope: Envelope { didSet { if envelope != oldValue { later("Envelope.json", envelope) } } }
  @Published var saved: [Letter]
  /// False shows the gallery.
  @Published var writing = false
  @Published var issue = ""
  let contacts = Contacts()
  private var tasks = [String: DispatchWorkItem]()
  private let queue = DispatchQueue(label: "local.deskjet.desk")

  init() {
    letter = Store.load("Letter.json") ?? Letter()
    saved = Store.load("Letters.json") ?? []
    // 0.11.0 kept the envelope in the preferences; the value stays there for a rollback.
    let old = UserDefaults.standard.data(forKey: "envelope").flatMap { try? JSONDecoder().decode(Envelope.self, from: $0) }
    envelope = Store.load("Envelope.json") ?? old ?? Envelope()
    if letter.kind.isEmpty, let first = Samples.shared["empty"] { letter.fill(first, "de") }
    if let me = contacts.me {
      if letter.from.empty { letter.from = me }
      if envelope.from.empty { envelope.from = me }
    }
  }
  private func later<T: Encodable>(_ name: String, _ value: T) {
    tasks[name]?.cancel()
    let task = DispatchWorkItem { [weak self] in
      do { try Store.save(value, name) } catch {
        let text = error.localizedDescription
        DispatchQueue.main.async { self?.issue = text }
      }
    }
    tasks[name] = task
    queue.asyncAfter(deadline: .now() + 0.4, execute: task)
  }
  func start(_ sample: Specimen, _ lang: String) {
    var next = letter
    next.fill(sample, lang)
    next.name = ""
    next.extras = ""
    next.style = sample.group == "family" && sample.id != "school" && sample.id != "empty" ? 4 : min(letter.style, 3)
    next.date = Date()
    if next.from.empty, let me = contacts.me { next.from = me }
    letter = next
    writing = true
  }
  /// Same sample in another language. Answers move along: fields have the same order everywhere.
  func translate(_ lang: String) {
    guard let sample = Samples.shared[letter.kind] else {
      letter.lang = lang
      return
    }
    var next = letter
    let old = letter.blanks
    next.fill(sample, lang)
    let new = next.blanks
    if old.count == new.count { for (a, b) in zip(old, new) where next.fields[b] == nil { next.fields[b] = letter.fields[a] } }
    letter = next
  }
  /// The text differs from the sample, so changing the language would lose something.
  var edited: Bool {
    guard let t = Samples.shared[letter.kind]?.text[letter.lang] else { return !letter.body.isEmpty }
    return (letter.subject, letter.body) != (t.s, t.b)
  }
  func keep(_ name: String) {
    letter.name = name
    saved.removeAll { $0.name == name }
    saved.insert(letter, at: 0)
    write()
  }
  func forget(_ name: String) {
    saved.removeAll { $0.name == name }
    write()
  }
  private func write() {
    do { try Store.save(saved, "Letters.json") } catch { issue = error.localizedDescription }
  }
}
/// Address fields with the address book, shared by letters and envelopes.
struct AddressForm: View {
  let title: String
  @Binding var address: Address
  @ObservedObject var contacts: Contacts
  let post: String
  var own = false
  var note: String?
  func field(_ label: String, _ key: WritableKeyPath<Address, String>) -> some View {
    TextField(t(label), text: Binding(get: { address[keyPath: key] }, set: { address[keyPath: key] = $0 }))
  }
  var body: some View {
    Section {
      field("Full name", \.name)
      field("Company line", \.extra)
      field("Street", \.street)
      HStack {
        field("Zip", \.zip).frame(maxWidth: 130)
        field("City", \.city)
      }
      if post == "ru" || !address.region.isEmpty { field("Region", \.region) }
      field("Country", \.country)
      if own { field("Contact line", \.contact) }
      if let issue = address.zipIssue(post) {
        Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
      }
      if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
      if !contacts.issue.isEmpty { Text(contacts.issue).font(.caption).foregroundStyle(.orange) }
    } header: {
      HStack {
        Text(t(title))
        Spacer()
        Menu {
          ForEach(contacts.list) { c in
            Button((c.mine ? "★ " : "") + c.address.title) { address = c.address }
          }
          if contacts.list.isEmpty { Text(t("Book empty")) }
          Divider()
          Button(t(own ? "Save as mine" : "Save to book")) { contacts.keep(address, mine: own) }
            .disabled(address.empty)
          Button(t("Paste address")) {
            if let text = NSPasteboard.general.string(forType: .string) { address = .parse(text) }
          }
          Button(t("Clear")) { address = Address() }
          if !contacts.list.isEmpty {
            Menu(t("Delete")) {
              ForEach(contacts.list) { c in Button(c.address.title) { contacts.remove(c.id) } }
            }
          }
        } label: {
          Label(t("Address book"), systemImage: "person.crop.circle")
        }.menuStyle(.borderlessButton).fixedSize().font(.callout)
      }
    }
  }
}
struct DecorPicker: View {
  @Binding var decor: Decor
  /// Aspect of the thumbnails follows the target.
  @LocalState private var mine = Pictures.all
  @LocalState private var issue = ""
  private static var cache = [String: NSImage]()
  static func thumb(_ id: String) -> NSImage? {
    if let hit = cache[id] { return hit }
    var d = Decor()
    d.id = id
    d.fill = true
    let size = CGSize(width: 60, height: 42)
    guard let im = Art.bitmap(d, mm: size, dpi: 80, white: true) else { return nil }
    let out = NSImage(cgImage: im, size: size)
    cache[id] = out
    return out
  }
  func add() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.image]
    guard p.runModal() == .OK, let url = p.url else { return }
    do {
      decor.id = try Pictures.add(url)
      mine = Pictures.all
      issue = ""
    } catch { issue = error.localizedDescription }
  }
  func tile<V: View>(_ id: String, _ name: String, @ViewBuilder _ content: () -> V) -> some View {
    Button {
      decor.id = id
      decor.dx = 0
      decor.dy = 0
      decor.scale = 1
    } label: {
      content().frame(width: 66, height: 46).background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
          RoundedRectangle(cornerRadius: 7).strokeBorder(
            decor.id == id ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: decor.id == id ? 2.5 : 1))
    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
      .accessibilityAddTraits(decor.id == id ? .isSelected : [])
  }
  var body: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 8)], spacing: 8) {
      tile("", t("No picture")) { Image(systemName: "nosign").foregroundStyle(.gray) }
      Button(action: add) {
        VStack(spacing: 2) {
          Image(systemName: "plus")
          Text(t("Own picture")).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(width: 66, height: 46)
          .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
          .contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
      ForEach(mine, id: \.self) { id in
        tile(id, t("Own picture")) {
          if let im = Self.thumb(id) { Image(nsImage: im).resizable().scaledToFill() }
        }.contextMenu {
          Button(t("Delete")) {
            if decor.id == id { decor.id = "" }
            Pictures.remove(id)
            mine = Pictures.all
          }
        }
      }
      ForEach(Art.scenes + Art.frames, id: \.self) { id in
        tile(id, t("art " + id)) { if let im = Self.thumb(id) { Image(nsImage: im).resizable().scaledToFit().padding(2) } }
      }
    }.onAppear { mine = Pictures.all }
      // A picture dropped on the preview appears here too.
      .onChange(of: decor.id) { _, _ in mine = Pictures.all }
    if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
    if !decor.id.isEmpty {
      if !decor.frame {
        Picker(t("Placement"), selection: $decor.place) {
          Text(t("As picture")).tag(0)
          Text(t("As background")).tag(1)
        }.pickerStyle(.segmented)
        LabeledContent(t("Size")) { Slider(value: $decor.scale, in: 0.4...2.5).frame(maxWidth: 170) }
        if decor.place == 1 {
          LabeledContent(t("Strength")) { Slider(value: $decor.fade, in: 0.08...0.45).frame(maxWidth: 170) }
        }
        if decor.file != nil && decor.place == 0 { Toggle(t("Fill the area"), isOn: $decor.fill) }
      }
      Toggle(t("Black ink only"), isOn: $decor.gray)
      if decor.dx != 0 || decor.dy != 0 || decor.scale != 1 {
        Button(t("Reset position")) {
          decor.dx = 0
          decor.dy = 0
          decor.scale = 1
        }
      }
    }
  }
}
/// The animated guide, optionally with the print button of the waiting job.
struct LoadGuide: View {
  @ObservedObject var m: Center
  let envelope: Envelope
  @Environment(\.dismiss) var dismiss
  @LocalState private var model: LoadScene?
  /// Envelope of a series that is loaded now.
  var number: Int {
    let n = max(1, envelope.all.count)
    return m.pending.isEmpty ? 0 : (n - m.pending.count % n) % n
  }
  var body: some View {
    VStack(spacing: 0) {
      if let model { GuideBody(model: model) } else { ProgressView().frame(width: 720, height: 520) }
      Divider()
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Label(t("Load empty"), systemImage: "envelope.open")
          Label(t("Load bad"), systemImage: "nosign")
        }.font(.caption).foregroundStyle(.secondary)
        Spacer()
        if m.printing {
          if !envelope.tray && envelope.all.count > 1 {
            Text("\(number + 1) / \(envelope.all.count) · " + (envelope.all.indices.contains(number) ? envelope.all[number].name : ""))
              .font(.callout).lineLimit(1)
          }
          Button(t("Cancel")) {
            if !m.pending.isEmpty { m.stop() }
            dismiss()
          }.keyboardShortcut(.cancelAction)
          Button {
            m.loaded(envelope)
          } label: {
            Label(t("Loaded print"), systemImage: "printer.fill")
          }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            .disabled(m.busy || (m.pending.isEmpty ? !m.canPrint : !m.ready))
        } else {
          Button(t("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
        }
      }.padding(14)
    }.frame(width: 720)
      .onAppear { build() }
      .onChange(of: number) { _, _ in build() }
      // Alerts belong to the window behind this sheet.
      .onChange(of: m.duplicate) { _, on in if on { dismiss() } }
      .onChange(of: m.error) { _, text in if !text.isEmpty { dismiss() } }
  }
  func build() {
    var image: CGImage?
    if let doc = try? envelope.proof(number).0, let page = doc.page(at: 0) {
      let s = page.bounds(for: .mediaBox).size
      image = page.thumbnail(of: CGSize(width: s.width * 2.2, height: s.height * 2.2), for: .mediaBox)
        .cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
    guard let p = envelope.paper else { return }
    let cm = 2.54 / 72
    model = LoadScene(
      face: image, size: CGSize(width: p.height * cm, height: p.width * cm), stock: envelope.stock,
      tray: envelope.tray, flap: t("Flap word"))
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { model?.show(0) }
  }
}
struct GuideBody: View {
  @ObservedObject var model: LoadScene
  var body: some View {
    let step = model.steps[model.step]
    VStack(spacing: 0) {
      LoadView(model: model).id(ObjectIdentifier(model)).frame(width: 720, height: 390)
        .background(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.88)], startPoint: .top, endPoint: .bottom))
        .accessibilityLabel(model.steps.map { t($0.title) + ". " + t($0.text) }.joined(separator: " "))
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 8) {
          ForEach(model.steps.indices, id: \.self) { i in
            Button {
              model.show(i)
            } label: {
              HStack(spacing: 5) {
                Image(systemName: "\(i + 1).circle.fill")
                Text(t(model.steps[i].title)).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
              }.padding(.vertical, 5).padding(.horizontal, 8).frame(maxWidth: .infinity)
                .background(i == model.step ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05), in: Capsule())
                .foregroundStyle(i == model.step ? Color.accentColor : Color.secondary)
            }.buttonStyle(.plain)
          }
        }
        HStack(alignment: .top) {
          Text(t(step.text)).font(.title3).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
          Button {
            model.show(model.step - 1)
          } label: {
            Image(systemName: "backward.end.fill")
          }.disabled(model.step == 0).help(t("Previous step"))
          Button {
            if model.playing { model.playing = false } else { model.resume() }
          } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
          }.help(t(model.playing ? "Pause" : "Play"))
          Button {
            model.show(model.step + 1)
          } label: {
            Image(systemName: "forward.end.fill")
          }.disabled(model.step == model.steps.count - 1).help(t("Next step"))
          Button {
            model.restart()
          } label: {
            Image(systemName: "arrow.counterclockwise")
          }.help(t("Start over"))
        }
      }.padding(14)
    }
  }
}
