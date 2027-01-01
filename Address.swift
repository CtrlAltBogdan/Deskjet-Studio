// Deskjet Studio, GPL-2.0-or-later
import AppKit

/// Small JSON files next to the letter draft. Tests point `folder` elsewhere.
enum Store {
  static var folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/Deskjet Studio")
  static func load<T: Decodable>(_ name: String, _ type: T.Type = T.self) -> T? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }
  static func save<T: Encodable>(_ value: T, _ name: String) throws {
    let file = folder.appendingPathComponent(name)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: file, options: .atomic)
  }
}
/// Bundled JSON with help texts and sample letters.
enum Library {
  static var folder = Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")
  static func load<T: Decodable>(_ name: String) -> T? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }
  /// Interface language, limited to the four that are translated.
  static var language: String {
    let code = String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2))
    return ["en", "ru", "uk", "de"].contains(code) ? code : "en"
  }
}
struct Address: Codable, Hashable {
  var name = "", extra = "", street = "", zip = "", city = "", region = "", country = "", contact = ""
  var empty: Bool { [name, extra, street, zip, city].allSatisfy { $0.isEmpty } }
  var title: String { [name, city].filter { !$0.isEmpty }.joined(separator: ", ") }

  static let homes = [
    "de": ["", "deutschland", "germany", "германия", "німеччина"],
    "ru": ["", "россия", "russia", "russland", "росія", "рф", "российская федерация"],
  ]
  static let countries =
    (homes["de"]! + homes["ru"]! + [
      "україна", "украина", "ukraine", "österreich", "austria", "австрия", "schweiz", "switzerland",
      "швейцария", "беларусь", "belarus", "казахстан", "kazakhstan", "france", "frankreich", "франция",
      "italia", "italy", "italien", "италия", "polska", "poland", "polen", "польша", "usa",
      "united kingdom", "great britain",
    ]).filter { !$0.isEmpty }
  func abroad(_ post: String) -> Bool {
    guard let home = Self.homes[post] else { return !country.isEmpty }
    return !home.contains(country.lowercased().trimmingCharacters(in: .whitespaces))
  }
  /// nil when the code looks right or cannot be checked.
  func zipIssue(_ post: String) -> String? {
    guard !zip.isEmpty, !abroad(post), let n = ["de": 5, "ru": 6][post] else { return nil }
    return zip.count == n && zip.allSatisfy({ $0.isASCII && $0.isNumber })
      ? nil : t(post == "de" ? "Zip five" : "Zip six")
  }
  /// Lines in the order of the postal service.
  func lines(_ post: String) -> [String] {
    let far = abroad(post)
    let land = far ? country.uppercased() : ""
    let russian = post == "ru" && !far
    let place =
      russian
      ? [city, region, zip]
      : [[zip, city].filter { !$0.isEmpty }.joined(separator: " "), far ? region : ""]
    return ([name, extra, street] + place + [land]).map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.filter { !$0.isEmpty }
  }
  /// Return address on one line, as printed above the recipient.
  var short: String {
    [name, street, [zip, city].filter { !$0.isEmpty }.joined(separator: " ")].filter { !$0.isEmpty }
      .joined(separator: " · ")
  }
  /// Best guess from pasted text; everything stays editable.
  static func parse(_ text: String) -> Address {
    var a = Address()
    var rows = text.components(separatedBy: .newlines)
    if rows.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count == 1 {
      rows = text.components(separatedBy: ",")
    }
    rows = rows.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,;\r")) }.filter {
      !$0.isEmpty
    }
    func take(_ pattern: String) -> String? {
      for i in rows.indices {
        guard let r = rows[i].range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
          continue
        }
        let found = String(rows[i][r])
        rows[i].removeSubrange(r)
        rows[i] = rows[i].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        return found
      }
      return nil
    }
    if let i = rows.lastIndex(where: { countries.contains($0.lowercased()) }) {
      a.country = rows.remove(at: i)
    }
    if let i = rows.firstIndex(where: { $0.contains("@") || $0.range(of: #"^(\+|tel|тел)"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
      a.contact = rows.remove(at: i)
    }
    if let z = take(#"(?<!\d)\d{6}(?!\d)"#) {
      a.zip = z
    } else if let i = rows.firstIndex(where: {
      $0.range(of: #"^([A-Z]{1,2}-)?\d{4,5} +\p{L}"#, options: .regularExpression) != nil
    }) {
      let parts = rows.remove(at: i).split(separator: " ", maxSplits: 1)
      a.zip = parts[0].replacingOccurrences(of: "D-", with: "")
      a.city = String(parts[1])
    }
    rows.removeAll { $0.isEmpty }
    if !rows.isEmpty { a.name = rows.removeFirst() }
    if let i = rows.firstIndex(where: { $0.contains(where: \.isNumber) }) ?? rows.indices.first {
      a.extra = rows[..<i].joined(separator: ", ")
      a.street = rows[i]
      rows.removeSubrange(...i)
    }
    if a.city.isEmpty && !rows.isEmpty { a.city = rows.removeFirst() }
    a.region = rows.joined(separator: ", ")
    return a
  }
}
struct Contact: Codable, Identifiable, Hashable {
  var id = UUID(), address = Address(), mine = false
}
/// Address book shared by letters and envelopes. It never leaves this Mac.
final class Contacts: ObservableObject {
  @Published private(set) var list = [Contact]()
  @Published var issue = ""
  init() {
    if let saved: [Contact] = Store.load("Contacts.json") {
      list = saved
    } else if let data = UserDefaults.standard.data(forKey: "addresses"),
      let old = try? JSONDecoder().decode([String].self, from: data)
    {
      // 0.11.0 kept plain text. The old value stays for a rollback.
      list = old.map { Contact(address: .parse($0)) }
    }
  }
  var me: Address? { list.first { $0.mine }?.address }
  private func write() {
    do {
      try Store.save(list, "Contacts.json")
      issue = ""
    } catch { issue = error.localizedDescription }
  }
  func keep(_ a: Address, mine: Bool = false) {
    guard !a.empty else { return }
    if mine { for i in list.indices { list[i].mine = false } }
    if let i = list.firstIndex(where: { $0.address == a || (!a.name.isEmpty && $0.address.name == a.name) }) {
      list[i].address = a
      if mine { list[i].mine = true }
    } else {
      list.insert(Contact(address: a, mine: mine), at: 0)
    }
    write()
  }
  func remove(_ id: UUID) {
    list.removeAll { $0.id == id }
    write()
  }
}
