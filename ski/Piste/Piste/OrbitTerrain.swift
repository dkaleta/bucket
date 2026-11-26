#if os(iOS) || os(macOS)
  import SwiftUI
  import SceneKit

  #if os(iOS)
    private typealias SceneColor = UIColor
  #else
    private typealias SceneColor = NSColor
  #endif

  @MainActor private final class PanoramaOrbitSurface: SCNView {
    private let eye = SCNNode()
    private let horizon = SCNPlane(width: 1, height: 1)
    private let skyline = SCNNode()
    private var atlas: AtlasScenery?
    private var installedCarriers = false
    private let terrain = SCNScene()
    override init(frame: CGRect, options: [String: Any]? = nil) {
      super.init(frame: frame, options: options)
      scene = terrain
      terrain.background.contents = SceneColor(red: 0.65, green: 0.72, blue: 0.81, alpha: 1)
      eye.camera = SCNCamera()
      eye.camera?.usesOrthographicProjection = true
      eye.camera?.zFar = 850
      terrain.rootNode.addChildNode(eye)
      pointOfView = eye
      if let url = Bundle.main.url(forResource: "PenkenSky", withExtension: "jpg") {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = url
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .clamp
        material.writesToDepthBuffer = false
        horizon.materials = [material]
        skyline.geometry = horizon
        skyline.renderingOrder = -100
        skyline.position.z = -780
        eye.addChildNode(skyline)
      }
      let sky = SCNNode()
      sky.light = SCNLight()
      sky.light?.type = .ambient
      sky.light?.intensity = 360
      sky.light?.color = SceneColor(red: 0.89, green: 0.93, blue: 1, alpha: 1)
      terrain.rootNode.addChildNode(sky)
      let sun = SCNNode()
      sun.light = SCNLight()
      sun.light?.type = .directional
      sun.light?.intensity = 780
      sun.light?.color = SceneColor(red: 1, green: 0.91, blue: 0.80, alpha: 1)
      sun.position = SCNVector3(-75, 105, 62)
      sun.look(at: SCNVector3Zero)
      terrain.rootNode.addChildNode(sun)
      antialiasingMode = .multisampling2X
      if let queue = commandQueue, let scenery = AtlasScenery(queue: queue) {
        atlas = scenery
        let foreground = SCNNode(geometry: scenery.layer)
        foreground.position.z = -600
        foreground.renderingOrder = -80
        eye.addChildNode(foreground)
        terrain.rootNode.addChildNode(scenery.occluder)
      } else if let url = Bundle.main.url(forResource: "PenkenPanorama", withExtension: "usdz"),
        let mesh = try? SCNScene(url: url, options: [.convertToYUp: true])
      {
        mesh.rootNode.enumerateChildNodes { node, _ in
          for material in node.geometry?.materials ?? [] {
            switch material.name {
            case "Baked_winter_light", "Snow_and_needles":
              material.lightingModel = .constant
              if material.name == "Snow_and_needles" {
                material.isDoubleSided = true
                // Alpha-tested boughs occlude each other correctly from every side.
                material.transparencyMode = .aOne
                material.blendMode = .replace
                material.writesToDepthBuffer = true
                material.shaderModifiers = [
                  .fragment: """
                  #pragma body
                  if (_output.color.a < 0.36) discard_fragment();
                  _output.color.a = 1.0;
                  """
                ]
              }
            default: break
            }
          }
        }
        for child in mesh.rootNode.childNodes { terrain.rootNode.addChildNode(child) }
      }
    }
    required init?(coder: NSCoder) { nil }

    private func installCarriers(_ map: PenkenGuide) {
      if let atlas { atlas.addPistes(map, to: terrain.rootNode) }
      let seat = SCNNode()
      func part(_ box: SCNBox, at p: SIMD3<Float>) {
        box.firstMaterial?.diffuse.contents = SceneColor.darkGray
        let node = SCNNode(geometry: box)
        node.simdPosition = p
        seat.addChildNode(node)
      }
      part(.init(width: 0.78, height: 0.11, length: 0.38, chamferRadius: 0.035), at: [0, -0.71, 0])
      part(
        .init(width: 0.78, height: 0.27, length: 0.06, chamferRadius: 0.02), at: [0, -0.55, -0.17])
      part(
        .init(width: 0.05, height: 0.58, length: 0.05, chamferRadius: 0.01), at: [0, -0.28, -0.16])
      let cabin = Bundle.main.url(forResource: "PenkenCabin", withExtension: "usdz")
        .flatMap { try? SCNScene(url: $0, options: [.convertToYUp: true]) }?.rootNode
      for lift in map.network.lifts {
        guard let path = map.art.lifts[lift.id], path.count > 1 else { continue }
        let count = lift.isGondola ? 5 : 4
        let seconds: Double = lift.name == "Penkenbahn" ? 42 : 32
        let delta = path[path.count - 1] - path[0]
        let normal = simd_normalize(SIMD3<Float>(delta.z, 0, -delta.x))
        for i in 0..<count {
          let holder = SCNNode()
          let model = lift.isGondola ? (cabin ?? seat).clone() : seat.clone()
          if lift.isGondola { model.simdScale = SIMD3(repeating: 0.22) }
          holder.addChildNode(model)
          terrain.rootNode.addChildNode(holder)
          let phase = 2 * Double(i) / Double(count)
          let travel = SCNAction.customAction(duration: seconds * 2) { node, elapsed in
            let t = (Double(elapsed) / seconds + phase).truncatingRemainder(dividingBy: 2)
            let f = (t < 1 ? t : 2 - t) * Double(path.count - 1)
            let j = min(path.count - 2, Int(f))
            node.simdPosition =
              path[j] + (path[j + 1] - path[j]) * Float(f - Double(j)) + normal
              * (t < 1 ? 0.48 : -0.48)
            node.simdEulerAngles.y = atan2(-delta.z, delta.x) + (t < 1 ? 0 : .pi)
          }
          holder.runAction(.repeatForever(travel))
        }
      }
      isPlaying = true
      installedCarriers = true
    }

    func update(_ map: PenkenGuide) {
      if !installedCarriers { installCarriers(map) }
      // Use the same orthographic frustum for the USD geometry and map labels.
      let w = map.width
      let h = w * Float(max(1, map.size.height) / max(1, map.size.width))
      eye.camera?.projectionDirection = .vertical
      eye.camera?.orthographicScale = Double(h / 2)
      var transform = matrix_identity_float4x4
      transform.columns.0 = SIMD4(map.right, 0)
      transform.columns.1 = SIMD4(map.up, 0)
      transform.columns.2 = SIMD4(map.bearing, 0)
      transform.columns.3 = SIMD4(map.target + map.bearing * 350, 1)
      eye.simdTransform = transform
      #if os(iOS)
        atlas?.update(map, pixelRatio: contentScaleFactor)
      #else
        atlas?.update(map, pixelRatio: window?.backingScaleFactor ?? 2)
      #endif
      // Place the skyline behind the relief. Its angular position follows the
      // orbit and its size follows the zoom just like a distant mountain range.
      horizon.width = CGFloat(w)
      horizon.height = CGFloat(h)
      let away = SIMD3<Float>(-sin(map.yaw), 0, -cos(map.yaw))
      let ridge = map.art.camera.target + away * 80 - SIMD3<Float>(0, 18, 0)
      let centerY = simd_dot(ridge - map.target, map.up)
      let centerX = simd_dot(map.art.camera.target - map.target, map.right)
      let panoramaWidth: Float = 178 * 5 / 6
      let u = 0.6 - map.yaw / (2 * .pi) - (centerX + w / 2) / panoramaWidth
      let v = 0.5 + (centerY - h / 2) / 59.34
      horizon.firstMaterial?.diffuse.contentsTransform = SCNMatrix4(
        simd_float4x4(
          columns: (
            SIMD4(w / panoramaWidth, 0, 0, 0), SIMD4(0, h / 59.34, 0, 0),
            SIMD4(0, 0, 1, 0), SIMD4(u, v, 0, 1)
          )))
    }
  }

  #if os(iOS)
    struct OrbitTerrain: UIViewRepresentable {
      let guide: PenkenGuide
      func makeUIView(context: Context) -> SCNView { PanoramaOrbitSurface(frame: .zero) }
      func updateUIView(_ view: SCNView, context: Context) {
        (view as? PanoramaOrbitSurface)?.update(guide)
      }
    }
  #else
    struct OrbitTerrain: NSViewRepresentable {
      let guide: PenkenGuide
      func makeNSView(context: Context) -> SCNView { PanoramaOrbitSurface(frame: .zero) }
      func updateNSView(_ view: SCNView, context: Context) {
        (view as? PanoramaOrbitSurface)?.update(guide)
      }
    }
  #endif
#endif
