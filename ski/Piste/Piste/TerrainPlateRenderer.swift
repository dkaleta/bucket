#if os(iOS) || os(macOS)
  import MetalKit
  import simd

  struct PlateCalibration: Decodable {
    let width, height, sampleGrid: Int
    let fx, fy, cx, cy, focalDistanceMeters, baseInclinationDegrees: Float
    let depthRangeMeters: [Float]
    let nearMeters, farMeters: Float
  }

  private struct PlateUniforms {
    var originalToEye: simd_float4x4
    var intrinsics, dimensions, adjustment, depth: SIMD4<Float>
    var clip: SIMD4<Float>
    var grid: SIMD4<UInt32>
  }

  private struct PlateTopology {
    let faces, edges: MTLBuffer
    let faceCount, edgeCount: Int

    init(device: MTLDevice, depth: [Float], calibration c: PlateCalibration, resolution n: Int)
      throws
    {
      let s = c.sampleGrid
      let stride = (s - 1) / (n - 1)
      // Inspect the fine depth grid even for coarse triangles: a silhouette can
      // fall between their endpoints. Reject both invalid samples and depth jumps.
      func continuous(_ start: Int, _ increment: Int) -> Bool {
        var i = start
        for _ in 0..<stride {
          let a = depth[i]
          let b = depth[i + increment]
          let footprint = min(a, b) * Float(c.width - 1) / Float(s - 1) / c.fx
          if a <= 0 || b <= 0 || abs(a - b) > max(7, 7.5 * footprint) { return false }
          i += increment
        }
        return true
      }
      var tri = [UInt32]()
      var lines = [UInt32]()
      tri.reserveCapacity((n - 1) * (n - 1) * 6)
      lines.reserveCapacity((n - 1) * (n - 1) * 6)
      for y in 0..<n - 1 {
        for x in 0..<n - 1 {
          let p = (y * s + x) * stride
          let a = UInt32(y * n + x)
          let b = a + 1
          let d = a + UInt32(n)
          let e = d + 1
          // Split along the shorter depth diagonal.
          let nearAE =
            abs(depth[p] - depth[p + stride * (s + 1)])
            <= abs(depth[p + stride] - depth[p + stride * s])
          let diagonal = nearAE ? continuous(p, s + 1) : continuous(p + stride, s - 1)
          guard diagonal else { continue }
          let top = continuous(p, 1)
          let left = continuous(p, s)
          let right = continuous(p + stride, s)
          let bottom = continuous(p + stride * s, 1)
          let first = nearAE ? top && right : top && left
          let second = nearAE ? bottom && left : bottom && right
          if first { tri.append(contentsOf: nearAE ? [a, b, e] : [a, b, d]) }
          if second { tri.append(contentsOf: nearAE ? [a, e, d] : [b, e, d]) }
          if first || second {
            lines.append(contentsOf: nearAE ? [a, e] : [b, d])
            if first { lines.append(contentsOf: [a, b]) }
            if nearAE ? second : first { lines.append(contentsOf: [a, d]) }
            if x == n - 2 && (nearAE ? first : second) { lines.append(contentsOf: [b, e]) }
            if y == n - 2 && second { lines.append(contentsOf: [d, e]) }
          }
        }
      }
      guard !tri.isEmpty,
        let f = device.makeBuffer(bytes: tri, length: tri.count * 4),
        let l = device.makeBuffer(bytes: lines, length: lines.count * 4)
      else { throw PlateError.invalidAssets }
      faces = f
      edges = l
      faceCount = tri.count
      edgeCount = lines.count
    }
  }

  enum PlateError: LocalizedError {
    case invalidAssets
    var errorDescription: String? { "The calibrated terrain assets could not be loaded." }
  }

  @MainActor final class TerrainPlateRenderer: NSObject, MTKViewDelegate {
    private let queue: MTLCommandQueue
    private let c: PlateCalibration
    private let texture: MTLTexture
    private let depths: [Float]
    private let depthBuffer: MTLBuffer
    private let flat, surface, wire: MTLRenderPipelineState
    private let testDepth, noDepth, lineDepth: MTLDepthStencilState
    private var topologies: [Int: PlateTopology] = [:]
    let controls: TerrainControls
    private var previousTime: CFTimeInterval = 0
    private var measureFrom: CFTimeInterval = 0
    private var frames = 0
    private var gpuSamples = 0, gpuTotal = 0.0
    private var lastGPUProbe: CFTimeInterval = 0

    init(view: MTKView, controls: TerrainControls) throws {
      self.controls = controls
      guard let device = view.device, let q = device.makeCommandQueue() else {
        throw PlateError.invalidAssets
      }
      queue = q
      func asset(_ name: String, _ ext: String) throws -> URL {
        guard let u = Bundle.main.url(forResource: name, withExtension: ext) else {
          throw PlateError.invalidAssets
        }
        return u
      }
      let calibration = try JSONDecoder().decode(
        PlateCalibration.self, from: Data(contentsOf: asset("camera", "json")))
      c = calibration
      let bytes = try Data(contentsOf: asset("terrain-depth", "f32"))
      guard calibration.sampleGrid == 513, calibration.width == 4096, calibration.height == 4096,
        calibration.depthRangeMeters.count == 2,
        bytes.count == calibration.sampleGrid * calibration.sampleGrid * 4,
        let buffer = bytes.withUnsafeBytes({
          device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)
        })
      else { throw PlateError.invalidAssets }
      depths = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
      depthBuffer = buffer
      let loader = MTKTextureLoader(device: device)
      let options: [MTKTextureLoader.Option: Any] = [
        .textureUsage: MTLTextureUsage.shaderRead.rawValue,
        .textureStorageMode: MTLStorageMode.private.rawValue,
      ]
      // The detailed beauty pass shares the 4K master's normalized camera rays.
      // Its sRGB format and mip chain are already encoded in the KTX.
      if let url = Bundle.main.url(forResource: "terrain-detail", withExtension: "ktx"),
        let detailed = try? loader.newTexture(URL: url, options: options)
      {
        texture = detailed
      } else {
        var pngOptions = options
        pngOptions[.origin] = MTKTextureLoader.Origin.topLeft.rawValue
        pngOptions[.SRGB] = true
        pngOptions[.generateMipmaps] = true
        texture = try loader.newTexture(URL: asset("terrain", "png"), options: pngOptions)
      }
      let library = try device.makeLibrary(
        source: String(contentsOf: asset("TerrainPlate", "msl"), encoding: .utf8), options: nil)
      func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: vertex)
        d.fragmentFunction = library.makeFunction(name: fragment)
        d.colorAttachments[0].pixelFormat = view.colorPixelFormat
        d.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        return try device.makeRenderPipelineState(descriptor: d)
      }
      flat = try pipeline("plateVertex", "plateColor")
      surface = try pipeline("terrainVertex", "terrainColor")
      wire = try pipeline("terrainVertex", "terrainWire")
      func depthState(_ compare: MTLCompareFunction, _ writes: Bool) throws -> MTLDepthStencilState
      {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = compare
        d.isDepthWriteEnabled = writes
        guard let state = device.makeDepthStencilState(descriptor: d) else {
          throw PlateError.invalidAssets
        }
        return state
      }
      testDepth = try depthState(.less, true)
      noDepth = try depthState(.always, false)
      lineDepth = try depthState(.lessEqual, false)
      super.init()
      controls.textureWidth = texture.width
      controls.baseInclination = c.baseInclinationDegrees
      controls.inclination = c.baseInclinationDegrees
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { view.isPaused = false }
    func draw(in view: MTKView) {
      let now = CACurrentMediaTime()
      let dt = Float(min(0.05, now - (previousTime == 0 ? now : previousTime)))
      previousTime = now
      let moving = controls.advance(dt)
      let n = controls.resolution
      if controls.mode != .flat && topologies[n] == nil {
        do {
          topologies[n] = try PlateTopology(
            device: queue.device, depth: depths, calibration: c, resolution: n)
        } catch {
          controls.failure = error.localizedDescription
          view.isPaused = true
          return
        }
      }
      guard let drawable = view.currentDrawable, let pass = view.currentRenderPassDescriptor,
        let cmd = queue.makeCommandBuffer(),
        let enc = cmd.makeRenderCommandEncoder(descriptor: pass)
      else { return }
      let w = Float(drawable.texture.width)
      let h = Float(drawable.texture.height)
      let fit = controls.plateSize(w, h)
      let viewWeight = controls.mode == .flat ? 0 : controls.strength
      let degrees = Float.pi / 180
      let inclination = c.baseInclinationDegrees * degrees
      let yaw = controls.yaw * viewWeight * degrees
      let tilt = (controls.inclination - c.baseInclinationDegrees) * viewWeight * degrees
      let worldUp = SIMD3<Float>(0, cos(inclination), sin(inclination))
      let rot = simd_quatf(angle: yaw, axis: worldUp) * simd_quatf(angle: -tilt, axis: [1, 0, 0])
      let distance = c.focalDistanceMeters
      let pan = controls.pan
      let shift = SIMD3<Float>(
        -pan.x * distance * Float(c.width) / c.fx, pan.y * distance * Float(c.height) / c.fy, 0)
      let eye = shift + rot.act([0, 0, distance]) - SIMD3<Float>(0, 0, distance)
      var transform = simd_float4x4(rot.inverse)
      transform.columns.3 = SIMD4(rot.inverse.act(-eye), 1)
      var u = PlateUniforms(
        originalToEye: transform, intrinsics: [c.fx, c.fy, c.cx, c.cy],
        dimensions: [Float(c.width), Float(c.height), fit / w, fit / h],
        adjustment: [controls.zoom, pan.x, pan.y, viewWeight],
        depth: [
          distance, c.depthRangeMeters[0], c.depthRangeMeters[1], Float(controls.mode.rawValue),
        ],
        clip: [c.nearMeters, c.farMeters, 0, 0],
        grid: [UInt32(n), UInt32(c.sampleGrid), 0, 0])
      enc.setVertexBytes(&u, length: MemoryLayout<PlateUniforms>.stride, index: 0)
      enc.setFragmentBytes(&u, length: MemoryLayout<PlateUniforms>.stride, index: 0)
      enc.setFragmentTexture(texture, index: 0)
      enc.setRenderPipelineState(flat)
      enc.setDepthStencilState(noDepth)
      enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      if controls.mode != .flat, let mesh = topologies[n] {
        enc.setVertexBuffer(depthBuffer, offset: 0, index: 1)
        enc.setRenderPipelineState(surface)
        enc.setDepthStencilState(testDepth)
        enc.drawIndexedPrimitives(
          type: .triangle, indexCount: mesh.faceCount, indexType: .uint32, indexBuffer: mesh.faces,
          indexBufferOffset: 0)
        if controls.mode == .wire {
          enc.setRenderPipelineState(wire)
          enc.setDepthStencilState(lineDepth)
          enc.setDepthBias(-1, slopeScale: -1, clamp: 0)
          enc.drawIndexedPrimitives(
            type: .line, indexCount: mesh.edgeCount, indexType: .uint32, indexBuffer: mesh.edges,
            indexBufferOffset: 0)
        }
      }
      enc.endEncoding()
      if controls.debug && now - lastGPUProbe > 0.15 {
        lastGPUProbe = now
        cmd.addCompletedHandler { [weak self] b in
          let ms = (b.gpuEndTime - b.gpuStartTime) * 1000
          if ms > 0 && ms.isFinite, let renderer = self {
            Task { @MainActor in
              renderer.gpuTotal += ms
              renderer.gpuSamples += 1
            }
          }
        }
      }
      cmd.present(drawable)
      cmd.commit()
      if controls.debug {
        frames += 1
        if measureFrom == 0 { measureFrom = now }
        if now - measureFrom >= 0.75 {
          controls.fps = Double(frames) / (now - measureFrom)
          controls.gpuMS = gpuSamples > 0 ? gpuTotal / Double(gpuSamples) : nil
          frames = 0
          measureFrom = now
          gpuSamples = 0
          gpuTotal = 0
        }
      } else {
        frames = 0
        measureFrom = 0
        if !moving { view.isPaused = true }
      }
    }
  }
#endif
