import PDFKit
import SwiftUI

struct LogItem: Codable, Identifiable {
  var id = UUID()
  var date = Date()
  var note: String
}
func remember(_ message: String) {
  let defaults = UserDefaults.standard
  var events =
    (try? JSONDecoder().decode([LogItem].self, from: defaults.data(forKey: "events") ?? Data()))
    ?? []
  events.insert(LogItem(note: message), at: 0)
  defaults.set(try? JSONEncoder().encode(Array(events.prefix(100))), forKey: "events")
}
struct Journal: View {
  @AppStorage("events") var data = Data()
  @AppStorage("confirmedPages") var count = 0
  @LocalState var n = 1
  var body: some View {
    Section(t("Service log")) {
      HStack {
        ForEach(["HP 45", "HP 78"], id: \.self) { pen in
          Menu(pen) {
            ForEach(["Refill", "Replacement"], id: \.self) { event in
              Button(t(event)) { remember(pen + " · " + t(event)) }
            }
          }
        }
      }
      Stepper(t("Confirmed pages") + "   \(count) + \(n)", value: $n, in: 1...999)
      Button(t("Record pages")) {
        count += n
        remember(t("Confirmed pages") + " +\(n)")
        n = 1
      }
      DisclosureGroup(t("History")) {
        ForEach((try? JSONDecoder().decode([LogItem].self, from: data)) ?? []) { event in
          VStack(alignment: .leading) {
            Text(event.date.formatted()).foregroundStyle(.secondary)
            Text(event.note).textSelection(.enabled)
          }.font(.caption)
        }
      }
    }
  }
}
struct Rescue: View {
  @ObservedObject var m: Center
  @LocalState var next = 1
  var body: some View {
    Section(t("Recovery")) {
      if !m.orphans.isEmpty {
        Text(t("Old worker") + " " + m.orphans).foregroundStyle(.orange)
        Text(t("Disconnect hint"))
      }
      if m.device.paperFault { Button(t("Paper feed")) { m.section = 4 } }
      if m.device.penError { Button(t("Cartridges")) { m.section = 2 } }
      if m.stalled || !m.orphans.isEmpty { Button(t("Refresh")) { m.refresh() } }
      Button(t("Export report")) {
        let p = NSSavePanel()
        p.allowedContentTypes = [.plainText]
        p.nameFieldStringValue = "Deskjet-Report.txt"
        if p.runModal() == .OK, let url = p.url {
          let line = [
            Date().ISO8601Format(), driver.name, m.device.status, m.stateText, m.reason, m.orphans,
            m.log,
          ].joined(separator: "\n")
          do { try line.write(to: url, atomically: true, encoding: .utf8) } catch {
            m.alert(error.localizedDescription)
          }
        }
      }
      if let doc = m.output, doc.pageCount > 1, m.prefs.feed != 3, m.prefs.get("Duplex") == "None" {
        Text(t("Resume hint")).font(.caption)
        Stepper(
          t("First sheet") + " \(next) / \(doc.pageCount)", value: $next, in: 1...doc.pageCount)
        Button(t("Prepare remainder")) {
          guard next <= doc.pageCount else { return }
          let count = m.files.reduce(0) { $0 + $1.pdf.pageCount }
          if let ids = try? selection(count, m.range, m.parity, m.prefs.reverse) {
            m.range = ids.dropFirst((next - 1) * m.prefs.nup).map(String.init).joined(
              separator: ",")
            m.copies = 1
            m.section = 0
            m.page = 0
            m.render()
          }
        }.disabled(!m.free || !m.active.isEmpty || !m.orphans.isEmpty)
      }
    }
  }
}
func lingering(_ uri: String, _ jobs: Set<Int>) -> String {
  guard uri.hasPrefix("usb://"), uri.contains("980C") else { return "" }
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: "/bin/ps")
  p.arguments = ["-axo", "user=,etime=,command="]
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  guard (try? p.run()) != nil else { return "" }
  let list = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  p.waitUntilExit()
  return list.split(separator: "\n").compactMap { line -> String? in
    let parts = line.split(separator: " ", maxSplits: 4)
    guard parts.count >= 4, parts[0] == "_lp", parts[2] == uri, let id = Int(parts[3]),
      !jobs.contains(id)
    else { return nil }
    let time = parts[1].split(separator: ":")
    guard time.count > 2 || (Int(time.first ?? "") ?? 0) >= 1 else { return nil }
    return "#\(id)"
  }.joined(separator: ", ")
}
