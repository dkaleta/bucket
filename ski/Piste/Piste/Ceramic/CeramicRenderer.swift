#if os(iOS) || os(macOS)
  @preconcurrency import MetalKit
  import simd

  private struct CeramicFrame {
    var camera, sun: simd_float4x4
    var light, pick: SIMD4<Float>
  }

  private struct CeramicDraw {
    var albedo: SIMD4<Float>
    var offset: Float = 0
    var id: UInt32 = 0
  }

  private struct BufferedMesh {
    let vertices, indices: MTLBuffer
    let count: Int
    init(_ mesh: MountainMeshData, on device: MTLDevice) throws {
      guard
        let v = device.makeBuffer(
          bytes: mesh.vertices, length: mesh.vertices.count * MemoryLayout<MountainVertex>.stride),
        let i = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * 4)
      else { throw CeramicError.resources }
      vertices = v
      indices = i
      count = mesh.indices.count
    }
    func draw(_ encoder: MTLRenderCommandEncoder) {
      encoder.setVertexBuffer(vertices, offset: 0, index: 0)
      encoder.drawIndexedPrimitives(
        type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: indices,
        indexBufferOffset: 0)
    }
  }

  private enum CeramicError: LocalizedError {
    case resources
    var errorDescription: String? { "Metal could not allocate the mountain rendering resources." }
  }

  @MainActor final class CeramicRenderer: NSObject, MTKViewDelegate {
    private let state: CeramicStudyState
    private let device: MTLDevice, queue: MTLCommandQueue
    private let shading, pigment, shadowPass, idPass: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let shadows: MTLTexture, pickColor: MTLTexture, pickDepth: MTLTexture
    private var terrain: TerrainMesh?
    private var mountain: BufferedMesh?, routes: [BufferedMesh] = []
    private var pending: Task<Void, Never>?
    private var requestedResolution = 0, requestedWidth: Float = 0
    private var lastLight = SIMD3<Float>.zero
    private var tap: (point: CGPoint, revision: Int)?
    private var lastFrame = CACurrentMediaTime(), statsStart = CACurrentMediaTime()
    private var frameCount = 0, gpuSum = 0.0, gpuCount = 0
    private var lastGPUProbe = 0.0

    init(view: MTKView, state: CeramicStudyState) throws {
      self.state = state
      guard let d = view.device, let q = d.makeCommandQueue(),
        let url = Bundle.main.url(forResource: "Ceramic", withExtension: "msl")
      else { throw CeramicError.resources }
      device = d
      queue = q
      let lib = try d.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
      func pipeline(
        _ vertex: String, _ fragment: String?, _ format: MTLPixelFormat, _ samples: Int = 1,
        multiply: Bool = false
      ) throws -> MTLRenderPipelineState {
        let p = MTLRenderPipelineDescriptor()
        p.label = vertex
        p.vertexFunction = lib.makeFunction(name: vertex)
        p.fragmentFunction = fragment.flatMap { lib.makeFunction(name: $0) }
        p.depthAttachmentPixelFormat = .depth32Float
        p.colorAttachments[0].pixelFormat = format
        if multiply {
          let color = p.colorAttachments[0]!
          color.isBlendingEnabled = true
          color.sourceRGBBlendFactor = .zero
          color.destinationRGBBlendFactor = .sourceColor
          color.sourceAlphaBlendFactor = .zero
          color.destinationAlphaBlendFactor = .one
        }
        p.rasterSampleCount = samples
        return try d.makeRenderPipelineState(descriptor: p)
      }
      shading = try pipeline(
        "ceramicSurface", "ceramicShade", view.colorPixelFormat, view.sampleCount)
      pigment = try pipeline(
        "ceramicSurface", "ceramicPigment", view.colorPixelFormat, view.sampleCount, multiply: true)
      shadowPass = try pipeline("ceramicLight", nil, .invalid)
      idPass = try pipeline("ceramicPick", "ceramicID", .r8Uint)
      let ds = MTLDepthStencilDescriptor()
      ds.depthCompareFunction = .lessEqual
      ds.isDepthWriteEnabled = true
      guard let test = d.makeDepthStencilState(descriptor: ds) else { throw CeramicError.resources }
      depth = test
      func attachment(_ format: MTLPixelFormat, _ size: Int, _ sampled: Bool = false) throws
        -> MTLTexture
      {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: format, width: size, height: size, mipmapped: false)
        desc.usage = sampled ? [.renderTarget, .shaderRead] : [.renderTarget]
        desc.storageMode = .private
        guard let texture = d.makeTexture(descriptor: desc) else { throw CeramicError.resources }
        return texture
      }
      shadows = try attachment(.depth32Float, 2048, true)
      pickColor = try attachment(.r8Uint, 1)
      pickDepth = try attachment(.depth32Float, 1)
      super.init()
      updateGeometry()
    }

    private func updateGeometry() {
      let n = state.resolution
      let width = state.width
      guard n != requestedResolution || width != requestedWidth else { return }
      requestedResolution = n
      requestedWidth = width
      pending?.cancel()
      let cached = terrain?.resolution == n ? terrain : nil
      pending = Task { [weak self] in
        let job = Task.detached(priority: .userInitiated) {
          let ground = cached ?? TerrainMesh(n)
          let paths = (0..<3).map { PisteGeometry(id: $0, width: width, terrain: ground) }
          return (ground, paths)
        }
        let (ground, paths) = await job.value
        guard !Task.isCancelled, let self else { return }
        do {
          let newMountain = try cached == nil ? BufferedMesh(ground.data, on: device) : nil
          let newRoutes = try paths.map { try BufferedMesh($0.data, on: self.device) }
          if let newMountain {
            mountain = newMountain
            terrain = ground
            lastLight = .zero
          }
          routes = newRoutes
          state.ready = true
        } catch { state.failure = error.localizedDescription }
      }
    }

    func pick(at normalized: CGPoint) { tap = (normalized, state.selection.beginPick()) }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func pass(depth texture: MTLTexture, keep: Bool) -> MTLRenderPassDescriptor {
      let pass = MTLRenderPassDescriptor()
      pass.depthAttachment.texture = texture
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.clearDepth = 1
      pass.depthAttachment.storeAction = keep ? .store : .dontCare
      return pass
    }
    private func bind(_ material: CeramicDraw, to enc: MTLRenderCommandEncoder) {
      var m = material
      enc.setVertexBytes(&m, length: MemoryLayout<CeramicDraw>.stride, index: 2)
      enc.setFragmentBytes(&m, length: MemoryLayout<CeramicDraw>.stride, index: 2)
    }

    private func drawScene(
      _ enc: MTLRenderCommandEncoder, frame: inout CeramicFrame,
      materials: [CeramicDraw], picking: Bool
    ) {
      enc.setRenderPipelineState(picking ? idPass : shading)
      enc.setDepthStencilState(depth)
      enc.setVertexBytes(&frame, length: MemoryLayout<CeramicFrame>.stride, index: 1)
      if !picking {
        enc.setFragmentBytes(&frame, length: MemoryLayout<CeramicFrame>.stride, index: 1)
        enc.setFragmentTexture(shadows, index: 0)
      }
      bind(.init(albedo: [0.903, 0.898, 0.878, 1]), to: enc)
      mountain?.draw(enc)
      if !picking { enc.setRenderPipelineState(pigment) }
      for (path, material) in zip(routes, materials) {
        bind(material, to: enc)
        path.draw(enc)
      }
      if !picking && state.wireframe {
        enc.setRenderPipelineState(shading)
        enc.setTriangleFillMode(.lines)
        enc.setDepthBias(-0.000008, slopeScale: -0.2, clamp: 0)
        bind(.init(albedo: [0.38, 0.40, 0.41, 1]), to: enc)
        mountain?.draw(enc)
        for path in routes {
          bind(.init(albedo: [0.21, 0.22, 0.23, 1], offset: state.offset, id: 1), to: enc)
          path.draw(enc)
        }
      }
      enc.endEncoding()
    }
    private func encodePick(
      _ cmd: MTLCommandBuffer, point: CGPoint, revision: Int, size: CGSize,
      frame: CeramicFrame, materials: [CeramicDraw]
    ) {
      let p = pass(depth: pickDepth, keep: false)
      p.colorAttachments[0].texture = pickColor
      p.colorAttachments[0].loadAction = .clear
      p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
      p.colorAttachments[0].storeAction = .store
      guard let out = device.makeBuffer(length: 256, options: .storageModeShared),
        let e = cmd.makeRenderCommandEncoder(descriptor: p)
      else { return }
      var f = frame
      f.pick = [
        2 * Float(point.x) - 1, 1 - 2 * Float(point.y), Float(size.width), Float(size.height),
      ]
      drawScene(e, frame: &f, materials: materials, picking: true)
      guard let blit = cmd.makeBlitCommandEncoder() else { return }
      blit.copy(
        from: pickColor, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
        sourceSize: .init(width: 1, height: 1, depth: 1), to: out, destinationOffset: 0,
        destinationBytesPerRow: 256, destinationBytesPerImage: 256)
      blit.endEncoding()
      let selection = state.selection
      cmd.addCompletedHandler { buf in
        guard buf.status == .completed else { return }
        let id = Int(out.contents().load(as: UInt8.self))
        if (1...3).contains(id) {
          Task { @MainActor in if selection.revision == revision { selection.select(id - 1) } }
        }
      }
    }

    func draw(in view: MTKView) {
      updateGeometry()
      let now = CACurrentMediaTime()
      state.camera.advance(Float(min(0.05, now - lastFrame)))
      lastFrame = now
      guard let cmd = queue.makeCommandBuffer(), let drawable = view.currentDrawable,
        let display = view.currentRenderPassDescriptor, let mountain
      else { return }
      let light = state.light.direction
      var f = CeramicFrame(
        camera: state.camera.matrix(
          aspect: Float(drawable.texture.width) / Float(drawable.texture.height)),
        sun: state.light.matrix, light: .init(light, state.light.shadow), pick: .zero)
      if lastLight != light,
        let e = cmd.makeRenderCommandEncoder(descriptor: pass(depth: shadows, keep: true))
      {
        e.setDepthBias(0.0002, slopeScale: 2.5, clamp: 0.004)
        e.setRenderPipelineState(shadowPass)
        e.setDepthStencilState(depth)
        e.setVertexBytes(&f, length: MemoryLayout<CeramicFrame>.stride, index: 1)
        mountain.draw(e)
        e.endEncoding()
        lastLight = light
      }
      let weights = state.selection.weights(now)
      let materials = state.selection.materials.enumerated().map { i, m in
        CeramicDraw(albedo: .init(m.albedo(weights[i]), 1), offset: state.offset, id: UInt32(i + 1))
      }
      if let e = cmd.makeRenderCommandEncoder(descriptor: display) {
        drawScene(e, frame: &f, materials: materials, picking: false)
      }
      if let tap {
        encodePick(
          cmd, point: tap.point, revision: tap.revision, size: view.drawableSize, frame: f,
          materials: materials)
        self.tap = nil
      }
      if state.inspecting {
        frameCount += 1
        if now - lastGPUProbe > 0.15 {
          lastGPUProbe = now
          cmd.addCompletedHandler { [weak self] command in
            let ms = (command.gpuEndTime - command.gpuStartTime) * 1000
            if ms.isFinite && ms > 0, let renderer = self {
              Task { @MainActor in
                renderer.gpuSum += ms
                renderer.gpuCount += 1
              }
            }
          }
        }
        if now - statsStart >= 0.75 {
          state.fps = Double(frameCount) / (now - statsStart)
          state.gpuMS = gpuCount > 0 ? gpuSum / Double(gpuCount) : nil
          statsStart = now
          frameCount = 0
          gpuSum = 0
          gpuCount = 0
        }
      } else {
        statsStart = now
        frameCount = 0
      }
      cmd.present(drawable)
      cmd.commit()
    }
  }
#endif
