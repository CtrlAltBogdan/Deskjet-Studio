import PDFKit
import SwiftUI
import UniformTypeIdentifiers

final class Draft: ObservableObject {
  @Published var paper = Paper()
  @Published var page = 0
  @Published var chosen: UUID?
  @Published var message = ""
  @Published var image: NSImage?
  @Published var clipped = Set<UUID>()
  @Published var past = [Paper]()
  @Published var future = [Paper]()
  var lastTrack = Date.distantPast
  var stepping = false
  var revision = 0
  let writes = DispatchQueue(label: "local.deskjet.draft")
  var saveTask: DispatchWorkItem?
  static var path: URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/Deskjet Studio/Draft.json")
  }
  init() {
    if FileManager.default.fileExists(atPath: Self.path.path) {
      do { try load(Self.path) } catch { message = error.localizedDescription }
    }
  }
  func load(_ url: URL) throws {
    var draft = try JSONDecoder().decode(Paper.self, from: Data(contentsOf: url))
    try draft.validate()
    page = 0
    chosen = nil
    paper = draft
  }
  func save(_ url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(paper).write(to: url, options: .atomic)
  }
  func render(_ changed: Bool = false) {
    revision += 1
    let token = revision
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
      guard let self, self.revision == token else { return }
      do {
        let result = try self.paper.pdf(self.page)
        self.image = result.0.page(at: 0)?.thumbnail(
          of: CGSize(width: 1190, height: 1684), for: .mediaBox)
        self.clipped = result.1
        self.message = ""
      } catch {
        self.message = error.localizedDescription
        self.image = nil
      }
    }
    if changed {
      saveTask?.cancel()
      let copy = paper
      let task = DispatchWorkItem {
        do {
          let path = Draft.path
          try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
          try JSONEncoder().encode(copy).write(to: path, options: .atomic)
        } catch { DispatchQueue.main.async { self.message = error.localizedDescription } }
      }
      saveTask = task
      writes.asyncAfter(deadline: .now() + 0.35, execute: task)
    }
  }
  func newPage(_ blocks: [Block]) {
    if paper.pages.count >= 300 {
      message = t("Limit reached")
      return
    }
    if paper.pages[page].isEmpty {
      paper.pages[page] = blocks
    } else {
      paper.pages.append(blocks)
      page = paper.pages.count - 1
    }
    chosen = blocks.first?.id
  }
  func add(_ block: Block) {
    paper.pages[page].append(block)
    chosen = block.id
  }
  func transfer(_ m: Center) {
    do {
      let (pdf, overflow) = try paper.pdf()
      guard overflow.isEmpty else { throw Failure("Text overflow") }
      guard !paper.pages.contains(where: { $0.isEmpty }) else { throw Failure("Blank page") }
      m.stage(pdf, t("Composition"))
    } catch { message = error.localizedDescription }
  }
}
struct Board: View {
  @ObservedObject var d: Draft
  @ObservedObject var m: Center
  @LocalState var size = 0
  @LocalState var replace = false
  @LocalState var importing = false
  @LocalState var signing = false
  @LocalState var start: Block?
  @LocalState var snap = true
  let sizes = [(35, 45), (40, 60), (90, 130), (100, 150), (130, 180), (150, 200)]
  var body: some View {
    HSplitView {
      VStack {
        HStack {
          Menu {
            ForEach(Paper.styles.indices, id: \.self) { i in
              Button(t(Paper.styles[i])) { d.newPage(Paper.letter(i)) }
            }
          } label: {
            Label(t("Letter"), systemImage: "doc.text")
          }.fixedSize()
          Menu {
            Button(t("Draw signature")) { signing = true }
            Button(t("Signature file") + "…") { mark(Block(x: 20, y: 250, w: 64, h: 24, role: 5)) }
            Button(t("Logo") + "…") { mark(Block(x: 150, y: 12, w: 40, h: 20, role: 5)) }
          } label: {
            Label(t("Sign"), systemImage: "signature")
          }.fixedSize()
          Button {
            d.step(back: true)
          } label: {
            Label(t("Undo"), systemImage: "arrow.uturn.backward").labelStyle(.iconOnly).help(t("Undo"))
          }.disabled(d.past.isEmpty).keyboardShortcut("z", modifiers: [.command, .option])
          Button {
            d.step(back: false)
          } label: {
            Label(t("Redo"), systemImage: "arrow.uturn.forward").labelStyle(.iconOnly).help(t("Redo"))
          }.disabled(d.future.isEmpty).keyboardShortcut("z", modifiers: [.command, .option, .shift])
          Button {
            d.add(Block(x: 20, y: 20, w: 130, h: 30, text: t("Text")))
          } label: {
            Label(t("Text"), systemImage: "textformat").labelStyle(.iconOnly).help(t("Text"))
          }
          Button {
            photos(false)
          } label: {
            Label(t("Photo"), systemImage: "photo").labelStyle(.iconOnly).help(t("Photo"))
          }
          Button {
            m.section = 7
          } label: {
            Label(t("Envelopes"), systemImage: "envelope").labelStyle(.iconOnly).help(t("Envelopes"))
          }
          Spacer()
          Menu(t("Project")) {
            Button(t("Save")) { save() }
            Button(t("Open")) { importing = true }
            Button(t("Save PDF")) { export() }
          }.fixedSize()
        }
        GeometryReader { g in
          let scale = min((g.size.width - 30) / 210, (g.size.height - 30) / 297)
          ZStack(alignment: .topLeading) {
            Color.white
            if let im = d.image { Image(nsImage: im).resizable().allowsHitTesting(false) }
            ForEach(0..<21, id: \.self) { i in
              Text(i % 5 == 0 ? "\(i*10)" : "·").font(.system(size: 8)).foregroundStyle(.secondary)
                .offset(x: Double(i) * 10 * scale, y: -14)
            }
            ForEach(0..<30, id: \.self) { i in
              Text(i % 5 == 0 ? "\(i*10)" : "·").font(.system(size: 8)).foregroundStyle(.secondary)
                .offset(x: -18, y: Double(i) * 10 * scale)
            }
            ForEach(d.paper.pages[d.page]) { block in overlay(block, scale) }
          }.frame(width: 210 * scale, height: 297 * scale).shadow(
            color: .black.opacity(0.18), radius: 3
          ).position(x: g.size.width / 2 + 6, y: g.size.height / 2 + 5)
        }
        HStack {
          Button {
            d.page -= 1
            d.chosen = nil
          } label: {
            Image(systemName: "chevron.left")
          }.disabled(d.page == 0)
          Text("\(d.page+1) / \(d.paper.pages.count)").monospacedDigit()
          Button {
            d.page += 1
            d.chosen = nil
          } label: {
            Image(systemName: "chevron.right")
          }.disabled(d.page + 1 >= d.paper.pages.count)
          Button {
            d.newPage([])
          } label: {
            Image(systemName: "plus")
          }
          Button {
            let i = d.page
            d.page = max(0, i - 1)
            d.chosen = nil
            d.paper.pages.remove(at: i)
          } label: {
            Image(systemName: "minus")
          }.disabled(d.paper.pages.count == 1 || !d.paper.pages[d.page].isEmpty)
        }
      }.padding().frame(minWidth: 340)
      VStack {
        Form {
          Section("A4 · mm") {
            Toggle(t("Snap"), isOn: $snap)
            Toggle(t("Cut marks"), isOn: $d.paper.marks)
            Toggle(
              t("Page numbers"),
              isOn: Binding(
                get: { d.paper.numbered == true }, set: { d.paper.numbered = $0 ? true : nil }))
            Picker(t("Photo box"), selection: $size) {
              ForEach(sizes.indices, id: \.self) { i in Text("\(sizes[i].0) × \(sizes[i].1)").tag(i)
              }
            }
            Button(t("Pack photos")) { photos(true) }
            Text(t("Fill notice")).font(.caption).foregroundStyle(.secondary)
          }
          if let i = d.paper.pages[d.page].firstIndex(where: { $0.id == d.chosen }) {
            let item = d.paper.pages[d.page][i]
            Inspector(
              b: Binding(
                get: { d.paper.pages[d.page].first(where: { $0.id == item.id }) ?? item },
                set: { value in
                  if let index = d.paper.pages[d.page].firstIndex(where: { $0.id == item.id }) {
                    d.paper.pages[d.page][index] = value
                  }
                }), d: d
            ).id(item.id)
          } else {
            Text(t("Select block"))
          }
        }.formStyle(.grouped)
        if !d.message.isEmpty || !d.clipped.isEmpty {
          Text(d.message.isEmpty ? t("Text overflow") : d.message).foregroundStyle(.orange).padding(
            .horizontal)
          if !d.clipped.isEmpty {
            Button(t("Continue on next page")) { d.flow() }
          }
        }
        Button(t("To print")) { if m.files.isEmpty { d.transfer(m) } else { replace = true } }
          .buttonStyle(.borderedProminent).controlSize(.large).padding(.bottom)
      }.frame(minWidth: 308, idealWidth: 330, maxWidth: 395)
    }.onAppear { d.render() }.onChange(of: d.paper) { old, _ in
      d.track(old)
      d.render(true)
    }.onChange(of: d.page)
    { _, _ in d.render() }
    .sheet(isPresented: $signing) {
      SignaturePad { png in
        d.add(Block(x: 20, y: 250, w: 64, h: 24, photo: png, role: 5))
      }
    }
    .confirmationDialog(t("Replace list"), isPresented: $replace) {
      Button(t("Continue")) { d.transfer(m) }
    }
    .confirmationDialog(t("Replace draft"), isPresented: $importing) {
      Button(t("Open")) { load() }
    }
  }
  func overlay(_ b: Block, _ s: Double) -> some View {
    let selected = d.chosen == b.id
    return Rectangle().strokeBorder(
      d.clipped.contains(b.id) ? Color.red : Color.accentColor.opacity(selected ? 1 : 0.18),
      lineWidth: selected ? 2 : 1
    )
    .contentShape(Rectangle()).gesture(drag(b, s, false))
    .overlay(alignment: .bottomTrailing) {
      if selected {
        Circle().fill(Color.accentColor).frame(width: 14, height: 14).gesture(drag(b, s, true))
      }
    }
    .frame(width: b.w * s, height: b.h * s).offset(x: b.x * s, y: b.y * s)
  }
  func drag(_ b: Block, _ s: Double, _ resize: Bool) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { v in
      d.chosen = b.id
      guard let i = d.paper.pages[d.page].firstIndex(where: { $0.id == b.id }) else { return }
      var item = start ?? b
      start = item
      func adjust(_ value: Double) -> Double { snap ? value.rounded() : value }
      let dx = v.translation.width / s
      let dy = v.translation.height / s
      if resize {
        item.w = adjust(item.w + dx)
        item.h = adjust(item.h + dy)
      } else {
        item.x = adjust(item.x + dx)
        item.y = adjust(item.y + dy)
      }
      item.limit()
      d.paper.pages[d.page][i] = item
    }.onEnded { _ in start = nil }
  }
  func photos(_ many: Bool) {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.image]
    p.allowsMultipleSelection = many
    guard p.runModal() == .OK else { return }
    do {
      let pictures = try p.urls.map { url -> Data in
        guard let image = try Source(url).image else { throw Failure("Cannot open file") }
        return try Formats.data(image, type: .png)
      }
      let w = Double(sizes[size].0)
      let h = Double(sizes[size].1)
      if many {
        var packed = d.paper
        packed.pack(pictures, width: w, height: h)
        try packed.validate()
        d.paper = packed
        d.page = packed.pages.count - 1
        d.chosen = nil
      } else {
        d.add(Block(x: 10, y: 12, w: w, h: h, photo: pictures[0]))
      }
    } catch { d.message = error.localizedDescription }
  }
  func mark(_ block: Block) {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.image]
    guard p.runModal() == .OK, let url = p.url else { return }
    do {
      guard let image = try Source(url).image else { throw Failure("Cannot open file") }
      var b = block
      b.photo = try Formats.data(image, type: .png)
      d.add(b)
    } catch { d.message = error.localizedDescription }
  }
  func save() {
    let p = NSSavePanel()
    p.allowedContentTypes = [.json]
    p.nameFieldStringValue = "Deskjet.json"
    if p.runModal() == .OK, let url = p.url {
      do { try d.save(url) } catch { d.message = error.localizedDescription }
    }
  }
  func load() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.json]
    if p.runModal() == .OK, let url = p.url {
      do { try d.load(url) } catch { d.message = error.localizedDescription }
    }
  }
  func export() {
    do {
      let (doc, overflow) = try d.paper.pdf()
      guard overflow.isEmpty else { throw Failure("Text overflow") }
      let p = NSSavePanel()
      p.allowedContentTypes = [.pdf]
      p.nameFieldStringValue = "A4.pdf"
      if p.runModal() == .OK, let url = p.url, !doc.write(to: url) { throw Failure("PDF error") }
    } catch { d.message = error.localizedDescription }
  }
}
struct Inspector: View {
  @Binding var b: Block
  @ObservedObject var d: Draft
  var body: some View {
    Section(t("Layout")) {
      if b.rule == true {
        Text(t("Line"))
      } else if b.photo == nil {
        TextEditor(text: $b.text).frame(minHeight: 105)
        Stepper("\(Int(b.size)) pt", value: $b.size, in: 6...96)
        Toggle(t("Bold"), isOn: $b.bold)
        Picker(t("Font"), selection: $b.font) {
          Text(t("System font")).tag(String?.none)
          ForEach(Block.fonts, id: \.self) { Text($0).tag(Optional($0)) }
        }
        Picker(t("Align"), selection: $b.align) {
          ForEach(["left", "center", "right"].indices, id: \.self) { i in
            Image(systemName: "text.align" + ["left", "center", "right"][i]).tag(i)
          }
        }.pickerStyle(.segmented)
      } else if let cg = b.image {
        let dpi = Int(min(Double(cg.width) / b.w, Double(cg.height) / b.h) * 25.4)
        Text("\(dpi) ppi").foregroundStyle(dpi < 180 ? Color.orange : Color.secondary)
      }
      HStack {
        dimension("X", \.x)
        dimension("Y", \.y)
      }
      HStack {
        dimension("↔", \.w)
        dimension("↕", \.h)
      }
      HStack {
        Button(t("Duplicate")) {
          var c = b
          c.id = UUID()
          c.y += 6
          c.x += 6
          c.limit()
          d.add(c)
        }
        Spacer()
        Button(role: .destructive) {
          let id = b.id
          d.chosen = nil
          d.paper.pages[d.page].removeAll { $0.id == id }
        } label: {
          Image(systemName: "trash")
        }
      }
    }
  }
  func dimension(_ label: String, _ k: WritableKeyPath<Block, Double>) -> some View {
    TextField(
      label,
      value: Binding(
        get: { b[keyPath: k] },
        set: { n in
          var copy = b
          copy[keyPath: k] = n
          copy.limit()
          b = copy
        }), format: .number.precision(.fractionLength(0...1)))
  }
}
extension Draft {
  func track(_ old: Paper) {
    if stepping {
      stepping = false
      return
    }
    future = []
    // Typing and dragging within a second is one step.
    if Date().timeIntervalSince(lastTrack) > 1 || past.isEmpty {
      past.append(old)
      if past.count > 60 { past.removeFirst() }
    }
    lastTrack = Date()
  }
  func step(back: Bool) {
    guard let target = back ? past.popLast() : future.popLast() else { return }
    if back { future.append(paper) } else { past.append(paper) }
    stepping = true
    page = min(page, target.pages.count - 1)
    chosen = nil
    paper = target
  }
  func flow() {
    var copy = paper
    copy.flow(page)
    if copy != paper { paper = copy } else { message = t("Text overflow") }
  }
}
