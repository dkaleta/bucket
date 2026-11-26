#if os(iOS) || os(macOS)
  import SwiftUI
  import MetalKit

  struct CeramicStudy: View {
    let openMap: () -> Void
    @State private var state = CeramicStudyState()

    var body: some View {
      GeometryReader { geo in
        ZStack {
          Color(white: 0.96)
          CeramicCanvas(state: state).ignoresSafeArea()
          if let failure = state.failure {
            ContentUnavailableView(
              "Mountain unavailable", systemImage: "mountain.2", description: Text(failure))
          } else if !state.ready {
            ProgressView("Shaping the mountain")
          }
          VStack {
            HStack {
              Button(action: openMap) {
                Image(systemName: "map").frame(width: 40, height: 40).contentShape(Rectangle())
              }
              .accessibilityLabel("Open piste map")
              Text("Piste study").font(.system(.title2, design: .serif, weight: .medium))
              Spacer()
              Button {
                state.camera.reset()
              } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 40, height: 40)
                  .contentShape(Rectangle())
              }
              .accessibilityLabel("Reset mountain camera")
              Button {
                state.inspecting.toggle()
              } label: {
                Image(systemName: state.inspecting ? "xmark" : "slider.horizontal.3").frame(
                  width: 40, height: 40
                ).contentShape(Rectangle())
              }.accessibilityLabel(
                state.inspecting ? "Close mountain inspector" : "Mountain inspector")
            }
            if state.inspecting {
              HStack {
                Spacer()
                MountainInspector(state: state)
                  .frame(maxWidth: 355, maxHeight: min(425, geo.size.height * 0.50))
                  .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
              }
            }
            Spacer()
            HStack(spacing: 8) {
              Picker("Drag mode", selection: Bindable(state.camera).dragMode) {
                Text("Rotate").tag(MapDragMode.orbit)
                Text("Pan").tag(MapDragMode.pan)
              }.pickerStyle(.segmented).labelsHidden().frame(width: 145)
              Divider().frame(height: 20)
              Button {
                state.camera.magnify(1 / 1.25)
              } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 40, height: 38)
                  .contentShape(Rectangle())
              }.accessibilityLabel("Zoom out")
              Button {
                state.camera.magnify(1.25)
              } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 40, height: 38).contentShape(
                  Rectangle())
              }.accessibilityLabel("Zoom in")
            }.padding(.horizontal, 8).background(.regularMaterial, in: Capsule())
            Picker(
              "Selected piste",
              selection: Binding(get: { state.selection.id }, set: { state.selection.select($0) })
            ) {
              ForEach(0..<3) { i in Text("Piste \(i+1)").tag(i) }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 325)
              .padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
          }.buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 8)
        }
      }.tint(.gray).preferredColorScheme(.light)
    }
  }

  private struct MountainInspector: View {
    @Bindable var state: CeramicStudyState
    @State private var previewWidth: Float = 16

    func slider(
      _ name: String, _ value: Binding<Float>, _ range: ClosedRange<Float>, _ readout: String,
      edited: @escaping (Bool) -> Void = { _ in }
    ) -> some View {
      VStack(spacing: 2) {
        HStack {
          Text(name)
          Spacer()
          Text(readout).monospacedDigit().foregroundStyle(.secondary)
        }
        Slider(value: value, in: range, onEditingChanged: edited).accessibilityLabel(name)
      }
    }
    var body: some View {
      @Bindable var light = state.light
      @Bindable var camera = state.camera
      let selected = state.selection.id
      return ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          HStack {
            Text("Inspector").font(.headline)
            Spacer()
            Text(String(format: "%.0f FPS", state.fps))
            Text(state.gpuMS.map { String(format: "%.1f ms GPU", $0) } ?? "GPU —")
          }.monospacedDigit()
          Text("Terrain grid")
          Picker("Terrain grid", selection: $state.resolution) {
            ForEach([97, 169, 257], id: \.self) { Text("\($0)²").tag($0) }
          }.pickerStyle(.segmented).labelsHidden()
          slider("Piste width", $previewWidth, 7...30, String(format: "%.1f m", previewWidth)) {
            editing in
            if !editing { state.width = previewWidth }
          }
          slider(
            "Surface offset", $state.offset, 0...0.5, String(format: "%.0f cm", state.offset * 100))
          HStack {
            Text("Piste \(selected+1) material")
            Spacer()
            ColorPicker(
              "Idle",
              selection: Binding(
                get: { state.selection.materials[selected].idle },
                set: { state.selection.materials[selected].idle = $0 }), supportsOpacity: false)
            ColorPicker(
              "Active",
              selection: Binding(
                get: { state.selection.materials[selected].selected },
                set: { state.selection.materials[selected].selected = $0 }), supportsOpacity: false)
          }.fixedSize(horizontal: false, vertical: true)
          Divider()
          slider("Sun direction", $light.azimuth, -180...180, "\(Int(light.azimuth))°")
          slider("Sun elevation", $light.elevation, 16...75, "\(Int(light.elevation))°")
          slider("Shadow intensity", $light.shadow, 0...1, "\(Int(light.shadow*100))%")
          slider("Field of view", $camera.fov, 22...55, "\(Int(camera.fov))°")
          slider(
            "Inclination", $camera.inclination, CameraController.pitchRange,
            "\(Int(camera.inclination))°")
          Toggle("Wireframe", isOn: $state.wireframe)
          Divider()
          #if os(macOS)
            Text(
              "Drag to rotate and tilt. Shift-drag pans. Pinch, scroll the mouse wheel, or Command-drag to zoom."
            )
          #else
            Text("Drag to rotate and tilt. Drag with two fingers to pan, or pinch to zoom.")
          #endif
        }.font(.caption).padding(15)
      }.onAppear { previewWidth = state.width }
    }
  }

  #if os(iOS)
    private typealias CeramicRepresentable = UIViewRepresentable
  #else
    private typealias CeramicRepresentable = NSViewRepresentable
  #endif
  private struct CeramicCanvas: CeramicRepresentable {
    let state: CeramicStudyState
    final class Coordinator { var renderer: CeramicRenderer? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func build(_ context: Context) -> MountainView {
      let v = MountainView(frame: .zero, device: MTLCreateSystemDefaultDevice())
      v.camera = state.camera
      v.colorPixelFormat = .bgra8Unorm_srgb
      v.depthStencilPixelFormat = .depth32Float
      v.sampleCount = v.device?.supportsTextureSampleCount(4) == true ? 4 : 1
      v.clearColor = MTLClearColorMake(0.903, 0.898, 0.878, 1)
      v.preferredFramesPerSecond = 60
      do {
        let r = try CeramicRenderer(view: v, state: state)
        v.delegate = r
        context.coordinator.renderer = r
        v.onPick = { [weak r] point in r?.pick(at: point) }
      } catch { Task { @MainActor in state.failure = error.localizedDescription } }
      return v
    }
    #if os(iOS)
      func makeUIView(context: Context) -> MountainView { build(context) }
      func updateUIView(_ view: MountainView, context: Context) {}
    #else
      func makeNSView(context: Context) -> MountainView { build(context) }
      func updateNSView(_ view: MountainView, context: Context) {}
    #endif
  }

  #if os(iOS)
    private final class MountainView: MTKView, UIGestureRecognizerDelegate {
      weak var camera: CameraController?
      var onPick: ((CGPoint) -> Void)?
      override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        isMultipleTouchEnabled = true
        let drag = UIPanGestureRecognizer(target: self, action: #selector(singleDrag(_:)))
        drag.maximumNumberOfTouches = 1
        let pan = UIPanGestureRecognizer(target: self, action: #selector(twoFingerPan(_:)))
        pan.minimumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(pick(_:)))
        tap.require(toFail: drag)
        for gesture in [
          drag, pan, tap, UIPinchGestureRecognizer(target: self, action: #selector(zoom(_:))),
          UIRotationGestureRecognizer(target: self, action: #selector(rotateMap(_:))),
        ] {
          gesture.delegate = self
          addGestureRecognizer(gesture)
        }
      }
      required init(coder: NSCoder) { fatalError("Programmatic Metal view") }
      func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
      ) -> Bool {
        !(gestureRecognizer is UITapGestureRecognizer
          || otherGestureRecognizer is UITapGestureRecognizer)
      }
      @objc func pick(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        onPick?(.init(x: p.x / bounds.width, y: p.y / bounds.height))
      }
      @objc func singleDrag(_ g: UIPanGestureRecognizer) {
        if g.modifierFlags.contains(.command) {
          if g.state == .began { camera?.beginPan() }
          if g.state == .changed {
            camera?.magnify(Float(exp(-g.translation(in: self).y * 0.012)))
            g.setTranslation(.zero, in: self)
          }
        } else if g.modifierFlags.contains(.shift) || camera?.dragMode == .pan {
          twoFingerPan(g)
        } else {
          if g.state == .began { camera?.beginPan() }
          if g.state == .changed {
            camera?.orbit(g.translation(in: self), in: bounds.size)
            g.setTranslation(.zero, in: self)
          }
        }
      }
      @objc func twoFingerPan(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: camera?.beginPan()
        case .changed:
          camera?.pan(g.translation(in: self), size: bounds.size)
          g.setTranslation(.zero, in: self)
        case .ended: camera?.release(g.velocity(in: self), size: bounds.size)
        default: break
        }
      }
      @objc func zoom(_ g: UIPinchGestureRecognizer) {
        if g.state == .changed {
          camera?.magnify(Float(g.scale))
          g.scale = 1
        }
      }
      @objc func rotateMap(_ g: UIRotationGestureRecognizer) {
        if g.state == .changed {
          camera?.yaw -= Float(g.rotation)
          g.rotation = 0
        }
      }
    }
  #else
    private final class MountainView: MTKView {
      weak var camera: CameraController?
      var onPick: ((CGPoint) -> Void)?
      private var lastPoint = CGPoint.zero, dragged = false, previous = 0.0, speed = CGPoint.zero
      override var mouseDownCanMoveWindow: Bool { false }
      override func mouseDown(with e: NSEvent) {
        camera?.beginPan()
        lastPoint = e.locationInWindow
        dragged = false
        previous = e.timestamp
        speed = .zero
      }
      override func mouseDragged(with e: NSEvent) {
        let p = e.locationInWindow
        let d = CGPoint(x: p.x - lastPoint.x, y: lastPoint.y - p.y)
        guard dragged || hypot(d.x, d.y) > 3 else { return }
        dragged = true
        lastPoint = p
        let dt = max(0.008, e.timestamp - previous)
        previous = e.timestamp
        if e.modifierFlags.contains(.command) {
          camera?.magnify(Float(exp(-d.y * 0.012)))
          speed = .zero
        } else if !e.modifierFlags.contains(.shift) && camera?.dragMode == .orbit {
          camera?.orbit(d, in: bounds.size)
          speed = .zero
        } else {
          camera?.pan(d, size: bounds.size)
          speed = CGPoint(x: d.x / dt, y: d.y / dt)
        }
      }
      override func mouseUp(with e: NSEvent) {
        if dragged {
          if e.timestamp - previous < 0.1 { camera?.release(speed, size: bounds.size) }
        } else {
          let p = convert(e.locationInWindow, from: nil)
          onPick?(
            .init(
              x: p.x / bounds.width, y: isFlipped ? p.y / bounds.height : 1 - p.y / bounds.height))
        }
      }
      override func magnify(with e: NSEvent) { camera?.magnify(Float(1 + e.magnification)) }
      override func rotate(with e: NSEvent) { camera?.yaw += Float(e.rotation) * .pi / 180 }
      override func scrollWheel(with e: NSEvent) {
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
          camera?.magnify(Float(exp(e.scrollingDeltaY * 0.025)))
        } else {
          camera?.beginPan()
          camera?.pan(.init(x: e.scrollingDeltaX, y: e.scrollingDeltaY), size: bounds.size)
        }
      }
    }
  #endif
#endif
