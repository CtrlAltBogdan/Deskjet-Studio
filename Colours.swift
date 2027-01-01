// Deskjet Studio, GPL-2.0-or-later
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Colour setting from a photo of the printed colour sheet.
class ColourDesk: ObservableObject {
  @Published var saved = Tones.current
  @Published var media = "Plain"
  /// The setting on the sliders, saved only by a button.
  @Published var tone = Tone()
  /// The sheet in the photo was printed with the saved setting.
  @Published var tuned = false
  @Published var vivid = false
  @Published var busy = false
  @Published var progress = 0.0
  @Published var problem = ""
  @Published var notes = [String]()
  @Published var flat: CGImage?
  @Published var tuning: Tuning?
  @Published var after = [V3]()
  private var light = [V3]()
  private var turn = 0

  var changed: Bool { tone != (saved.media[media] ?? Tone()) }
  var weak: [Int] { tuning?.weak ?? [] }
  func choose(_ name: String) {
    media = name
    tone = saved.media[name] ?? Tone()
    forget()
  }
  func forget() {
    turn += 1
    tuning = nil
    flat = nil
    after = []
    notes = []
    problem = ""
    busy = false
  }
  func save(_ t: Tone?) {
    saved.media[media] = t?.neutral == true ? nil : t
    store()
  }
  func store() {
    do {
      try saved.save()
      Tones.current = saved
      problem = ""
    } catch { problem = error.localizedDescription }
  }
  func open(_ url: URL) {
    do { load(try Formats.decode(url, frame: 0).0) } catch { problem = error.localizedDescription }
  }
  func load(_ photo: CGImage) {
    forget()
    work { self.light = [] } task: {
      let shot = try Snapshot(photo)
      return { self.flat = shot.flat; self.notes = shot.notes; self.light = shot.light; self.calculate() }
    }
  }
  func calculate() {
    guard light.count == ColourSheet.patches.count else { return }
    let (light, media, rate) = (light, media, vivid ? 1.15 : 1)
    let base = tuned ? saved.printed[media] ?? saved.media[media] ?? Tone() : Tone()
    let mine = turn + 1
    work {} task: {
      let tuning = try Tuning(light: light, base: base, media: media, vivid: rate)
      let tone = try tuning.search { share in
        DispatchQueue.main.async { if self.turn == mine { self.progress = share } }
      }
      let after = tuning.expect(try ColourSheet.coverage(tone, media: media))
      return { self.tuning = tuning; self.tone = tone; self.after = after }
    }
  }
  /// Shows what the sliders do, without printing.
  func predict() {
    guard let tuning, !busy else { return }
    let (tone, media) = (tone, media)
    work {} task: {
      let after = tuning.expect(try ColourSheet.coverage(tone, media: media))
      return { self.after = after }
    }
  }
  private func work(_ start: () -> Void, task: @escaping () throws -> () -> Void) {
    turn += 1
    let mine = turn
    busy = true
    progress = 0
    problem = ""
    start()
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try task() }
      DispatchQueue.main.async {
        // A newer photo or paper type has replaced this one.
        guard self.turn == mine else { return }
        self.busy = false
        switch result {
        case .success(let finish): finish()
        case .failure(let e): self.problem = e.localizedDescription
        }
      }
    }
  }
}
extension Center {
  /// Opens the colour sheet in the print menu. Printing stays with the user.
  func colourSheet(_ tuned: Bool) {
    let tone = tuned ? colour.saved.media[colour.media] ?? Tone() : Tone()
    func list(_ a: [Double]) -> String { a.map { String(Int(($0 * 100).rounded())) }.joined(separator: " ") }
    let footer =
      optionName("MediaType", colour.media) + " · "
      + (tone.neutral
        ? t("Without setting")
        : "C M Y K \(list(tone.density)) · \(list(tone.gamma)) · \(list(tone.balance))")
    do {
      stage(try ColourSheet.draw(footer), t("Colour sheet"))
      prefs.options["MediaType"] = colour.media
      prefs.raw = tuned ? nil : true
      files[0].test = true
      if tuned {
        colour.saved.printed[colour.media] = tone
        colour.store()
      }
      colour.tuned = tuned
      render()
    } catch { alert(error.localizedDescription) }
  }
}
struct ColourView: View {
  @ObservedObject var m: Center
  @ObservedObject var desk: ColourDesk
  @LocalState private var over = false
  private let inks: [Color] = [.cyan, Color(red: 0.9, green: 0.1, blue: 0.55), Color(red: 0.95, green: 0.8, blue: 0), .primary]
  private let names = ["Ink C", "Ink M", "Ink Y", "Ink K"]
  var body: some View {
    Form {
      Section {
        HStack(alignment: .top, spacing: 14) {
          Image(systemName: "paintpalette.fill").font(.system(size: 30)).foregroundStyle(.tint)
          VStack(alignment: .leading, spacing: 4) {
            Text(t("Colour lead")).font(.headline)
            Text(t("Colour how")).foregroundStyle(.secondary)
          }.fixedSize(horizontal: false, vertical: true)
        }
        Picker(selection: Binding(get: { desk.media }, set: { desk.choose($0) })) {
          ForEach(driver.values["MediaType"] ?? ["Plain"], id: \.self) { Text(optionName("MediaType", $0)).tag($0) }
        } label: {
          Asked(t("Media Type"), "media")
        }
        if let now = desk.saved.media[desk.media] {
          Toggle(isOn: Binding(get: { desk.saved.on }, set: { desk.saved.on = $0; desk.store() })) {
            Asked(t("Use colour setting"), "tone")
          }
          LabeledContent(t("Saved setting")) {
            Text(zip(["C", "M", "Y", "K"], now.density).map { "\($0) \(percent($1))" }.joined(separator: "  ")).monospacedDigit()
          }
        } else {
          LabeledContent {
            Text(t("Without setting"))
          } label: {
            Asked(t("Saved setting"), "tone")
          }
        }
      }
      Section(t("Colour step 1")) {
        Text(t("Colour sheet note")).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button(t("Open sheet")) { m.colourSheet(false) }
          if desk.saved.media[desk.media] != nil { Button(t("Open check sheet")) { m.colourSheet(true) } }
        }
      }
      Section(t("Colour step 2")) {
        HStack(alignment: .top, spacing: 18) {
          tip("sun.max", "Photo tip light")
          tip("bolt.slash", "Photo tip flash")
          tip("viewfinder", "Photo tip frame")
        }.frame(maxWidth: .infinity)
        Picker(t("Sheet printed"), selection: $desk.tuned) {
          Text(t("Without setting")).tag(false)
          Text(t("With setting")).tag(true)
        }.pickerStyle(.segmented).disabled(desk.busy || desk.saved.media[desk.media] == nil)
          .onChange(of: desk.tuned) { if desk.flat != nil { desk.calculate() } }
        Button(action: pick) {
          HStack {
            Image(systemName: "photo.badge.plus").font(.title2)
            Text(t(desk.flat == nil ? "Choose photo" : "Another photo"))
          }.frame(maxWidth: .infinity).padding(.vertical, 18)
            .background(Color.accentColor.opacity(over ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
              RoundedRectangle(cornerRadius: 10).strokeBorder(
                Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).dropDestination(for: URL.self) { urls, _ in
          guard let url = urls.first else { return false }
          desk.open(url)
          return true
        } isTargeted: { over = $0 }
        if desk.busy {
          ProgressView(value: desk.progress) {
            Text(t(desk.flat == nil ? "Finding sheet" : "Trying settings"))
          }
        }
        if !desk.problem.isEmpty { Label(desk.problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        ForEach(desk.notes, id: \.self) { Label(t($0), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
      }
      if let tuning = desk.tuning { result(tuning) }
      Section {
        ForEach(0..<4, id: \.self) { i in
          VStack(alignment: .leading, spacing: 6) {
            Label(t(names[i]), systemImage: "drop.fill").foregroundStyle(inks[i]).font(.headline)
            slider("Ink strength", $desk.tone.density[i], Tone.limits.density)
            if i < 3 { slider("Ink middle", $desk.tone.gamma[i], Tone.limits.gamma) }
          }.padding(.vertical, 2)
        }
        if desk.tone.balance != [1, 1, 1] {
          LabeledContent(t("Grey share")) {
            Text(zip(["C", "M", "Y"], desk.tone.balance).map { "\($0) \(percent($1))" }.joined(separator: "  ")).monospacedDigit()
          }
        }
        HStack {
          Button(t("Save setting")) { desk.save(desk.tone) }.buttonStyle(.borderedProminent)
            .disabled(desk.busy || !desk.changed || !desk.weak.isEmpty)
          Button(t("Undo")) {
            desk.tone = desk.saved.media[desk.media] ?? Tone()
            desk.predict()
          }.disabled(desk.busy || !desk.changed)
          Spacer()
          Button(t("Factory colours")) {
            desk.tone = Tone()
            desk.save(nil)
            desk.predict()
          }.disabled(desk.busy || (desk.tone.neutral && desk.saved.media[desk.media] == nil))
        }
        Text(t("Colour limits")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } header: {
        HStack {
          Text(t("Colour step 3"))
          HelpMark("tone")
        }
      }
    }.formStyle(.grouped)
  }
  private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
  private func tip(_ icon: String, _ text: String) -> some View {
    VStack(spacing: 6) {
      Image(systemName: icon).font(.title2).foregroundStyle(.tint).frame(height: 26)
      Text(t(text)).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity)
  }
  private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
    HStack {
      Text(t(name)).frame(width: 130, alignment: .leading)
      Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 * 100).rounded() / 100 }), in: range) {
        if !$0 { desk.predict() }
      }.labelsHidden().accessibilityLabel(t(name))
      Text(percent(value.wrappedValue)).monospacedDigit().frame(width: 52, alignment: .trailing)
    }.disabled(desk.busy)
  }
  private func pick() {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.image]
    if p.runModal() == .OK, let url = p.url { desk.open(url) }
  }
  private func shade(_ v: V3) -> Color {
    let c = encoded(v)
    return Color(.sRGB, red: c.x, green: c.y, blue: c.z)
  }
  @ViewBuilder private func result(_ tuning: Tuning) -> some View {
    Section(t("Colour result")) {
      if !desk.weak.isEmpty {
        HStack {
          Label(
            t("Ink missing") + " " + desk.weak.map { t(names[$0]) }.joined(separator: ", ") + ". " + t("Ink missing note"),
            systemImage: "exclamationmark.triangle.fill"
          ).foregroundStyle(.orange)
          Spacer()
          Button(t("Cartridges")) { m.section = 2 }
        }
      }
      HStack(alignment: .top, spacing: 18) {
        if let flat = desk.flat {
          Image(decorative: flat, scale: 1).resizable().scaledToFit().frame(width: 190)
            .overlay(Rectangle().strokeBorder(.secondary.opacity(0.4)))
        }
        VStack(alignment: .leading, spacing: 10) {
          let after = desk.after.count == tuning.light.count ? desk.after : tuning.light
          strip("Inks", tuning, after) { [.solid].contains($0.kind) }
          strip("Skin tones", tuning, after) { $0.kind == .soft && $0.box.minY < 660 }
          strip("Pastel", tuning, after) { $0.kind == .soft && $0.box.minY > 660 }
          strip("Grey scale", tuning, after) { $0.kind == .grey && $0.box.minY > 700 }
          Text(t("Strip note")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      LabeledContent(t("Colour distance")) {
        Text(
          String(format: "%.1f", tuning.distance(tuning.light))
            + (desk.after.isEmpty ? "" : String(format: "  →  %.1f", tuning.distance(desk.after)))
        ).monospacedDigit().font(.headline)
      }
      Picker(selection: $desk.vivid) {
        Text(t("Natural")).tag(false)
        Text(t("Vivid")).tag(true)
      } label: {
        Text(t("Character"))
      }.pickerStyle(.segmented).disabled(desk.busy).onChange(of: desk.vivid) { desk.calculate() }
    }
  }
  /// Three rows: photo, expected print, screen.
  private func strip(_ name: String, _ tuning: Tuning, _ after: [V3], _ use: (Patch) -> Bool) -> some View {
    let ids = tuning.patches.indices.filter { use(tuning.patches[$0]) }
    return VStack(alignment: .leading, spacing: 3) {
      Text(t(name)).font(.caption.weight(.semibold))
      ForEach(0..<3, id: \.self) { row in
        HStack(spacing: 2) {
          Text(t(["Now", "Expected", "On screen"][row])).font(.caption2).foregroundStyle(.secondary).frame(width: 72, alignment: .leading)
          ForEach(ids, id: \.self) { i in
            Rectangle().fill(shade(row == 0 ? tuning.light[i] : row == 1 ? after[i] : linear(tuning.patches[i].rgb))).frame(height: 15)
          }
        }
      }
    }
  }
}
