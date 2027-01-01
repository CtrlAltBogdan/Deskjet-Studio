// Deskjet Studio, GPL-2.0-or-later
// Two-sided printing: choice, miniature sheets and a sheet that really turns.
import Combine
import PDFKit
import SwiftUI

/// Shows `front` or `back` depending on the angle, like a sheet in the hand.
struct Turning<F: View, B: View>: View, Animatable {
  var angle: Double
  /// Turn around the horizontal axis (calendar) instead of the vertical one (book).
  let up: Bool
  let front: F, back: B
  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }
  var body: some View {
    let a = angle.truncatingRemainder(dividingBy: 360)
    let hidden = a > 90 && a < 270
    let axis: (x: CGFloat, y: CGFloat, z: CGFloat) = up ? (1, 0, 0) : (0, 1, 0)
    ZStack {
      front.opacity(hidden ? 0 : 1)
      back.rotation3DEffect(.degrees(180), axis: axis).opacity(hidden ? 1 : 0)
    }.rotation3DEffect(.degrees(up ? angle : -angle), axis: axis, perspective: 0.35)
  }
}
/// Miniature page for the cards.
struct MiniPage: View {
  let number: Int
  var width: CGFloat = 30
  var body: some View {
    RoundedRectangle(cornerRadius: 2.5).fill(Color.white)
      .overlay(
        VStack(spacing: width * 0.09) {
          Text("\(number)").font(.system(size: width * 0.42, weight: .bold, design: .rounded))
            .foregroundStyle(number % 2 == 1 ? Color.accentColor : Color.orange)
          ForEach(0..<3, id: \.self) { i in
            Capsule().fill(Color.gray.opacity(0.4)).frame(width: width * (i == 2 ? 0.4 : 0.66), height: 1.5)
          }
        }
      )
      .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(Color.gray.opacity(0.5), lineWidth: 0.7))
      .frame(width: width, height: width * 1.414)
  }
}
struct MiniTurn: View {
  let up: Bool, active: Bool
  var width: CGFloat = 30
  @LocalState private var angle = 0.0
  let clock = Timer.publish(every: 1.9, on: .main, in: .common).autoconnect()
  var body: some View {
    Turning(angle: angle, up: up, front: MiniPage(number: 1, width: width), back: MiniPage(number: 2, width: width))
      .onReceive(clock) { _ in
        guard active, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        withAnimation(.easeInOut(duration: 1)) { angle += 180 }
      }
      .onChange(of: active) { _, on in if !on { angle = 0 } }
  }
}
struct SidesPicker: View {
  @ObservedObject var m: Center
  /// Driver to return to after automatic two-sided printing.
  @LocalState private var usual: Int?
  func card<V: View>(_ name: String, _ on: Bool, _ tap: @escaping () -> Void, @ViewBuilder _ art: () -> V) -> some View {
    Button(action: tap) {
      VStack(spacing: 7) {
        art().frame(height: 50)
        Text(name).font(.caption.weight(on ? .semibold : .regular)).lineLimit(2).multilineTextAlignment(.center)
          .minimumScaleFactor(0.85).frame(height: 28)
      }.padding(.vertical, 8).padding(.horizontal, 4).frame(maxWidth: .infinity)
        .background(on ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 1.8))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
  }
  var body: some View {
    let s = m.prefs.sides
    Section {
      HStack(spacing: 8) {
        card(Sides.one.name, s == .one, { choose(.one) }) {
          HStack(spacing: 5) {
            MiniPage(number: 1, width: 26)
            MiniPage(number: 2, width: 26)
          }
        }
        card(Sides.auto.name, s == .auto, { choose(.auto) }) {
          HStack(spacing: 3) {
            MiniTurn(up: false, active: s == .auto)
            Image(systemName: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
          }
        }
        card(Sides.hand.name, s == .hand, { choose(.hand) }) {
          HStack(spacing: 3) {
            MiniPage(number: 1)
            Image(systemName: "hand.raised").font(.callout).foregroundStyle(.secondary)
          }
        }
      }
      Text(s.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if s == .auto {
        HStack(spacing: 8) {
          let long = !m.prefs.shortEdge
          // On a sideways page the long edge is at the top, so the two pictures swap.
          let side = m.prefs.sideways
          card(t("Like book"), long != side, { edge(!side) }) { MiniTurn(up: false, active: long != side) }
          card(t("Like calendar"), long == side, { edge(side) }) { MiniTurn(up: true, active: long == side) }
        }
        if let issue = m.nativeIssue {
          Label(issue, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
          if !["A4", "Letter"].contains(m.prefs.get("PageSize")) || m.prefs.get("MediaType") != "Plain"
            || !(60...90).contains(m.prefs.weight)
          {
            Button(t("Make it fit duplex")) {
              if !["A4", "Letter"].contains(m.prefs.get("PageSize")) { m.prefs.options["PageSize"] = "A4" }
              m.prefs.options["MediaType"] = "Plain"
              if !(60...90).contains(m.prefs.weight) { m.prefs.weight = 80 }
            }
          }
        }
      }
      if s != .hand && s != .auto {
        Picker(selection: $m.prefs.feed) {
          ForEach(0..<3, id: \.self) { i in Text(t(["Batch", "One by one", "Manual feed"][i])).tag(i) }
        } label: {
          Asked(t("Feed"), "feed")
        }
        if m.prefs.feed > 0 { Text(t("Wait info")).font(.caption).foregroundStyle(.secondary) }
      }
    } header: {
      HStack {
        Text(t("Sides"))
        HelpMark("sides")
        Spacer()
        if s == .auto {
          Text(t("Like book") + " / " + t("Like calendar")).font(.caption).foregroundStyle(.secondary)
          HelpMark("edge")
        }
      }
    }
  }
  func choose(_ s: Sides) {
    if m.prefs.sides != .auto { usual = m.prefs.engine }
    m.prefs.choose(s, usual: usual)
  }
  func edge(_ long: Bool) { m.prefs.options["Duplex"] = long ? "DuplexNoTumble" : "DuplexTumble" }
}
/// The finished stack: a large sheet that turns on click and a strip of all sheets.
struct SheetsPreview: View {
  @ObservedObject var m: Center
  let doc: PDFDocument
  @LocalState private var angle = 0.0
  @LocalState private var images = [Int: NSImage]()
  var plan: [(front: Int, back: Int?)] { sheetPlan(doc.pageCount, m.prefs.sides) }
  var sheet: Int { min(m.page / 2, max(0, plan.count - 1)) }
  var side: Bool { m.prefs.sideways }
  /// Direction as the reader sees it.
  var up: Bool { m.prefs.shortEdge != side }
  func image(_ i: Int) -> NSImage? { images[i] }
  func load(_ list: [Int], big: Bool) {
    for i in list where images[i] == nil || big && images[i]!.size.width < 600 {
      guard let page = doc.page(at: i) else { continue }
      let s = page.bounds(for: .mediaBox).size
      let k = big ? 1.8 : 0.32
      images[i] = page.thumbnail(of: CGSize(width: s.width * k, height: s.height * k), for: .mediaBox)
    }
  }
  /// `flat` is the size of the sheet as the reader holds it.
  @ViewBuilder func face(_ i: Int?, _ flat: CGSize, _ label: Bool) -> some View {
    let paper = side ? CGSize(width: flat.height, height: flat.width) : flat
    ZStack {
      Color.white
      if let i {
        if let im = image(i) {
          Image(nsImage: im).resizable().interpolation(.high)
            .saturation(["Gray", "Black"].contains(m.prefs.get("ColorModel")) ? 0 : 1)
            .frame(width: paper.width, height: paper.height).rotationEffect(.degrees(side ? 90 : 0))
        }
      } else if label {
        VStack(spacing: 6) {
          Image(systemName: "doc").font(.title)
          Text(t("Blank back"))
        }.foregroundStyle(.gray)
      } else {
        Text("—").foregroundStyle(.gray)
      }
    }.frame(width: flat.width, height: flat.height)
      .clipShape(RoundedRectangle(cornerRadius: 2))
      .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.gray.opacity(0.35), lineWidth: 0.6))
  }
  func size(_ box: CGSize) -> CGSize {
    var s = doc.page(at: 0)?.bounds(for: .mediaBox).size ?? CGSize(width: 595, height: 842)
    if side { s = CGSize(width: s.height, height: s.width) }
    let k = min(box.width / s.width, box.height / s.height)
    return CGSize(width: s.width * k, height: s.height * k)
  }
  var showsBack: Bool { Int((angle / 180).rounded()) % 2 != 0 }
  func turn() {
    guard !plan.isEmpty else { return }
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    withAnimation(still ? nil : .easeInOut(duration: 0.9)) { angle += 180 }
    let p = plan[sheet]
    m.page = showsBack ? p.back ?? p.front : p.front
  }
  func go(_ i: Int) {
    guard plan.indices.contains(i) else { return }
    angle = 0
    m.page = plan[i].front
  }
  func refresh() {
    guard plan.indices.contains(sheet) else { return }
    load([plan[sheet].front, plan[sheet].back].compactMap { $0 }, big: true)
  }
  var body: some View {
    VStack(spacing: 8) {
      GeometryReader { g in
        let s = size(CGSize(width: g.size.width - 40, height: g.size.height - 30))
        if plan.indices.contains(sheet), s.width > 10 {
          let p = plan[sheet]
          Turning(angle: angle, up: up, front: face(p.front, s, true), back: face(p.back, s, true))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
            .contentShape(Rectangle()).onTapGesture { turn() }
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .accessibilityLabel(caption).accessibilityAddTraits(.isButton)
        }
      }.background(.primary.opacity(0.045))
      HStack(spacing: 10) {
        Button { go(sheet - 1) } label: { Image(systemName: "chevron.left") }.disabled(sheet == 0)
        Text(caption).font(.callout).monospacedDigit().lineLimit(1)
        Button { go(sheet + 1) } label: { Image(systemName: "chevron.right") }.disabled(sheet + 1 >= plan.count)
        Button(action: turn) { Label(t("Turn over"), systemImage: "arrow.uturn.right") }.buttonStyle(.borderedProminent)
      }
      ScrollView(.horizontal) {
        LazyHStack(spacing: 12) {
          ForEach(plan.indices, id: \.self) { i in
            let small = size(CGSize(width: 60, height: 60))
            VStack(spacing: 4) {
              HStack(spacing: 3) {
                face(plan[i].front, small, false)
                face(plan[i].back, small, false)
              }
              Text(t("Sheet") + " \(i + 1)").font(.caption2).foregroundStyle(.secondary)
            }.padding(6)
              .background(i == sheet ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
              .contentShape(Rectangle()).onTapGesture { go(i) }
              .onAppear { load([plan[i].front, plan[i].back].compactMap { $0 }, big: false) }
          }
        }.padding(.horizontal, 12)
      }.frame(height: 96)
      Text(summary).font(.caption).foregroundStyle(.secondary).padding(.bottom, 6)
    }
    .onAppear {
      angle = m.page % 2 == 1 ? 180 : 0
      refresh()
    }
    .onChange(of: ObjectIdentifier(doc)) { _, _ in
      images = [:]
      angle = 0
      refresh()
      load(Array(0..<min(doc.pageCount, 24)), big: false)
    }
    .onChange(of: sheet) { _, _ in refresh() }
  }
  var caption: String {
    t("Sheet") + " \(sheet + 1) / \(plan.count) · " + t(showsBack ? "Back side" : "Front side")
  }
  var summary: String {
    t("Pages") + ": \(doc.pageCount) → " + t("Sheets") + ": \(plan.count * m.copies) · "
      + t(up ? "Like calendar" : "Like book")
  }
}
