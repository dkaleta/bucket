#if os(iOS) || os(macOS)
  import SwiftUI
  import MetalKit

  enum TerrainMode: Int, CaseIterable {
    case flat, relief, depth, wire
    var title: String { ["Flat", "Relief", "Depth", "Wireframe"][rawValue] }
  }

  @MainActor @Observable final class TerrainControls {
    var mode: TerrainMode = .relief
    @ObservationIgnored var wake: (() -> Void)?
    var debug = false { didSet { wake?() } }
    var strength: Float = 1
    @ObservationIgnored var baseInclination: Float = 45
    var inclination: Float = 45
    var resolution = 129
    var fps: Double = 0
    var gpuMS: Double?
    var textureWidth = 0
    var failure: String?
    @ObservationIgnored var pan = SIMD2<Float>.zero
    @ObservationIgnored private var destination = SIMD2<Float>.zero
    @ObservationIgnored private var velocity = SIMD2<Float>.zero
    @ObservationIgnored var zoom: Float = 1
    @ObservationIgnored private var targetZoom: Float = 1
    @ObservationIgnored var yaw: Float = 0
    @ObservationIgnored private var orbit: Float = 0

    func plateSize(_ w: Float, _ h: Float) -> Float { min(w * 1.16, h * 1.34) }
    func beginPan() { velocity = .zero }
    func move(_ delta: CGSize, in size: CGSize) {
      let scale = max(1, plateSize(Float(size.width), Float(size.height)) * zoom)
      wake?()
      destination += SIMD2(Float(delta.width), Float(delta.height)) / scale
      constrain()
    }
    func release(_ speed: CGPoint, in size: CGSize) {
      let scale = max(1, plateSize(Float(size.width), Float(size.height)) * zoom)
      wake?()
      velocity = simd_clamp(
        SIMD2(Float(speed.x), Float(speed.y)) / scale, SIMD2(repeating: -1.1), SIMD2(repeating: 1.1)
      )
    }
    private func constrain() {
      let bound = SIMD2<Float>(repeating: 0.14 + 0.10 * (targetZoom - 1))
      let actual = simd_clamp(destination, -bound, bound)
      if actual.x != destination.x { velocity.x = 0 }
      if actual.y != destination.y { velocity.y = 0 }
      destination = actual
    }
    func magnify(_ factor: CGFloat) {
      wake?()
      targetZoom = min(2.5, max(0.9, targetZoom * Float(factor)))
      constrain()
    }
    func turn(_ degrees: Float) {
      wake?()
      orbit = min(5, max(-5, orbit + degrees))
    }
    func advance(_ dt: Float) -> Bool {
      destination += velocity * dt
      velocity *= exp(-5.2 * dt)
      if simd_length_squared(velocity) < 0.0000001 { velocity = .zero }
      constrain()
      let a = 1 - exp(-19 * dt)
      pan += (destination - pan) * a
      zoom += (targetZoom - zoom) * a
      let angle = min(5, max(-5, orbit + pan.x * 18))
      yaw += (angle - yaw) * a
      return velocity != .zero || simd_length_squared(destination - pan) > 1e-10
        || abs(targetZoom - zoom) > 0.00001 || abs(angle - yaw) > 0.001
    }
    func reset() {
      wake?()
      pan = .zero
      destination = .zero
      velocity = .zero
      zoom = 1
      targetZoom = 1
      orbit = 0
      yaw = 0
      inclination = baseInclination
    }
  }

  struct TerrainStudy: View {
    let openMap: () -> Void
    @State private var controls = TerrainControls()
    var body: some View {
      @Bindable var c = controls
      ZStack(alignment: .bottom) {
        TerrainCanvas(controls: controls).ignoresSafeArea()
        if let failure = controls.failure {
          ContentUnavailableView(
            "Terrain unavailable", systemImage: "mountain.2", description: Text(failure))
        }
        VStack(spacing: 12) {
          if controls.debug {
            HStack {
              Text("Terrain inspector").font(.headline)
              Spacer()
              Text(String(format: "%.0f FPS", controls.fps))
              Text(controls.gpuMS.map { String(format: "%.1f ms GPU", $0) } ?? "GPU —")
            }.font(.caption.monospacedDigit())
            Picker("Rendering", selection: $c.mode) {
              ForEach(TerrainMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            HStack {
              Text("Parallax").frame(width: 78, alignment: .leading)
              Slider(value: $c.strength, in: 0...1).accessibilityLabel("Parallax")
              Text(controls.strength, format: .percent.precision(.fractionLength(0))).frame(
                width: 48, alignment: .trailing)
            }
            HStack {
              Text("Inclination").frame(width: 78, alignment: .leading)
              Slider(
                value: $c.inclination,
                in: (controls.baseInclination - 5)...(controls.baseInclination + 5)
              ).accessibilityLabel("Inclination")
              Text(String(format: "%.1f°", controls.inclination)).frame(
                width: 48, alignment: .trailing)
            }
            HStack {
              Text("Mesh grid")
              Spacer()
              Picker("Geometry sampling", selection: $c.resolution) {
                ForEach([65, 129, 257, 513], id: \.self) { Text("\($0)²").tag($0) }
              }.pickerStyle(.segmented).frame(maxWidth: 250)
            }
            HStack {
              Text("Color texture")
              Spacer()
              Text("\(controls.textureWidth) × \(controls.textureWidth)")
                .accessibilityIdentifier("terrain-texture-dimensions")
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
          }
          HStack(spacing: 16) {
            Button(action: openMap) { Image(systemName: "map") }.accessibilityLabel(
              "Open piste map")
            Spacer()
            Button {
              controls.debug.toggle()
            } label: {
              Label(
                controls.debug ? "Close inspector" : "Terrain inspector",
                systemImage: "slider.horizontal.3"
              ).fixedSize()
            }
            Spacer()
            Button {
              controls.reset()
            } label: {
              Image(systemName: "arrow.counterclockwise")
            }
            .accessibilityLabel("Reset terrain camera")
          }.buttonStyle(.plain).frame(minHeight: 34)
        }
        .font(.subheadline.monospacedDigit()).padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: controls.debug ? 420 : 312)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 12).padding(.bottom, 8)
      }
    }
  }

  #if os(iOS)
    private typealias PlateRepresentable = UIViewRepresentable
  #else
    private typealias PlateRepresentable = NSViewRepresentable
  #endif

  private struct TerrainCanvas: PlateRepresentable {
    let controls: TerrainControls
    final class Coordinator { var renderer: TerrainPlateRenderer? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    private func build(_ context: Context) -> PlateView {
      let view = PlateView(frame: .zero, device: MTLCreateSystemDefaultDevice())
      view.controls = controls
      controls.wake = { [weak view] in view?.isPaused = false }
      view.colorPixelFormat = .bgra8Unorm_srgb
      view.depthStencilPixelFormat = .depth32Float
      view.preferredFramesPerSecond = 60
      do {
        let renderer = try TerrainPlateRenderer(view: view, controls: controls)
        context.coordinator.renderer = renderer
        view.delegate = renderer
      } catch {
        view.isPaused = true
        Task { @MainActor in controls.failure = error.localizedDescription }
      }
      return view
    }
    #if os(iOS)
      func makeUIView(context: Context) -> PlateView { build(context) }
      func updateUIView(_ uiView: PlateView, context: Context) {}
    #else
      func makeNSView(context: Context) -> PlateView { build(context) }
      func updateNSView(_ nsView: PlateView, context: Context) {}
    #endif
  }

  #if os(iOS)
    private final class PlateView: MTKView, UIGestureRecognizerDelegate {
      weak var controls: TerrainControls?
      override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        isMultipleTouchEnabled = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        let turn = UIRotationGestureRecognizer(target: self, action: #selector(turn(_:)))
        for g in [pan, pinch, turn] {
          g.delegate = self
          addGestureRecognizer(g)
        }
      }
      required init(coder: NSCoder) { fatalError("Programmatic Metal view") }
      @objc private func pan(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: controls?.beginPan()
        case .changed:
          let d = g.translation(in: self)
          controls?.move(CGSize(width: d.x, height: d.y), in: bounds.size)
          g.setTranslation(.zero, in: self)
        case .ended: controls?.release(g.velocity(in: self), in: bounds.size)
        default: break
        }
      }
      @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .changed {
          controls?.magnify(g.scale)
          g.scale = 1
        }
      }
      @objc private func turn(_ g: UIRotationGestureRecognizer) {
        if g.state == .changed {
          controls?.turn(Float(-g.rotation * 180 / .pi))
          g.rotation = 0
        }
      }
      func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
      ) -> Bool { true }
    }
  #else
    private final class PlateView: MTKView {
      weak var controls: TerrainControls?
      private var speed = CGPoint.zero
      private var last: TimeInterval = 0
      override func mouseDown(with event: NSEvent) {
        controls?.beginPan()
        speed = .zero
        last = event.timestamp
      }
      override func mouseDragged(with event: NSEvent) {
        let dt = max(0.008, event.timestamp - last)
        last = event.timestamp
        if event.modifierFlags.contains(.command) {
          controls?.magnify(exp(-event.deltaY * 0.012))
          speed = .zero
        } else if event.modifierFlags.contains(.shift) {
          controls?.turn(Float(event.deltaX) * 0.08)
          speed = .zero
        } else {
          controls?.move(CGSize(width: event.deltaX, height: event.deltaY), in: bounds.size)
          speed = CGPoint(x: event.deltaX / dt, y: event.deltaY / dt)
        }
      }
      override func mouseUp(with event: NSEvent) {
        if event.timestamp - last < 0.10 { controls?.release(speed, in: bounds.size) }
      }
      override func magnify(with event: NSEvent) { controls?.magnify(1 + event.magnification) }
      override func rotate(with event: NSEvent) { controls?.turn(Float(event.rotation)) }
      override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
          controls?.magnify(exp(event.scrollingDeltaY * 0.025))
        } else {
          controls?.beginPan()
          controls?.move(
            CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY), in: bounds.size)
        }
      }
    }
  #endif
#endif
