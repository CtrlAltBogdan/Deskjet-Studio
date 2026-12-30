import SwiftUI
import UserNotifications

struct QueueView: View {
  @AppStorage("recoverUSB") var recoverUSB = false
  @ObservedObject var m: Center
  var body: some View {
    Form {
      Section(queueName) {
        LabeledContent("CUPS", value: m.stateText)
        LabeledContent("HP 980C", value: m.phase)
        if let percent = m.percent {
          ProgressView(value: percent, total: 100) {
            Text(t("Filter progress") + " · " + String(Int(percent)) + "%")
          }
        }
        if !m.reason.isEmpty { Text(m.reason).textSelection(.enabled) }
        HStack {
          Button(t("Pause")) { m.control(0, 0) }
          Button(t("Resume")) { m.control(0, 1) }
          if m.state == "5" { Button(t("Resume as admin")) { m.admin(false) } }
        }.disabled(m.busy)
        Toggle(t("Auto USB"), isOn: $recoverUSB)
        Text(t("Auto USB note")).font(.caption).foregroundStyle(.secondary)
        Text(t("USB recovery")).foregroundStyle(.secondary)
      }
      Rescue(m: m)
      Section(t("History")) {
        Text(t("CUPS note")).font(.callout).foregroundStyle(.secondary)
        ForEach(m.jobs) { j in
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text("#\(j.id)").monospacedDigit()
              Text(j.row["title"] as? String ?? "").lineLimit(1)
              Spacer()
              Text(j.label).foregroundStyle(.secondary)
            }
            Text(
              Date(timeIntervalSince1970: j.row["time"] as? Double ?? 0).formatted()
                + "  ·  \(j.row["kb"] as? Int ?? 0) KB"
            ).font(.caption)
            if j.state <= 6 {
              Text(j.details).font(.caption.monospaced()).textSelection(.enabled)
              if j.state == 5 { ProgressView().controlSize(.small) }
              HStack {
                Button(t(j.state == 4 ? "Resume" : "Pause")) {
                  m.control(j.id, j.state == 4 ? 3 : 2)
                }
                Button(t("Cancel"), role: .destructive) { m.control(j.id, 4) }
              }.disabled(m.busy)
            }
          }
        }
      }
    }.formStyle(.grouped)
  }
}
struct Supplies: View {
  @ObservedObject var m: Center
  @LocalState var selected: Service?
  @LocalState var arrow = 0
  var body: some View {
    Form {
      Section(m.device.status) {
        if m.device.penError { Text(t("Pen warning")).foregroundStyle(.orange) }
        ForEach(1...2, id: \.self) { i in
          HStack {
            Image(systemName: "drop.fill").font(.title).foregroundStyle(
              i == 1 ? Color.primary : Color.teal)
            VStack(alignment: .leading) {
              Text(i == 1 ? "HP 45  ·  51645A" : "HP 78  ·  C6578DN / C6578AN").bold()
              if let p = m.device.pens[i] {
                Text(
                  t(
                    m.device.penError && p.health == 0
                      ? "Unconfirmed"
                      : ["OK", "Check installation", "Wrong cartridge", "Failed"][p.health])
                    + " · HPLIP trigger \(p.trigger)"
                ).font(.caption)
              }
            }
            Spacer()
            Text(level(m.device, i)).font(.title2.monospacedDigit())
          }
        }
        Text(t("Ink estimate")).foregroundStyle(.secondary)
      }
      Journal()
      Section(t("Cartridge light")) {
        Picker(t("Yellow arrow"), selection: $arrow) {
          Text("—").tag(0)
          Text("HP 78 · " + t("Cartridge error")).tag(1)
          Text("HP 45 · " + t("Cartridge error")).tag(2)
          Text("HP 78 · " + t("Low ink")).tag(3)
          Text("HP 45 · " + t("Low ink")).tag(4)
          Text("OK").tag(5)
        }
        if arrow == 0 {
          Text(t("Arrow instructions"))
        } else if arrow == 5 {
          Text(m.device.status)
        } else {
          Text(
            (arrow % 2 == 1 ? "HP 78  ·  C6578DN/C6578AN" : "HP 45  ·  51645A") + "\n"
              + t(arrow <= 2 ? "Reseat" : "Replace low"))
        }
        Button(t("Refresh")) { m.refresh() }
      }
      Section("Embedded PML  ·  PCL3GUI") {
        Text(t("Clean warning"))
        ForEach(Service.allCases, id: \.rawValue) { s in
          HStack {
            Button(s.title) { selected = s }.disabled(
              !m.free || !m.matched || m.device.code != 1000)
            Spacer()
            Text((s == .align ? "1.1.5.2" : "1.4.1.5.1.1") + "  ·  \(s.rawValue)").font(
              .caption.monospaced()
            ).foregroundStyle(.secondary)
          }
        }
      }
      Section { Tests(m: m) }
    }.formStyle(.grouped).alert(
      selected?.title ?? "",
      isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
      presenting: selected
    ) { s in
      Button(t("Continue")) { m.service(s) }
      Button(t("Cancel"), role: .cancel) {}
    } message: { _ in
      Text(t("Confirm service"))
    }
  }
}
struct Tests: View {
  @ObservedObject var m: Center
  var body: some View {
    HStack {
      Button(t("CMYK test")) { m.test(false) }
      Button(t("Black test")) { m.test(true) }
      Button(t("HPLIP sheet")) { m.controlSheet() }
    }
    HStack {
      Button("HP 45 · K / 600 dpi") { m.target(true) }
      Button("HP 78 · M + Y / 300 dpi") { m.target(false) }
    }
    HStack { ForEach(0..<4, id: \.self) { i in Button(["C", "M", "Y", "K"][i]) { m.channel(i) } } }
    Text(t("MY note")).font(.caption).foregroundStyle(.secondary)
    Text(t("Test note")).font(.caption).foregroundStyle(.secondary)
  }
}
struct Feed: View {
  @ObservedObject var m: Center
  @LocalState var symptom = 0
  @LocalState var trial = 0
  var body: some View {
    Form {
      Section(m.device.status) {
        Text(t("Mechanism")).onAppear {
          if m.device.code == 1014 || m.device.code == 1016 { symptom = 3 }
        }
        Picker(t("Symptom"), selection: $symptom) {
          ForEach(0..<4, id: \.self) { i in
            Text(t(["Multiple sheets", "No pickup", "Skew", "Paper jam"][i])).tag(i)
          }
        }.onChange(of: symptom) { trial = 0 }
      }
      Section("01") {
        Text(t(symptom == 3 ? "Clear jam" : "Paper trial"))
        Button(t("Manual feed")) {
          m.prefs.feed = 2
          m.section = 0
        }
      }
      Section("02") {
        Picker(t("Result"), selection: $trial) {
          Text("—").tag(0)
          Text(t("Fixed")).tag(1)
          Text(t("Only stack")).tag(2)
          Text(t("Single fails")).tag(3)
        }
        if trial != 0 {
          Text(
            t(
              trial == 1
                ? "Keep dry" : trial == 2 ? "Separator" : symptom == 2 ? "Guide" : "Rollers")
          ).bold()
        }
      }
      Section("03") {
        Text(t("Maintenance"))
        Text(t("Mechanical limits")).foregroundStyle(.secondary)
        Link(
          t("Manual"),
          destination: URL(
            string: "https://www.notice-facile.com/en/manual/1276868/hp%2Bdeskjet-980cxi")!)
      }
    }.formStyle(.grouped)
  }
}
struct Diagnostics: View {
  @AppStorage("restoreFiles") var restoreFiles = false
  @ObservedObject var m: Center
  @Binding var notifications: Bool
  var body: some View {
    Form {
      Section("USB · IEEE 1284") {
        Text(m.device.raw).font(.body.monospaced()).textSelection(.enabled)
        Text(m.device.status)
        Label(
          t(m.matched ? "Serial verified" : "Check USB"),
          systemImage: m.matched ? "checkmark.circle" : "exclamationmark.triangle")
        HStack {
          Button(t("Reconnect")) { m.refresh() }
          Button(t("Printer settings")) {
            NSWorkspace.shared.open(
              URL(string: "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")!)
          }
          if m.info["device-uri"] == nil { Button(t("Set up queue")) { m.admin(true) } }
        }
      }
      Section(queueName) {
        Text(driver.name)
        Text(m.info["device-uri"] as? String ?? "—").textSelection(.enabled)
        Text(t("Limits"))
        Text(t("USB recovery"))
        Toggle(t("Restore files"), isOn: $restoreFiles).onChange(of: restoreFiles) { _, value in
          if value {
            m.storeSession()
          } else {
            try? FileManager.default.removeItem(at: Session.path)
          }
        }
        Toggle(t("Notifications"), isOn: $notifications).onChange(of: notifications) {
          if notifications {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
              ok, _ in DispatchQueue.main.async { notifications = ok }
            }
          }
        }
      }
      Section(t("Log")) {
        Button(t("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([logURL]) }
        Text(m.log).font(.caption.monospaced()).textSelection(.enabled)
      }
    }.formStyle(.grouped)
  }
}
final class Comparison: ObservableObject {
  @Published var photos = [Sample?](repeating: nil, count: 2)
  @Published var reports = ["", ""]
}
struct Defects: View {
  @ObservedObject var m: Center
  @ObservedObject var scans: Comparison
  @LocalState var missing = Set<String>()
  @LocalState var bands = false
  @LocalState var smear = false
  @LocalState var offset = false
  init(m: Center) {
    self.m = m
    scans = m.scans
  }
  var body: some View {
    Form {
      Section("01") { Tests(m: m) }
      Section("02") {
        Text(t("Scan instructions"))
        HStack(alignment: .top) {
          ForEach(0...1, id: \.self) { i in
            VStack(alignment: .leading) {
              Button(t(i == 0 ? "Before" : "After") + "…") {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.image]
                if p.runModal() == .OK, let url = p.url, let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                {
                  scans.photos[i] = Sample(cg)
                  scans.reports[i] = ""
                }
              }
              if let s = scans.photos[i] {
                CropView(sample: s) { rect in
                  scans.photos[i]?.box = rect
                  scans.reports[i] = ""
                }
                HStack {
                  Button(t("Analyze")) {
                    scans.reports[i] = s.analyze()
                    remember(t(i == 0 ? "Before" : "After") + "\n" + scans.reports[i])
                  }
                  Button(t("Reset")) {
                    scans.photos[i]?.box = CGRect(x: 0, y: 0, width: 1, height: 1)
                    scans.reports[i] = ""
                  }
                }
                Text(scans.reports[i]).font(.caption.monospaced()).textSelection(.enabled)
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        Text(t("Scan limits")).font(.caption).foregroundStyle(.secondary)
      }
      Section("03") {
        HStack {
          Text(t("Missing"))
          Spacer()
          ForEach(["C", "M", "Y", "K"], id: \.self) { k in
            Toggle(
              k,
              isOn: Binding(
                get: { missing.contains(k) },
                set: { if $0 { missing.insert(k) } else { missing.remove(k) } }))
          }
        }.toggleStyle(.checkbox)
        Toggle(t("Bands"), isOn: $bands)
        Toggle(t("Smearing"), isOn: $smear)
        Toggle(t("Offset"), isOn: $offset)
        if smear { Text(t("Dry advice")) }
        if !missing.isEmpty || bands {
          Text(
            (missing.contains("K") ? "HP 45  " : "")
              + (missing.subtracting(["K"]).isEmpty ? "" : "HP 78  ") + t("Check nozzles"))
        }
        if offset { Text(t("Align cartridges")) }
        if bands {
          Text(t("Try profile"))
          Button("Anti-Banding") {
            m.profile = 7
            m.prefs.preset(7)
            m.section = 0
          }
        }
        Button(t("Cartridges")) { m.section = 2 }
      }
    }.formStyle(.grouped)
  }
}
struct CropView: View {
  let sample: Sample, change: (CGRect) -> Void
  var body: some View {
    let ratio = CGFloat(sample.image.width) / CGFloat(sample.image.height)
    Image(decorative: sample.image, scale: 1).resizable().aspectRatio(ratio, contentMode: .fit)
      .overlay {
        GeometryReader { g in
          let w = g.size.width
          let h = g.size.height
          let b = sample.box
          Rectangle().stroke(.orange, lineWidth: 2).frame(width: w * b.width, height: h * b.height)
            .offset(x: w * b.minX, y: h * b.minY)
          Color.clear.contentShape(Rectangle()).gesture(
            DragGesture().onChanged { v in
              let rect = CGRect(
                x: v.startLocation.x / w, y: v.startLocation.y / h, width: v.translation.width / w,
                height: v.translation.height / h
              ).standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
              if rect.width > 0.1 && rect.height > 0.1 { change(rect) }
            })
        }
      }.frame(maxHeight: 350)
  }
}
