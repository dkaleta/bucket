#if os(iOS) || os(macOS)
  import SwiftUI
  import simd
  import QuartzCore

  struct PisteMaterial {
    var idle = Color(white: 0.68) { didSet { idleRGB = Self.linear(idle) } }
    var selected = Color(red: 1, green: 149 / 255, blue: 0) {
      didSet { selectedRGB = Self.linear(selected) }
    }
    private var idleRGB = Self.linear(Color(white: 0.68))
    private var selectedRGB = Self.linear(Color(red: 1, green: 149 / 255, blue: 0))

    private static func linear(_ color: Color) -> SIMD3<Float> {
      let c = color.resolve(in: EnvironmentValues())
      return [c.linearRed, c.linearGreen, c.linearBlue]
    }
    func albedo(_ t: Float) -> SIMD3<Float> {
      idleRGB + (selectedRGB - idleRGB) * t
    }
  }

  @Observable final class SelectionState {
    private(set) var id = 1
    var materials = Array(repeating: PisteMaterial(), count: 3)
    @ObservationIgnored private var from = SIMD3<Float>(0, 1, 0)
    @ObservationIgnored private var since: Double = 0
    @ObservationIgnored private(set) var revision = 0

    func beginPick() -> Int {
      revision += 1
      return revision
    }

    func weights(_ now: Double) -> SIMD3<Float> {
      let t = Float(min(1, max(0, (now - since) / 0.2)))
      var target = SIMD3<Float>.zero
      target[id] = 1
      return from + (target - from) * (t * t * (3 - 2 * t))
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

  @Observable final class CameraController {
    var fov: Float = 32
    static let pitchRange: ClosedRange<Float> = 10...85
    var dragMode: MapDragMode = .orbit
    var inclination: Float = 45
    @ObservationIgnored var yaw: Float = 0.08
    @ObservationIgnored private var focus = SIMD2<Float>(-18, 24)
    @ObservationIgnored private var velocity = SIMD2<Float>.zero
    @ObservationIgnored private var zoom: Float = 1
    @ObservationIgnored private var targetZoom: Float = 1
    private let homeSpan: Float = 950

    func reset() {
      yaw = 0.08
      focus = [-18, 24]
      inclination = 45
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
    func magnify(_ factor: Float) { targetZoom = min(3.3, max(0.66, targetZoom * factor)) }
    private func worldDelta(_ delta: CGPoint, size: CGSize) -> SIMD2<Float> {
      let lensScale = tan(fov * .pi / 360) / tan(16 * Float.pi / 180)
      let metres = homeSpan * lensScale / (max(1, Float(min(size.width, size.height))) * zoom)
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
      let clamped = simd_clamp(focus, .init(repeating: -490), .init(repeating: 490))
      if clamped.x != focus.x { velocity.x = 0 }
      if clamped.y != focus.y { velocity.y = 0 }
      focus = clamped
    }
    func advance(_ dt: Float) {
      focus += velocity * dt
      velocity *= exp(-5.8 * dt)
      limit()
      zoom += (targetZoom - zoom) * (1 - exp(-19 * dt))
    }
    func matrix(aspect: Float) -> simd_float4x4 {
      let vertical = fov * .pi / 180
      // Fit the model along the short axis at home. FOV remains a genuine lens control.
      let distance = homeSpan / (2 * tan(16 * Float.pi / 180) * min(aspect, 1) * zoom)
      let pitch = inclination * .pi / 180
      let center = SIMD3(focus.x, 103, focus.y)
      let eye = center + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
      let s = 1 / tan(vertical / 2)
      let near = max(10, distance * 0.14)
      let far: Float = 32000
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
      let target = SIMD3<Float>(0, 80, 0)
      let view = mountainLookAt(eye: target + direction * 1400, target: target)
      return simd_float4x4(rows: [
        [1 / 950, 0, 0, 0], [0, 1 / 950, 0, 0], [0, 0, -1 / 2600, 0], [0, 0, 0, 1],
      ]) * view
    }
  }

  @Observable final class CeramicStudyState {
    let camera = CameraController(), selection = SelectionState(), light = Lighting()
    var resolution = 169
    var width: Float = 16
    var offset: Float = 0.045
    var wireframe = false
    var inspecting = false
    var ready = false
    var failure: String?
    var fps: Double = 0
    var gpuMS: Double?
  }
#endif
