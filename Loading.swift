// Deskjet Studio, GPL-2.0-or-later
// Animated loading guide. Sides follow HP Quick Help bpd08643, pages 18 and 20: the flap is on the
// left and faces up. The address therefore faces down.
import SceneKit
import SwiftUI

final class LoadScene: NSObject, ObservableObject, SCNSceneRendererDelegate {
  struct Step {
    let title: String, text: String, start: Double, still: Double
  }
  @Published var step = 0
  @Published var playing = true
  let scene = SCNScene()
  let camera = SCNNode()
  let tray: Bool
  let steps: [Step]
  let length: Double
  private let envelope = SCNNode(), arrow = SCNNode(), input = SCNNode(), slot = SCNNode()
  private let size: CGSize
  private var time = 0.0, last: TimeInterval?
  /// Tenths of a second that the view asked for; read on the render thread.
  private var jump: Double?

  /// `size` is the address face in centimetres.
  init(face: CGImage?, size: CGSize, stock: Int, tray: Bool, flap: String) {
    self.size = size
    self.tray = tray
    steps =
      tray
      ? [
        Step(title: "Load 1", text: "Load 1 text", start: 0, still: 1.6),
        Step(title: "Load 2", text: "Load 2 text", start: 2.6, still: 4.8),
        Step(title: "Load 3", text: "Load 3 text", start: 5.6, still: 7.6),
        Step(title: "Tray 4", text: "Tray 4 text", start: 8.6, still: 11.6),
        Step(title: "Tray 5", text: "Tray 5 text", start: 12.4, still: 14.6),
      ]
      : [
        Step(title: "Load 1", text: "Load 1 text", start: 0, still: 1.6),
        Step(title: "Load 2", text: "Load 2 text", start: 2.6, still: 4.8),
        Step(title: "Load 3", text: "Load 3 text", start: 5.6, still: 7.6),
        Step(title: "Load 4", text: "Load 4 text", start: 8.6, still: 11.8),
        Step(title: "Load 5", text: "Load 5 text", start: 12.8, still: 17),
      ]
    length = tray ? 16.5 : 18.6
    super.init()
    build()
    dress(face, stock, flap)
    apply(0)
  }
  private static func paint(_ hex: Int, gloss: Double = 0.2, alpha: Double = 1) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .blinn
    m.diffuse.contents = NSColor(
      srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
      alpha: alpha)
    m.specular.contents = NSColor(white: gloss, alpha: 1)
    m.shininess = 0.4
    return m
  }
  @discardableResult private func box(
    _ x: Double, _ y: Double, _ z: Double, _ w: Double, _ h: Double, _ d: Double, _ m: SCNMaterial,
    round: Double = 0.2, in parent: SCNNode? = nil
  ) -> SCNNode {
    // x, y, z is the lower left rear corner.
    let g = SCNBox(width: w, height: h, length: d, chamferRadius: round)
    g.materials = [m]
    let n = SCNNode(geometry: g)
    n.position = SCNVector3(x + w / 2, y + h / 2, z + d / 2)
    (parent ?? scene.rootNode).addChildNode(n)
    return n
  }
  /// Side profile (z, y) pulled along x.
  private func pull(_ path: NSBezierPath, _ x: Double, _ w: Double, _ m: SCNMaterial, _ round: Double = 0.35) {
    path.flatness = 0.05
    let g = SCNShape(path: path, extrusionDepth: w)
    g.chamferRadius = round
    g.materials = [m]
    let n = SCNNode(geometry: g)
    // Shape x -> world z, shape y -> world y, shape z -> world -x.
    n.eulerAngles = SCNVector3(0, -Double.pi / 2, 0)
    n.position = SCNVector3(x + w / 2, 0, 0)
    scene.rootNode.addChildNode(n)
  }
  private func build() {
    let root = scene.rootNode
    let shell = Self.paint(0xE3E6E6, gloss: 0.3)
    let cover = Self.paint(0x59676F, gloss: 0.7)
    let glass = Self.paint(0x3B474E, gloss: 0.9)
    let upper = Self.paint(0xCDD3D5)
    let lower = Self.paint(0x8C969B)
    let dark = Self.paint(0x23292D, gloss: 0)

    func profile(_ points: [(Double, Double)], _ curves: [Int: ((Double, Double), (Double, Double))] = [:]) -> NSBezierPath {
      let p = NSBezierPath()
      for (i, q) in points.enumerated() {
        let to = NSPoint(x: q.0, y: q.1)
        if i == 0 { p.move(to: to) } else if let c = curves[i] {
          p.curve(to: to, controlPoint1: NSPoint(x: c.0.0, y: c.0.1), controlPoint2: NSPoint(x: c.1.0, y: c.1.1))
        } else { p.line(to: to) }
      }
      p.close()
      return p
    }
    // Towers left and right of the opening, then the bridge with the dark cover above it.
    let side = profile(
      [(-25, -5), (-25, 9), (-20, 14.5), (-5, 14.5), (1, 6), (1, -5)],
      [2: ((-25, 12.5), (-23, 14.5)), 4: ((-1, 14.5), (1, 11))])
    pull(side, -22, 8.6, shell)
    pull(side, 13.4, 8.6, shell)
    let bridge = profile(
      [(-25, 4.6), (-25, 9), (-20, 14.5), (-5, 14.5), (1, 6), (1, 4.6)],
      [2: ((-25, 12.5), (-23, 14.5)), 4: ((-1, 14.5), (1, 11))])
    pull(bridge, -13.4, 26.8, shell, 0.05)
    let lid = profile(
      [(-15, 14.2), (-15, 14.9), (-5, 14.9), (1.45, 6.6), (0.6, 6.6), (-5.4, 14)],
      [3: ((-1, 14.9), (1.45, 11.2)), 5: ((0.6, 10.8), (-1.6, 14))])
    pull(lid, -10.5, 21, cover, 0.15)
    let window = profile(
      [(-12, 14.6), (-12, 15.05), (-5, 15.05), (0.6, 9.6), (0.1, 9.6), (-5.2, 14.4)],
      [3: ((-2, 15.05), (0.2, 12.6)), 5: ((-0.2, 12.4), (-2.4, 14.4))])
    pull(window, -7, 14, glass, 0.1)
    for (i, hex) in [0x59676F, 0x59676F, 0x4FA36B].enumerated() {
      let g = SCNCylinder(radius: 0.75, height: 0.3)
      g.materials = [Self.paint(hex, gloss: 0.6)]
      let n = SCNNode(geometry: g)
      n.position = SCNVector3(15.4 + Double(i) * 2.2, 14.6, -7.5)
      root.addChildNode(n)
    }
    // Dark inside of the opening.
    box(-13.4, -4.8, -9, 26.8, 9.6, 0.4, dark, round: 0)
    box(-13.4, 4.5, -9, 26.8, 0.2, 9.6, dark, round: 0)
    // Low cheeks beside the trays.
    let cheek = profile([(0, -5), (0, 5), (18.5, -2.4), (18.5, -5)], [2: ((3, 0.6), (11, -1.6))])
    pull(cheek, -14.6, 1.4, shell, 0.3)
    pull(cheek, 13.2, 1.4, shell, 0.3)
    // Out tray, down. The single envelope slot is a gap in it, to the right.
    box(-13, -0.7, -8.6, 26, 0.7, 25.6, upper, round: 0.25)
    let frame = box(-5.4, -0.02, 2.4, 17.8, 0.09, 1.7, Self.paint(0xA9B2B6), round: 0.04)
    box(-4.9, 0, 2.8, 16.8, 0.1, 0.9, dark, round: 0)
    slot.geometry = frame.geometry
    // In tray under it.
    input.addChildNode(SCNNode())
    root.addChildNode(input)
    box(-13, -4.7, -7, 26, 0.6, 25, lower, round: 0.25, in: input)
    box(-13, -4.1, 17.2, 26, 0.9, 0.8, lower, round: 0.2, in: input)
    let guide = Self.paint(0x59676F)
    box(12.3, -4.1, -6, 0.6, 1.3, 22, guide, round: 0.1, in: input)
    if tray { box(12 - size.height - 0.9, -4.1, 6, 0.6, 1.3, 7, guide, round: 0.1, in: input) }

    let floor = SCNFloor()
    floor.reflectivity = 0
    floor.materials = [Self.paint(0xF3F5F7, gloss: 0)]
    floor.firstMaterial?.lightingModel = .shadowOnly
    let ground = SCNNode(geometry: floor)
    ground.position.y = -5.05
    root.addChildNode(ground)

    let red = Self.paint(0xD2383F, gloss: 0.3)
    red.emission.contents = NSColor(srgbRed: 0.35, green: 0.04, blue: 0.06, alpha: 1)
    let shape = NSBezierPath()
    for (i, q) in [(0.0, 3.2), (-2.4, 0.4), (-1.1, 0.4), (-1.1, -3), (1.1, -3), (1.1, 0.4), (2.4, 0.4)].enumerated() {
      i == 0 ? shape.move(to: NSPoint(x: q.0, y: q.1)) : shape.line(to: NSPoint(x: q.0, y: q.1))
    }
    shape.close()
    let solid = SCNShape(path: shape, extrusionDepth: 0.5)
    solid.materials = [red]
    let pointer = SCNNode(geometry: solid)
    pointer.eulerAngles.x = -.pi / 2
    arrow.addChildNode(pointer)
    root.addChildNode(arrow)
    root.addChildNode(envelope)

    let sun = SCNNode()
    sun.light = SCNLight()
    sun.light?.type = .directional
    sun.light?.intensity = 780
    sun.light?.castsShadow = true
    sun.light?.shadowMode = .deferred
    sun.light?.shadowRadius = 9
    sun.light?.shadowSampleCount = 24
    sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
    sun.light?.shadowColor = NSColor(white: 0, alpha: 0.28)
    sun.light?.orthographicScale = 60
    sun.light?.zNear = 1
    sun.light?.zFar = 200
    sun.position = SCNVector3(-24, 60, 34)
    sun.look(at: SCNVector3(0, 0, 4))
    root.addChildNode(sun)
    let sky = SCNNode()
    sky.light = SCNLight()
    sky.light?.type = .ambient
    sky.light?.intensity = 520
    root.addChildNode(sky)
    camera.camera = SCNCamera()
    camera.camera?.fieldOfView = 34
    camera.camera?.zFar = 400
    camera.position = tray ? SCNVector3(-6, 56, 74) : SCNVector3(-6, 48, 68)
    camera.look(at: SCNVector3(0, 1, tray ? 11 : 6))
    root.addChildNode(camera)
  }
  /// The real face in front, a drawn back with the flap behind.
  private func dress(_ face: CGImage?, _ stock: Int, _ flap: String) {
    let paper = [0xFFFFFF, 0xF6EBD2, 0xC9A67C][min(2, max(0, stock))]
    let k = 60.0
    let (w, h) = (size.width * k, size.height * k)
    let edge = Self.paint(paper, gloss: 0)
    edge.lightingModel = .lambert
    func picture(_ draw: (CGContext) -> Void) -> SCNMaterial {
      let m = SCNMaterial()
      m.lightingModel = .lambert
      m.specular.contents = NSColor.black
      if let c = CGContext(
        data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      {
        c.setFillColor(edge.diffuse.contents.flatMap { ($0 as? NSColor)?.cgColor } ?? .white)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        draw(c)
        c.setStrokeColor(gray: 0, alpha: 0.35)
        c.setLineWidth(5)
        c.stroke(CGRect(x: 0, y: 0, width: w, height: h))
        m.diffuse.contents = c.makeImage()
      }
      m.diffuse.mipFilter = .linear
      m.diffuse.maxAnisotropy = 8
      return m
    }
    let front = picture { c in
      guard let face else { return }
      c.interpolationQuality = .high
      c.setBlendMode(.multiply)
      c.draw(face, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    let back = picture { c in
      c.setLineJoin(.round)
      c.setStrokeColor(gray: 0, alpha: 0.28)
      c.setLineWidth(3)
      c.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: w * 0.5, y: h * 0.52), CGPoint(x: w, y: 0)])
      c.strokePath()
      let depth = h * 0.46
      let p = CGMutablePath()
      p.addLines(between: [
        CGPoint(x: 0, y: h), CGPoint(x: w * 0.1, y: h - depth * 0.82), CGPoint(x: w * 0.17, y: h - depth),
        CGPoint(x: w * 0.83, y: h - depth), CGPoint(x: w * 0.9, y: h - depth * 0.82), CGPoint(x: w, y: h),
      ])
      p.closeSubpath()
      c.saveGState()
      c.setShadow(offset: CGSize(width: 0, height: -5), blur: 14, color: CGColor(gray: 0, alpha: 0.4))
      c.addPath(p)
      c.setFillColor(CGColor(srgbRed: 1, green: 0.79, blue: 0.42, alpha: 1))
      c.fillPath()
      c.restoreGState()
      c.addPath(p)
      c.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.45, blue: 0.08, alpha: 1))
      c.setLineWidth(6)
      c.strokePath()
      let text = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: flap,
          attributes: [
            .font: NSFont.systemFont(ofSize: h * 0.13, weight: .bold),
            .foregroundColor: NSColor(srgbRed: 0.42, green: 0.25, blue: 0.02, alpha: 1),
          ]))
      let wide = CTLineGetTypographicBounds(text, nil, nil, nil)
      c.textPosition = CGPoint(x: w / 2 - wide / 2, y: h - depth * 0.62)
      CTLineDraw(text, c)
    }
    let count = tray ? 5 : 1
    for i in 0..<count {
      let g = SCNBox(width: size.width, height: size.height, length: 0.1, chamferRadius: 0)
      // SCNBox order: front, right, back, left, top, bottom.
      g.materials = [front, edge, back, edge, edge, edge]
      let n = SCNNode(geometry: g)
      n.position = SCNVector3(Double(i % 2) * 0.12, Double(i % 3) * 0.1, Double(i) * 0.13)
      envelope.addChildNode(n)
    }
  }
  /// Position, turns in degrees (roll over the long side, then clockwise, then tilt), tray and arrow.
  private struct Pose {
    var t: Double, x = 0.0, y = 9.0, z = 22.0, roll = 0.0, yaw = 0.0, tilt = 44.0, tray = 0.0, arrow = 0.0
  }
  private var poses: [Pose] {
    let (l, h) = (size.width, size.height)
    let right = 11.9 - h / 2
    var a = [
      Pose(t: 0), Pose(t: 2.6), Pose(t: 4.4, roll: 180), Pose(t: 5.6, roll: 180),
      Pose(t: 7.2, roll: 180, yaw: -90), Pose(t: 8.6, roll: 180, yaw: -90),
    ]
    if tray {
      let deep = l / 2 - 5
      a += [
        Pose(t: 8.7, roll: 180, yaw: -90, arrow: 0),
        Pose(t: 9.6, x: right, y: 3, z: deep + 26, roll: 180, yaw: -90, tilt: 6, tray: 15, arrow: 1),
        Pose(t: 10, x: right, y: -3.5, z: deep + 21, roll: 180, yaw: -90, tilt: 0, tray: 15, arrow: 1),
        Pose(t: 11.4, x: right, y: -3.5, z: deep + 15, roll: 180, yaw: -90, tilt: 0, tray: 15, arrow: 1),
        Pose(t: 12.4, x: right, y: -3.5, z: deep + 15, roll: 180, yaw: -90, tilt: 0, tray: 15, arrow: 0),
        Pose(t: 14.2, x: right, y: -3.5, z: deep, roll: 180, yaw: -90, tilt: 0, tray: 0, arrow: 0),
        Pose(t: 16.5, x: right, y: -3.5, z: deep, roll: 180, yaw: -90, tilt: 0, tray: 0, arrow: 0),
      ]
      return a
    }
    // Along the slope into the slot: `d` centimetres of the envelope are inside.
    let slope = 9.0 * .pi / 180
    func at(_ t: Double, _ d: Double, _ arrow: Double) -> Pose {
      let out = l / 2 - d
      return Pose(
        t: t, x: right, y: 0.25 + sin(slope) * out, z: 3.3 + cos(slope) * out, roll: 180, yaw: -90, tilt: -9,
        arrow: arrow)
    }
    a += [
      at(10, -5, 1), at(11.4, 4.5, 1), at(12.8, 4.5, 0), at(14, l + 3, 0),
      // Comes back out above the tray, address up.
      Pose(t: 14.02, x: right, y: 1.7, z: -l / 2 - 1, roll: 0, yaw: 90, tilt: 0),
      Pose(t: 14.6, x: right, y: 1.7, z: -l / 2 - 1, roll: 0, yaw: 90, tilt: 0),
      Pose(t: 16.4, x: right, y: 0.7, z: l / 2 + 1, roll: 0, yaw: 90, tilt: 0),
      Pose(t: 18.6, x: right, y: 0.7, z: l / 2 + 1, roll: 0, yaw: 90, tilt: 0),
    ]
    return a
  }
  private lazy var path = poses
  func apply(_ t: Double) {
    guard let i = path.lastIndex(where: { $0.t <= t }) else { return }
    let a = path[i]
    let b = path[min(i + 1, path.count - 1)]
    var f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
    f = f * f * (3 - 2 * f)
    func mix(_ k: KeyPath<Pose, Double>) -> Double { a[keyPath: k] + (b[keyPath: k] - a[keyPath: k]) * f }
    let rad = Double.pi / 180
    func turn(_ degrees: Double, _ x: Double, _ y: Double) -> simd_quatd {
      simd_quatd(angle: degrees * rad, axis: SIMD3(x, y, 0))
    }
    // The box stands upright: lay it on its back first, address up.
    let q = turn(mix(\.tilt), 1, 0) * turn(mix(\.yaw), 0, 1) * turn(mix(\.roll) - 90, 1, 0)
    envelope.simdOrientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
    envelope.position = SCNVector3(mix(\.x), mix(\.y), mix(\.z))
    // Inside the printer there is nothing to see.
    envelope.isHidden = !tray && t > 13.8 && t < 14.6
    input.position.z = mix(\.tray)
    let glow = mix(\.arrow)
    arrow.opacity = glow
    let sway = sin(t * 5) * 0.8
    arrow.position =
      tray
      ? SCNVector3(12 - size.height - 6, -2.5, 26 - sway) : SCNVector3(11.9 - size.height - 3.4, 2, 12 - sway)
    slot.geometry?.firstMaterial?.emission.contents = NSColor(
      srgbRed: 0.9 * (tray ? 0 : glow), green: 0.42 * (tray ? 0 : glow), blue: 0, alpha: 1)
  }
  func index(_ t: Double) -> Int { steps.lastIndex { $0.start <= t } ?? 0 }
  /// Shows the finished position of a step and stops there.
  func show(_ i: Int) {
    let i = min(max(0, i), steps.count - 1)
    playing = false
    step = i
    jump = steps[i].still
  }
  func resume() { playing = true }
  func restart() {
    jump = 0
    playing = true
  }
  func renderer(_ renderer: SCNSceneRenderer, updateAtTime now: TimeInterval) {
    let delta = min(0.1, now - (last ?? now))
    last = now
    if let j = jump {
      time = j
      jump = nil
    } else if playing {
      time += delta
      if time >= length { time = 0 }
    } else {
      return
    }
    apply(time)
    let i = index(time)
    if i != step { DispatchQueue.main.async { if self.playing { self.step = i } } }
  }
}
struct LoadView: NSViewRepresentable {
  let model: LoadScene
  func makeNSView(context: Context) -> SCNView {
    let v = SCNView()
    v.scene = model.scene
    v.pointOfView = model.camera
    v.delegate = model
    v.isPlaying = true
    v.rendersContinuously = true
    v.preferredFramesPerSecond = 60
    v.antialiasingMode = .multisampling4X
    v.backgroundColor = .clear
    v.allowsCameraControl = true
    return v
  }
  func updateNSView(_ v: SCNView, context: Context) {}
  static func dismantleNSView(_ v: SCNView, coordinator: ()) {
    v.isPlaying = false
    v.delegate = nil
    v.scene = nil
  }
}
