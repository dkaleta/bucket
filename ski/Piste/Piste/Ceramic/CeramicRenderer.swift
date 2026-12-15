#if os(iOS) || os(macOS)
  @preconcurrency import MetalKit
  import SwiftUI
  import simd

  private struct CeramicFrame {
    var camera, sun: simd_float4x4
    var light, pick: SIMD4<Float>
    var elevationDatum, fadeEdges: Float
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
    private let depth, paintDepth: MTLDepthStencilState
    private let paintOrder: [Int]
    private let shadows: MTLTexture, pickColor: MTLTexture, pickDepth: MTLTexture
    private let survey: ResortSurface
    private let liftTitles: [Int: LiftTitle]
    private var terrain: TerrainMesh?
    private var mountain: BufferedMesh?, routes: [BufferedMesh?] = []
    private var guideAnchors: [[[SIMD3<Float>]]] = []
    private var townAnchor: SIMD3<Float>?
    private var badgeAnchors: [[SIMD3<Float>]] = []
    private var badgeSelection = -1
    private var badgeCamera: simd_float4x4?
    private var badgeViewport = CGSize.zero
    private var badgeArea = CGRect.zero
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
      guard let surveyURL = Bundle.main.url(forResource: state.resort.asset, withExtension: "json")
      else { throw CeramicError.resources }
      survey = try JSONDecoder().decode(ResortSurface.self, from: Data(contentsOf: surveyURL))
      liftTitles = state.resort == .kaltenbach ? LiftTitle.catalogue(survey) : [:]
      let features = survey.runs + survey.lifts
      guard survey.resolution > 1, survey.decimeters.count == survey.resolution * survey.resolution,
        survey.surfaceFade == nil || survey.surfaceFade?.count == survey.decimeters.count,
        !features.isEmpty, features.count < 255,
        features.allSatisfy({ !$0.lines.isEmpty || $0.location != nil }),
        state.resort != .kaltenbach
          || (liftTitles.count == survey.lifts.count
            && features.allSatisfy { $0.guide?.paths.isEmpty == false })
      else { throw CeramicError.resources }
      let connectors = survey.runs.indices.filter { features[$0].isConnector }
      paintOrder =
        connectors + survey.runs.indices.filter { !features[$0].isConnector }
        + Array(survey.runs.count..<features.count)
      state.pisteCount = survey.runs.count
      state.features = features
      state.selection.configure(
        resort: state.resort, runs: survey.runs, lifts: survey.lifts.count,
        initial: survey.runs.firstIndex { $0.number == state.resort.initialNumber } ?? 0)
      state.camera.surface = survey
      if state.resort == .kaltenbach,
        let id = survey.lifts.firstIndex(where: { $0.name == "Hochzillertal III" })
      {
        state.valleyLift = survey.runs.count + id
        state.camera.valley = survey.lifts[id].lines.first?.first
      }
      device = d
      queue = q
      let lib = try d.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
      func pipeline(
        _ vertex: String, _ fragment: String?, _ format: MTLPixelFormat, _ samples: Int = 1
      ) throws -> MTLRenderPipelineState {
        let p = MTLRenderPipelineDescriptor()
        p.label = vertex
        p.vertexFunction = lib.makeFunction(name: vertex)
        p.fragmentFunction = fragment.flatMap { lib.makeFunction(name: $0) }
        p.depthAttachmentPixelFormat = .depth32Float
        p.colorAttachments[0].pixelFormat = format
        p.rasterSampleCount = samples
        return try d.makeRenderPipelineState(descriptor: p)
      }
      shading = try pipeline(
        "ceramicSurface", "ceramicShade", view.colorPixelFormat, view.sampleCount)
      pigment = try pipeline(
        "ceramicSurface", "ceramicPigment", view.colorPixelFormat, view.sampleCount)
      shadowPass = try pipeline("ceramicLight", nil, .invalid)
      idPass = try pipeline("ceramicPick", "ceramicID", .r8Uint)
      let ds = MTLDepthStencilDescriptor()
      ds.depthCompareFunction = .lessEqual
      ds.isDepthWriteEnabled = true
      guard let test = d.makeDepthStencilState(descriptor: ds) else { throw CeramicError.resources }
      depth = test
      ds.isDepthWriteEnabled = false
      guard let paint = d.makeDepthStencilState(descriptor: ds) else {
        throw CeramicError.resources
      }
      paintDepth = paint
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
      let schematic = state.resort == .kaltenbach
      let width = schematic ? 0 : state.width
      guard n != requestedResolution || width != requestedWidth else { return }
      requestedResolution = n
      requestedWidth = width
      pending?.cancel()
      let survey = self.survey
      let cached = terrain?.resolution == n ? terrain : nil
      pending = Task { [weak self] in
        let job = Task.detached(priority: .userInitiated) {
          let ground = cached ?? TerrainMesh(n, surface: survey)
          // The guide owns both drawing and picking, including at the closest zoom.
          if schematic { return (ground, [MountainMeshData]()) }
          let paths = survey.runs.map {
            PisteGeometry(
              lines: $0.lines, width: $0.ribbonWidth(width), terrain: ground
            ).data
          }
          let dashes =
            cached == nil
            ? survey.lifts.map { MountainMeshData.liftDashes($0.lines, on: ground) } : []
          return (ground, paths + dashes)
        }
        let (ground, paths) = await job.value
        guard !Task.isCancelled, let self else { return }
        do {
          let newMountain = try cached == nil ? BufferedMesh(ground.data, on: device) : nil
          let newRoutes = try paths.map { mesh in
            mesh.indices.isEmpty ? nil : try BufferedMesh(mesh, on: self.device)
          }
          if let newMountain {
            mountain = newMountain
            terrain = ground
            if schematic {
              guideAnchors = state.features.map { feature in
                feature.mapLines.map { line in line.map { ground.sample(at: $0).point } }
              }
              townAnchor = state.camera.valley.map { ground.sample(at: $0).point }
            } else {
              badgeAnchors = state.features.map { feature in
                if let point = feature.location { return [ground.sample(at: point).point] }
                if let sites = feature.labelSites {
                  return sites.map { ground.sample(at: $0).point }
                }
                // Longest branch first. Try other pieces when a ridge hides its label.
                return feature.lines.prefix(4).flatMap { points in
                  [0.45, 0.73, 0.2].map { fraction in
                    ground.sample(at: points[Int(Double(points.count - 1) * fraction)]).point
                  }
                }
              }
            }
            badgeCamera = nil
            lastLight = .zero
          }
          routes =
            cached == nil ? newRoutes : newRoutes + Array(routes.dropFirst(survey.runs.count))
          state.ready = true
        } catch { state.failure = error.localizedDescription }
      }
    }

    private func updateBadges(
      camera: simd_float4x4, viewport: CGSize, area: CGRect, terrain: TerrainMesh
    ) {
      guard
        camera != badgeCamera || viewport != badgeViewport || area != badgeArea
          || badgeSelection != state.selection.id
      else { return }
      badgeSelection = state.selection.id
      badgeCamera = camera
      badgeViewport = viewport
      badgeArea = area
      let inverse = camera.inverse
      let radius = PisteBadge.diameter / 2
      var badges: [PisteBadge] = []
      let selected = state.selection.id
      func project(_ anchor: SIMD3<Float>, checkingVisibility: Bool) -> CGPoint? {
        let clip = camera * SIMD4<Float>(anchor, 1)
        guard clip.w > 0, clip.z > 0, clip.z < clip.w else { return nil }
        let ndc = clip / clip.w
        if checkingVisibility {
          // Trace toward the near plane so a label cannot show through a nearer ridge.
          let near = inverse * SIMD4<Float>(ndc.x, ndc.y, 0, 1)
          let end = SIMD3(near.x, near.y, near.z) / near.w
          guard terrain.isVisible(from: end, to: anchor) else { return nil }
        }
        return CGPoint(
          x: CGFloat(1 + ndc.x) * viewport.width / 2,
          y: CGFloat(1 - ndc.y) * viewport.height / 2)
      }

      if state.resort == .kaltenbach {
        state.guide = KaltenbachGuide(
          anchors: guideAnchors, features: state.features, pisteCount: state.pisteCount,
          selected: selected, viewport: viewport, area: area,
          metresPerPoint: state.camera.metresPerPoint(in: viewport),
          terrain: terrain
        ) { anchor in
          project(anchor, checkingVisibility: true)
        }
      }
      if let townAnchor {
        let point = project(townAnchor, checkingVisibility: true)
        state.town = point.flatMap {
          var stationArea = area
          // Outside the central control bar, the label can use the bottom margin.
          if abs($0.x - area.midX) > 235 { stationArea.size.height += 76 }
          return ValleyStation.Placement(anchor: $0, area: stationArea, guide: state.guide)
        }
      }

      if let guide = state.guide {
        let placed = guide.labels(
          area: area, town: state.town?.bounds, titles: liftTitles, previous: state.labels)
        if placed != state.labels { state.labels = placed }
        return
      }
      let overview = state.camera.metresPerPoint(in: viewport) > 12
      let overviewNumbers = state.resort.overviewNumbers
      let numbered = survey.runs.indices.filter {
        guard $0 != selected, let number = survey.runs[$0].number, !number.isEmpty else {
          return false
        }
        return !overview || overviewNumbers.contains(number)
      }
      for index in [selected] + numbered {
        let feature = state.features[index]
        func available(_ center: CGPoint) -> Bool {
          area.insetBy(dx: radius, dy: radius).contains(center)
            && !badges.contains(where: {
              let sameNumber = $0.number == feature.number
              return hypot($0.center.x - center.x, $0.center.y - center.y)
                < (sameNumber ? 150 : 2 * radius + 9)
            })
        }
        let site = badgeAnchors[index].lazy.compactMap { anchor -> CGPoint? in
          guard let center = project(anchor, checkingVisibility: false), available(center)
          else { return nil }
          return project(anchor, checkingVisibility: true)
        }.first
        if let center = site {
          badges.append(
            PisteBadge(id: index, feature: feature, pisteCount: state.pisteCount, center: center))
        }
      }
      if badges != state.labels.badges { state.labels.badges = badges }
    }

    func pick(at normalized: CGPoint) {
      let x = normalized.x * badgeViewport.width
      let y = normalized.y * badgeViewport.height
      let point = CGPoint(x: x, y: y)
      if let lift = state.labels.lift(at: point) {
        state.selection.select(lift)
      } else if let badge = state.labels.badges.lazy.filter(\.visible).min(by: {
        hypot($0.center.x - x, $0.center.y - y) < hypot($1.center.x - x, $1.center.y - y)
      }), hypot(badge.center.x - x, badge.center.y - y) <= PisteBadge.diameter / 2 {
        state.selection.select(badge.id)
      } else if state.labels.hut?.contains(point) == true {
        state.showingHut = true
      } else if let guide = state.guide {
        if let id = guide.pick(point) { state.selection.select(id) }
      } else {
        tap = (normalized, state.selection.beginPick())
      }
    }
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
      if !routes.isEmpty {
        if !picking { enc.setRenderPipelineState(pigment) }
        // Test every coat against the mountain. Overlapping paint never owns terrain depth.
        enc.setDepthStencilState(paintDepth)
        let selected = state.selection.id
        for i in paintOrder where i != selected {
          bind(materials[i], to: enc)
          routes[i]?.draw(enc)
        }
        bind(materials[selected], to: enc)
        routes[selected]?.draw(enc)
      }
      if !picking && state.wireframe {
        enc.setRenderPipelineState(shading)
        enc.setTriangleFillMode(.lines)
        enc.setDepthBias(-0.000008, slopeScale: -0.2, clamp: 0)
        bind(.init(albedo: [0.38, 0.40, 0.41, 1]), to: enc)
        mountain?.draw(enc)
        for path in routes {
          bind(.init(albedo: [0.21, 0.22, 0.23, 1], offset: state.offset, id: 1), to: enc)
          path?.draw(enc)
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
      let featureCount = state.features.count
      let selection = state.selection
      cmd.addCompletedHandler { buf in
        guard buf.status == .completed else { return }
        let id = Int(out.contents().load(as: UInt8.self))
        if id > 0 && id <= featureCount {
          Task { @MainActor in if selection.revision == revision { selection.select(id - 1) } }
        }
      }
    }

    func draw(in view: MTKView) {
      updateGeometry()
      let now = CACurrentMediaTime()
      state.camera.resize(view.bounds.size)
      state.camera.advance(Float(min(0.05, now - lastFrame)))
      lastFrame = now
      guard let cmd = queue.makeCommandBuffer(), let drawable = view.currentDrawable,
        let display = view.currentRenderPassDescriptor, let mountain
      else { return }
      let light = state.light.direction
      var f = CeramicFrame(
        camera: state.camera.matrix(
          aspect: Float(drawable.texture.width) / Float(drawable.texture.height)),
        sun: state.light.matrix, light: .init(light, state.light.shadow), pick: .zero,
        elevationDatum: survey.datumMeters, fadeEdges: survey.surfaceFade == nil ? 0 : 1)
      if let terrain {
        let top = view.safeAreaInsets.top + MapLabels.toolbarHeight
        let bottom = view.safeAreaInsets.bottom + 96
        let area = CGRect(
          x: 0, y: top, width: view.bounds.width, height: max(0, view.bounds.height - top - bottom))
        updateBadges(camera: f.camera, viewport: view.bounds.size, area: area, terrain: terrain)
      }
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
      let weights = routes.isEmpty ? [] : state.selection.weights(now)
      let materials = routes.indices.map { i in
        let ink = state.selection.materials[i].albedo(weights[i])
        return CeramicDraw(albedo: .init(ink, 1), offset: state.offset, id: UInt32(i + 1))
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
