// Deskjet Studio, GPL-2.0-or-later
// Printing through HPLIP PCL3GUI, the one-sheet duplex test and USB hot plug.
import IOKit
import PDFKit
import SwiftUI

struct Built: Identifiable {
  let id = UUID()
  let passes: [Pass], sheets: Int, digest: String?
}
/// Calls back on the main queue when the printer is plugged in or out.
final class USBWatch {
  private var port: IONotificationPortRef?
  private var items = [io_iterator_t]()
  private let changed: () -> Void
  init(_ changed: @escaping () -> Void) {
    self.changed = changed
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    self.port = port
    IONotificationPortSetDispatchQueue(port, .main)
    let callback: IOServiceMatchingCallback = { context, iterator in
      USBWatch.drain(iterator)
      guard let context else { return }
      Unmanaged<USBWatch>.fromOpaque(context).takeUnretainedValue().changed()
    }
    for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
      guard let match = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary? else { continue }
      match["idVendor"] = 0x03F0
      match["idProduct"] = 0x3004
      var iterator: io_iterator_t = 0
      if IOServiceAddMatchingNotification(
        port, kind, match, callback, Unmanaged.passUnretained(self).toOpaque(), &iterator)
        == KERN_SUCCESS
      {
        // Draining arms the notification.
        Self.drain(iterator)
        items.append(iterator)
      }
    }
  }
  private static func drain(_ iterator: io_iterator_t) {
    while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
  }
  deinit {
    items.forEach { IOObjectRelease($0) }
    if let port { IONotificationPortDestroy(port) }
  }
}
extension Center {
  static let steps = [
    "PDF ready", "Job checked", "CUPS accepted", "USB transfer", "Printing", "CUPS completed",
    "Sheet out",
  ]
  func mark(_ step: String) { if trace[step] == nil { trace[step] = Date() } }
  /// Called on every refresh. CUPS "completed" only means that the data left the Mac.
  func follow() {
    if trace["CUPS accepted"] != nil, trace["Sheet out"] == nil {
      if active.contains(where: { $0.state == 5 }) { mark("USB transfer") }
      if link == 2 && device.code == 1002 { mark("Printing") }
      if tracked > 0, jobs.first(where: { $0.id == tracked })?.state == 9 { mark("CUPS completed") }
    }
    guard let id = trial else { return }
    let state = jobs.first { $0.id == id }?.state ?? 9
    if link == 2 && device.code == 1009 && !UserDefaults.standard.bool(forKey: "trialAsked") {
      UserDefaults.standard.set(true, forKey: "trialAsked")
      UserDefaults.standard.set(true, forKey: "trialSecond")
      addHistory(t("Second sheet"))
      secondSheet = state < 7
    }
  }
  var nativeOptions: HplipOptions {
    var o = HplipOptions()
    o.gray = prefs.get("ColorModel") == "Gray" ? 2 : 0
    o.quality = ["Draft": -1, "High": 1][prefs.get("StpQuality")] ?? 0
    // HPLIP's PPD: draft 300 dpi, normal and best 600 dpi.
    o.dpi = o.quality < 0 ? 300 : 600
    o.media = prefs.get("MediaType") == "Glossy" ? 3 : 0
    o.duplex =
      ["DuplexNoTumble": "long", "DuplexTumble": "short"][prefs.feed == 0 ? prefs.get("Duplex") : ""]
      ?? "none"
    return o
  }
  /// Why the HPLIP path cannot take the current settings, or nil.
  var nativeIssue: String? {
    guard prefs.native else { return nil }
    if !Hplip.available { return t("Helpers missing") }
    if !["A4", "Letter"].contains(prefs.get("PageSize")) { return t("Only A4 Letter") }
    if !["Plain", "Glossy"].contains(prefs.get("MediaType")) { return t("Only plain glossy") }
    if nativeOptions.duplex != "none" {
      if link == 2 && device.duplexer != true { return t("Duplex missing") }
      if !(60...90).contains(prefs.weight) { return t("Duplex weight") }
      if prefs.get("MediaType") != "Plain" { return t("Duplex plain") }
    }
    if files.contains(where: { $0.fixed && !prefs.fit && !Hplip.clipped($0.pdf, duplex: nativeOptions.duplex != "none").isEmpty }) {
      return t("Outside printable")
    }
    return nil
  }
  func prepareNative(_ doc: PDFDocument, _ digest: String?) {
    if let issue = nativeIssue, issue != t("Outside printable") {
      alert(issue)
      return
    }
    let o = nativeOptions
    let feed = prefs.feed
    let copies = copies
    let title = files.count == 1 ? files[0].name : "Deskjet · \(files.count)"
    let parts: [Data]
    do {
      parts =
        feed == 0
        ? [doc.dataRepresentation()].compactMap { $0 }
        : try (0..<doc.pageCount).map { try single(doc, $0) }
    } catch {
      alert(error.localizedDescription)
      return
    }
    let count = doc.pageCount
    let sheets = (o.duplex == "none" && feed != 3 ? count : (count + 1) / 2) * copies
    trace = [:]
    mark("PDF ready")
    building = true
    notice = t("Building job")
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result {
        try parts.map { try Hplip.checked($0, o, pages: feed == 0 ? count : 1).0 }
      }
      DispatchQueue.main.async {
        self.building = false
        self.notice = ""
        switch result {
        case .failure(let e): self.alert(e.localizedDescription)
        case .success(let jobs):
          self.mark("Job checked")
          var passes = [Pass]()
          for copy in 1...max(1, copies) {
            for (i, d) in jobs.enumerated() {
              let prompt =
                feed < 2 ? "" : t(feed == 3 && i % 2 == 1 ? "Reload back" : "Load one sheet")
              passes.append(
                Pass(
                  data: d, title: "\(title) · \(copy)/\(i + 1)", options: ["raw": "", "copies": "1"],
                  prompt: prompt))
            }
          }
          self.built = Built(passes: passes, sheets: sheets, digest: digest)
        }
      }
    }
  }
  func send(_ b: Built) {
    guard free else { return }
    pending = b.passes
    if let digest = b.digest {
      lastID = digest
      UserDefaults.standard.set(digest, forKey: "lastPrint")
    }
    if b.passes.first?.prompt.isEmpty == true { sendNext() } else { ready = true }
  }
  /// The checks are repeated by sendNext() right before CUPS gets the job.
  var trialBlock: String? {
    if !Hplip.available { return t("Helpers missing") }
    if link != 2 || !matched { return t(link == 1 ? "USB silent" : "USB offline") }
    if !active.isEmpty { return t("Old job") + " #" + active.map { String($0.id) }.joined(separator: ", #") }
    if state != "3" { return t("Queue stopped") }
    if device.code != 1000 || device.coverOpen { return device.status }
    if device.duplexer != true { return t("Duplex missing") }
    return free ? nil : notice
  }
  func startTrial(_ data: Data) {
    guard trialBlock == nil else { return }
    UserDefaults.standard.set(false, forKey: "trialAsked")
    UserDefaults.standard.set(false, forKey: "trialSecond")
    trace = [:]
    mark("PDF ready")
    mark("Job checked")
    pending = [
      Pass(
        data: data, title: "Deskjet Studio · 01/02", options: ["raw": "", "copies": "1", "trial": "1"],
        prompt: "")
    ]
    sendNext()
  }
}
