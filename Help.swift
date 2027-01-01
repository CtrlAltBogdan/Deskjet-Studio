// Deskjet Studio, GPL-2.0-or-later
import SwiftUI

/// One answer of help.txt in the interface language.
struct Topic: Identifiable {
  struct Row: Hashable { let kind: Character, name: String, text: String }
  let id: String, icon: String
  var title = "", lead = "", rows = [Row]()

  /// Format: "@id|symbol", "lang|title", then a lead line and "* name: text", "+ hint", "! warning".
  static func parse(_ text: String, _ lang: String) -> [Topic] {
    var out = [Topic]()
    var mine = false
    for raw in text.components(separatedBy: "\n") {
      let line = raw.trimmingCharacters(in: .whitespaces)
      guard let mark = line.first else { continue }
      if mark == "@" {
        let f = line.dropFirst().components(separatedBy: "|")
        out.append(Topic(id: f[0], icon: f.count > 1 ? f[1] : "questionmark"))
        mine = false
      } else if out.isEmpty {
        continue
      } else if line.count > 3, line[line.index(line.startIndex, offsetBy: 2)] == "|" {
        mine = line.hasPrefix(lang + "|")
        if mine { out[out.count - 1].title = String(line.dropFirst(3)) }
      } else if mine {
        if "*+!".contains(mark) {
          let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
          let cut = mark == "*" ? body.range(of: ": ") : nil
          out[out.count - 1].rows.append(
            Row(
              kind: mark, name: cut.map { String(body[..<$0.lowerBound]) } ?? "",
              text: cut.map { String(body[$0.upperBound...]) } ?? body))
        } else {
          out[out.count - 1].lead = line
        }
      }
    }
    return out
  }
  static let all: [Topic] = {
    guard let url = Bundle.main.url(forResource: "help", withExtension: "txt"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return [] }
    return parse(text, Library.language)
  }()
}
struct TopicBody: View {
  let topic: Topic
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(topic.title, systemImage: topic.icon).font(.headline).foregroundStyle(Color.accentColor)
      Text(topic.lead).fixedSize(horizontal: false, vertical: true)
      ForEach(topic.rows, id: \.self) { row in
        if row.kind == "*" {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Color.accentColor.opacity(0.6)).frame(width: 5, height: 5).offset(y: -3)
            (Text(row.name).fontWeight(.semibold) + Text(row.name.isEmpty ? row.text : ": " + row.text))
              .fixedSize(horizontal: false, vertical: true)
          }
        } else {
          let warn = row.kind == "!"
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: warn ? "exclamationmark.triangle.fill" : "lightbulb.fill")
              .foregroundStyle(warn ? Color.orange : Color.green)
            Text(row.text).fixedSize(horizontal: false, vertical: true)
          }.font(.callout).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background((warn ? Color.orange : Color.green).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
      }
    }.accessibilityElement(children: .combine)
  }
}
/// The round "?" next to an option.
struct HelpMark: View {
  let id: String
  @LocalState private var open = false
  init(_ id: String) { self.id = id }
  var body: some View {
    if let topic = Topic.all.first(where: { $0.id == id }) {
      Button {
        open.toggle()
      } label: {
        Image(systemName: "questionmark.circle").foregroundStyle(open ? Color.accentColor : Color.secondary)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).help(topic.title).accessibilityLabel(t("Help") + ": " + topic.title)
        .popover(isPresented: $open, arrowEdge: .leading) {
          TopicBody(topic: topic).padding(16).frame(width: 340)
        }
    }
  }
}
/// Option name followed by its "?".
struct Asked: View {
  let name: String, topic: String
  init(_ name: String, _ topic: String) { (self.name, self.topic) = (name, topic) }
  var body: some View {
    HStack(spacing: 5) {
      Text(name)
      HelpMark(topic)
    }
  }
}
struct HelpList: View {
  @Environment(\.dismiss) var dismiss
  @LocalState private var query = ""
  var found: [Topic] {
    let q = query.trimmingCharacters(in: .whitespaces)
    if q.isEmpty { return Topic.all }
    return Topic.all.filter { x in
      ([x.title, x.lead] + x.rows.flatMap { [$0.name, $0.text] }).contains { $0.localizedCaseInsensitiveContains(q) }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(t("What to choose")).font(.title2.weight(.semibold))
        Spacer()
        TextField(t("Search"), text: $query).textFieldStyle(.roundedBorder).frame(width: 220)
        Button(t("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(16)
      Divider()
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
          ForEach(found) { x in
            TopicBody(topic: x).padding(14).frame(maxWidth: .infinity, alignment: .topLeading)
              .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
          }
        }.padding(16)
        if found.isEmpty { Text(t("Nothing found")).foregroundStyle(.secondary).padding(40) }
      }
    }.frame(width: 780, height: 620)
  }
}
/// Driver values in the interface language, for example "opt MediaTypePlain".
func optionName(_ key: String, _ value: String) -> String {
  let id = "opt " + key + value
  let mine = t(id)
  if mine != id { return mine }
  let label = driver.labels[key + value] ?? value
  // Scales such as "1.100".
  if let n = Double(label), label.contains("."), key.hasPrefix("Stp") { return "\(Int((n * 100).rounded()))%" }
  return label
}
/// Everyday sizes first, the rest of the driver's list below.
let everyday = ["A4", "A5", "A6", "w288h432", "w360h504", "B5", "Letter", "Legal", "DL", "C6", "C5", "COM10"]
