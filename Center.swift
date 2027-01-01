import CryptoKit
import PDFKit
import SwiftUI
import UserNotifications

typealias Row = [String: Any]
struct Job: Identifiable {
  let row: Row
  var id: Int { row["id"] as? Int ?? 0 }
  var state: Int { row["state"] as? Int ?? 0 }
  var label: String {
    t(
      [
        3: "Waiting", 4: "Held", 5: "Processing", 6: "Stopped", 7: "Cancelled", 8: "Aborted",
        9: "CUPS completed",
      ][state] ?? "Unknown")
  }
  var details: String {
    [
      "job-state-reasons", "job-state-message", "job-impressions-completed", "job-impressions",
      "job-k-octets-processed", "job-media-progress",
    ].compactMap { k in (row[k] as? String).map { k + " = " + $0 } }.joined(separator: " · ")
  }
}
struct Pass {
  var data: Data, title: String, options: [String: String], prompt: String
}
let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Logs/DeskjetStudio.log")
let io = DispatchQueue(label: "local.deskjet.usb-cups", qos: .utility)
class Center: ObservableObject {
  let scans = Comparison()
  let draft = Draft()
  let desk = Desk()
  let colour = ColourDesk()
  /// Loading guide: visible, and whether its button prints.
  @Published var guide = false
  /// All answers of the "?" marks in one window.
  @Published var answers = false
  @Published var printing = false
  @Published var staged: Envelope?
  var timer: Timer?
  @Published var section: Int? = 0
  @Published var info = Row()
  @Published var device = Device("")
  /// 0 not on the bus, 1 connected but silent, 2 answering.
  @Published var link = 0
  @Published var port = -1
  @Published var seen: Date?
  @Published var trace = [String: Date]()
  @Published var built: Built?
  @Published var building = false
  /// CUPS id of the one-sheet duplex test while it runs.
  @Published var trial: Int?
  @Published var secondSheet = false
  var watch: USBWatch?
  @Published var jobs = [Job]()
  @Published var busy = false
  @Published var notice = ""
  @Published var error = ""
  @Published var log = ""
  @Published var orphans = ""
  var scanWorkers = Date.distantPast
  var wasOnline = false
  @Published var stalled = false
  @Published var files = [Source]()
  @Published var prefs = Settings()
  @Published var range = ""
  @Published var parity = 0
  @Published var copies = 1
  @Published var profile = 1
  @Published var page = 0
  @Published var lastPreview: PDFDocument?
  @Published var output: PDFDocument?
  @Published var problem = ""
  @Published var pending = [Pass]()
  @Published var tracked = 0
  @Published var ready = false
  @Published var duplicate = false
  @Published var profiles = [String: Settings]()
  var recovery = Recovery()
  var canPrint: Bool {
    free && orphans.isEmpty && output != nil && matched && accepts(device) && state == "3"
      && active.isEmpty && info["jobsOK"] as? Bool == true
      && info["printer-is-accepting-jobs"] as? String != "false"
  }
  var fetching = false, last = "", lastChange = Date(), lastID = "", ticks = 0, lastEvent = "",
    renderTask: DispatchWorkItem?
  var state: String { info["printer-state"] as? String ?? "—" }
  var percent: Double? {
    guard state == "4", let message = info["printer-state-message"] as? String,
      let range = message.range(of: "[0-9]{1,3}%", options: .regularExpression),
      let n = Double(message[range].dropLast()), n <= 100
    else { return nil }
    return n
  }
  var phase: String {
    if device.fault || device.coverOpen { return device.status }
    if state == "5" { return t("Stopped") }
    if device.code == 1002 { return t("Printing") }
    if state == "4" {
      let text = (reason + " " + active.map(\.details).joined()).lowercased()
      if text.contains("sending data") || text.contains("отправка данных")
        || text.contains("transmitting")
      {
        return t("USB transfer")
      }
      if percent != nil || text.contains("filter") { return t("Filtering") }
      return t("Processing")
    }
    return device.status
  }
  var stateText: String {
    t(["3": "Idle", "4": "Processing", "5": "Stopped"][state] ?? "Check queue")
  }
  var reason: String {
    ["error", "printer-state-reasons", "printer-state-message", "printer-alert-description"]
      .compactMap { info[$0] as? String }.filter { !$0.isEmpty && $0 != "none" }.joined(
        separator: " · ")
  }
  var matched: Bool { link == 2 && device.matches(info["device-uri"] as? String ?? "") }
  var active: [Job] { jobs.filter { $0.state < 7 } }
  var free: Bool { !busy && !building && pending.isEmpty && tracked == 0 }
  init() {
    timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
      self?.refresh()
    }
    profiles =
      (try? JSONDecoder().decode(
        [String: Settings].self, from: UserDefaults.standard.data(forKey: "profiles") ?? Data()))
      ?? [:]
    prefs.preset(1)
    if driver.sizes["A4"] != nil { prefs.options["PageSize"] = "A4" }
    restore()
    watch = USBWatch { [weak self] in self?.refresh() }
    refresh()
  }
  func record(_ message: String) {
    let line = Date().ISO8601Format() + "   " + message + "\n"
    log = String((line + log).prefix(12000))
    io.async {
      let fm = FileManager.default
      try? fm.createDirectory(
        at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      if !fm.fileExists(atPath: logURL.path) {
        fm.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 384])
      }
      if let file = try? FileHandle(forWritingTo: logURL) {
        defer { try? file.close() }
        if let n = try? file.seekToEnd(), n > 2_000_000 { try? file.truncate(atOffset: 0) }
        try? file.write(contentsOf: Data(line.utf8))
      }
    }
  }
  /// `log` replaces the text in the log when the message names a document.
  func alert(_ msg: String, log: String? = nil) {
    error = msg
    record(log ?? msg)
  }
  func notify(_ msg: String) {
    guard UserDefaults.standard.bool(forKey: "notify") else { return }
    let c = UNMutableNotificationContent()
    c.title = "Deskjet 980C"
    c.body = msg
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
  }
  func refresh() {
    if fetching { return }
    fetching = true
    let inspect = Date().timeIntervalSince(scanWorkers) > 20
    if inspect { scanWorkers = Date() }
    io.async {
      let snap = snapshot() as? Row ?? [:]
      let dev = Device(probe() ?? "")
      let link = Int(linkState())
      let port = Int(portStatus())
      let ids = Set((snap["jobs"] as? [Row] ?? []).map(Job.init).filter { $0.state < 7 }.map(\.id))
      let workers =
        inspect && snap["jobsOK"] as? Bool == true
        ? lingering(snap["device-uri"] as? String ?? "", ids) : nil
      DispatchQueue.main.async {
        if let workers { self.orphans = workers }
        self.fetching = false
        self.info = snap
        if link != self.link { addHistory(t(["USB offline", "USB silent", "USB connected"][link])) }
        self.link = link
        self.port = port
        // A silent printer keeps its last answer on screen, marked as old.
        if link != 1 {
          if dev.code != self.device.code, dev.code != nil { addHistory(dev.status) }
          self.device = dev
        }
        if link == 2 && dev.code != nil { self.seen = Date() }
        self.jobs = (snap["jobs"] as? [Row] ?? []).map(Job.init).sorted { $0.id > $1.id }
        self.react()
      }
    }
  }
  func react() {
    if matched != wasOnline {
      wasOnline = matched
      record(matched ? "USB connected" : "USB disconnected")
      if matched { notify(t("Reconnected")) }
    }
    follow()
    let key =
      state + " " + reason + " " + device.status + " "
      + active.map { "#\($0.id) \($0.label) \($0.details)" }.joined()
    if key != last {
      record(key)
      last = key
      lastChange = Date()
      if state == "5" || device.fault { notify(device.status + " · " + stateText + " " + reason) }
    }
    stalled =
      !orphans.isEmpty
      || (active.contains { [3, 5].contains($0.state) }
        && Date().timeIntervalSince(lastChange) > 180)
    if !stalled {
      lastEvent = ""
    } else if lastEvent.isEmpty {
      lastEvent = "stall"
      notify(t("No progress"))
    }
    if recovery.shouldResume(
      enabled: UserDefaults.standard.bool(forKey: "recoverUSB")
        && !UserDefaults.standard.bool(forKey: "userPaused"),
      state: state, reason: reason,
      empty: free && orphans.isEmpty && active.isEmpty && info["jobsOK"] as? Bool == true,
      idle: matched && device.code == 1000 && !device.coverOpen)
    {
      record("Auto USB · IPP Resume-Printer")
      control(0, 1)
    }
    if tracked > 0, !busy {
      guard let job = jobs.first(where: { $0.id == tracked }) else {
        ready = false
        notice = t("Check history")
        return
      }
      if job.state == 7 || job.state == 8 {
        stop()
        alert(job.label)
        return
      }
      if job.state == 9 {
        if pending.isEmpty {
          tracked = 0
          notice = t("CUPS completed")
          notify(notice)
          return
        }
        if state == "3" && active.isEmpty && matched && accepts(device) {
          ticks += 1
        } else {
          ticks = 0
        }
        ready = ticks >= 2
        if ready && pending[0].prompt.isEmpty { sendNext() }
      } else {
        ready = false
        ticks = 0
      }
    }
  }
  func save(_ name: String, _ remove: Bool = false) {
    profiles[name] = remove ? nil : prefs
    UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles")
  }
  func add(_ urls: [URL]) {
    // A document after a test sheet must not inherit the switched-off inks of the test.
    if !urls.isEmpty, !files.isEmpty, files.allSatisfy(\.test) {
      files = []
      prefs = Settings()
      prefs.options["PageSize"] = "A4"
      prefs.preset(1)
      profile = 1
    }
    for url in urls {
      if files.contains(where: { $0.url == url }) {
        alert(t("Already open") + " · " + url.lastPathComponent, log: t("Already open"))
        continue
      }
      do { files.append(try Source(url)) } catch {
        alert(
          url.lastPathComponent + " · " + error.localizedDescription, log: error.localizedDescription)
      }
    }
    section = 0
  }
  func open() {
    let p = NSOpenPanel()
    p.allowsMultipleSelection = true
    p.allowedContentTypes = [.pdf, .image, .plainText, .rtf] + Formats.inputs
    if p.runModal() == .OK { add(p.urls) }
  }
  func render(focus: UUID? = nil) {
    renderTask?.cancel()
    if let output { lastPreview = output }
    output = nil
    problem = ""
    guard !files.isEmpty else {
      storeSession()
      lastPreview = nil
      page = 0
      return
    }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      do {
        for index in files.indices where files[index].adjustments != files[index].applied {
          files[index] = try files[index].edited(files[index].adjustments)
        }
        let doc = try layout(files, prefs, range, parity)
        if let focus, let i = files.firstIndex(where: { $0.id == focus }) {
          let count = files.reduce(0) { $0 + $1.pdf.pageCount }
          let number = 1 + files.prefix(i).reduce(0) { $0 + $1.pdf.pageCount }
          let chosen = try selection(count, range, parity, prefs.reverse)
          if let offset = chosen.firstIndex(of: number) {
            page = offset / prefs.nup
          } else {
            problem = t("Outside range")
          }
        }
        page = min(page, doc.pageCount - 1)
        output = doc
        storeSession()
        lastPreview = nil
      } catch {
        lastPreview = nil
        problem = error.localizedDescription
      }
    }
    renderTask = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
  }
  func test(_ black: Bool) {
    do {
      var f = Source(chart: try chart(black), black: black)
      f.test = true
      files = [f]
      range = ""
      parity = 0
      copies = 1
      profile = black ? 2 : 6
      let size = prefs.get("PageSize")
      prefs = Settings()
      prefs.options["PageSize"] = size
      prefs.preset(profile)
      prefs.raw = true
      section = 0
      render()
    } catch { alert(error.localizedDescription) }
  }
  func target(_ mono: Bool) {
    do {
      var item = Source(chart: try mono ? blackTarget() : myTarget())
      item.testName = mono ? "HP 45 · K" : "HP 78 · M + Y"
      item.test = true
      files = [item]
      range = ""
      parity = 0
      copies = 1
      profile = mono ? 9 : 8
      prefs = Settings()
      prefs.options["PageSize"] = "A4"
      prefs.preset(mono ? 9 : 7)
      if !mono {
        prefs.options["StpQuality"] = "Standard"
        prefs.options["StpCyanDensity"] = "0"
        prefs.options["StpBlackDensity"] = "0"
      }
      prefs.raw = true
      section = 0
      render()
    } catch { alert(error.localizedDescription) }
  }
  func controlSheet() {
    guard let url = Bundle.main.url(forResource: "Clean", withExtension: "pdf") else {
      alert(t("PDF error"))
      return
    }
    do {
      var sheet = try Source(url)
      sheet.test = true
      files = [sheet]
      range = ""
      parity = 0
      copies = 1
      profile = 6
      prefs = Settings()
      prefs.options["PageSize"] = "A4"
      prefs.preset(6)
      prefs.raw = true
      section = 0
      render()
    } catch { alert(error.localizedDescription) }
  }
  func export() {
    guard let output else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    panel.nameFieldStringValue = "Deskjet.pdf"
    if panel.runModal() == .OK, let url = panel.url, !output.write(to: url) {
      alert(t("PDF error"))
    }
  }
  func printNow(_ confirmed: Bool = false) {
    guard free, let doc = output, let data = doc.dataRepresentation() else { return }
    // Gutenprint prints the 980C in plain PCL3, where the duplexer is not driven.
    if !prefs.native, prefs.feed == 0, prefs.get("Duplex").hasPrefix("Duplex") {
      alert(t("Duplex needs HPLIP"))
      return
    }
    var hash = SHA256()
    for file in files {
      if let url = file.url, let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) {
        hash.update(data: SHA256.hash(data: bytes).withUnsafeBytes { Data($0) })
      } else {
        // Letters and envelopes have no file: two different ones are not a repeat.
        hash.update(data: Data((file.name + (file.pdf.string ?? "")).utf8))
      }
    }
    hash.update(data: Data((range + "|" + String(parity) + "|" + String(doc.pageCount)).utf8))
    let digest = hash.finalize().description
    if !confirmed
      && (lastID == digest || UserDefaults.standard.string(forKey: "lastPrint") == digest)
    {
      duplicate = true
      return
    }
    if prefs.native {
      prepareNative(doc, digest)
      return
    }
    trace = [:]
    mark("PDF ready")
    var opts = prefs.output
    let title = files.count == 1 ? files[0].name : "Deskjet · \(files.count)"
    opts["PageSize"] = prefs.get("PageSize")
    opts["number-up"] = "1"
    opts["print-scaling"] = "none"
    opts["outputorder"] = "normal"
    if prefs.feed == 0 {
      opts["copies"] = String(copies)
      pending = [Pass(data: data, title: title, options: opts, prompt: "")]
    } else {
      opts["Duplex"] = "None"
      opts["copies"] = "1"
      var passes = [Pass]()
      do {
        let pages = try (0..<doc.pageCount).map { try single(doc, $0) }
        for copy in 1...copies {
          for (i, d) in pages.enumerated() {
            let prompt =
              prefs.feed == 1
              ? ""
              : t(prefs.feed == 3 && i % 2 == 1 ? "Reload back" : envelope != nil ? "Load one envelope" : "Load one sheet")
            passes.append(
              Pass(data: d, title: "\(title) · \(copy) / \(i+1)", options: opts, prompt: prompt))
          }
        }
      } catch {
        alert(error.localizedDescription)
        return
      }
      pending = passes
    }
    lastID = digest
    UserDefaults.standard.set(digest, forKey: "lastPrint")
    if prefs.feed < 2 { sendNext() } else { ready = true }
  }
  func service(_ s: Service) {
    guard free else { return }
    pending = [
      Pass(
        data: s.packet, title: "980C · " + s.title, options: ["raw": "", "copies": "1"], prompt: "")
    ]
    sendNext()
  }
  func stop() {
    pending = []
    tracked = 0
    ready = false
    ticks = 0
    notice = ""
  }
  func sendNext() {
    guard !busy, let p = pending.first else { return }
    if !orphans.isEmpty {
      stop()
      alert(t("Old worker"))
      return
    }
    busy = true
    ready = false
    ticks = 0
    io.async {
      let snap = snapshot() as? Row ?? [:]
      let dev = Device(probe() ?? "")
      var msg = ""
      var id: Int32 = 0
      let uri = snap["device-uri"] as? String ?? ""
      if snap["jobsOK"] as? Bool != true || !dev.matches(uri) || !self.accepts(dev)
        || !(snap["printer-make-and-model"] as? String ?? "").uppercased().contains("980C")
        || snap["printer-state"] as? String != "3"
        || (snap["jobs"] as? [Row] ?? []).contains(where: { ($0["state"] as? Int ?? 0) < 7 })
        || snap["printer-is-accepting-jobs"] as? String == "false"
      {
        msg = t("Require idle")
      } else {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(
          UUID().uuidString + (p.options["raw"] == nil ? ".pdf" : ".prn"))
        defer { try? FileManager.default.removeItem(at: file) }
        do {
          try p.data.write(to: file, options: .atomic)
          id = submit(file.path, p.title, p.options.filter { $0.key != "trial" })
          if id <= 0 { msg = lastError() ?? "CUPS" }
        } catch { msg = error.localizedDescription }
      }
      let result = Int(id)
      let message = msg
      DispatchQueue.main.async {
        self.busy = false
        if result <= 0 {
          self.stop()
          self.alert(message)
          return
        }
        self.pending.removeFirst()
        self.tracked = result
        if p.options["trial"] != nil { self.trial = result }
        self.mark("CUPS accepted")
        self.notice = "#\(result) · " + t("Sent to CUPS")
        self.record(self.notice + " " + String(describing: p.options))
        self.refresh()
      }
    }
  }
  func control(_ job: Int, _ op: Int) {
    if job == 0 && op == 0 {
      recovery.attempted = true
      UserDefaults.standard.set(true, forKey: "userPaused")
    }
    if job == 0 && op == 1 { UserDefaults.standard.set(false, forKey: "userPaused") }
    busy = true
    io.async {
      let reply = action(Int32(job), Int32(op)) ?? "IPP"
      DispatchQueue.main.async {
        self.busy = false
        self.record("IPP \(op) #\(job) " + reply)
        if !reply.isEmpty { self.alert(reply) }
        self.refresh()
      }
    }
  }
  func admin(_ setup: Bool) {
    var cmd = "/usr/sbin/cupsenable " + queueName
    if setup {
      guard info["device-uri"] == nil,
        FileManager.default.fileExists(
          atPath: "/Library/Printers/PPDs/Contents/Resources/Gutenprint-hp-dj_980c.ppd.gz"),
        let serial = device.fields["SN"],
        serial.range(of: "^[A-Za-z0-9]+$", options: .regularExpression) != nil,
        device.fields["MDL"] == "DESKJET 980C"
      else {
        alert(t("Check USB") + " · " + t("Check PPD"))
        return
      }
      cmd =
        "/usr/sbin/lpadmin -p " + queueName + " -E -v 'usb://HEWLETT-PACKARD/DESKJET%20980C?serial="
        + serial + "' -m Library/Printers/PPDs/Contents/Resources/Gutenprint-hp-dj_980c.ppd.gz"
    }
    var err: NSDictionary?
    NSAppleScript(source: "do shell script \"" + cmd + "\" with administrator privileges")?
      .executeAndReturnError(&err)
    if let err {
      alert(err.description)
    } else {
      record(setup ? "lpadmin" : "cupsenable")
      refresh()
      if setup { notice = t("Restart app") }
    }
  }
}
