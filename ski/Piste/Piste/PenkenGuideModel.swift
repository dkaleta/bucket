#if os(iOS) || os(macOS)
  import CoreLocation
  import Foundation
  import SwiftUI
  import simd

  enum PisteGrade: String, Decodable {
    case easy, intermediate, advanced
    var title: String {
      switch self {
      case .easy: "Easy"
      case .intermediate: "Intermediate"
      case .advanced: "Difficult"
      }
    }
    var color: Color {
      switch self {
      case .easy: Color(red: 0.035, green: 0.40, blue: 0.88)
      case .intermediate: Color(red: 0.79, green: 0.13, blue: 0.14)
      case .advanced: Color(red: 0.11, green: 0.12, blue: 0.16)
      }
    }
  }
  struct MappedLine: Decodable {
    let geo: [SIMD2<Double>]  // latitude, longitude
    let map: [SIMD3<Float>]
  }
  struct PenkenRun: Decodable, Identifiable {
    let id, number, name: String
    let grade: PisteGrade
    let lines: [MappedLine]
  }
  struct PenkenLift: Decodable, Identifiable {
    let id, name, kind: String
    let map: [SIMD3<Float>]
    var isGondola: Bool { kind != "chair_lift" }
  }
  struct PenkenNetwork: Decodable {
    let runs: [PenkenRun]
    let lifts: [PenkenLift]
  }
  struct IllustratedLines: Decodable {
    struct Camera: Decodable {
      let target: SIMD3<Float>
      let width, pitch, aspect: Float
    }
    let camera: Camera
    let runs: [String: [[SIMD3<Float>]]]
    let lifts: [String: [SIMD3<Float>]]
  }
  struct RunMatch {
    let run: PenkenRun
    let distance: Double
    let point: SIMD3<Float>
  }
  extension PenkenNetwork {
    func nearestRuns(to location: CLLocationCoordinate2D) -> [RunMatch] {
      let origin = SIMD2(location.latitude, location.longitude)
      let metres = SIMD2(111_195.0, 111_195 * cos(location.latitude * .pi / 180))
      return runs.compactMap { run -> RunMatch? in
        var nearest: RunMatch?
        for line in run.lines where line.geo.count == line.map.count && line.geo.count > 1 {
          for i in 1..<line.geo.count {
            let a = (line.geo[i - 1] - origin) * metres
            let direction = (line.geo[i] - line.geo[i - 1]) * metres
            let t = min(
              1, max(0, -simd_dot(a, direction) / max(0.0001, simd_length_squared(direction))))
            let distance = simd_length(a + t * direction)
            if distance < nearest?.distance ?? .infinity {
              nearest = RunMatch(
                run: run, distance: distance,
                point: line.map[i - 1] + Float(t) * (line.map[i] - line.map[i - 1]))
            }
          }
        }
        return nearest
      }.sorted { $0.distance < $1.distance }
    }
  }

  @MainActor @Observable final class PenkenGuide: NSObject, MapNavigation, CLLocationManagerDelegate
  {
    let network: PenkenNetwork
    let art: IllustratedLines
    var dragMode: MapDragMode = .pan
    var selected: String?
    var status: String?
    var tracking = false
    var skier: SIMD3<Float>?
    var size: CGSize = .zero
    var target: SIMD3<Float>
    var yaw: Float = 0
    var pitch: Float
    var width: Float = 131
    @ObservationIgnored private var lastLocatedID: String?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private let locator = CLLocationManager()

    override init() {
      func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
          throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
      }
      // These two versioned resources are generated and validated together.
      network = (try? read(PenkenNetwork.self, "PenkenTrails")) ?? .init(runs: [], lifts: [])
      art =
        (try? read(IllustratedLines.self, "PanoramaLines"))
        ?? .init(
          camera: .init(target: .zero, width: 155, pitch: 0.56, aspect: 1.435), runs: [:],
          lifts: [:])
      pitch = art.camera.pitch
      target = art.camera.target
      super.init()
      locator.delegate = self
      locator.desiredAccuracy = kCLLocationAccuracyBest
      locator.distanceFilter = 4
    }

    var right: SIMD3<Float> { [cos(yaw), 0, -sin(yaw)] }
    var up: SIMD3<Float> { [-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch)] }
    var bearing: SIMD3<Float> { simd_cross(right, up) }
    var scale: CGFloat { max(1, size.width) / CGFloat(width) }

    func project(_ point: SIMD3<Float>) -> CGPoint {
      let v = point - target
      return CGPoint(
        x: size.width / 2 + CGFloat(simd_dot(v, right)) * scale,
        y: size.height / 2 - CGFloat(simd_dot(v, up)) * scale)
    }
    func reset() {
      yaw = 0
      pitch = art.camera.pitch
      target = art.camera.target
      width =
        size.width > size.height * 1.6
        ? max(140, Float(size.width / max(size.height, 1)) * 80) : 132
      dragMode = .pan
    }
    func resize(_ new: CGSize) {
      let first = size == .zero
      size = new
      if first { reset() }
    }
    func drag(dx: CGFloat, dy: CGFloat, height: CGFloat) {
      if dragMode == .pan {
        pan(dx: dx, dy: dy, height: height)
      } else {
        yaw -= Float(dx) * 0.009
        pitch = min(1.43, max(0.24, pitch + Float(dy) * 0.006))
      }
    }
    func pan(dx: CGFloat, dy: CGFloat, height: CGFloat) {
      let back = SIMD3<Float>(sin(yaw), 0, cos(yaw))
      target -= (Float(dx) * right + Float(dy) / max(0.23, sin(pitch)) * back) / Float(scale)
      target.x = max(-80, min(80, target.x))
      target.z = max(-64, min(60, target.z))
    }
    func zoom(by factor: CGFloat) { width = max(10, min(170, width / Float(max(factor, 0.01)))) }
    func zoom(verticalDelta: CGFloat) { zoom(by: exp(verticalDelta * 0.009)) }
    func select(_ id: String, focus: Bool) {
      selected = id
      let points = (art.runs[id] ?? [art.lifts[id] ?? []]).flatMap { $0 }
      guard focus, let first = points.first else { return }
      var lo = first
      var hi = first
      for p in points {
        lo = simd_min(lo, p)
        hi = simd_max(hi, p)
      }
      target = (lo + hi) / 2
      let span = hi - lo
      width = min(
        120,
        max(
          23,
          max(
            span.x + span.z * abs(sin(yaw)),
            (span.z + span.y) * Float(size.width / max(1, size.height))) * 1.35))
    }

    func toggleLocation() {
      if tracking {
        stopLocation()
        return
      }
      tracking = true
      status = "Finding your position…"
      switch locator.authorizationStatus {
      case .notDetermined: locator.requestWhenInUseAuthorization()
      default: locationManagerDidChangeAuthorization(locator)
      }
    }
    private func clearFix(_ message: String?) {
      if selected == lastLocatedID { selected = nil }
      lastLocatedID = nil
      skier = nil
      status = message
      expiry?.cancel()
      expiry = nil
    }
    func stopLocation() {
      locator.stopUpdatingLocation()
      tracking = false
      clearFix(nil)
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
      guard tracking else { return }
      switch manager.authorizationStatus {
      case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
      case .denied, .restricted:
        stopLocation()
        status = "Location access is off. Choose a piste from the index."
      default: break
      }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
      if (error as? CLError)?.code == .locationUnknown, skier != nil { return }
      if tracking { clearFix("Location unavailable. Check your location signal.") }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
      guard tracking, let fix = locations.last else { return }
      guard (0...35).contains(fix.horizontalAccuracy), abs(fix.timestamp.timeIntervalSinceNow) < 30
      else {
        clearFix("Waiting for a more precise location…")
        return
      }
      let matches = network.nearestRuns(to: fix.coordinate)
      guard let near = matches.first, near.distance < max(16, min(35, fix.horizontalAccuracy + 12))
      else {
        clearFix("Outside the mapped pistes")
        return
      }
      if let other = matches.dropFirst().first,
        other.distance < near.distance + max(5, fix.horizontalAccuracy)
      {
        clearFix("Near a junction · \(near.run.number) / \(other.run.number)")
        return
      }
      let first = skier == nil
      skier = near.point
      selected = near.run.id
      lastLocatedID = near.run.id
      expiry?.cancel()
      expiry = Task { [weak self] in
        try? await Task.sleep(for: .seconds(30))
        guard !Task.isCancelled else { return }
        self?.clearFix("Waiting for a fresh location…")
      }
      status = "Likely piste · \(near.run.number) \(near.run.name)"
      if first {
        target = near.point
        width = 32
      }
    }
  }
#endif
