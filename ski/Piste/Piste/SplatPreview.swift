#if os(iOS) || os(macOS)
  import MetalKit
  import SwiftUI
  import simd

  // The file includes the surrounding landscape. Orbit the chalet's facade so
  // the starting camera is near the source view instead of at the cloud bounds.
  private struct ChaletCamera: Equatable {
    var target = SIMD3<Float>(-12.5, 3.75, -18.3)
    var yaw: Float = 0.599
    var pitch: Float = 0.025
    var distance: Float = 22.5

    var right: SIMD3<Float> { [cos(yaw), 0, -sin(yaw)] }
    var up: SIMD3<Float> { [-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch)] }
    func focal(_ width: Float, _ height: Float) -> Float {
      min(1.32 * width, 1.72 * height)
    }
  }

  @MainActor @Observable private final class ChaletOrbit: MapNavigation {
    var camera = ChaletCamera()
    var size = CGSize.zero

    func drag(dx: CGFloat, dy: CGFloat, height: CGFloat) {
      camera.yaw -= Float(dx) * 0.005
      camera.pitch = max(0, min(1.48, camera.pitch + Float(dy) * 0.005))
    }
    func pan(dx: CGFloat, dy: CGFloat, height: CGFloat) {
      let units = camera.distance / max(1, camera.focal(Float(size.width), Float(size.height)))
      camera.target += (-Float(dx) * camera.right + Float(dy) * camera.up) * units
    }
    func zoom(verticalDelta: CGFloat) { zoom(by: exp(verticalDelta * 0.012)) }
    func zoom(by factor: CGFloat) {
      camera.distance = min(120, max(1, camera.distance / Float(max(factor, 0.01))))
    }
  }

  struct SplatPreview: View {
    let openMap: () -> Void
    @State private var orbit = ChaletOrbit()
    @State private var unavailable = false

    var body: some View {
      VStack(spacing: 0) {
        HStack {
          Button(action: openMap) { Label("Piste map", systemImage: "map") }
          Spacer()
          Text("splats-1.ply").font(.headline)
          Spacer()
          Button {
            orbit.camera = ChaletCamera()
          } label: {
            Image(systemName: "arrow.counterclockwise").frame(width: 40, height: 38)
          }
          .accessibilityLabel("Reset chalet view")
          .help("Reset chalet view")
        }
        .buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 4)
        Divider()
        ZStack {
          SplatCanvas(camera: orbit.camera, unavailable: $unavailable)
          MapGestures(map: orbit)
          if unavailable {
            ContentUnavailableView(
              "Chalet preview unavailable", systemImage: "cube",
              description: Text("The app could not load the splats on this device."))
          }
        }
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: {
          orbit.size = $0
        }
      }
    }
  }

  #if os(iOS)
    private typealias PreviewRepresentable = UIViewRepresentable
  #else
    private typealias PreviewRepresentable = NSViewRepresentable
  #endif

  private struct SplatCanvas: PreviewRepresentable {
    let camera: ChaletCamera
    @Binding var unavailable: Bool

    @MainActor final class Coordinator: NSObject, MTKViewDelegate {
      var renderer: SplatRenderer?
      var camera = ChaletCamera()

      func draw(in view: MTKView) {
        guard let renderer, let pass = view.currentRenderPassDescriptor,
          let drawable = view.currentDrawable
        else { return }
        let w = Float(drawable.texture.width)
        let h = Float(drawable.texture.height)
        let projection = SplatCamera(
          right: SIMD4(camera.right, 0), up: SIMD4(camera.up, 0),
          target: SIMD4(camera.target, 0),
          viewport: [w, h, camera.focal(w, h), Float(renderer.pointCount)],
          projection: [camera.distance, 0, 0, 0])
        renderer.render(projection, pass: pass, present: drawable)
      }
      func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { invalidate(view) }
      func invalidate(_ view: MTKView) {
        #if os(iOS)
          view.setNeedsDisplay()
        #else
          view.needsDisplay = true
        #endif
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeCanvas(_ context: Context) -> MTKView {
      let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
      view.isPaused = true
      view.enableSetNeedsDisplay = true
      view.colorPixelFormat = .bgra8Unorm_srgb
      view.clearColor = MTLClearColorMake(0.40, 0.58, 0.83, 1)
      view.delegate = context.coordinator
      if let queue = view.device?.makeCommandQueue(),
        let url = Bundle.main.url(forResource: "splats-1", withExtension: "gaussians"),
        let data = try? Data(contentsOf: url, options: .mappedIfSafe)
      {
        context.coordinator.renderer = SplatRenderer(
          queue: queue, data: data,
          pointCount: data.count / 24, format: view.colorPixelFormat)
      }
      if context.coordinator.renderer == nil {
        Task { @MainActor in unavailable = true }
      }
      return view
    }

    func updateCanvas(_ view: MTKView, _ context: Context) {
      context.coordinator.camera = camera
      context.coordinator.invalidate(view)
    }

    #if os(iOS)
      func makeUIView(context: Context) -> MTKView { makeCanvas(context) }
      func updateUIView(_ view: MTKView, context: Context) { updateCanvas(view, context) }
    #else
      func makeNSView(context: Context) -> MTKView { makeCanvas(context) }
      func updateNSView(_ view: MTKView, context: Context) { updateCanvas(view, context) }
    #endif
  }
#endif
