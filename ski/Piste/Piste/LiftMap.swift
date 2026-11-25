#if os(iOS) || os(macOS)
import Foundation
import Observation
import RealityKit
import SwiftUI
import simd

enum MapPlace: String, CaseIterable {
    case valley = "Valley", overview = "Overview", upper = "Summit"
}

enum MapDragMode: String, CaseIterable {
    case pan = "Pan", orbit = "Rotate"
}

private struct StationView: Decodable {
    let target: SIMD3<Float>
    let direction: SIMD3<Float>
}

private struct LiftRoute: Decodable {
    // Each Blender key contains seconds, east, elevation, south and unwrapped yaw.
    let points: [[Double]]
    let offsets: [Double]
    let stations: [String: StationView]

    var period: Double { points.last![0] }

    func pose(at seconds: Double) -> (SIMD3<Float>, Float) {
        let t = seconds.truncatingRemainder(dividingBy: period)
        var lo = 0
        var hi = points.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if points[mid][0] <= t { lo = mid } else { hi = mid }
        }
        let a = points[lo], b = points[hi]
        let fraction = (t - a[0]) / (b[0] - a[0])
        func value(_ i: Int) -> Float { Float(a[i] + (b[i] - a[i]) * fraction) }
        return (SIMD3(value(1), value(2), value(3)), value(4))
    }
}

@MainActor @Observable
final class LiftMap {
    var dragMode: MapDragMode = .pan
    var place: MapPlace? = .upper
    var following = false
    var speed = 1
    var ready = false
    var failure: String?

    @ObservationIgnored let world = Entity()
    @ObservationIgnored let camera = PerspectiveCamera()
    @ObservationIgnored private let overviewLine = Entity()
    @ObservationIgnored private var subscription: EventSubscription?
    @ObservationIgnored private var route: LiftRoute?
    @ObservationIgnored private var cabins = [Entity]()
    @ObservationIgnored private var heights = [Int16]()
    @ObservationIgnored private var elapsed = 0.0
    @ObservationIgnored private var followedIndex = 0
    @ObservationIgnored private var target = SIMD3<Float>.zero
    @ObservationIgnored private var yaw: Float = 0
    @ObservationIgnored private var pitch: Float = 0.6
    @ObservationIgnored private var distance: Float = 120
    @ObservationIgnored private var aspect: Float = 0.5
    // Coordinates and navigation use survey metres. Render a uniformly scaled
    // world so the camera can resolve thin steel cables as well as the whole valley.
    private let scale: Float = 0.01

    func load(into content: inout RealityViewCameraContent) async {
        do {
            func url(_ name: String, _ ext: String) throws -> URL {
                guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                return url
            }
            let path = try JSONDecoder().decode(LiftRoute.self, from: Data(contentsOf: url("LiftRoute", "json")))
            let grid = try Data(contentsOf: url("PenkenHeights", "bin"))
            guard grid.count == 301 * 201 * 2, path.points.count > 1,
                  path.points.allSatisfy({ $0.count == 5 }), path.period > 0,
                  !path.offsets.isEmpty, path.stations["upper"] != nil,
                  path.stations["valley"] != nil else { throw CocoaError(.fileReadCorruptFile) }
            let terrain = try await Entity(contentsOf: url("PenkenMap", "usdz"))
            let prototype = try await Entity(contentsOf: url("PenkenCabin", "usdz"))
            try Task.checkCancellation()
            // RealityView can recreate its content after a window is detached.
            subscription?.cancel()
            world.children.removeAll()
            cabins.removeAll()
            route = path
            heights = grid.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            world.scale = SIMD3(repeating: scale)
            world.addChild(terrain)
            try makeOverviewLine(path)
            world.addChild(overviewLine)
            for _ in path.offsets {
                let carriage = Entity()
                carriage.addChild(prototype.clone(recursive: true))
                cabins.append(carriage)
                world.addChild(carriage)
            }
            camera.camera = .init(near: 0.012, far: 500, fieldOfViewInDegrees: 46)
            let sun = DirectionalLight()
            sun.light.intensity = 950
            sun.shadow = .init(shadowProjection: .automatic(maximumDistance: 3.5), depthBias: 1)
            sun.look(at: .zero, from: [2, 4, 2.5], relativeTo: nil)
            content.camera = .virtual
            content.add(world)
            content.add(camera)
            content.add(sun)
            updateCabins()
            go(to: place ?? .upper)
            subscription = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                self?.advance(event.deltaTime)
            }
            failure = nil
            ready = true
        } catch is CancellationError {
            return
        } catch {
            failure = error.localizedDescription
        }
    }

    private func advance(_ dt: TimeInterval) {
        guard let route else { return }
        elapsed = (elapsed + dt * Double(speed)).truncatingRemainder(dividingBy: route.period)
        updateCabins()
        if following {
            target = cabins[followedIndex].position - [0, 2.5, 0]
            positionCamera()
        }
    }

    private func updateCabins() {
        guard let route else { return }
        for (i, car) in cabins.enumerated() {
            let (position, angle) = route.pose(at: elapsed + route.offsets[i])
            car.position = position
            car.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
        }
    }

    func resize(width: CGFloat, height: CGFloat) {
        guard width > 0, height > 0 else { return }
        aspect = Float(width / height)
        if place == .overview { go(to: .overview) }
    }

    func go(to place: MapPlace) {
        guard let route else { return }
        following = false
        self.place = place
        if place == .overview {
            target = [0, 650, 0]
            yaw = 0.45
            pitch = 1.04
            distance = max(6400, 10600 / aspect)
        } else if let station = route.stations[place == .upper ? "upper" : "valley"] {
            target = station.target
            yaw = atan2(station.direction.x, station.direction.z)
            pitch = asin(station.direction.y)
            distance = max(95, 62 / aspect)
        }
        positionCamera()
    }

    func toggleFollow() {
        guard !cabins.isEmpty else { return }
        if following {
            following = false
        } else {
            // Start outside the roof. Near a terminal, favour a departing
            // cabin so following starts with the journey across the mountain.
            guard let route else { return }
            let station = route.stations.values.min {
                simd_distance_squared($0.target, target) < simd_distance_squared($1.target, target)
            }!
            let nearby = simd_distance(station.target, target) < 65
            let outdoors = cabins.indices.filter { i in
                route.stations.values.allSatisfy { simd_distance(cabins[i].position, $0.target) > 38 }
            }
            let outbound = nearby ? outdoors.filter { i in
                let car = cabins[i].position
                let next = route.pose(at: elapsed + route.offsets[i] + 1).0
                return simd_dot(car - station.target, next - car) > 0
            } : []
            let options = outbound.isEmpty ? outdoors : outbound
            followedIndex = options.min {
                simd_distance_squared(cabins[$0].position, target) < simd_distance_squared(cabins[$1].position, target)
            } ?? 0
            following = true
            place = nil
            distance = max(30, 22 / aspect)
            target = cabins[followedIndex].position - [0, 2.5, 0]
            positionCamera()
        }
    }

    func changeSpeed() {
        speed = speed == 1 ? 8 : speed == 8 ? 32 : 1
    }

    func orbit(dx: CGFloat, dy: CGFloat) {
        place = nil
        yaw -= Float(dx) * 0.008
        pitch = min(1.48, max(0.12, pitch + Float(dy) * 0.006))
        positionCamera()
    }

    func drag(dx: CGFloat, dy: CGFloat, height: CGFloat) {
        switch dragMode {
        case .pan: pan(dx: dx, dy: dy, height: height)
        case .orbit: orbit(dx: dx, dy: dy)
        }
    }

    func pan(dx: CGFloat, dy: CGFloat, height: CGFloat) {
        guard dx != 0 || dy != 0 else { return }
        place = nil
        following = false
        let metres = distance * 0.85 / Float(max(height, 1))
        let right = SIMD3<Float>(cos(yaw), 0, -sin(yaw))
        let back = SIMD3<Float>(sin(yaw), 0, cos(yaw))
        let previousElevation = elevation(at: target)
        target -= (right * Float(dx) + back * Float(dy) / max(sin(pitch), 0.32)) * metres
        target.x = min(3000, max(-3000, target.x))
        target.z = min(2000, max(-2000, target.z))
        target.y += elevation(at: target) - previousElevation
        positionCamera()
    }

    func zoom(verticalDelta: CGFloat) {
        guard verticalDelta != 0 else { return }
        zoom(by: exp(verticalDelta * 0.009))
    }

    func zoom(by factor: CGFloat) {
        guard factor > 0 else { return }
        place = nil
        distance = min(max(20000, 11500 / aspect), max(9, distance / Float(factor)))
        positionCamera()
    }

    private func elevation(at point: SIMD3<Float>) -> Float {
        guard !heights.isEmpty else { return 0 }
        let x = min(300, max(0, (point.x + 3000) / 20))
        let z = min(200, max(0, (point.z + 2000) / 20))
        let i = min(299, Int(x)), j = min(199, Int(z))
        func row(_ r: Int) -> Float {
            let a = Float(heights[r * 301 + i]), b = Float(heights[r * 301 + i + 1])
            return a + (b - a) * (x - Float(i))
        }
        return (row(j) + (row(j + 1) - row(j)) * (z - Float(j))) / 10
    }

    // At mountain scale the actual cables are narrower than a pixel.
    // Draw a ski-map line along the uphill track and mark its two ends.
    private func makeOverviewLine(_ route: LiftRoute) throws {
        let upper = route.stations["upper"]!.target
        let end = route.points.indices.min { i, j in
            func distance(_ k: Int) -> Float {
                let p = route.points[k]
                return simd_distance_squared([Float(p[1]), Float(p[2]), Float(p[3])], upper)
            }
            return distance(i) < distance(j)
        }!
        let samples = Array(stride(from: 0, to: end, by: 8)) + [end]
        var positions = [SIMD3<Float>]()
        var indices = [UInt32]()
        var last: SIMD3<Float>?
        for index in samples {
            let p = route.points[index]
            let point = SIMD3<Float>(Float(p[1]), Float(p[2]) + 5, Float(p[3]))
            if let last {
                let tangent = point - last
                let normal = SIMD3<Float>(-tangent.z, 0, tangent.x)
                if simd_length_squared(normal) > 0.01 {
                    let side = simd_normalize(normal) * 12
                    let n = UInt32(positions.count)
                    positions += [last - side, last + side, point - side, point + side]
                    indices += [n, n+1, n+2, n+1, n+3, n+2]
                }
            }
            last = point
        }
        var strip = MeshDescriptor(name: "Penkenbahn overview alignment")
        strip.positions = .init(positions)
        strip.primitives = .triangles(indices)
        var ink = UnlitMaterial(color: .init(red: 0.62, green: 0.18, blue: 0.11, alpha: 1))
        ink.faceCulling = .none
        overviewLine.children.removeAll()
        overviewLine.addChild(ModelEntity(mesh: try .generate(from: [strip]), materials: [ink]))
        for station in route.stations.values {
            let dot = ModelEntity(mesh: .generateSphere(radius: 34), materials: [ink])
            dot.position = station.target
            overviewLine.addChild(dot)
        }
    }

    private func positionCamera() {
        overviewLine.isEnabled = distance * min(aspect, 1) > 1500
        let bearing = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        var eye = target + bearing * distance
        eye.y = max(eye.y, elevation(at: eye) + 2.5)
        camera.look(at: target * scale, from: eye * scale, relativeTo: nil)
    }
}
#endif
