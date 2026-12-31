// Deskjet Studio, GPL-2.0-or-later
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

func statusHistory() -> [LogItem] {
  (try? JSONDecoder().decode(
    [LogItem].self, from: UserDefaults.standard.data(forKey: "statusHistory") ?? Data())) ?? []
}
func addHistory(_ note: String) {
  let list = [LogItem(note: note)] + statusHistory()
  UserDefaults.standard.set(try? JSONEncoder().encode(Array(list.prefix(300))), forKey: "statusHistory")
}
let trialResults = [
  "Trial good", "Trial upside", "Trial two sheets", "Trial one side", "Trial jam",
]
struct Capability: Decodable, Identifiable {
  struct Origin: Decodable { let name: String, url: String, ref: String }
  let id: String, group: String, daily: Bool, title: [String: String], purpose: [String: String]
  let sources: [Origin], transport: String, direction: String, scope: String
  let conditions: [String: String], consumes: String, reply: String, timeout: String
  let stop: [String: String], status: String, date: String, note: [String: String]
  static let language = Bundle.main.preferredLocalizations.first ?? "en"
  func text(_ d: [String: String]) -> String { d[Self.language] ?? d["en"] ?? "" }
  /// A physical result recorded by the user outranks the shipped status.
  var current: String {
    guard id == "duplex-hplip" else { return status }
    let r = UserDefaults.standard.integer(forKey: "trialResult")
    return r == 0 ? status : r <= 2 ? "verified" : "refused"
  }
  static let all: [Capability] = {
    struct File: Decodable { let items: [Capability] }
    guard let url = Bundle.main.url(forResource: "capabilities", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [] }
    return (try? JSONDecoder().decode(File.self, from: data).items) ?? []
  }()
}
extension Center {
  /// The firmware still decides whether to print; this only lifts the app's own block.
  func accepts(_ d: Device) -> Bool {
    d.code == 1000 && !d.coverOpen
      || UserDefaults.standard.bool(forKey: "overridePens") && d.penOnlyFault
  }
  var portText: String {
    guard port >= 0 else { return "—" }
    return String(format: "0x%02X", port) + " · "
      + [
        port & 0x20 != 0 ? t("Port empty") : nil, t(port & 0x10 != 0 ? "Port selected" : "Port not selected"),
        t(port & 0x08 != 0 ? "Port ok" : "Port error"),
      ].compactMap { $0 }.joined(separator: ", ")
  }
  var report: String {
    let result = UserDefaults.standard.integer(forKey: "trialResult")
    var out = [
      "Deskjet Studio " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""),
      Date().ISO8601Format(), "", "IEEE 1284: " + device.masked, "USB port: " + portText,
      t("Last answer") + ": " + (seen?.ISO8601Format() ?? "—"), "",
    ]
    out += device.decoded.map { "\(t($0.id)) = \($0.raw) · \($0.value)" }
    out += ["", "CUPS: " + stateText + " · " + reason, "Driver: " + driver.name]
    out.append(t("Duplex test") + ": " + (result == 0 ? "—" : t(trialResults[result - 1])))
    out += ["", t("Error history")]
    out += statusHistory().map { $0.date.ISO8601Format() + "  " + $0.note }
    let text = (out + ["", t("Log"), log]).joined(separator: "\n")
    let serial = device.fields["SN"] ?? ""
    return
      (serial.isEmpty ? text : text.replacingOccurrences(of: serial, with: "***"))
      .replacingOccurrences(of: NSHomeDirectory(), with: "~")
      .replacingOccurrences(of: "serial=[^ ;&]*", with: "serial=***", options: .regularExpression)
  }
}
struct Engineer: View {
  @ObservedObject var m: Center
  @LocalState var tab = 0
  static let tabs = ["Overview", "Duplex test", "Compare drivers", "Catalog", "Journal tab"]
  var body: some View {
    VStack(spacing: 0) {
      Picker("", selection: $tab) {
        ForEach(Self.tabs.indices, id: \.self) { Text(t(Self.tabs[$0])).tag($0) }
      }.pickerStyle(.segmented).labelsHidden().padding([.horizontal, .top])
      switch tab {
      case 1: DuplexTrial(m: m)
      case 2: DriverCompare(m: m)
      case 3: CatalogView()
      case 4: JournalView(m: m)
      default: Overview(m: m)
      }
    }
  }
}
struct Overview: View {
  @ObservedObject var m: Center
  var body: some View {
    Form {
      Section(t("Timeline")) {
        ForEach(Center.steps, id: \.self) { step in
          LabeledContent {
            Text(m.trace[step]?.formatted(date: .omitted, time: .standard) ?? "—").monospacedDigit()
          } label: {
            Label(t(step), systemImage: m.trace[step] == nil ? "circle" : "checkmark.circle.fill")
          }
        }
        if m.trace["CUPS completed"] != nil && m.trace["Sheet out"] == nil {
          Button(t("I see the sheet")) { m.mark("Sheet out") }
        }
        Text(t("Timeline note")).font(.caption).foregroundStyle(.secondary)
      }
      Section(t("Live hardware")) {
        LabeledContent("USB 03F0:3004", value: t(["USB offline", "USB silent", "USB connected"][m.link]))
        LabeledContent(
          t("Last answer"), value: m.seen?.formatted(date: .omitted, time: .standard) ?? "—")
        LabeledContent(t("Port status"), value: m.portText)
        LabeledContent("CUPS", value: m.stateText + (m.reason.isEmpty ? "" : " · " + m.reason))
        if m.device.decoded.isEmpty { Text(t("No device status")).foregroundStyle(.orange) }
        ForEach(m.device.decoded) { f in
          LabeledContent {
            Text(f.value).foregroundStyle(f.known ? Color.primary : Color.secondary)
          } label: {
            Text(t(f.id)) + Text("   " + f.raw).font(.caption.monospaced()).foregroundColor(.secondary)
          }
        }
        DisclosureGroup("IEEE 1284") {
          Text(m.device.masked).font(.caption.monospaced()).textSelection(.enabled)
        }
      }
      Section(t("Duplexer")) {
        LabeledContent(t("Duplex in driver"), value: t("Yes"))
        LabeledContent(
          t("Duplex in status"),
          value: m.device.duplexer.map { t($0 ? "Yes" : "No") } ?? t("Undetermined"))
        LabeledContent(t("Duplex mechanism"), value: mechanism)
        Text(t("Duplex three")).font(.caption).foregroundStyle(.secondary)
      }
    }.formStyle(.grouped)
  }
  var mechanism: String {
    let r = UserDefaults.standard.integer(forKey: "trialResult")
    return r == 1 || r == 2 ? t("Trial proved") : t("Undetermined")
  }
}
/// One sheet, one job, and only what the user saw counts as the result.
struct DuplexTrial: View {
  @ObservedObject var m: Center
  @AppStorage("trialResult") var result = 0
  @LocalState var data: Data?
  @LocalState var job: PCLJob?
  @LocalState var failure = ""
  @LocalState var loaded = false
  @LocalState var confirm = false
  var body: some View {
    Form {
      Section("01 · " + t("Module check")) {
        Text(t("Module steps"))
        LabeledContent(
          t("Duplex in status"),
          value: m.device.duplexer.map { t($0 ? "Yes" : "No") } ?? t("Undetermined"))
      }
      Section("02 · " + t("Test data")) {
        if let job {
          Label(t("Self-check OK"), systemImage: "checkmark.seal").foregroundStyle(.green)
          PageRow(job: job, duplex: true)
          Text(t("Decoded note")).font(.caption).foregroundStyle(.secondary)
        } else if failure.isEmpty {
          ProgressView().controlSize(.small)
        }
        if !failure.isEmpty { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
      }
      Section("03 · " + t("Print one sheet")) {
        Text(t("Trial paper"))
        Toggle(t("Trial loaded"), isOn: $loaded)
        if let block = m.trialBlock { Text(block).foregroundStyle(.orange) }
        Button(t("Print one sheet")) { confirm = true }
          .disabled(data == nil || !loaded || m.trialBlock != nil)
        if let id = m.trial {
          LabeledContent("#\(id)", value: m.jobs.first { $0.id == id }?.label ?? "—")
          if m.active.contains(where: { $0.id == id }) {
            Button(t("Cancel test job"), role: .destructive) { m.control(id, 4) }
          }
        }
      }
      Section("04 · " + t("What came out")) {
        Picker(t("Result"), selection: $result) {
          Text("—").tag(0)
          ForEach(trialResults.indices, id: \.self) { Text(t(trialResults[$0])).tag($0 + 1) }
        }.pickerStyle(.radioGroup).onChange(of: result) { _, r in
          if r > 0 { addHistory(t("Duplex test") + ": " + t(trialResults[r - 1])) }
        }
        if result > 0 { Text(t(trialResults[result - 1] + " next")) }
      }
    }.formStyle(.grouped).onAppear {
      guard job == nil else { return }
      DispatchQueue.global(qos: .userInitiated).async {
        let r = Result { try Hplip.checked(Hplip.duplexSheet(), HplipOptions(), pages: 2) }
        DispatchQueue.main.async {
          switch r {
          case .success(let (d, j)):
            data = d
            job = j
          case .failure(let e): failure = e.localizedDescription
          }
        }
      }
    }.alert(t("Print one sheet"), isPresented: $confirm) {
      Button(t("Print")) {
        if let data {
          result = 0
          loaded = false
          m.startTrial(data)
        }
      }
      Button(t("Cancel"), role: .cancel) {}
    } message: {
      Text(t("Trial confirm"))
    }
  }
}
struct PageRow: View {
  let job: PCLJob, duplex: Bool
  var body: some View {
    ScrollView(.horizontal) {
      HStack {
        ForEach(job.pages.indices.prefix(40), id: \.self) { i in
          VStack {
            if let im = job.pages[i].image {
              Image(decorative: im, scale: 1).resizable().scaledToFit().frame(height: 210)
                .border(.secondary)
            }
            Text(duplex ? "\(i / 2 + 1) · " + t(i % 2 == 0 ? "Front" : "Back") : "\(i + 1)")
              .font(.caption)
          }
        }
      }
    }
  }
}
struct DriverCompare: View {
  @ObservedObject var m: Center
  @LocalState var o = HplipOptions()
  @LocalState var job: PCLJob?
  @LocalState var gutenprint: PCLJob?
  @LocalState var gutenprintPage: CGImage?
  @LocalState var source: ObjectIdentifier?
  @LocalState var working = false
  @LocalState var failure = ""
  @LocalState var outside = [Int]()
  @LocalState var opened: PCLJob?
  @LocalState var openedName = ""
  @LocalState var openError = ""
  var current: Bool { job != nil && source == m.output.map { ObjectIdentifier($0) } }
  func build() {
    guard let doc = m.output, let pdf = doc.dataRepresentation() else { return }
    working = true
    failure = ""
    job = nil
    let options = o
    var prefs = m.prefs
    prefs.options["Duplex"] =
      ["long": "DuplexNoTumble", "short": "DuplexTumble"][o.duplex] ?? "None"
    if o.gray > 0 { prefs.options["ColorModel"] = "Gray" }
    let count = doc.pageCount
    let id = ObjectIdentifier(doc)
    let clipped = o.fit ? [] : Hplip.clipped(doc, duplex: o.duplex != "none")
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try Hplip.checked(pdf, options, pages: count).1 }
      let raw = try? Ink.pcl(pdf, prefs)
      let other = raw.flatMap { try? PCLJob($0) }
      let picture = raw.flatMap { try? Ink.decode($0, picture: true).image() }
      DispatchQueue.main.async {
        working = false
        gutenprint = other
        gutenprintPage = picture
        outside = clipped
        switch result {
        case .success(let parsed):
          guard options == o else { return }
          job = parsed
          source = id
        case .failure(let e): failure = e.localizedDescription
        }
      }
    }
  }
  var body: some View {
    Form {
      Section(t("HPLIP driver")) {
        Text(t("HPLIP note")).font(.callout).foregroundStyle(.secondary)
        Picker(t("Duplex"), selection: $o.duplex) {
          Text(t("Off")).tag("none")
          Text(t("Long edge")).tag("long")
          Text(t("Short edge")).tag("short")
        }.pickerStyle(.segmented)
        Picker(t("Print colour"), selection: $o.gray) {
          Text(t("Black pen only")).tag(2)
          Text(t("Composite gray")).tag(1)
          Text(t("Full colour")).tag(0)
        }
        Picker(t("Quality"), selection: $o.quality) {
          Text(t("Draft mode")).tag(-1)
          Text(t("Normal")).tag(0)
          Text(t("Best")).tag(1)
        }
        Picker("dpi", selection: $o.dpi) {
          Text("300").tag(300)
          Text("600").tag(600)
        }.pickerStyle(.segmented)
        Toggle(t("Fit"), isOn: $o.fit)
        HStack {
          Button(t("Build offline"), action: build).disabled(m.output == nil || working)
          if working { ProgressView().controlSize(.small) }
          Spacer()
          Button(t("Use in Print")) {
            m.prefs.engine = 1
            m.prefs.options["Duplex"] =
              ["long": "DuplexNoTumble", "short": "DuplexTumble"][o.duplex] ?? "None"
            m.section = 0
          }
        }
        if m.output == nil { Text(t("Open document first")).foregroundStyle(.secondary) }
        if !failure.isEmpty { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
        if !outside.isEmpty {
          Text(t("Outside printable") + " " + outside.prefix(20).map { String($0 + 1) }.joined(separator: ", "))
            .foregroundStyle(.orange)
        }
        if let job, current {
          Label(t("Self-check OK"), systemImage: "checkmark.seal").foregroundStyle(.green)
          PageRow(job: job, duplex: o.duplex != "none")
          Text(t("Decoded note")).font(.caption).foregroundStyle(.secondary)
        }
      }
      if let job, current {
        Section("HPLIP / Gutenprint") {
          HStack(alignment: .top, spacing: 24) {
            ForEach(["HPLIP", "Gutenprint"], id: \.self) { name in
              if let im = name == "HPLIP" ? job.pages.first?.image : gutenprintPage {
                VStack {
                  Image(decorative: im, scale: 1).resizable().scaledToFit().frame(height: 300)
                    .border(.secondary)
                  Text(name).font(.caption)
                }.accessibilityLabel(name)
              }
            }
          }.frame(maxWidth: .infinity)
          row("", "HPLIP", "Gutenprint")
          row(t("Language"), job.language, gutenprint?.language ?? "—")
          row("ESC&l#S", side(job), gutenprint.map(side) ?? "—")
          row("ESC&a2G", job.bidiSide ? "+" : "—", gutenprint.map { $0.bidiSide ? "+" : "—" } ?? "—")
          row("dpi", "\(job.pages.first?.dpi ?? 0)", "\(gutenprint?.pages.first?.dpi ?? 0)")
          row(t("Size"), "\(job.size / 1024) KB", gutenprint.map { "\($0.size / 1024) KB" } ?? "—")
          if o.duplex != "none", let g = gutenprint {
            ForEach(g.duplexIssues, id: \.self) { Text("Gutenprint: " + t($0)).font(.caption) }
            Text(t("Issues note")).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      Section(t("PCL analyzer")) {
        Text(t("Analyzer note")).font(.caption).foregroundStyle(.secondary)
        Button(t("Open") + " .pcl / .prn…", action: openFile)
        if !openError.isEmpty { Text(openError).foregroundStyle(.orange) }
        if let j = opened {
          LabeledContent(openedName, value: "\(j.language) · \(j.pages.count) p · \(j.size) B")
          if j.pages.contains(where: { $0.image != nil }) { PageRow(job: j, duplex: false) }
          if j.pages.contains(where: { $0.duplex > 0 }) {
            ForEach(j.duplexIssues, id: \.self) {
              Text(t($0)).font(.caption).foregroundStyle(.orange)
            }
          }
          DisclosureGroup(t("Commands")) {
            Text(j.commands.prefix(400).map { "\($0.offset)\t\($0.text)" }.joined(separator: "\n"))
              .font(.caption.monospaced()).textSelection(.enabled)
          }
        }
      }
    }.formStyle(.grouped).onChange(of: o) { _, _ in job = nil }
  }
  func side(_ j: PCLJob) -> String { j.pages.map { "\($0.duplex)" }.prefix(6).joined(separator: " ") }
  func row(_ a: String, _ b: String, _ c: String) -> some View {
    HStack {
      Text(a).frame(maxWidth: .infinity, alignment: .leading)
      Text(b).frame(width: 110, alignment: .trailing)
      Text(c).frame(width: 110, alignment: .trailing).foregroundStyle(.secondary)
    }.font(.callout.monospacedDigit())
  }
  func openFile() {
    let p = NSOpenPanel()
    guard p.runModal() == .OK, let url = p.url else { return }
    openedName = url.lastPathComponent
    openError = ""
    opened = nil
    DispatchQueue.global(qos: .userInitiated).async {
      let r = Result { try PCLJob(Data(contentsOf: url, options: .mappedIfSafe), preview: true) }
      DispatchQueue.main.async {
        switch r {
        case .success(let j): opened = j
        case .failure(let e): openError = e.localizedDescription
        }
      }
    }
  }
}
struct CatalogView: View {
  static let states = ["verified", "ready", "source", "refused", "nodata", "unsupported"]
  @LocalState var filter = ""
  @LocalState var search = ""
  var items: [Capability] {
    Capability.all.filter { c in
      (filter.isEmpty || c.current == filter)
        && (search.isEmpty || (c.text(c.title) + c.id + c.text(c.purpose)).localizedCaseInsensitiveContains(search))
    }
  }
  var body: some View {
    Form {
      Section {
        TextField(t("Search"), text: $search)
        Picker(t("Verification"), selection: $filter) {
          Text(t("All")).tag("")
          ForEach(Self.states, id: \.self) { Text(t("cap " + $0)).tag($0) }
        }
        Text("\(items.count) / \(Capability.all.count)").foregroundStyle(.secondary)
      }
      ForEach([true, false], id: \.self) { daily in
        let list = items.filter { $0.daily == daily }
        if !list.isEmpty {
          Section(t(daily ? "Everyday" : "Expert")) { ForEach(list) { row($0) } }
        }
      }
    }.formStyle(.grouped)
  }
  func row(_ c: Capability) -> some View {
    DisclosureGroup {
      Text(c.text(c.note)).fixedSize(horizontal: false, vertical: true)
      LabeledContent(t("Transport"), value: c.transport + " · " + c.direction)
      LabeledContent(t("Applies to"), value: c.scope)
      LabeledContent(t("Conditions"), value: c.text(c.conditions))
      LabeledContent(t("Uses up"), value: c.consumes)
      LabeledContent(t("Reply"), value: c.reply + " · " + c.timeout)
      LabeledContent(t("How to stop"), value: c.text(c.stop))
      ForEach(c.sources, id: \.ref) { s in
        if let url = URL(string: s.url) { Link(s.name + " · " + s.ref, destination: url).font(.caption) }
      }
      Text(c.id + " · " + c.date).font(.caption.monospaced()).foregroundStyle(.secondary)
    } label: {
      HStack {
        VStack(alignment: .leading) {
          Text(c.text(c.title))
          Text(c.text(c.purpose)).font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Text(t("cap " + c.current)).font(.caption).foregroundStyle(
          c.current == "verified" ? Color.green : c.current == "refused" ? .red : .secondary)
      }
    }
  }
}
struct JournalView: View {
  @ObservedObject var m: Center
  @LocalState var history = [LogItem]()
  var body: some View {
    Form {
      Section(t("Error history")) {
        if history.isEmpty { Text("—") }
        ForEach(history.prefix(60)) { h in
          LabeledContent(h.date.formatted(date: .numeric, time: .standard), value: h.note).font(.caption)
        }
      }
      Section(t("Log")) {
        Text(String(m.log.prefix(5000))).font(.caption.monospaced()).textSelection(.enabled)
        Text(t("Log privacy")).font(.caption).foregroundStyle(.secondary)
        Button(t("Export report"), action: export)
      }
    }.formStyle(.grouped).onAppear { history = statusHistory() }
      .onChange(of: m.device.code) { _, _ in history = statusHistory() }
  }
  func export() {
    let p = NSSavePanel()
    p.allowedContentTypes = [.plainText]
    p.nameFieldStringValue = "Deskjet-Engineering.txt"
    guard p.runModal() == .OK, let url = p.url else { return }
    do { try m.report.write(to: url, atomically: true, encoding: .utf8) } catch {
      m.alert(error.localizedDescription)
    }
  }
}
