import SwiftUI
import UniformTypeIdentifiers

struct PhotoEditor: View {
  let ratios: [Double] = [
    1, 2.0 / 3, 3.0 / 2, 3.0 / 4, 4.0 / 3, 9.0 / 13, 13.0 / 9, 13.0 / 18, 18.0 / 13, 16.0 / 9,
  ]
  @ObservedObject var m: Center
  let file: Source
  let done: () -> Void
  @LocalState var preview: CGImage?
  @LocalState var anchor: CGPoint?

  @LocalState var before: Source?
  var a: Adjustments { file.adjustments }
  var values: Binding<Adjustments> {
    Binding(
      get: { file.adjustments },
      set: { new in
        guard let i = m.files.firstIndex(where: { $0.id == file.id }) else { return }
        m.files[i].adjustments = new
        m.render(focus: file.id)
      })
  }
  func update() {
    guard let original = file.original else { return }
    do { preview = try a.render(original, preview: true) } catch {
      m.alert(error.localizedDescription)
    }
  }
  func save(_ type: UTType) {
    guard let cg = file.image, m.output != nil else { return }
    let p = NSSavePanel()
    p.allowedContentTypes = [type]
    p.nameFieldStringValue =
      (file.url?.deletingPathExtension().lastPathComponent ?? "Photo") + " - Edit."
      + (type.preferredFilenameExtension ?? "png")
    if p.runModal() == .OK, let url = p.url {
      do { try Formats.data(cg, type: type).write(to: url, options: .atomic) } catch {
        m.alert(error.localizedDescription)
      }
    }
  }
  var body: some View {
    Group {
      Section {
        HStack {
          Text(file.name).lineLimit(1).truncationMode(.middle).font(.headline)
          Spacer()
          Button(t("Done"), action: done).buttonStyle(.borderedProminent)
        }
        if file.frameCount > 1 {
          Stepper(
            t("Frame") + "  \(file.frameIndex+1) / \(file.frameCount)",
            value: Binding(
              get: { file.frameIndex },
              set: { n in
                guard let url = file.url, let i = m.files.firstIndex(where: { $0.id == file.id })
                else { return }
                do {
                  let source = try Source(url, frame: n)
                  m.files[i].original = source.original
                  m.files[i].image = source.image
                  m.files[i].frameIndex = n
                  m.files[i].applied = Adjustments()
                  m.render(focus: file.id)
                } catch { m.alert(error.localizedDescription) }
              }), in: 0...(file.frameCount - 1))
        }
        if let preview {
          canvas(preview).frame(maxWidth: .infinity).frame(height: 148).background(
            .black.opacity(0.85)
          ).clipShape(RoundedRectangle(cornerRadius: 7))
        }
        HStack {
          if let cg = file.image {
            Text("\(file.format)  ·  \(cg.width) × \(cg.height)").font(.caption).foregroundStyle(
              .secondary)
          }
          Spacer()
          Menu(t("Save image")) {
            ForEach(Formats.outputs, id: \.identifier) { type in
              Button(type.preferredFilenameExtension?.uppercased() ?? type.identifier) {
                save(type)
              }
            }
          }.fixedSize().disabled(m.output == nil)
        }
      }
      Section(t("Crop")) {
        HStack {
          Button {
            values.wrappedValue.turns = (a.turns + 3) % 4
          } label: {
            Image(systemName: "rotate.left")
          }
          Button {
            values.wrappedValue.turns = (a.turns + 1) % 4
          } label: {
            Image(systemName: "rotate.right")
          }
          Button {
            values.wrappedValue.mirror.toggle()
          } label: {
            Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
          }
          Spacer()
          Button(t("Centre")) {
            var v = a
            v.x = 0.5
            v.y = 0.5
            values.wrappedValue = v
          }
        }
        Picker(t("Aspect"), selection: values.ratio) {
          Text(t("Original")).tag(0.0)
          ForEach(ratios, id: \.self) { r in
            Text(r == 1 ? "1 × 1" : ratioText(r)).tag(r)
          }
        }
        slider("Zoom", values.zoom, 1...6)
        Text(t("Move frame")).font(.caption).foregroundStyle(.secondary)
      }
      Section(t("Adjust")) {
        slider("Brightness", values.brightness, -0.5...0.5)
        slider("Contrast", values.contrast, 0.25...2)
        slider("Saturation", values.saturation, 0...2)
      }
      HStack {
        Button(t("Original")) { values.wrappedValue = Adjustments() }
        Button(t("Undo edits")) {
          if let before, let i = m.files.firstIndex(where: { $0.id == file.id }) {
            m.files[i] = before
            m.render(focus: file.id)
          }
        }
      }
    }.onAppear {
      if before == nil { before = file }
      update()
    }
    .onChange(of: [
      Double(file.frameIndex), Double(a.turns), a.mirror ? 1 : 0, a.brightness, a.contrast,
      a.saturation,
    ]) { _, _ in update() }
  }
  func ratioText(_ ratio: Double) -> String {
    for d in 1...18 {
      let n = ratio * Double(d)
      if abs(n - n.rounded()) < 0.0001 { return "\(Int(n.rounded())) × \(d)" }
    }
    return "—"
  }
  func slider(_ label: String, _ value: Binding<Double>, _ bounds: ClosedRange<Double>) -> some View
  {
    VStack {
      HStack {
        Text(t(label))
        Spacer()
        Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))).monospacedDigit()
          .foregroundStyle(.secondary)
      }
      Slider(value: value, in: bounds, step: 0.01).accessibilityLabel(t(label))
    }
  }
  func canvas(_ cg: CGImage) -> some View {
    Image(decorative: cg, scale: 1).resizable().scaledToFit().overlay {
      GeometryReader { g in
        let box = a.crop(g.size)
        ZStack {
          Path { p in
            p.addRect(CGRect(origin: .zero, size: g.size))
            p.addRect(box)
          }.fill(.black.opacity(0.62), style: FillStyle(eoFill: true))
          Path { p in
            p.addRect(box)
            for i in [1.0 / 3, 2.0 / 3] {
              let x = box.minX + i * box.width
              let y = box.minY + i * box.height
              p.move(to: CGPoint(x: x, y: box.minY))
              p.addLine(to: CGPoint(x: x, y: box.maxY))
              p.move(to: CGPoint(x: box.minX, y: y))
              p.addLine(to: CGPoint(x: box.maxX, y: y))
            }
          }.stroke(.white.opacity(0.72), lineWidth: 1)
        }.contentShape(Rectangle()).gesture(
          DragGesture().onChanged { v in
            let start = anchor ?? CGPoint(x: a.x, y: a.y)
            anchor = start
            var adjusted = a
            adjusted.x = max(
              0, min(1, start.x + v.translation.width / max(1, g.size.width - box.width)))
            adjusted.y = max(
              0, min(1, start.y + v.translation.height / max(1, g.size.height - box.height)))
            values.wrappedValue = adjusted
          }.onEnded { _ in anchor = nil })
      }
    }
  }
}
