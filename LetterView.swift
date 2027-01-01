// Deskjet Studio, GPL-2.0-or-later
// Letters: gallery of samples and the editor for one letter.
import PDFKit
import SwiftUI

/// Live pictures of letters, drawn off the main thread and kept while the app runs.
final class Thumbs: ObservableObject {
  @Published private(set) var done = [String: NSImage]()
  private var asked = Set<String>()
  private let queue = DispatchQueue(label: "local.deskjet.thumbs", qos: .userInitiated)
  static func example(_ sample: Specimen, _ lang: String, _ hand: Bool) -> Letter {
    var l = Letter()
    l.fill(sample, lang)
    l.hand = hand
    l.style = sample.group == "family" && sample.id != "school" && sample.id != "empty" ? 4 : 0
    if l.style == 4 { l.size = 13 }
    if !hand {
      let names = [
        "de": ("Max Beispiel", "Beispielweg 3", "Musterstadt"), "ru": ("Анна Примерова", "ул. Примерная, 3", "Москва"),
        "en": ("Alex Sample", "3 Sample Street", "London"), "uk": ("Олена Зразкова", "вул. Зразкова, 3", "Київ"),
      ]
      let n = names[lang] ?? names["de"]!
      l.from = Address(name: n.0, street: n.1, zip: lang == "ru" ? "101000" : "12345", city: n.2)
      l.to = l.from
      l.to.name = ["de": "Beispielamt", "ru": "Ведомство", "en": "Sample Office", "uk": "Установа"][lang] ?? ""
    }
    return l
  }
  static func draw(_ letter: Letter, _ page: Int = 0, _ scale: Double) -> NSImage? {
    guard let doc = try? letter.paper().pdf(page).0, let p = doc.page(at: 0) else { return nil }
    return p.thumbnail(of: CGSize(width: 595 * scale, height: 842 * scale), for: .mediaBox)
  }
  func ask(_ key: String, _ letter: @escaping () -> Letter) {
    guard asked.insert(key).inserted else { return }
    queue.async {
      let im = Self.draw(letter(), 0, 0.9)
      DispatchQueue.main.async { self.done[key] = im }
    }
  }
}
struct LetterView: View {
  @ObservedObject var m: Center
  @ObservedObject var desk: Desk
  var body: some View {
    if desk.writing { LetterEditor(m: m, desk: desk) } else { LetterGallery(m: m, desk: desk) }
  }
}
struct LetterGallery: View {
  @ObservedObject var m: Center
  @ObservedObject var desk: Desk
  @StateObject private var thumbs = Thumbs()
  @AppStorage("letterLang") private var lang = "de"
  @AppStorage("letterHand") private var hand = false
  @LocalState private var group = ""
  @LocalState private var query = ""
  @LocalState private var gone: String?
  let samples = Samples.shared
  /// Words of the sample in the interface language and in the letter language.
  func matches(_ s: Specimen) -> Bool {
    let q = query.trimmingCharacters(in: .whitespaces)
    if q.isEmpty { return group.isEmpty || s.group == group }
    return s.title.values.contains { $0.localizedCaseInsensitiveContains(q) }
      || [lang, Library.language].contains { s.text[$0].map { ($0.s + $0.b).localizedCaseInsensitiveContains(q) } ?? false }
  }
  func chip(_ id: String, _ name: String) -> some View {
    Button(name) {
      group = id
      query = ""
    }.buttonStyle(.plain).font(.callout.weight(group == id ? .semibold : .regular))
      .padding(.vertical, 5).padding(.horizontal, 11)
      .background(group == id ? Color.accentColor : Color.primary.opacity(0.07), in: Capsule())
      .foregroundStyle(group == id ? Color.white : Color.primary)
  }
  func card(_ key: String, _ title: String, _ under: String, _ icon: String, note: Bool = false, _ letter: @escaping () -> Letter, _ tap: @escaping () -> Void) -> some View {
    Button(action: tap) {
      VStack(alignment: .leading, spacing: 8) {
        ZStack(alignment: .top) {
          Color.white
          if let im = thumbs.done[key] {
            Image(nsImage: im).resizable().interpolation(.high).scaledToFit()
          } else {
            ProgressView().controlSize(.small).padding(.top, 90)
          }
        }.frame(width: 178, height: 252).clipShape(RoundedRectangle(cornerRadius: 4))
          .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.gray.opacity(0.3), lineWidth: 0.6))
          .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
          .overlay(alignment: .topTrailing) {
            if note {
              Image(systemName: "clock.badge.exclamationmark.fill").foregroundStyle(.white).padding(5)
                .background(Color.orange, in: Circle()).padding(6).help(t("Has deadline"))
            }
          }
        HStack(alignment: .top, spacing: 6) {
          Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 18)
          VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            if !under.isEmpty { Text(under).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
          }
        }.frame(width: 178, alignment: .topLeading).frame(minHeight: 48, alignment: .top)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).onAppear { thumbs.ask(key, letter) }.accessibilityLabel(title)
  }
  let columns = [GridItem(.adaptive(minimum: 186), spacing: 18, alignment: .top)]
  func heading(_ text: String) -> some View {
    Text(text).font(.title3.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
  }
  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 10) {
        HStack(spacing: 14) {
          TextField(t("Search letters"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
          Spacer()
          Toggle(t("Form by hand"), isOn: $hand).toggleStyle(.switch).controlSize(.small)
          HelpMark("form")
          Picker(t("Letter language"), selection: $lang) {
            ForEach(Letter.languages, id: \.self) { Text($0.uppercased()).tag($0) }
          }.pickerStyle(.segmented).fixedSize()
        }
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 7) {
            chip("", t("All"))
            ForEach(samples.groups, id: \.self) { chip($0, t("group " + $0)) }
          }
        }
      }.padding(14)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          if query.isEmpty && group.isEmpty {
            heading(t("Start here"))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
              if !desk.letter.kind.isEmpty && (desk.edited || !desk.letter.to.empty || !desk.letter.fields.isEmpty) {
                let now = desk.letter
                card(
                  "now \(now.hashValueForCard)", t("Continue letter"),
                  now.name.isEmpty ? now.filled(now.subject) : now.name, "pencil.and.outline", { now }
                ) { desk.writing = true }
              }
              if let empty = samples["empty"] {
                card("empty " + lang, t("Empty letter"), "", "doc", { Thumbs.example(empty, lang, false) }) {
                  desk.start(empty, lang)
                  desk.letter.hand = false
                }
                card("lines " + lang, t("Lined form"), "", "pencil.line", { Thumbs.example(empty, lang, true) }) {
                  desk.start(empty, lang)
                  desk.letter.hand = true
                }
              }
            }
            if !desk.saved.isEmpty {
              heading(t("My letters"))
              LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(desk.saved, id: \.name) { l in
                  card("my \(l.name) \(l.hashValueForCard)", l.name, l.to.name, "tray.full", { l }) {
                    desk.letter = l
                    desk.writing = true
                  }.contextMenu { Button(t("Delete")) { gone = l.name } }
                }
              }
            }
          }
          ForEach(samples.groups, id: \.self) { g in
            let list = samples.kinds.filter { $0.group == g && $0.id != "empty" && matches($0) }
            if !list.isEmpty {
              heading(t("group " + g))
              LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(list) { s in
                  card(
                    "\(s.id) \(lang) \(hand)", s.name(Library.language),
                    lang == Library.language ? "" : s.name(lang), s.icon, note: s.note != nil,
                    { Thumbs.example(s, lang, hand) }
                  ) {
                    desk.start(s, lang)
                    desk.letter.hand = hand
                  }
                }
              }
            }
          }
          if !samples.kinds.contains(where: { $0.id != "empty" && matches($0) }) {
            Text(t("Nothing found")).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(40)
          }
          Text(t("No legal advice")).font(.caption).foregroundStyle(.secondary).padding(.top, 8)
        }.padding(18)
      }
    }
    .confirmationDialog(
      t("Delete") + " “\(gone ?? "")”?", isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } })
    ) { Button(t("Delete"), role: .destructive) { if let gone { desk.forget(gone) } } }
  }
}
extension Letter {
  /// Changes whenever the letter looks different.
  var hashValueForCard: Int { (try? JSONEncoder().encode(self)).map { [UInt8]($0).hashValue } ?? 0 }
}
struct StyleThumb: View {
  let style: Int
  var body: some View {
    Canvas { c, s in
      func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double = 1.6, _ shade: Double = 0.55) {
        c.fill(
          Path(CGRect(x: x / 210 * s.width, y: y / 297 * s.height, width: w / 210 * s.width, height: h)),
          with: .color(Color(white: shade)))
      }
      c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.white))
      let up = style == 1 ? 24.0 : 0
      var y = 120.0
      switch style {
      case 0, 1:
        bar(25, 18, 50, 2.4, 0.3)
        for i in 0..<3 { bar(25, 66 - up + Double(i) * 10, 60) }
        for i in 0..<3 { bar(130, 60 - up + Double(i) * 10, 44) }
        y = 118 - up
      case 2:
        bar(22, 18, 90, 4, 0.25)
        bar(22, 42, 168, 1, 0.2)
        for i in 0..<3 { bar(22, 58 + Double(i) * 10, 60) }
        bar(150, 58, 40)
        y = 108
      case 3:
        for i in 0..<3 { bar(22, 20 + Double(i) * 10, 55) }
        for i in 0..<3 { bar(125, 54 + Double(i) * 10, 60) }
        y = 108
      default:
        bar(25, 22, 50)
        y = 42
      }
      if style != 4 { bar(25, y, 90, 2.4, 0.3) }
      var line = y + 16
      while line < 232 {
        bar(25, line, line > 222 ? 80 : 160, 1.2, 0.75)
        line += 11
      }
      bar(25, 252, 50)
    }.frame(width: 42, height: 59.4)
  }
}
struct LetterEditor: View {
  @ObservedObject var m: Center
  @ObservedObject var desk: Desk
  @LocalState private var images = [NSImage]()
  @LocalState private var page = 0
  @LocalState private var task: DispatchWorkItem?
  @LocalState private var signing = false
  @LocalState private var replace = false
  @LocalState private var board = false
  @LocalState private var next = ""
  @LocalState private var naming = false
  @LocalState private var name = ""
  @LocalState private var issue = ""
  var l: Letter { desk.letter }
  var sample: Specimen? { Samples.shared[l.kind] }

  func draw() {
    task?.cancel()
    let letter = l
    let work = DispatchWorkItem {
      let paper = letter.paper()
      let list = paper.pages.indices.compactMap { i -> NSImage? in
        guard let p = try? paper.pdf(i).0.page(at: 0) else { return nil }
        return p.thumbnail(of: CGSize(width: 1190, height: 1684), for: .mediaBox)
      }
      DispatchQueue.main.async {
        guard letter == desk.letter else { return }
        images = list
        page = min(page, max(0, list.count - 1))
      }
    }
    task = work
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.12, execute: work)
  }
  func pdf() -> PDFDocument? {
    do {
      let (doc, clipped) = try l.paper().pdf()
      guard clipped.isEmpty else { throw Failure("Text overflow") }
      issue = ""
      return doc
    } catch {
      issue = error.localizedDescription
      return nil
    }
  }
  func go() {
    guard let doc = pdf() else { return }
    let title = l.name.isEmpty ? sample?.name(Library.language) ?? t("Letters") : l.name
    m.stage(doc, title)
    m.prefs.options["ColorModel"] = l.decor.id.isEmpty || l.decor.gray ? "Gray" : "RGB"
  }
  func export() {
    guard let doc = pdf() else { return }
    let p = NSSavePanel()
    p.allowedContentTypes = [.pdf]
    p.nameFieldStringValue = (l.name.isEmpty ? sample?.name(l.lang) ?? "Brief" : l.name).replacingOccurrences(of: "/", with: "-") + ".pdf"
    if p.runModal() == .OK, let url = p.url, !doc.write(to: url) { issue = t("PDF error") }
  }
  func toBoard() {
    let d = m.draft
    d.past.append(d.paper)
    d.future = []
    d.page = 0
    d.chosen = nil
    d.paper = l.paper()
    d.render(true)
    m.section = 6
  }
  func speak(_ lang: String) {
    if desk.edited { next = lang } else { desk.translate(lang) }
  }
  func options(_ list: [String], _ key: WritableKeyPath<Letter, String>) -> some View {
    Menu {
      ForEach(list, id: \.self) { s in Button(s) { desk.letter[keyPath: key] = s } }
    } label: {
      Image(systemName: "text.badge.plus")
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(t("Ready phrases"))
  }
  var preview: some View {
    VStack(spacing: 10) {
      HStack {
        Button { desk.writing = false } label: { Label(t("All samples"), systemImage: "chevron.left") }
        Spacer()
        if let sample {
          Label(sample.name(Library.language), systemImage: sample.icon).font(.headline).lineLimit(1)
        }
        Spacer()
        Menu {
          Button(t("Save to my letters")) {
            name = l.name.isEmpty ? sample?.name(Library.language) ?? "" : l.name
            naming = true
          }
          Button(t("Save PDF"), action: export)
          Button(t("Open as layout")) { board = true }
        } label: {
          Label(t("More"), systemImage: "ellipsis.circle")
        }.fixedSize()
      }
      GeometryReader { g in
        let k = min((g.size.width - 24) / 210, (g.size.height - 16) / 297)
        ZStack {
          Color.white
          if images.indices.contains(page) { Image(nsImage: images[page]).resizable().interpolation(.high) }
        }.frame(width: max(1, 210 * k), height: max(1, 297 * k)).shadow(color: .black.opacity(0.2), radius: 7, y: 3)
          .position(x: g.size.width / 2, y: g.size.height / 2)
          .accessibilityLabel(t("Letter") + " \(page + 1) / \(images.count)")
      }
      if images.count > 1 {
        HStack {
          Button { page -= 1 } label: { Image(systemName: "chevron.left") }.disabled(page == 0)
          Text("\(page + 1) / \(images.count)").monospacedDigit()
          Button { page += 1 } label: { Image(systemName: "chevron.right") }.disabled(page + 1 >= images.count)
        }.deskGlass()
      }
    }.padding(16).frame(minWidth: 360, maxWidth: .infinity)
  }
  var body: some View {
    HSplitView {
      preview
      VStack(spacing: 0) {
        Form {
          if let note = sample?.note?[Library.language] {
            Section {
              Label(note, systemImage: "clock.badge.exclamationmark").font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }.listRowBackground(Color.orange.opacity(0.14))
          }
          looks
          if !l.blanks.isEmpty { blanks }
          AddressForm(title: "To", address: $desk.letter.to, contacts: desk.contacts, post: l.post)
          AddressForm(title: "From", address: $desk.letter.from, contacts: desk.contacts, post: l.post, own: true)
          words
          signature
          Section {
            DecorPicker(decor: $desk.letter.decor)
          } header: {
            Text(t("Picture"))
          }
        }.formStyle(.grouped)
        Divider()
        VStack(spacing: 8) {
          if !issue.isEmpty || !desk.issue.isEmpty {
            Text(issue.isEmpty ? desk.issue : issue).font(.caption).foregroundStyle(.orange)
          }
          if !l.missing.isEmpty && !l.hand {
            Label(t("Fields left") + ": \(l.missing.count)", systemImage: "exclamationmark.circle")
              .font(.caption).foregroundStyle(.orange)
          }
          HStack {
            Button {
              desk.envelope.from = l.from
              desk.envelope.to = l.to
              desk.envelope.more = []
              desk.envelope.post = l.post
              m.section = 7
            } label: {
              Label(t("Sign envelope"), systemImage: "envelope")
            }.disabled(l.to.empty)
            Button {
              if m.files.isEmpty { go() } else { replace = true }
            } label: {
              Label(t("To print"), systemImage: "printer")
            }.buttonStyle(.borderedProminent).disabled(!m.free)
          }.controlSize(.large)
        }.padding(12)
      }.frame(minWidth: 350, idealWidth: 400, maxWidth: 470)
    }
    .onAppear { draw() }.onChange(of: l) { _, _ in draw() }
    .sheet(isPresented: $signing) { SignaturePad { desk.letter.sign = $0 } }
    .confirmationDialog(t("Replace list"), isPresented: $replace) { Button(t("Continue")) { go() } }
    .confirmationDialog(t("Replace layout"), isPresented: $board) { Button(t("Continue"), action: toBoard) }
    .confirmationDialog(
      t("Replace text"), isPresented: Binding(get: { !next.isEmpty }, set: { if !$0 { next = "" } })
    ) { Button(t("Continue")) { desk.translate(next) } }
    .alert(t("Save to my letters"), isPresented: $naming) {
      TextField(t("Name"), text: $name)
      Button(t("Save")) { desk.keep(name.trimmingCharacters(in: .whitespaces)) }
        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
      Button(t("Cancel"), role: .cancel) {}
    } message: {
      Text(t(desk.saved.contains { $0.name == name } ? "Name replaces" : "Save letter note"))
    }
  }
  var looks: some View {
    Section {
      Picker(t("Letter language"), selection: Binding(get: { l.lang }, set: speak)) {
        ForEach(Letter.languages, id: \.self) { Text($0.uppercased()).tag($0) }
      }.pickerStyle(.segmented)
      if l.lang != Library.language, let mine = sample?.text[Library.language], l.kind != "empty" {
        DisclosureGroup(t("What it says")) {
          Text([mine.s, mine.g, mine.b, mine.c].filter { !$0.isEmpty }.joined(separator: "\n\n"))
            .font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
          Text(t("Translation note")).font(.caption).foregroundStyle(.secondary)
        }
      }
      HStack(spacing: 6) {
        ForEach(Letter.styles.indices, id: \.self) { i in
          Button { desk.letter.style = i } label: {
            VStack(spacing: 4) {
              StyleThumb(style: i).overlay(
                Rectangle().strokeBorder(l.style == i ? Color.accentColor : Color.gray.opacity(0.4), lineWidth: l.style == i ? 2 : 0.6))
              Text(i < 2 ? Letter.styles[i] : t(Letter.styles[i])).font(.system(size: 9.5)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(l.style == i ? .isSelected : [])
        }
      }
      Picker(t("Font"), selection: $desk.letter.font) {
        ForEach(Envelope.fonts, id: \.self) { Text($0).tag(Optional($0)) }
      }
      Stepper(t("Size") + "   " + String(format: "%.0f pt", l.size), value: $desk.letter.size, in: 9...18)
      if l.style < 2 {
        Toggle(isOn: $desk.letter.folds) { Asked(t("Fold marks"), "folds") }
      }
      Toggle(isOn: $desk.letter.hand) { Asked(t("Form by hand"), "form") }
    } header: {
      HStack {
        Text(t("Style"))
        HelpMark("style")
      }
    }
  }
  var blanks: some View {
    Section {
      ForEach(l.blanks, id: \.self) { key in
        TextField(
          key.prefix(1).uppercased() + key.dropFirst(),
          text: Binding(get: { l.fields[key] ?? "" }, set: { desk.letter.fields[key] = $0 }),
          prompt: Text(l.hand ? t("Line for pen") : "…"), axis: .vertical
        ).lineLimit(1...5)
      }
    } header: {
      HStack {
        Text(t("Fill in"))
        Spacer()
        Text("\(l.blanks.count - l.missing.count) / \(l.blanks.count)").monospacedDigit()
          .foregroundStyle(l.missing.isEmpty ? Color.green : Color.secondary)
      }
    } footer: {
      Text(t("Fill in note")).font(.caption).foregroundStyle(.secondary)
    }
  }
  var words: some View {
    Section(t("Text")) {
      DatePicker(t("Date"), selection: $desk.letter.date, displayedComponents: .date)
      TextField(t("Place"), text: $desk.letter.place)
      if l.style != 4 { TextField(t("Subject"), text: $desk.letter.subject, axis: .vertical).lineLimit(1...3) }
      HStack {
        TextField(t("Greeting"), text: $desk.letter.greeting)
        options(Samples.shared.greetings[l.lang] ?? [], \.greeting)
      }
      TextEditor(text: $desk.letter.body).font(.body).frame(height: 190)
        .accessibilityLabel(t("Text"))
      HStack {
        TextField(t("Closing"), text: $desk.letter.closing)
        options(Samples.shared.closings[l.lang] ?? [], \.closing)
      }
      TextField(t("Enclosures"), text: $desk.letter.extras, prompt: Text(l.lang == "de" ? "Anlagen: …" : "…"), axis: .vertical)
        .lineLimit(1...4)
    }
  }
  var signature: some View {
    Section(t("Sign")) {
      if let data = l.sign, let im = NSImage(data: data) {
        HStack {
          Image(nsImage: im).resizable().scaledToFit().frame(height: 44).padding(4).background(.white, in: RoundedRectangle(cornerRadius: 6))
          Spacer()
          Button(t("Delete")) { desk.letter.sign = nil }
        }
      }
      HStack {
        Button(t("Draw signature")) { signing = true }
        Button(t("Signature file") + "…") {
          let p = NSOpenPanel()
          p.allowedContentTypes = [.image]
          guard p.runModal() == .OK, let url = p.url else { return }
          do {
            guard let image = try Source(url).image else { throw Failure("Cannot open file") }
            desk.letter.sign = try Formats.data(image, type: .png)
          } catch { issue = error.localizedDescription }
        }
      }
      Text(t("Sign note")).font(.caption).foregroundStyle(.secondary)
    }
  }
}
