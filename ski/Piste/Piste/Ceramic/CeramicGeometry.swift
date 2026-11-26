#if os(iOS) || os(macOS)
  import simd
  import Foundation

  nonisolated struct MountainVertex: Sendable {
    var point: SIMD3<Float>
    var normalAO: SIMD4<Float>
  }

  nonisolated struct MountainMeshData: Sendable {
    var vertices: [MountainVertex] = []
    var indices: [UInt32] = []
  }

  nonisolated struct TerrainMesh: Sendable {
    static let halfExtent: Float = 670
    let resolution: Int
    let spacing: Float
    let data: MountainMeshData

    // World coordinates are metres. +Y is up and the long skiable face looks toward +Z.
    static func elevation(_ point: SIMD2<Float>) -> Float {
      let x = point.x + 38
      let z = point.y + 107
      let a = atan2(x, z)
      let radius = hypot(x, z)
      let influence = min(radius / 105, 1)
      let side = sin(3 * a + radius * 0.0028 + 0.36) + 0.46 * cos(5 * a - radius * 0.0036 + 0.4)
      let length: Float = 438 + 73 * cos(a) + influence * (49 * side + 21 * cos(2 * a - 0.65))
      let r = radius / length
      guard r < 1 else { return 0 }
      let broad = sqrt(r * r + 0.0019) - sqrt(Float(0.0019))
      let flank = pow(max(0, 1 - broad / (sqrt(Float(1.0019)) - sqrt(Float(0.0019)))), 1.65)
      // Folded buttresses and broad snow bowls lose relief at both summit and foot.
      let envelope = pow(sin(.pi * r), 1.38)
      let fold = cos(4 * a + r * 2.5 - 0.45) + 0.5 * cos(7 * a - r * 3.6 + 1.1)
      let shoulder = 21 * exp(-pow((r - 0.43) / 0.18, 2)) * (0.45 + 0.55 * cos(3 * a - 0.7))
      // Swept crests divide the ski face into three bowls. Broad lateral
      // shoulders break the conical silhouette without adding another summit.
      func crest(_ bearing: Float, _ sharpness: Float) -> Float {
        exp(sharpness * (cos(a - bearing) - 1))
      }
      let west = 62 * crest(-0.63 + 0.36 * sin(4.5 * r), 48)
      let east = 77 * crest(0.63 - 0.23 * sin(5 * r), 41)
      let back = 56 * crest(2.1 + 0.41 * r, 19) + 42 * crest(-2.18 - 0.32 * r, 27)
      let ledge = exp(-pow((r - 0.41) / 0.22, 2)) * (62 * crest(-1.38, 9) + 47 * crest(1.46, 13))
      return max(0, 336 * flank + envelope * (18 * fold + shoulder + west + east + back + ledge))
    }

    init(_ resolution: Int) {
      self.resolution = resolution
      let step = 2 * Self.halfExtent / Float(resolution - 1)
      spacing = step
      var heights = [Float](repeating: 0, count: resolution * resolution)
      for j in 0..<resolution {
        for i in 0..<resolution {
          let p = SIMD2(Float(i) * step, Float(j) * step) - Self.halfExtent
          heights[j * resolution + i] = Self.elevation(p)
        }
      }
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
          mesh.vertices.append(
            .init(
              point: [Float(i) * step - Self.halfExtent, y, Float(j) * step - Self.halfExtent],
              normalAO: .init(normal, 1 - blocked / 8)))
          if i + 1 < resolution && j + 1 < resolution {
            let a = UInt32(j * resolution + i)
            let d = a + UInt32(resolution)
            mesh.indices += [a, d, d + 1, a, d + 1, a + 1]
          }
        }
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

    func grid(_ point: SIMD2<Float>) -> SIMD2<Float> { (point + Self.halfExtent) / spacing }

    func sample(at p: SIMD2<Float>) -> MountainVertex {
      let uv = grid(p)
      let i = Int(floor(uv.x))
      let j = Int(floor(uv.y))
      return sample(uv, i: i, j: j, upper: uv.y - Float(j) > uv.x - Float(i))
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
        normalAO: a.normalAO + wb * (b.normalAO - a.normalAO) + wc * (c.normalAO - a.normalAO))
    }
  }

  nonisolated struct PisteGeometry: Sendable {
    let id: Int
    let data: MountainMeshData

    // Surveying the procedural surface gives each run an uninterrupted descent.
    // Curvature stays gentle enough to accommodate even the widest inspector setting.
    private static let courses:
      [(
        start: Float, end: Float, bearing: Float, sweep: Float,
        turns: Float, phase: Float, drift: Float
      )] = [
        (69.3, 474.2, -0.815, 0.223, 9.25, -1.763, 0.185),
        (34.5, 508.3, -0.108, 0.186, 10.39, -1.454, -0.140),
        (36.8, 467.7, 0.829, 0.182, 9.64, 2.152, -0.134),
      ]
    static func center(_ id: Int, _ t: Float) -> SIMD2<Float> {
      let c = courses[id]
      let r = c.start + (c.end - c.start) * t
      let a = c.bearing + c.sweep * sin(t * c.turns + c.phase) + c.drift * (t - 0.5)
      return SIMD2(-38, -107) + r * SIMD2(sin(a), cos(a))
    }

    init(id: Int, width: Float, terrain: TerrainMesh) {
      self.id = id
      var mesh = MountainMeshData()
      // Clip the ribbon footprint to every underlying terrain triangle. Even at the
      // coarsest grid, its interior and edges lie on the same planes as the mountain.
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
      func place(_ outline: [SIMD2<Float>]) {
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
              let first = UInt32(mesh.vertices.count)
              for p in piece { mesh.vertices.append(terrain.sample(p, i: i, j: j, upper: upper)) }
              for k in 2..<piece.count {
                mesh.indices += [first, first + UInt32(k - 1), first + UInt32(k)]
              }
            }
          }
        }
      }
      var previous: (SIMD2<Float>, SIMD2<Float>)?
      let sections = 160
      for row in 0...sections {
        let t = Float(row) / Float(sections)
        let p = Self.center(id, t)
        let along = simd_normalize(Self.center(id, t + 0.0001) - Self.center(id, t - 0.0001))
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
        if let previous { place([previous.0, previous.1, pair.1, pair.0]) }
        if row == 0 || row == sections {
          let tip = SIMD2(tangent.x, tangent.z) * (row == 0 ? -1 : 1)
          let cap = (0...16).map { k in
            let angle = Float(k) * Float.pi / 16
            return terrain.walk(
              from: p, towards: across * cos(angle) + tip * sin(angle), metres: width * 0.5)
          }
          place(cap)
        }
        previous = pair
      }
      data = mesh
    }
  }
#endif
