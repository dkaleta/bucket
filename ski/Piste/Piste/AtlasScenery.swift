#if os(iOS) || os(macOS)
  import Metal
  import SceneKit
  import SwiftUI
  import simd

  /// Renders the static, registered Atlas reconstruction when its camera changes.
  /// SceneKit composites the result with the skyline and the animated lift models.
  @MainActor final class AtlasScenery {
    private let renderer: SplatRenderer
    private let queue: MTLCommandQueue
    private var texture: MTLTexture?
    private var previous: SplatCamera?
    let layer = SCNPlane(width: 1, height: 1)
    let occluder: SCNNode

    init?(queue: MTLCommandQueue) {
      self.queue = queue
      guard let file = Bundle.main.url(forResource: "PenkenAtlas", withExtension: "splats"),
        let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.count >= 32
      else { return nil }
      func uint(_ offset: Int) -> Int {
        data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
      }
      func float(_ offset: Int) -> Float { Float(bitPattern: UInt32(uint(offset))) }
      let pointCount = uint(4)
      let rows = uint(8)
      let columns = uint(12)
      guard data.prefix(4) == Data("PAS1".utf8), (2...1024).contains(rows),
        (2...1024).contains(columns), (1...3_000_000).contains(pointCount)
      else { return nil }
      let start = 32 + rows * columns * 4
      guard
        let renderer = SplatRenderer(
          queue: queue, data: data, start: start,
          pointCount: pointCount, format: .rgba16Float)
      else { return nil }
      self.renderer = renderer

      // Snow beneath sparse edge coverage also occludes cabins on the far side of a ridge.
      let x0 = float(16)
      let y0 = float(20)
      let step = float(24)
      var vertices = [SCNVector3]()
      var faces = [UInt32]()
      for y in 0..<rows {
        for x in 0..<columns {
          let i = y * columns + x
          vertices.append(
            SCNVector3(x0 + Float(x) * step, float(32 + i * 4) - 0.35, -(y0 + Float(y) * step)))
          if x + 1 < columns && y + 1 < rows {
            let a = UInt32(i)
            let b = UInt32(i + columns)
            faces.append(contentsOf: [a, a + 1, b, b, a + 1, b + 1])
          }
        }
      }
      let ground = SCNGeometry(
        sources: [.init(vertices: vertices)],
        elements: [.init(indices: faces, primitiveType: .triangles)])
      let depth = SCNMaterial()
      depth.lightingModel = .constant
      depth.diffuse.contents = CGColor(srgbRed: 0.85, green: 0.87, blue: 0.90, alpha: 1)
      depth.writesToDepthBuffer = true
      ground.materials = [depth]
      occluder = SCNNode(geometry: ground)
      occluder.renderingOrder = -90

      let material = SCNMaterial()
      material.lightingModel = .constant
      material.readsFromDepthBuffer = false
      material.writesToDepthBuffer = false
      layer.materials = [material]
    }

    /// Live ribbons and cable tracks share their coordinates with the picker and vehicles.
    func addPistes(_ map: PenkenGuide, to root: SCNNode) {
      for grade in [PisteGrade.easy, .intermediate, .advanced] {
        var vertices = [SCNVector3]()
        var faces = [UInt32]()
        for run in map.network.runs where run.grade == grade {
          for line in map.art.runs[run.id] ?? [] where line.count > 1 {
            for (i, point) in line.enumerated() {
              let tangent = line[min(i + 1, line.count - 1)] - line[max(i - 1, 0)]
              let side = SIMD3<Float>(tangent.z, 0, -tangent.x)
              let offset = side / max(simd_length(side), 0.0001) * 0.19
              let center = point + SIMD3<Float>(0, 0.17, 0)
              let n = UInt32(vertices.count)
              vertices.append(SCNVector3(center - offset))
              vertices.append(SCNVector3(center + offset))
              if i > 0 { faces.append(contentsOf: [n - 2, n - 1, n, n, n - 1, n + 1]) }
            }
          }
        }
        let geometry = SCNGeometry(
          sources: [.init(vertices: vertices)],
          elements: [.init(indices: faces, primitiveType: .triangles)])
        let material = SCNMaterial()
        material.isDoubleSided = true
        material.lightingModel = .constant
        #if os(iOS)
          material.diffuse.contents = UIColor(grade.color)
        #else
          material.diffuse.contents = NSColor(grade.color)
        #endif
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.renderingOrder = -60
        root.addChildNode(node)
      }

      var vertices = [SCNVector3]()
      var segments = [UInt32]()
      for lift in map.network.lifts {
        guard let path = map.art.lifts[lift.id], let start = path.first, let end = path.last else {
          continue
        }
        let delta = end - start
        let side = simd_normalize(SIMD3<Float>(delta.z, 0, -delta.x)) * 0.48
        for direction: Float in [-1, 1] {
          for (i, point) in path.enumerated() {
            let n = UInt32(vertices.count)
            vertices.append(SCNVector3(point + side * direction))
            if i > 0 { segments.append(contentsOf: [n - 1, n]) }
          }
        }
      }
      let ropes = SCNGeometry(
        sources: [.init(vertices: vertices)],
        elements: [.init(indices: segments, primitiveType: .line)])
      let metal = SCNMaterial()
      metal.lightingModel = .constant
      metal.diffuse.contents = CGColor(gray: 0.32, alpha: 1)
      ropes.materials = [metal]
      let cables = SCNNode(geometry: ropes)
      cables.renderingOrder = -50
      root.addChildNode(cables)
    }

    func update(_ map: PenkenGuide, pixelRatio: CGFloat) {
      guard map.size.width > 0, map.size.height > 0 else { return }
      let ratio = min(pixelRatio, 1536 / max(map.size.width, map.size.height))
      let w = max(1, Int((map.size.width * ratio).rounded()))
      let h = max(1, Int((map.size.height * ratio).rounded()))
      let camera = SplatCamera(
        right: SIMD4(map.right, 0), up: SIMD4(map.up, 0), target: SIMD4(map.target, 0),
        viewport: [Float(w), Float(h), Float(w) / map.width, Float(renderer.pointCount)])
      guard camera != previous else { return }
      if texture?.width != w || texture?.height != h {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
        desc.storageMode = .private
        desc.usage = [.renderTarget, .shaderRead]
        texture = queue.device.makeTexture(descriptor: desc)
        layer.firstMaterial?.diffuse.contents = texture
      }
      guard let texture else { return }
      let pass = MTLRenderPassDescriptor()
      let color = pass.colorAttachments[0]!
      color.texture = texture
      color.loadAction = .clear
      color.clearColor = MTLClearColorMake(0, 0, 0, 0)
      color.storeAction = .store
      guard renderer.render(camera, pass: pass) else { return }
      previous = camera
      layer.width = CGFloat(map.width)
      layer.height = CGFloat(map.width) * map.size.height / map.size.width
    }
  }
#endif
