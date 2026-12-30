import PDFKit
import SwiftUI

struct Estimate: View {
  @ObservedObject var m: Center
  @AppStorage("paperCost") var paperCost = 0.0
  @AppStorage("kCost") var kCost = 0.0
  @AppStorage("colourCost") var colourCost = 0.0
  @LocalState var steps = [Ink]()
  @LocalState var token = UUID()
  @LocalState var running = false
  @LocalState var failure = ""
  var pages: Int { m.output?.pageCount ?? 0 }
  var totals: [Double] {
    (0..<4).map { channel in steps.reduce(0.0) { $0 + $1.fraction[channel] } * Double(m.copies) }
  }
  var cost: Double {
    let a = totals
    let duplex =
      m.prefs.feed == 3 || (m.prefs.feed == 0 && m.prefs.get("Duplex").hasPrefix("Duplex"))
    let sheets = duplex ? (pages + 1) / 2 : pages
    return Double(sheets * m.copies) * paperCost
      + (a[0] * kCost + (a[1] + a[2] + a[3]) * colourCost) / 0.05
  }
  var blanks: [Int] { steps.indices.filter { steps[$0].blank } }
  func analyze(_ id: UUID, _ doc: PDFDocument, _ prefs: Settings, _ i: Int) {
    guard token == id, m.output === doc else { return }
    if i >= doc.pageCount {
      running = false
      return
    }
    do {
      let page = try single(doc, i)
      DispatchQueue.global(qos: .utility).async {
        let result = Result { try Ink.filter(page, prefs) }
        DispatchQueue.main.async {
          guard token == id, m.output === doc else { return }
          switch result {
          case .success(let ink):
            steps.append(ink)
            analyze(id, doc, prefs, i + 1)
          case .failure(let err):
            failure = err.localizedDescription
            running = false
          }
        }
      }
    } catch {
      failure = error.localizedDescription
      running = false
    }
  }
  func reset() {
    token = UUID()
    steps = []
    running = false
    failure = ""
  }
  var body: some View {
    DisclosureGroup(t("Consumption")) {
      Button(running ? t("Cancel") : t("Calculate")) {
        let stop = running
        reset()
        if !stop, let doc = m.output {
          running = true
          analyze(token, doc, m.prefs, 0)
        }
      }.disabled(pages == 0)
      if running { ProgressView(value: Double(steps.count), total: Double(max(1, pages))) }
      if !failure.isEmpty { Text(failure).foregroundStyle(.orange) }
      if steps.count == pages && pages > 0 {
        if steps.indices.contains(m.page) {
          let current = steps[m.page]
          Text("\(m.page+1) / \(pages) · \(current.dpi) dpi").font(.caption.monospacedDigit())
          ForEach(0..<4, id: \.self) { i in
            HStack {
              Text(["K", "C", "M", "Y"][i])
              ProgressView(value: min(1, current.fraction[i])).tint(
                [Color.primary, .cyan, .pink, .yellow][i])
              Text(String(format: "%.2f %%", current.fraction[i] * 100)).monospacedDigit()
            }
          }
          if current.fraction.reduce(0, +) > 0.65 {
            Text(t("Heavy coverage")).foregroundStyle(.orange)
          }
        }
        if !blanks.isEmpty {
          Text(t("Blank page") + " " + blanks.map { String($0 + 1) }.joined(separator: ", "))
          if m.prefs.feed == 0 && m.prefs.get("Duplex") == "None" && m.prefs.nup == 1
            && blanks.count < pages
          {
            Button(t("Exclude blanks")) {
              let count = m.files.reduce(0) { $0 + $1.pdf.pageCount }
              if let ids = try? selection(count, m.range, m.parity, m.prefs.reverse) {
                m.range = ids.indices.filter { !blanks.contains($0) }.map { String(ids[$0]) }
                  .joined(separator: ",")
              }
            }
          }
        }
        Text(t("Rate note")).font(.caption)
        TextField(t("Sheet price"), value: $paperCost, format: .number)
        TextField("K · 5 %", value: $kCost, format: .number)
        TextField("C / M / Y · 5 %", value: $colourCost, format: .number)
        if paperCost > 0 && kCost >= 0 && colourCost >= 0 && (kCost > 0 || totals[0] == 0)
          && (colourCost > 0 || totals.dropFirst().reduce(0, +) == 0)
        {
          Text(t("Estimated cost") + " ≈ " + String(format: "%.2f", cost)).bold()
        }
      }
    }.onChange(of: m.output.map(ObjectIdentifier.init)) { _, _ in reset() }.onDisappear { reset() }
  }
}
