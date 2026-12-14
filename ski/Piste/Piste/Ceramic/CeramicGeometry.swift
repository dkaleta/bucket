#if os(iOS) || os(macOS)
  import simd
  import Foundation

  nonisolated struct MountainVertex: Sendable {
    var positionAndContour: SIMD4<Float>
    var normalAO: SIMD4<Float>
    var point: SIMD3<Float> {
      SIMD3(positionAndContour.x, positionAndContour.y, positionAndContour.z)
    }

    init(point: SIMD3<Float>, normalAO: SIMD4<Float>, contour: Float = 0) {
      positionAndContour = .init(point, contour)
      self.normalAO = normalAO
    }
  }

  nonisolated struct MountainMeshData: Sendable {
    var vertices: [MountainVertex] = []
    var indices: [UInt32] = []
  }

  nonisolated enum PisteDifficulty: String, Decodable, CaseIterable, Sendable {
    case easy, medium, difficult
  }

  nonisolated struct ResortSurface: Decodable, Sendable {
    struct Guide: Decodable, Sendable {
      enum Rank: String, Decodable, Sendable {
        case main, regular, variant, local, twin
      }
      enum LiftType: String, Decodable, Sendable {
        case gondola, chair, surface
      }
      let rank: Rank
      let liftType: LiftType?
      let paths: [[SIMD2<Float>]]
      /// Zero-based knot index plus a fraction of the next curve. The middle
      /// of the knot sequence is a good default for short branches and lifts.
      private let labelAt: CGFloat?
      var labelAnchor: (segment: Int, t: CGFloat)? {
        guard let path = paths.first, path.count >= 2 else { return nil }
        let value = labelAt ?? CGFloat(path.count - 1) / 2
        guard value >= 0, value < CGFloat(path.count - 1) else { return nil }
        return (Int(value), value - floor(value))
      }

      var labelFocus: SIMD2<Float>? {
        guard let line = paths.first, let anchor = labelAnchor else { return nil }
        let start = line[anchor.segment]
        return start + (line[anchor.segment + 1] - start) * Float(anchor.t)
      }
    }

    struct Feature: Decodable, Sendable {
      let number: String?
      let name: String
      let sector: String
      let lines: [[SIMD2<Float>]]
      let guide: Guide?
      var mapLines: [[SIMD2<Float>]] { guide?.paths ?? lines }
      let location: SIMD2<Float>?
      let labelSites: [SIMD2<Float>]?
      let practiceArea: Bool?
      let difficulty: PisteDifficulty?
      func ribbonWidth(_ pisteWidth: Float) -> Float {
        if practiceArea == true { return min(14, pisteWidth * 0.5) }
        return isConnector ? pisteWidth * 0.56 : pisteWidth
      }
      var isConnector: Bool { name == "Connecting pistes" }
      var title: String {
        guard let number, !number.isEmpty, name != "Piste " + number else { return name }
        return number + " · " + name
      }
    }
    let halfExtent: Float
    let resolution: Int
    let decimeters: [Int16]
    let surveyMask: Data?
    let surfaceFade: Data?
    let datumMeters: Float
    let lifts: [Feature]
    let runs: [Feature]

    func height(at point: SIMD2<Float>) -> Float {
      let uv = (point + halfExtent) * (Float(resolution - 1) / (2 * halfExtent))
      let x = min(resolution - 2, max(0, Int(floor(uv.x))))
      let z = min(resolution - 2, max(0, Int(floor(uv.y))))
      let a = uv.x - Float(x)
      let b = uv.y - Float(z)
      let idx = z * resolution + x
      let top = Float(decimeters[idx]) * (1 - a) + Float(decimeters[idx + 1]) * a
      let bottom =
        Float(decimeters[idx + resolution]) * (1 - a) + Float(decimeters[idx + resolution + 1]) * a
      return (top * (1 - b) + bottom * b) * 0.1
    }
  }

  nonisolated struct TerrainMesh: Sendable {
    let halfExtent: Float
    let resolution: Int
    let spacing: Float
    private let highestPoint: Float
    let data: MountainMeshData

    init(_ resolution: Int, surface: ResortSurface) {
      self.resolution = resolution
      halfExtent = surface.halfExtent
      let step = 2 * halfExtent / Float(resolution - 1)
      spacing = step
      var heights = [Float](repeating: 0, count: resolution * resolution)
      for j in 0..<resolution {
        for i in 0..<resolution {
          let p = SIMD2(Float(i) * step, Float(j) * step) - halfExtent
          heights[j * resolution + i] = surface.height(at: p)
        }
      }
      highestPoint = heights.max() ?? 0
      func h(_ i: Int, _ j: Int) -> Float {
        heights[min(resolution - 1, max(0, j)) * resolution + min(resolution - 1, max(0, i))]
      }
      var mesh = MountainMeshData()
      mesh.vertices.reserveCapacity(heights.count + 4)
      mesh.indices.reserveCapacity(6 * (resolution - 1) * (resolution - 1) + 24)
      // Sample the terrain horizon in eight azimuths for diffuse sky occlusion.
      let directions = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
      let offsets = [14, 32, 68, 140, 285].map { max(1, Int((Float($0) / step).rounded())) }
      for j in 0..<resolution {
        for i in 0..<resolution {
          let y = h(i, j)
          let normal = simd_normalize(
            SIMD3(h(i - 1, j) - h(i + 1, j), 2 * step, h(i, j - 1) - h(i, j + 1)))
          var blocked: Float = 0
          for (dx, dz) in directions {
            var horizon: Float = 0
            let distance = step * (dx == 0 || dz == 0 ? 1 : Float(2).squareRoot())
            for offset in offsets {
              horizon = max(
                horizon, (h(i + dx * offset, j + dz * offset) - y) / (Float(offset) * distance))
            }
            blocked += horizon * horizon / (1 + horizon * horizon)
          }
          let sourceRow = Int(
            (Double(j * (surface.resolution - 1)) / Double(resolution - 1)).rounded())
          let sourceCol = Int(
            (Double(i * (surface.resolution - 1)) / Double(resolution - 1)).rounded())
          let bit = sourceRow * surface.resolution + sourceCol
          let weight: Float
          if let fade = surface.surfaceFade {
            weight = Float(fade[bit]) / 255
          } else if let mask = surface.surveyMask, bit / 8 < mask.count {
            weight = mask[bit / 8] & (1 << (bit % 8)) != 0 ? 1 : 0
          } else {
            weight = 0
          }
          mesh.vertices.append(
            .init(
              point: [Float(i) * step - halfExtent, y, Float(j) * step - halfExtent],
              normalAO: .init(normal, 1 - blocked / 8), contour: weight))
          if i + 1 < resolution && j + 1 < resolution {
            let a = UInt32(j * resolution + i)
            let d = a + UInt32(resolution)
            mesh.indices += [a, d, d + 1, a, d + 1, a + 1]
          }
        }
      }
      if surface.surfaceFade != nil {
        data = mesh
        return
      }
      // Extend the level perimeter into a seamless studio floor.
      let k = UInt32(mesh.vertices.count)
      for (x, z): (Float, Float) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] {
        mesh.vertices.append(.init(point: [x * 18000, 0, z * 18000], normalAO: [0, 1, 0, 1]))
      }
      let n = UInt32(resolution)
      let corners: [UInt32] = [0, n - 1, n * n - 1, n * (n - 1)]
      for side in 0..<4 {
        let next = (side + 1) % 4
        mesh.indices += [
          corners[side], k + UInt32(side), k + UInt32(next), corners[side], k + UInt32(next),
          corners[next],
        ]
      }
      data = mesh
    }

    func grid(_ point: SIMD2<Float>) -> SIMD2<Float> { (point + halfExtent) / spacing }

    func sample(at p: SIMD2<Float>) -> MountainVertex {
      let uv = grid(p)
      let i = Int(floor(uv.x))
      let j = Int(floor(uv.y))
      return sample(uv, i: i, j: j, upper: uv.y - Float(j) > uv.x - Float(i))
    }

    func isVisible(from eye: SIMD3<Float>, to anchor: SIMD3<Float>) -> Bool {
      let ray = eye - anchor
      let steps = max(1, Int(ceil(simd_length(SIMD2(ray.x, ray.z)) / (spacing * 0.5))))
      for i in 1..<steps {
        let t = Float(i) / Float(steps)
        let y = anchor.y + ray.y * t
        if y >= highestPoint && ray.y >= 0 { break }
        // Test the same triangle as sample(at:), without interpolating normals,
        // contours and lighting for every step along every guide sightline.
        let x = (anchor.x + ray.x * t + halfExtent) / spacing
        let z = (anchor.z + ray.z * t + halfExtent) / spacing
        guard x > 0, z > 0, x < Float(resolution - 1), z < Float(resolution - 1) else { break }
        let column = Int(x)
        let row = Int(z)
        let u = x - Float(column)
        let v = z - Float(row)
        let index = row * resolution + column
        let a = data.vertices[index].positionAndContour.y
        let b = data.vertices[index + (v > u ? resolution : 1)].positionAndContour.y
        let c = data.vertices[index + resolution + 1].positionAndContour.y
        if a + abs(u - v) * (b - a) + min(u, v) * (c - a) > y + 0.2 { return false }
      }
      return true
    }

    // Walk an exact surface distance. Vertical/horizontal grid lines and the
    // shared cell diagonals are the only places where the ground slope can change.
    func walk(from p: SIMD2<Float>, towards direction: SIMD2<Float>, metres: Float) -> SIMD2<Float>
    {
      let delta = simd_normalize(direction) * metres
      let a = grid(p)
      let b = grid(p + delta)
      var stops: [Float] = [1]
      for (start, end) in [(a.x, b.x), (a.y, b.y), (a.x - a.y, b.x - b.y)] {
        var boundary = floor(min(start, end)) + 1
        while boundary < max(start, end) {
          stops.append((boundary - start) / (end - start))
          boundary += 1
        }
      }
      var remaining = metres
      var last = sample(at: p).point
      var previous: Float = 0
      for stop in stops.sorted() {
        let next = sample(at: p + stop * delta).point
        let length = simd_distance(last, next)
        if length >= remaining && length > 0 {
          return p + delta * (previous + (stop - previous) * remaining / length)
        }
        remaining -= length
        last = next
        previous = stop
      }
      return p + delta
    }

    // Barycentric attributes on the actual rendered triangle, including smooth shading.
    func sample(_ p: SIMD2<Float>, i: Int, j: Int, upper: Bool) -> MountainVertex {
      let base = j * resolution + i
      let a = data.vertices[base]
      let b = data.vertices[base + (upper ? resolution : 1)]
      let c = data.vertices[base + resolution + 1]
      let u = p.x - Float(i)
      let v = p.y - Float(j)
      let wb = upper ? v - u : u - v
      let wc = upper ? u : v
      return .init(
        point: a.point + wb * (b.point - a.point) + wc * (c.point - a.point),
        normalAO: a.normalAO + wb * (b.normalAO - a.normalAO) + wc * (c.normalAO - a.normalAO),
        contour: a.positionAndContour.w + wb * (b.positionAndContour.w - a.positionAndContour.w)
          + wc * (c.positionAndContour.w - a.positionAndContour.w))
    }
  }

  nonisolated extension MountainMeshData {
    // Clip each painted footprint to the faces of the active terrain grid.
    mutating func drape(_ outline: [SIMD2<Float>], on terrain: TerrainMesh) {
      func clip(_ polygon: [SIMD2<Float>], normal: SIMD2<Float>, limit: Float) -> [SIMD2<Float>] {
        guard var last = polygon.last else { return [] }
        var previous = simd_dot(last, normal) - limit
        var result: [SIMD2<Float>] = []
        for p in polygon {
          let d = simd_dot(p, normal) - limit
          if (previous < 0) != (d < 0) {
            result.append(last + (p - last) * (previous / (previous - d)))
          }
          if d >= 0 { result.append(p) }
          last = p
          previous = d
        }
        return result
      }

      let poly = outline.map(terrain.grid)
      let low = poly.reduce(poly[0], simd_min)
      let high = poly.reduce(poly[0], simd_max)
      for j in Int(floor(low.y))...Int(floor(high.y)) {
        for i in Int(floor(low.x))...Int(floor(high.x)) {
          guard i >= 0 && j >= 0 && i + 1 < terrain.resolution && j + 1 < terrain.resolution
          else { continue }
          var cell = clip(poly, normal: [1, 0], limit: Float(i))
          cell = clip(cell, normal: [-1, 0], limit: -Float(i + 1))
          cell = clip(cell, normal: [0, 1], limit: Float(j))
          cell = clip(cell, normal: [0, -1], limit: -Float(j + 1))
          guard cell.count >= 3 else { continue }
          for upper in [false, true] {
            let sign: Float = upper ? 1 : -1
            let piece = clip(cell, normal: sign * SIMD2(-1, 1), limit: sign * Float(j - i))
            guard piece.count >= 3 else { continue }
            let first = UInt32(vertices.count)
            for p in piece { vertices.append(terrain.sample(p, i: i, j: j, upper: upper)) }
            for k in 2..<piece.count {
              indices += [first, first + UInt32(k - 1), first + UInt32(k)]
            }
          }
        }
      }
    }

    static func liftDashes(_ lines: [[SIMD2<Float>]], on terrain: TerrainMesh) -> Self {
      var mesh = Self()
      let dash: Float = 38
      let period: Float = 68
      let halfWidth: Float = 3.7
      for points in lines {
        var distance: Float = 0
        for (start, end) in zip(points, points.dropFirst()) {
          let delta = end - start
          let length = simd_length(delta)
          guard length > 0 else { continue }
          let tangent = delta / length
          let side = SIMD2(-tangent.y, tangent.x) * halfWidth
          // Carry the dash phase across OSM nodes, including short station segments.
          var mark = floor(distance / period) * period
          while mark < distance + length {
            let lower = max(mark - distance, 0)
            let upper = min(mark + dash - distance, length)
            if lower < upper {
              let a = start + tangent * lower
              let b = start + tangent * upper
              mesh.drape([a - side, a + side, b + side, b - side], on: terrain)
            }
            mark += period
          }
          distance += length
        }
      }
      return mesh
    }
  }

  nonisolated struct PisteGeometry: Sendable {
    let data: MountainMeshData

    init(lines: [[SIMD2<Float>]], width: Float, terrain: TerrainMesh) {
      var mesh = MountainMeshData()
      for points in lines where points.count >= 2 {
        var previous: (SIMD2<Float>, SIMD2<Float>)?
        let sections = points.count - 1
        for (row, p) in points.enumerated() {
          let direction = points[min(sections, row + 1)] - points[max(0, row - 1)]
          guard simd_length_squared(direction) > 0.0001 else { continue }
          let along = simd_normalize(direction)
          let n = terrain.sample(at: p).normalAO
          let normal = simd_normalize(SIMD3(n.x, n.y, n.z))
          let rise = -(normal.x * along.x + normal.z * along.y) / normal.y
          let tangent = simd_normalize(SIMD3(along.x, rise, along.y))
          let side = simd_cross(normal, tangent)
          let across = SIMD2(side.x, side.z)
          let pair = (
            terrain.walk(from: p, towards: -across, metres: width * 0.5),
            terrain.walk(from: p, towards: across, metres: width * 0.5)
          )
          if let previous { mesh.drape([previous.0, previous.1, pair.1, pair.0], on: terrain) }
          if row == 0 || row == sections {
            let tip = SIMD2(tangent.x, tangent.z) * (row == 0 ? -1 : 1)
            let cap = (0...16).map { k in
              let angle = Float(k) * Float.pi / 16
              return terrain.walk(
                from: p, towards: across * cos(angle) + tip * sin(angle), metres: width * 0.5)
            }
            mesh.drape(cap, on: terrain)
          }
          previous = pair
        }
      }
      data = mesh
    }
  }
#endif
