#if os(iOS) || os(macOS)
  import Metal
  import simd

  struct SplatCamera: Equatable {
    var right, up, target, viewport: SIMD4<Float>
    // Zero selects the map's orthographic projection. A positive distance places
    // a perspective eye this far along the viewing axis from the orbit target.
    var projection: SIMD4<Float> = .zero
  }

  @MainActor final class SplatRenderer {
    private let queue: MTLCommandQueue
    private let points, keys, counts, order, indirect: MTLBuffer
    private let count, bins, scatter: MTLComputePipelineState
    private let pipeline: MTLRenderPipelineState
    let pointCount: Int

    init?(
      queue: MTLCommandQueue, data: Data, start: Int = 0, pointCount: Int, format: MTLPixelFormat
    ) {
      self.queue = queue
      self.pointCount = pointCount
      let device = queue.device
      guard (1...3_000_000).contains(pointCount),
        let shader = Bundle.main.url(forResource: "AtlasSplat", withExtension: "msl"),
        let source = try? String(contentsOf: shader, encoding: .utf8)
      else { return nil }
      let bytes = pointCount * 24
      guard data.count == start + bytes,
        let buffer = data.withUnsafeBytes({ raw in
          device.makeBuffer(
            bytes: raw.baseAddress!.advanced(by: start), length: bytes, options: .storageModeShared)
        }),
        let keyBuffer = device.makeBuffer(length: pointCount * 4, options: .storageModePrivate),
        let sorted = device.makeBuffer(length: pointCount * 4, options: .storageModePrivate),
        let buckets = device.makeBuffer(length: 8192 * 4, options: .storageModePrivate),
        let draw = device.makeBuffer(length: 16, options: .storageModePrivate)
      else { return nil }
      points = buffer
      keys = keyBuffer
      order = sorted
      counts = buckets
      indirect = draw
      do {
        let library = try device.makeLibrary(source: source, options: nil)
        func compute(_ name: String) throws -> MTLComputePipelineState {
          try device.makeComputePipelineState(function: library.makeFunction(name: name)!)
        }
        count = try compute("countSplats")
        bins = try compute("offsets")
        scatter = try compute("sortSplats")
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "atlasVertex")
        desc.fragmentFunction = library.makeFunction(name: "atlasFragment")
        let color = desc.colorAttachments[0]!
        color.pixelFormat = format
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
      } catch {
        NSLog("Atlas scenery pipeline failed: %@", error.localizedDescription)
        return nil
      }

    }

    @discardableResult
    func render(
      _ input: SplatCamera, pass: MTLRenderPassDescriptor, present drawable: MTLDrawable? = nil
    ) -> Bool {
      var camera = input
      guard let command = queue.makeCommandBuffer(),
        let clear = command.makeBlitCommandEncoder()
      else { return false }
      clear.fill(buffer: counts, range: 0..<counts.length, value: 0)
      clear.endEncoding()
      guard let work = command.makeComputeCommandEncoder() else { return false }
      let threads = MTLSize(width: pointCount, height: 1, depth: 1)
      let group = MTLSize(width: 128, height: 1, depth: 1)
      work.setComputePipelineState(count)
      work.setBuffer(points, offset: 0, index: 0)
      work.setBytes(&camera, length: MemoryLayout<SplatCamera>.stride, index: 1)
      work.setBuffer(keys, offset: 0, index: 2)
      work.setBuffer(counts, offset: 0, index: 3)
      work.dispatchThreads(threads, threadsPerThreadgroup: group)
      work.memoryBarrier(scope: .buffers)
      work.setComputePipelineState(bins)
      work.setBuffer(counts, offset: 0, index: 0)
      work.setBuffer(indirect, offset: 0, index: 1)
      let one = MTLSize(width: 1, height: 1, depth: 1)
      work.dispatchThreads(one, threadsPerThreadgroup: one)
      work.memoryBarrier(scope: .buffers)
      work.setComputePipelineState(scatter)
      work.setBuffer(keys, offset: 0, index: 0)
      work.setBuffer(counts, offset: 0, index: 1)
      work.setBuffer(order, offset: 0, index: 2)
      work.setBytes(&camera, length: MemoryLayout<SplatCamera>.stride, index: 3)
      work.dispatchThreads(threads, threadsPerThreadgroup: group)
      work.endEncoding()
      guard let render = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
      render.setRenderPipelineState(pipeline)
      render.setVertexBuffer(points, offset: 0, index: 0)
      render.setVertexBuffer(order, offset: 0, index: 1)
      render.setVertexBytes(&camera, length: MemoryLayout<SplatCamera>.stride, index: 2)
      render.drawPrimitives(type: .triangleStrip, indirectBuffer: indirect, indirectBufferOffset: 0)
      render.endEncoding()
      if let drawable { command.present(drawable) }
      command.commit()
      return true
    }
  }
#endif
