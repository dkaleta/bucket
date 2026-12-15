#if os(iOS) || os(macOS)
  import SwiftUI
  import simd
  import QuartzCore

  extension PisteDifficulty {
    func material(for resort: CeramicResort) -> PisteMaterial {
      let guide = resort == .kaltenbach
      switch self {
      case .easy:
        return PisteMaterial(
          idle: guide
            ? Color(red: 0.14, green: 0.45, blue: 0.71) : Color(red: 0.59, green: 0.72, blue: 0.83),
          selected: Color(red: 0.08, green: 0.46, blue: 0.90))
      case .medium:
        return PisteMaterial(
          idle: guide
            ? Color(red: 0.81, green: 0.25, blue: 0.24) : Color(red: 0.82, green: 0.64, blue: 0.63),
          selected: Color(red: 0.87, green: 0.19, blue: 0.23))
      case .difficult:
        return PisteMaterial(
          idle: guide ? Color(red: 0.25, green: 0.26, blue: 0.28) : Color(white: 0.49),
          selected: Color(white: 0.17))
      }
    }

    var label: String {
      switch self {
      case .easy: "Easy"
      case .medium: "Intermediate"
      case .difficult: "Difficult"
      }
    }
  }

  struct PisteMaterial {
    var idle: Color { didSet { idleRGB = Self.linear(idle) } }
    var selected: Color { didSet { selectedRGB = Self.linear(selected) } }
    private var idleRGB: SIMD3<Float>
    private var selectedRGB: SIMD3<Float>

    init(idle: Color = Color(white: 0.73), selected: Color = Color(white: 0.38)) {
      self.idle = idle
      self.selected = selected
      idleRGB = Self.linear(idle)
      selectedRGB = Self.linear(selected)
    }

    func badgeInk(active: Bool) -> Color {
      let luminance = simd_dot(active ? selectedRGB : idleRGB, SIMD3(0.2126, 0.7152, 0.0722))
      return luminance > 0.179 ? .black : .white
    }

    private static func linear(_ color: Color) -> SIMD3<Float> {
      let c = color.resolve(in: EnvironmentValues())
      return [c.linearRed, c.linearGreen, c.linearBlue]
    }
    func albedo(_ t: Float) -> SIMD3<Float> {
      idleRGB + (selectedRGB - idleRGB) * t
    }
  }

  @Observable final class SelectionState {
    private(set) var id = 0
    var materials = [PisteMaterial()]
    @ObservationIgnored private var from: [Float] = [1]
    @ObservationIgnored private var since: Double = 0
    @ObservationIgnored private(set) var revision = 0

    func beginPick() -> Int {
      revision += 1
      return revision
    }

    func configure(resort: CeramicResort, runs: [ResortSurface.Feature], lifts: Int, initial: Int) {
      materials = runs.map { run in
        guard let difficulty = run.difficulty else {
          return PisteMaterial(idle: Color(white: run.isConnector ? 0.77 : 0.73))
        }
        return difficulty.material(for: resort)
      }
      let lift = PisteMaterial(
        idle: Color(white: 0.60), selected: Color(red: 1, green: 149 / 255, blue: 0))
      materials += Array(repeating: lift, count: lifts)
      id = initial
      from = materials.indices.map { $0 == initial ? 1 : 0 }
    }

    func weights(_ now: Double) -> [Float] {
      let t = Float(min(1, max(0, (now - since) / 0.2)))
      let eased = t * t * (3 - 2 * t)
      return from.indices.map { from[$0] + (($0 == id ? 1 : 0) - from[$0]) * eased }
    }
    func select(_ next: Int) {
      revision += 1
      guard next != id, materials.indices.contains(next) else { return }
      let now = CACurrentMediaTime()
      from = weights(now)
      since = now
      id = next
    }
  }

  func mountainLookAt(eye: SIMD3<Float>, target: SIMD3<Float>) -> simd_float4x4 {
    let back = simd_normalize(eye - target)
    let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), back))
    let up = simd_cross(back, right)
    return simd_float4x4(rows: [
      .init(right, -simd_dot(right, eye)), .init(up, -simd_dot(up, eye)),
      .init(back, -simd_dot(back, eye)), [0, 0, 0, 1],
    ])
  }

  enum CeramicResort: String, CaseIterable {
    case mayrhofen, zellGerlos, kaltenbach

    var name: String {
      switch self {
      case .mayrhofen: "Mayrhofen"
      case .zellGerlos: "Zell am Ziller + Gerlos"
      case .kaltenbach: "Kaltenbach"
      }
    }
    var header: String { self == .zellGerlos ? "Zell & Gerlos" : name }
    var asset: String {
      switch self {
      case .mayrhofen: "MayrhofenSurface"
      case .zellGerlos: "ZellGerlosSurface"
      case .kaltenbach: "KaltenbachSurface"
      }
    }
    var initialNumber: String {
      switch self {
      case .mayrhofen: "34"
      case .zellGerlos: "21"
      case .kaltenbach: "1"
      }
    }
    var overviewNumbers: [String] {
      switch self {
      case .mayrhofen: ["5", "16", "34", "45", "66", "76"]
      case .zellGerlos: ["10", "15", "21", "31", "36", "42"]
      case .kaltenbach: []  // The guide pins numbers to the schematic curves.
      }
    }
    func overview(in size: CGSize) -> (span: Float, yaw: Float, focus: SIMD2<Float>) {
      switch self {
      case .mayrhofen: (13700, -0.86, [-950, -1150])
      case .zellGerlos: (15650, .pi - 0.15, [-390, -450])
      case .kaltenbach:
        if size.width < size.height * 0.8 {
          // On very narrow screens the valley callout must fit left of piste 1.
          (
            max(7550, 13700 * Float(size.width / size.height)), -0.84,
            size.width < 360 ? [-1700, 0] : [-1160, 100]
          )
        } else if size.width < size.height * 1.15 {
          (10800, -0.47, [-750, 250])
        } else if size.height < 550 {
          // Turn the valley across the short view so the gondola name clears piste 1.
          (
            max(7850, 13000 * Float(size.height / max(size.width, 1))), 0.21,
            [size.width < 640 ? -1440 : -960, 1000]
          )
        } else {
          // Keep the Neuhütten junction under the center as the user zooms.
          (size.height < 720 ? 10200 : 9750, -0.22, [-970, 10])
        }
      }
    }
  }

  @Observable final class CameraController {
    var fov: Float = 32
    static let pitchRange: ClosedRange<Float> = 10...85
    var dragMode: MapDragMode = .orbit
    var inclination: Float = 51
    @ObservationIgnored var yaw: Float = -0.86
    @ObservationIgnored private var focus = SIMD2<Float>(-950, -1150)
    @ObservationIgnored private var velocity = SIMD2<Float>.zero
    @ObservationIgnored private var zoom: Float = 1
    @ObservationIgnored private var targetZoom: Float = 1
    private let resort: CeramicResort
    @ObservationIgnored private var viewport = CGSize.zero
    private var homeSpan: Float { resort.overview(in: viewport).span }
    func resize(_ size: CGSize) {
      guard size != viewport else { return }
      let previous = resort.overview(in: viewport)
      let next = resort.overview(in: size)
      viewport = size
      if zoom == 1 && targetZoom == 1 && focus == previous.focus {
        yaw += next.yaw - previous.yaw
        focus = next.focus
      }
    }
    init(resort: CeramicResort) {
      self.resort = resort
      reset()
    }
    @ObservationIgnored var surface: ResortSurface?
    @ObservationIgnored var valley: SIMD2<Float>?
    @ObservationIgnored private var focusHeight: Float = 1050

    func frame(_ feature: ResortSurface.Feature) {
      frame(points: feature.mapLines.flatMap { $0 } + (feature.location.map { [$0] } ?? []))
      if let valley, feature.guide?.rank == .main, feature.mapLines.first?.contains(valley) == true
      {
        // Leave room for both the valley label and the controls below the descent.
        yaw = -0.22
        let compact = viewport.width > viewport.height && viewport.height < 500
        focus = compact ? [-3110, 2000] : [-3110, 1590]
        targetZoom = homeSpan / (viewport.width < viewport.height ? 3650 : (compact ? 5350 : 4650))
        zoom = targetZoom
        focusHeight = surface?.height(at: focus) ?? 1050
      } else if viewport.width > viewport.height, viewport.height < 750,
        let pin = feature.guide?.labelFocus
      {
        // In a short landscape view the toolbar covers much of the lower slope.
        // Frame closer to the fixed number when opening a directory entry.
        let bias = min(0.7, Float(750 - viewport.height) / 580)
        focus += (pin - focus) * bias
        focusHeight = surface?.height(at: focus) ?? 1050
      }
    }

    func frame(points: [SIMD2<Float>]) {
      guard let first = points.first, let surface else { return }
      let lo = points.reduce(first, simd_min)
      let hi = points.reduce(first, simd_max)
      focus = (lo + hi) / 2
      let span = max(1000, max(hi.x - lo.x, hi.y - lo.y) * 1.55)
      targetZoom = min(18, homeSpan / span)
      zoom = targetZoom
      inclination = 52
      focusHeight = surface.height(at: focus)
      velocity = .zero
    }

    func reset() {
      yaw = resort.overview(in: viewport).yaw
      focus = resort.overview(in: viewport).focus
      focusHeight = 1050
      inclination = 51
      fov = 32
      zoom = 1
      targetZoom = 1
      velocity = .zero
    }
    func beginPan() { velocity = .zero }
    func orbit(_ delta: CGPoint, in size: CGSize) {
      let radiansPerPoint = Float.pi / max(1, Float(min(size.width, 580)))
      yaw -= Float(delta.x) * radiansPerPoint
      let pitch = inclination + Float(delta.y) * radiansPerPoint * 180 / .pi
      inclination = min(Self.pitchRange.upperBound, max(Self.pitchRange.lowerBound, pitch))
    }
    func magnify(_ factor: Float) { targetZoom = min(20, max(0.66, targetZoom * factor)) }
    private var visibleSpan: Float {
      let lens = tan(fov * .pi / 360) / tan(16 * Float.pi / 180)
      return homeSpan * lens / zoom
    }
    func metresPerPoint(in size: CGSize) -> Float {
      visibleSpan / max(1, Float(min(size.width, size.height)))
    }
    private func worldDelta(_ delta: CGPoint, size: CGSize) -> SIMD2<Float> {
      let metres = metresPerPoint(in: size)
      let right = SIMD2(cos(yaw), -sin(yaw))
      let front = SIMD2(sin(yaw), cos(yaw))
      return metres
        * (-Float(delta.x) * right - Float(delta.y) * front
          / max(0.33, sin(inclination * .pi / 180)))
    }
    func pan(_ delta: CGPoint, size: CGSize) {
      focus += worldDelta(delta, size: size)
      limit()
    }
    func release(_ speed: CGPoint, size: CGSize) {
      velocity = simd_clamp(
        worldDelta(speed, size: size), .init(repeating: -1200), .init(repeating: 1200))
    }
    private func limit() {
      let edge = (surface?.halfExtent ?? 8250) - 200
      let clamped = simd_clamp(focus, .init(repeating: -edge), .init(repeating: edge))
      if clamped.x != focus.x { velocity.x = 0 }
      if clamped.y != focus.y { velocity.y = 0 }
      focus = clamped
    }
    func advance(_ dt: Float) {
      focus += velocity * dt
      velocity *= exp(-5.8 * dt)
      limit()
      zoom += (targetZoom - zoom) * (1 - exp(-19 * dt))
      if let surface {
        let local = min(1, max(0, (zoom - 1) / 2))
        let height = 1050 + local * (surface.height(at: focus) - 1050)
        focusHeight += (height - focusHeight) * (1 - exp(-12 * dt))
      }
    }
    func matrix(aspect: Float) -> simd_float4x4 {
      let vertical = fov * .pi / 180
      // Fit the model along the short axis at home. FOV remains a genuine lens control.
      let distance = homeSpan / (2 * tan(16 * Float.pi / 180) * min(aspect, 1) * zoom)
      let pitch = inclination * .pi / 180
      let center = SIMD3(focus.x, focusHeight, focus.y)
      let eye = center + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
      let s = 1 / tan(vertical / 2)
      let near = max(10, distance * 0.14)
      let far = distance + 65000
      let projection = simd_float4x4(rows: [
        [s / aspect, 0, 0, 0], [0, s, 0, 0], [0, 0, far / (near - far), near * far / (near - far)],
        [0, 0, -1, 0],
      ])
      return projection * mountainLookAt(eye: eye, target: center)
    }
  }

  @Observable final class Lighting {
    var azimuth: Float = -88
    var elevation: Float = 34
    var shadow: Float = 0.52
    var direction: SIMD3<Float> {
      let a = azimuth * .pi / 180
      let e = elevation * .pi / 180
      return [sin(a) * cos(e), sin(e), cos(a) * cos(e)]
    }
    var matrix: simd_float4x4 {
      let target = SIMD3<Float>(0, 1000, 0)
      let view = mountainLookAt(eye: target + direction * 16500, target: target)
      return simd_float4x4(rows: [
        [1 / 11500, 0, 0, 0], [0, 1 / 11500, 0, 0], [0, 0, -1 / 34000, 0], [0, 0, 0, 1],
      ]) * view
    }
  }

  struct PisteBadge: Equatable, Identifiable {
    let id: Int
    let number: String
    let center: CGPoint
    var visible = true
    static let diameter: CGFloat = 24

    init(id: Int, feature: ResortSurface.Feature, pisteCount: Int, center: CGPoint) {
      self.id = id
      self.center = center
      if let number = feature.number, !number.isEmpty {
        self.number = number
      } else {
        number = id >= pisteCount ? "lift" : "flag"
      }
    }
  }

  @Observable final class CeramicStudyState {
    let resort: CeramicResort
    let camera: CameraController
    let selection = SelectionState(), light = Lighting()
    init(resort: CeramicResort) {
      self.resort = resort
      camera = CameraController(resort: resort)
    }
    var features: [ResortSurface.Feature] = []
    var pisteCount = 0
    var browsing = false
    var showingHut = false

    func visit(_ sector: String) {
      if features[selection.id].sector != sector,
        let first = features.firstIndex(where: { $0.sector == sector })
      {
        selection.select(first)
      }
      camera.frame(
        points: features.filter { $0.sector == sector }.flatMap { $0.mapLines.flatMap { $0 } })
      browsing = false
    }

    func visit(_ index: Int) {
      selection.select(index)
      camera.frame(features[index])
      browsing = false
    }
    var labels = MapLabels()
    var guide: KaltenbachGuide?
    var town: ValleyStation.Placement?
    var valleyLift: Int?
    var resolution = 321
    var width: Float = 24
    var offset: Float = 0.045
    var wireframe = false
    var inspecting = false
    var ready = false
    var failure: String?
    var fps: Double = 0
    var gpuMS: Double?
  }
#endif
