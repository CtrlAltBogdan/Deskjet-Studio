import PDFKit
import SwiftUI
import UserNotifications

let sections = [
  "Print", "Queue", "Cartridges", "Print defects", "Paper feed", "Diagnostics", "Composition",
  "Envelopes", "Engineering", "Letters", "Colours",
]
let symbols = [
  "printer", "list.bullet.rectangle", "drop", "chart.bar.xaxis", "doc.on.doc", "waveform.path.ecg",
  "doc.badge.plus", "envelope", "wrench.and.screwdriver", "doc.text", "paintpalette",
]
/// Order on screen. The numbers stay fixed because other screens refer to them.
let areas = [("Documents", [0, 1]), ("Write", [9, 7, 6]), ("Printer", [2, 10, 3, 4, 5, 8])]
@main struct Studio: App {
  @StateObject var m = Center()
  @Environment(\.openWindow) var window
  var body: some Scene {
    Window("Deskjet Studio", id: "main") {
      Root(m: m).frame(minWidth: 940, minHeight: 645).onOpenURL { m.add([$0]) }
    }.defaultSize(width: 1120, height: 755).commands {
      CommandGroup(replacing: .newItem) {
        Button(t("New letter")) {
          window(id: "main")
          m.desk.writing = false
          m.section = 9
        }.keyboardShortcut("n")
        Button(t("Envelopes")) {
          window(id: "main")
          m.section = 7
        }.keyboardShortcut("e")
        Button(t("Composition")) {
          window(id: "main")
          m.section = 6
        }.keyboardShortcut("l")
        Button(t("Open")) {
          window(id: "main")
          m.open()
        }.keyboardShortcut("o")
        Button(t("Print")) { m.requestPrint() }.keyboardShortcut("p").disabled(
          !m.canPrint || m.section != 0)
        Button(t("Save PDF")) { m.export() }.keyboardShortcut("s").disabled(
          m.output == nil || m.section != 0)
        Button(t("Refresh")) { m.refresh() }.keyboardShortcut("r")
      }
      CommandGroup(replacing: .help) {
        Button(t("What to choose")) {
          window(id: "main")
          m.answers = true
        }.keyboardShortcut("?")
      }
    }
    MenuBarExtra("Deskjet 980C", systemImage: "printer") {
      Text(m.device.status)
      Text("CUPS · " + m.stateText)
      ForEach(1...2, id: \.self) { i in
        Text("HP " + (i == 1 ? "45" : "78") + "   " + level(m.device, i))
      }
      Divider()
      ForEach(areas.flatMap(\.1), id: \.self) { i in
        Button(t(sections[i])) {
          m.section = i
          window(id: "main")
          NSApp.activate(ignoringOtherApps: true)
        }
      }
      Button(t("Refresh")) { m.refresh() }
      if !m.profiles.isEmpty {
        Menu(t("My profiles")) {
          ForEach(m.profiles.keys.sorted(), id: \.self) { name in
            Button(name) {
              if let settings = m.profiles[name] {
                m.profile = 8
                m.prefs = settings
                m.section = 0
                window(id: "main")
              }
            }
          }
        }
      }
      Button(t("Quit")) { NSApp.terminate(nil) }
    }
  }
}
func level(_ d: Device, _ i: Int) -> String {
  guard let p = d.pens[i], p.level <= 100, p.health == 0 else { return "—" }
  return "\(p.level)%"
}
struct Root: View {
  @ObservedObject var m: Center
  @AppStorage("notify") var notifications = false
  var body: some View {
    window
    .dropDestination(for: URL.self) { urls, _ in
      // The envelope screen takes a dropped picture itself.
      m.add(urls)
      return true
    }
    .onChange(of: m.files.map(\.id)) { m.render() }.onChange(of: m.prefs) { m.render() }.onChange(
      of: m.range
    ) { m.render() }.onChange(of: m.parity) { m.render() }
    .sheet(isPresented: $m.guide) {
      LoadGuide(m: m, envelope: (m.printing ? m.envelope : nil) ?? m.desk.envelope)
    }
    .sheet(isPresented: $m.answers) { HelpList() }
    .alert(
      m.error, isPresented: Binding(get: { !m.error.isEmpty }, set: { if !$0 { m.error = "" } })
    ) { Button("OK") { m.error = "" } }
    .alert(
      t("Print via HPLIP"),
      isPresented: Binding(get: { m.built != nil }, set: { if !$0 { m.built = nil } }),
      presenting: m.built
    ) { b in
      Button(t("Print")) { m.send(b) }
      Button(t("Cancel"), role: .cancel) {}
    } message: { b in
      Text(t("Sheets") + ": \(b.sheets). " + t("HPLIP confirm"))
    }
    .alert(t("Second sheet"), isPresented: $m.secondSheet) {
      Button(t("Cancel test job"), role: .destructive) { if let id = m.trial { m.control(id, 4) } }
      Button(t("Leave"), role: .cancel) {}
    } message: {
      Text(t("Second sheet note"))
    }
    .alert(t("Print again?"), isPresented: $m.duplicate) {
      Button(t("Print")) { m.printNow(true) }
      Button(t("Cancel"), role: .cancel) {}
    }
  }
  var window: some View {
    NavigationSplitView {
      List(selection: $m.section) {
        ForEach(areas, id: \.0) { area in
          Section(t(area.0)) {
            ForEach(area.1, id: \.self) { i in Label(t(sections[i]), systemImage: symbols[i]).tag(i) }
          }
        }
      }.navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 245)
        .safeAreaInset(edge: .bottom) {
          VStack(alignment: .leading, spacing: 9) {
            Label(m.device.status, systemImage: "circle.fill").foregroundStyle(
              m.device.code == 1000 ? Color.green : Color.orange
            ).font(.caption)
            ForEach(1...2, id: \.self) { i in
              HStack {
                Text(i == 1 ? "HP 45" : "HP 78")
                Spacer()
                Text(level(m.device, i)).monospacedDigit()
              }
              if let p = m.device.pens[i], p.level <= 100 && p.health == 0 {
                ProgressView(value: Double(p.level), total: 100).tint(
                  i == 1 ? Color.primary : Color.teal)
              }
            }
          }.padding().font(.callout)
        }
    } detail: {
      VStack(spacing: 0) {
        if !m.matched && !m.info.isEmpty {
          HStack {
            Label(t(m.link == 1 ? "USB silent" : "USB offline"), systemImage: "cable.connector.slash")
            if let seen = m.seen {
              Text(t("Last answer") + " " + seen.formatted(date: .omitted, time: .standard))
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button(t("Refresh")) { m.refresh() }
          }.padding(10).background(.orange.opacity(0.10))
        } else if m.device.fault || m.device.coverOpen {
          HStack {
            Label(m.device.status, systemImage: "exclamationmark.triangle.fill")
            Spacer()
            Button(
              t(
                m.device.penError
                  ? "Cartridges" : (m.device.paperFault ? "Paper feed" : "Diagnostics"))
            ) {
              m.section = m.device.penError ? 2 : (m.device.paperFault ? 4 : 5)
            }
          }.padding(10).background(.red.opacity(0.13))
        }
        if m.state == "5" || m.stalled {
          HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(m.stalled ? t("No progress") : m.reason)
            Spacer()
            Button(t("Queue")) { m.section = 1 }
          }.padding(10).background(.orange.opacity(0.13))
        }
        Group {
          switch m.section {
          case 1: QueueView(m: m)
          case 2: Supplies(m: m)
          case 3: Defects(m: m)
          case 4: Feed(m: m)
          case 5: Diagnostics(m: m, notifications: $notifications)
          case 6: Board(d: m.draft, m: m)
          case 7: EnvelopeView(m: m, desk: m.desk)
          case 8: Engineer(m: m)
          case 9: LetterView(m: m, desk: m.desk)
          case 10: ColourView(m: m, desk: m.colour)
          default: PrintView(m: m)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        if !m.free || !m.notice.isEmpty {
          Divider()
          HStack {
            if m.busy { ProgressView().controlSize(.small) }
            Text(m.notice)
            if let next = m.pending.first {
              Text(next.prompt)
              Spacer()
              if !next.prompt.isEmpty {
                Button(t("Continue")) { m.sendNext() }.disabled(!m.ready || m.busy).buttonStyle(
                  .borderedProminent)
              }
            }
            Spacer()
            if !m.pending.isEmpty {
              Button(t("Stop sequence")) { m.stop() }.disabled(m.busy)
            } else if !m.busy {
              Button {
                m.stop()
              } label: {
                Image(systemName: "xmark")
              }.buttonStyle(.plain)
            }
          }.padding(10)
        }
      }.navigationTitle(t(sections[m.section ?? 0]))
        .toolbar(id: "Deskjet") {
          ToolbarItem(id: "open") {
            Button(action: m.open) { Label(t("Open"), systemImage: "folder.badge.plus") }
          }
          ToolbarItem(id: "refresh") {
            Button(action: m.refresh) { Label(t("Refresh"), systemImage: "arrow.clockwise") }
          }
          ToolbarItem(id: "pdf") {
            Button(action: m.export) { Label(t("Save PDF"), systemImage: "square.and.arrow.up") }
              .disabled(m.output == nil || m.section != 0)
          }
          ToolbarItem(id: "print", placement: .primaryAction) {
            Button {
              m.requestPrint()
            } label: {
              Label(t("Print"), systemImage: "printer.fill")
            }.disabled(!m.canPrint || m.section != 0)
          }
        }
    }
  }
}
struct PrintView: View {
  @ObservedObject var m: Center
  @LocalState var name = ""
  @LocalState var editing: UUID?
  /// Two-sided preview: single pages instead of sheets.
  @LocalState var flat = false
  var body: some View {
    HSplitView {
      VStack(spacing: 10) {
        if !m.files.isEmpty {
          List {
            ForEach(Array(m.files.enumerated()), id: \.element.id) { i, f in
              HStack {
                if let image = f.image {
                  Image(decorative: image, scale: 1).resizable().scaledToFill().frame(
                    width: 26, height: 24
                  ).clipped().cornerRadius(4)
                } else {
                  Image(systemName: "doc.richtext")
                }
                Text(f.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if f.image != nil {
                  Button {
                    editing = editing == f.id ? nil : f.id
                    if editing != nil { m.render(focus: f.id) }
                  } label: {
                    Label(t("Edit"), systemImage: "slider.horizontal.3")
                  }.foregroundStyle(Color.accentColor)
                } else {
                  Text("\(f.pdf.pageCount)").foregroundStyle(.secondary)
                }
                if let url = f.url {
                  Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                  } label: {
                    Image(systemName: "magnifyingglass")
                  }
                }
                Button {
                  if i > 0 { m.files.swapAt(i, i - 1) }
                } label: {
                  Image(systemName: "chevron.up")
                }.disabled(i == 0)
                Button {
                  m.files.removeAll { $0.id == f.id }
                } label: {
                  Image(systemName: "xmark")
                }
              }.buttonStyle(.borderless)
                .draggable(f.id.uuidString)
                .dropDestination(for: String.self) { ids, _ in
                  guard let from = m.files.firstIndex(where: { $0.id.uuidString == ids.first }),
                    from != i
                  else { return false }
                  m.files.move(fromOffsets: IndexSet(integer: from), toOffset: from < i ? i + 1 : i)
                  return true
                }
            }
          }.frame(height: min(110, CGFloat(32 * m.files.count + 12)))
          if m.files.count == 1, let f = m.files.first, f.pdf.pageCount > 1, m.range.isEmpty,
            m.parity == 0, m.prefs.nup == 1, !m.prefs.reverse
          {
            PagesStrip(m: m, file: f)
          }
          if let pdf = m.output ?? m.lastPreview {
            if !m.problem.isEmpty { Text(m.problem).foregroundStyle(.orange) }
            if m.prefs.sides != .one {
              Picker(t("Preview"), selection: $flat) {
                Text(t("As sheets")).tag(false)
                Text(t("As pages")).tag(true)
              }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 320).padding(.top, 8)
            }
            if m.prefs.sides != .one && !flat {
              SheetsPreview(m: m, doc: pdf)
            } else {
            SheetProof(doc: pdf, index: m.page, prefs: m.prefs)
              .overlay(alignment: .topTrailing) {
                if m.output == nil { ProgressView().controlSize(.small).padding() }
              }
            HStack {
              Button {
                m.page -= 1
              } label: {
                Image(systemName: "chevron.left")
              }.disabled(m.page <= 0)
              Text("\(m.page+1) / \(pdf.pageCount)").monospacedDigit()
              Button {
                m.page += 1
              } label: {
                Image(systemName: "chevron.right")
              }.disabled(m.page >= pdf.pageCount - 1)
            }.deskGlass().padding(.bottom, 6)
            }
          } else {
            Spacer()
            if m.problem.isEmpty { ProgressView() }
            Text(m.problem).foregroundStyle(.orange)
            Spacer()
          }
        } else {
          Spacer()
          Image(systemName: "doc.on.doc").font(.system(size: 44, weight: .light)).foregroundStyle(
            .secondary)
          HStack {
            Button { m.section = 9 } label: { Label(t("Letters"), systemImage: "doc.text") }
            Button { m.section = 7 } label: { Label(t("Envelopes"), systemImage: "envelope") }
            Button { m.answers = true } label: { Label(t("What to choose"), systemImage: "questionmark.circle") }
          }.controlSize(.large)
          Text(t("Drop documents")).font(.title2.weight(.medium))
          Text("JPEG  ·  HEIC  ·  PNG  ·  TIFF  ·  WebP  ·  AVIF  ·  RAW  ·  PSD  ·  PDF").help(
            Formats.extensions
          ).font(.caption)
            .foregroundStyle(.secondary)
          Button(t("Open") + "…", action: m.open).controlSize(.large).padding(.top, 8)
          Spacer()
        }
      }.frame(minWidth: 315, maxWidth: .infinity, maxHeight: .infinity)
      VStack(spacing: 0) {
        Form {
          if let file = m.files.first(where: { $0.id == editing }) {
            PhotoEditor(m: m, file: file) { editing = nil }.id(file.id)
          }
          Section {
            if let models = driver.values["ColorModel"], models.contains("RGB"), models.contains("Gray") {
              Picker(
                selection: Binding(
                  get: { m.prefs.get("ColorModel") },
                  set: { value in
                    m.profile = 8
                    m.prefs.options["ColorModel"] = value
                  })
              ) {
                Text(t("Full colour")).tag("RGB")
                Text(t("Monochrome")).tag("Gray")
                if !["Gray", "RGB"].contains(m.prefs.get("ColorModel")) {
                  Text(optionName("ColorModel", m.prefs.get("ColorModel"))).tag(m.prefs.get("ColorModel"))
                }
              } label: {
                Asked(t("Color Model"), "colour")
              }.pickerStyle(.segmented)
            }
            if Tones.current.media[m.prefs.get("MediaType")] != nil {
              Toggle(
                isOn: Binding(
                  get: { m.prefs.tone != nil }, set: { m.prefs.raw = $0 ? nil : true })
              ) {
                Asked(t("Colour by photo"), "tone")
              }.disabled(m.prefs.native || m.prefs.get("ColorModel") != "RGB" || !Tones.current.on)
            }
            Picker(selection: $m.profile) {
              ForEach(presets.indices, id: \.self) { i in Text(t(presets[i])).tag(i) }
            } label: {
              Asked(t("Profile"), "profile")
            }.onChange(of: m.profile) {
              guard m.profile != 8 else { return }
              // A profile must not silently switch two-sided printing off.
              let (sides, edge, engine) = (m.prefs.sides, m.prefs.get("Duplex"), m.prefs.engine)
              m.prefs.preset(m.profile)
              m.prefs.engine = engine
              if sides == .auto { m.prefs.options["Duplex"] = edge }
            }
            DisclosureGroup(t("My profiles")) {
              HStack {
                TextField(t("Name"), text: $name)
                Button(t("Save")) { m.save(name) }.disabled(name.isEmpty)
              }
              ForEach(m.profiles.keys.sorted(), id: \.self) { k in
                HStack {
                  Button(k) {
                    if let s = m.profiles[k] {
                      m.profile = 8
                      m.prefs = s
                    }
                  }
                  Spacer()
                  Button {
                    m.save(k, true)
                  } label: {
                    Image(systemName: "trash")
                  }
                }
              }
            }
            if m.profile == 7 { Text(t("Try profile")).font(.caption) }
            Stepper(t("Copies") + "   \(m.copies)", value: $m.copies, in: 1...99)
            TextField(text: $m.range, prompt: Text("1-3, 5")) { Asked(t("Pages"), "pages") }
            Picker(t("Which pages"), selection: $m.parity) {
              Text(t("All")).tag(0)
              Text(t("Odd")).tag(1)
              Text(t("Even")).tag(2)
            }.pickerStyle(.segmented)
            Toggle(t("Reverse"), isOn: $m.prefs.reverse)
          } header: {
            HStack {
              Text(t("Print"))
              Spacer()
              Button { m.answers = true } label: { Label(t("What to choose"), systemImage: "questionmark.circle") }
                .controlSize(.small)
            }
          }
          SidesPicker(m: m)
          paperControls
          layoutControls
          if let file = m.files.first(where: { $0.id == editing }) { PhotoPrint(m: m, file: file) }
          Estimate(m: m)
          settings
        }.formStyle(.grouped)
        Divider()
        Button {
          m.requestPrint()
        } label: {
          Label(m.canPrint || m.output == nil ? t("Print") : m.phase, systemImage: "printer.fill")
            .frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(
          !m.canPrint
        ).padding()
      }.frame(minWidth: 345, idealWidth: 380, maxWidth: 475)
    }
  }
  var paperControls: some View {
    Section(t("Paper")) {
      Picker(
        selection: Binding(
          get: { m.prefs.get("PageSize") },
          set: {
            m.profile = 8
            m.prefs.options["PageSize"] = $0
          })
      ) {
        let sizes = driver.values["PageSize"] ?? []
        ForEach(everyday.filter(sizes.contains), id: \.self) { Text(optionName("PageSize", $0)).tag($0) }
        Divider()
        ForEach(sizes.filter { !everyday.contains($0) }, id: \.self) { Text(optionName("PageSize", $0)).tag($0) }
      } label: {
        Asked(t("Paper size"), "size")
      }
      option("MediaType", "media")
      Stepper(value: $m.prefs.weight, in: 50...350, step: 5) {
        Asked(t("Weight") + "   \(m.prefs.weight) g/m²", "weight")
      }
      option("StpQuality", "quality")
    }
  }
  var layoutControls: some View {
    Section {
      Toggle(t("Landscape"), isOn: $m.prefs.landscape)
      Toggle(t("Auto rotate"), isOn: $m.prefs.auto)
      Toggle(t("Fit"), isOn: $m.prefs.fit)
      Picker(selection: $m.prefs.nup) {
        ForEach([1, 2, 4, 6, 9], id: \.self) { Text("\($0)").tag($0) }
      } label: {
        Asked(t("Per sheet"), "nup")
      }
      Picker(selection: $m.prefs.photo) {
        Text(t("Off")).tag(0)
        Text("9 × 13 cm").tag(1)
        Text("10 × 15 cm").tag(2)
        Text("13 × 18 cm").tag(3)
        Text("15 × 20 cm").tag(4)
        Text(t("Custom size")).tag(5)
      } label: {
        Asked(t("Photo box"), "photo")
      }
      if m.prefs.photo == 5 {
        HStack {
          TextField(t("Width cm"), value: centimetres(\.photoW, 100), format: .number)
          TextField(t("Height cm"), value: centimetres(\.photoH, 150), format: .number)
        }
      }
      if let dpi = m.files.compactMap({ resolution($0, m.prefs) }).min() {
        Text("\(Int(dpi)) dpi" + (dpi < 150 ? " · " + t("Low resolution") : "")).font(.caption)
          .foregroundStyle(dpi < 150 ? Color.orange : Color.secondary)
      }
      Stepper(value: $m.prefs.margin, in: 0...60) {
        Asked(t("Margins") + "   \(Int(m.prefs.margin)) mm", "margins")
      }
      Slider(value: $m.prefs.scale, in: 10...200, step: 1) { Text(t("Scale") + "   \(Int(m.prefs.scale))%") }
    } header: {
      HStack {
        Text(t("Layout"))
        HelpMark("place")
      }
    }
  }
  func centimetres(_ key: WritableKeyPath<Settings, Double?>, _ standard: Double) -> Binding<Double> {
    Binding(
      get: { (m.prefs[keyPath: key] ?? standard) / 10 },
      set: { m.prefs[keyPath: key] = min(600, max(10, $0 * 10)) })
  }
  static let common = [
    ("StpImageType", "content"), ("StpDensity", "tone"), ("StpBrightness", "tone"), ("StpContrast", "tone"),
    ("StpSaturation", "tone"), ("StpColorCorrection", "correction"), ("Resolution", "resolution"), ("ColorModel", "colour"),
  ]
  @ViewBuilder var settings: some View {
    Section {
      Picker(
        selection: Binding(
          get: { m.prefs.native ? 1 : 0 },
          set: {
            m.prefs.engine = $0 == 1 ? 1 : nil
            // Gutenprint cannot drive the duplexer of this printer.
            if $0 == 0 && m.prefs.sides == .auto { m.prefs.options["Duplex"] = "None" }
          })
      ) {
        Text("Gutenprint").tag(0)
        Text(t("HPLIP short")).tag(1).disabled(!Hplip.available)
      } label: {
        Asked(t("Driver"), "driver")
      }
      if m.prefs.native {
        Text(t("HPLIP uses")).font(.caption).foregroundStyle(.secondary)
        if let issue = m.nativeIssue { Text(issue).font(.caption).foregroundStyle(.orange) }
      } else {
        DisclosureGroup(t("Fine tuning")) {
          ForEach(Self.common, id: \.0) { option($0.0, $0.1) }
        }
        DisclosureGroup(t("Advanced")) {
          ForEach(
            driver.keys.filter { k in
              !["PageSize", "Duplex", "MediaType", "StpQuality"].contains(k) && !Self.common.contains { $0.0 == k }
            }, id: \.self
          ) { option($0) }
          Button(t("RGB ICC for images")) {
            let p = NSOpenPanel()
            if p.runModal() == .OK, let url = p.url { m.prefs.icc = url.path }
          }
          if !m.prefs.icc.isEmpty {
            Button("×  " + URL(fileURLWithPath: m.prefs.icc).lastPathComponent) { m.prefs.icc = "" }
          }
        }
      }
      Text(t("Limits")).font(.caption).foregroundStyle(.secondary)
    } header: {
      Text(t("Driver"))
    }
  }
  @ViewBuilder func option(_ k: String, _ topic: String? = nil) -> some View {
    if let choices = driver.values[k] {
      Picker(
        selection: Binding(
          get: { m.prefs.get(k) },
          set: { v in
            m.profile = 8
            m.prefs.options[k] = v
            if k == "Resolution" && v != "301x300dpi" { m.prefs.options["StpQuality"] = "None" }
            if k == "StpQuality" { m.prefs.options["Resolution"] = "301x300dpi" }
          })
      ) {
        ForEach(choices, id: \.self) { v in Text(optionName(k, v)).tag(v) }
      } label: {
        if let topic { Asked(t(driver.names[k] ?? k), topic) } else { Text(t(driver.names[k] ?? k)) }
      }
    }
  }
}

struct SheetProof: View {
  let doc: PDFDocument
  let index: Int
  let prefs: Settings
  @LocalState private var proof: NSImage?
  @LocalState private var space: NSColorSpace?
  @LocalState private var proofName = ""
  @LocalState private var proofError = false
  @LocalState private var zoom: CGFloat = 1
  func setting(_ key: String) -> Double { (Double(prefs.get(key)) ?? 1000) / 1000 }
  func update() {
    guard let page = doc.page(at: index) else {
      proof = nil
      return
    }
    let size = page.bounds(for: .mediaBox).size
    let scale = min(4, 2400 / max(size.width, size.height))
    let raw = page.thumbnail(
      of: CGSize(width: size.width * scale, height: size.height * scale), for: .mediaBox)
    proof = raw
    if let space {
      guard let cg = raw.cgImage(forProposedRect: nil, context: nil, hints: nil),
        let rep = NSBitmapImageRep(cgImage: cg).converting(
          to: space, renderingIntent: .relativeColorimetric),
        let screen = rep.converting(to: .sRGB, renderingIntent: .relativeColorimetric),
        let output = screen.cgImage
      else {
        proofError = true
        return
      }
      proofError = false
      proof = NSImage(cgImage: output, size: raw.size)
    }

  }
  var body: some View {
    VStack(spacing: 6) {
      GeometryReader { geo in
        if let proof {
          let factor =
            max(
              0.01,
              min(
                (geo.size.width - 32) / proof.size.width, (geo.size.height - 32) / proof.size.height
              )) * zoom
          ScrollView([.horizontal, .vertical]) {
            Image(nsImage: proof).resizable().interpolation(.high)
              .frame(width: proof.size.width * factor, height: proof.size.height * factor)
              .background(Color.white)
              .saturation(
                ["Gray", "Black"].contains(prefs.get("ColorModel")) ? 0 : setting("StpSaturation")
              )
              .contrast(setting("StpContrast"))
              .brightness((setting("StpBrightness") - 1) * 0.4)
              .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
              .padding(16).frame(minWidth: geo.size.width, minHeight: geo.size.height)
          }.background(.primary.opacity(0.045))
        }
      }
      HStack {
        Text(optionName("PageSize", prefs.get("PageSize")) + " · " + optionName("MediaType", prefs.get("MediaType"))).font(.caption)
        Spacer()
        Button {
          zoom = 1
        } label: {
          Image(systemName: "arrow.down.right.and.arrow.up.left")
        }.help(t("Fit"))
        Slider(value: $zoom, in: 1...4).frame(width: 92).accessibilityLabel(t("Zoom"))
        Text("\(Int(zoom*100))%").font(.caption.monospacedDigit()).frame(width: 40)
      }.padding(.horizontal)
      HStack {
        Button(space == nil ? t("Proof profile") + "…" : "× " + proofName) {
          if space != nil {
            space = nil
            proofError = false
            update()
            return
          }
          let panel = NSOpenPanel()
          if panel.runModal() == .OK, let url = panel.url {
            guard let data = try? Data(contentsOf: url),
              let target = NSColorSpace(iccProfileData: data),
              [NSColorSpace.Model.rgb, .cmyk].contains(target.colorSpaceModel)
            else {
              proofError = true
              return
            }
            space = target
            proofName = url.lastPathComponent
            update()
          }
        }.lineLimit(1).help(t("Proof only"))
        Text(proofError ? t("RGB ICC error") : t("Approximate preview")).font(.caption)
          .foregroundStyle(.secondary)
      }
    }.onAppear { update() }.onChange(of: ObjectIdentifier(doc)) { _, _ in update() }.onChange(
      of: index
    ) { _, _ in update() }
  }
}
