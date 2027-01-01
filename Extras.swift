import PDFKit
import SwiftUI

struct Session: Codable {
  struct Entry: Codable {
    let url: URL, frame: Int, edit: Adjustments
  }
  let inputs: [Entry], settings: Settings, range: String, parity: Int
  static let path = Draft.path.deletingLastPathComponent().appendingPathComponent("Session.json")
}
extension Center {
  func storeSession() {
    guard UserDefaults.standard.bool(forKey: "restoreFiles") else { return }
    if files.isEmpty {
      try? FileManager.default.removeItem(at: Session.path)
      return
    }
    let list = files.compactMap { file in
      file.url.map { Session.Entry(url: $0, frame: file.frameIndex, edit: file.adjustments) }
    }
    guard list.count == files.count else { return }
    do {
      try FileManager.default.createDirectory(
        at: Session.path.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(Session(inputs: list, settings: prefs, range: range, parity: parity))
        .write(to: Session.path, options: .atomic)
    } catch { record(error.localizedDescription) }
  }
  func restore() {
    guard UserDefaults.standard.bool(forKey: "restoreFiles"),
      let data = try? Data(contentsOf: Session.path)
    else { return }
    do {
      let session = try JSONDecoder().decode(Session.self, from: data)
      let s = session.settings
      guard [1, 2, 4, 6, 9].contains(s.nup), (0...5).contains(s.photo), (0...3).contains(s.feed)
      else { throw Failure("Cannot open file") }
      let list = try session.inputs.map { entry -> Source in
        guard entry.url.isFileURL, (0...3).contains(entry.edit.turns),
          (1...6).contains(entry.edit.zoom), entry.edit.ratio >= 0
        else { throw Failure("Cannot open file") }
        var file = try Source(entry.url, frame: entry.frame)
        file.adjustments = entry.edit
        return file
      }
      files = list
      profile = 8
      prefs = s
      range = session.range
      parity = session.parity
      render()
    } catch { alert(error.localizedDescription) }
  }
  func stage(_ pdf: PDFDocument, _ title: String) {
    var f = Source(chart: pdf)
    f.testName = title
    f.fixed = true
    files = [f]
    range = ""
    parity = 0
    page = 0
    copies = 1
    prefs = Settings()
    prefs.preset(3)
    prefs.options["PageSize"] = "A4"
    prefs.fit = false
    prefs.auto = false
    profile = 8
    section = 0
    render()
  }
  func channel(_ k: Int) {
    do {
      let name = ["C", "M", "Y", "K"][k]
      stage(try swatch(k), "HP · " + name)
      prefs.fit = true
      prefs.preset(k == 3 ? 9 : 3)
      if k < 3 {
        for j in 0..<4 where j != k {
          prefs.options["Stp" + ["Cyan", "Magenta", "Yellow", "Black"][j] + "Density"] = "0"
        }
      }
      prefs.raw = true
      files[0].test = true
      render()
    } catch { alert(error.localizedDescription) }
  }
}
struct PhotoPrint: View {
  @ObservedObject var m: Center
  let file: Source
  @LocalState var cols = 2
  @LocalState var rows = 2
  @LocalState var confirm = false
  var body: some View {
    if let cg = file.image {
      Section(t("Photo")) {
        if let page = driver.sizes[m.prefs.get("PageSize")], page.count == 2 {
          let dpi =
            Double(min(cg.width, cg.height)) * 72 / min(page[0], page[1]) * 100
            / max(1, m.prefs.scale)
          Text(t("Full sheet") + " ≈ \(Int(dpi)) ppi").foregroundStyle(
            dpi < 180 ? Color.orange : Color.secondary)
          if dpi < 180 { Text(t("Low PPI")).font(.caption) }
        }
        DisclosureGroup(t("Poster")) {
          Stepper("↔  \(cols)", value: $cols, in: 1...6)
          Stepper("↕  \(rows)", value: $rows, in: 1...6)
          Text("\(cols*190) × \(rows*270) mm · \(cols*rows) A4")
          Button(t("Prepare poster")) { confirm = true }.disabled(m.output == nil)
        }
      }.confirmationDialog(t("Replace list"), isPresented: $confirm) {
        Button(t("Continue")) {
          do { m.stage(try poster(cg, cols: cols, rows: rows), t("Poster")) } catch {
            m.alert(error.localizedDescription)
          }
        }
      }
    }
  }
}
extension View {
  @ViewBuilder func deskGlass() -> some View {
    if #available(macOS 26, *) {
      self.padding(6).glassEffect(.regular, in: .capsule)
    } else {
      self.padding(6).background(.regularMaterial, in: Capsule())
    }
  }
}
struct PagesStrip: View {
  @ObservedObject var m: Center
  let file: Source
  var body: some View {
    DisclosureGroup(t("Arrange pages")) {
      ScrollView(.horizontal) {
        HStack {
          ForEach(0..<file.pdf.pageCount, id: \.self) { i in
            VStack {
              if let p = file.pdf.page(at: i) {
                Image(nsImage: p.thumbnail(of: CGSize(width: 86, height: 108), for: .mediaBox))
                  .resizable().scaledToFit().frame(width: 45, height: 56)
              }
              Text("\(i+1)").font(.caption)
            }.contentShape(Rectangle()).onTapGesture { m.page = i }
              .draggable("sheet-" + String(i))
              .dropDestination(for: String.self) { payload, _ in
                guard let text = payload.first, text.hasPrefix("sheet-"),
                  let old = Int(text.dropFirst(6)), old >= 0, old < file.pdf.pageCount, old != i
                else { return false }
                var ids = Array(0..<file.pdf.pageCount)
                ids.insert(ids.remove(at: old), at: i)
                let doc = PDFDocument()
                for index in ids {
                  guard let page = file.pdf.page(at: index)?.copy() as? PDFPage else {
                    return false
                  }
                  doc.insert(page, at: doc.pageCount)
                }
                var item = file
                item.pdf = doc
                m.files = [item]
                m.page = i
                m.render()
                return true
              }
          }
        }
      }
    }.padding(.horizontal)
  }
}
