#if os(iOS) || os(macOS)
  import SwiftUI
  import MetalKit

  struct CeramicStudy: View {
    let openMap: () -> Void
    @SceneStorage("ceramic.resort") private var resort = CeramicResort.mayrhofen

    var body: some View {
      ResortMap(openMap: openMap, resort: $resort).id(resort)
    }
  }

  private struct ResortMap: View {
    let openMap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var resort: CeramicResort
    @State private var state: CeramicStudyState

    init(openMap: @escaping () -> Void, resort: Binding<CeramicResort>) {
      self.openMap = openMap
      _resort = resort
      _state = State(initialValue: CeramicStudyState(resort: resort.wrappedValue))
    }

    var body: some View {
      GeometryReader { geo in
        ZStack {
          Color(white: 0.96)
          CeramicCanvas(state: state)
            .overlay {
              if let guide = state.guide {
                // Commit the paths and their pins in the same frame, even on a fast pan.
                ZStack {
                  GuideLines(guide: guide, selection: state.selection, width: state.width)
                    .allowsHitTesting(false).accessibilityHidden(true)
                  ForEach(state.labels.lifts) { label in
                    LiftNameplate(label: label, selection: state.selection)
                  }
                  badges
                  if let hut = state.labels.hut {
                    HutMarker(offset: hut.offset, compact: hut.compact) { state.showingHut = true }
                      .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.2), value: hut.direction
                      )
                      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: hut.compact)
                      .position(hut.anchor)
                  }
                  if let town = state.town, let lift = state.valleyLift {
                    // Only ease a change of side. The dot tracks the lift exactly.
                    ValleyStation(offset: town.offset) { state.visit(lift) }
                      .animation(.easeInOut(duration: 0.2), value: town.side)
                      .position(town.anchor)
                  }
                }.drawingGroup()
              } else {
                badges
              }
            }
            .ignoresSafeArea()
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
              VStack(alignment: .leading, spacing: 3) {
                Menu {
                  Picker("Ski area", selection: $resort) {
                    ForEach(CeramicResort.allCases, id: \.self) { area in
                      Text(verbatim: area.name).tag(area)
                    }
                  }
                } label: {
                  HStack(spacing: 5) {
                    Text(verbatim: state.resort.header)
                      .font(.system(.title2, design: .serif, weight: .medium))
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                  }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(.primary)
                .accessibilityLabel("Choose ski area").accessibilityValue(state.resort.name)
                HStack(spacing: 5) {
                  if state.resort == .kaltenbach {
                    HStack(spacing: 0) {
                      Circle().frame(width: 5, height: 5)
                      Rectangle().frame(width: 12, height: 1.5)
                      Circle().frame(width: 5, height: 5)
                    }.foregroundStyle(GuideLines.cable)
                  } else {
                    Path { line in
                      line.move(to: CGPoint(x: 0, y: 1))
                      line.addLine(to: CGPoint(x: 22, y: 1))
                    }.stroke(style: StrokeStyle(lineWidth: 2, dash: [4, 3])).frame(
                      width: 22, height: 2)
                  }
                  Text("Ski lift").font(.caption)
                }.foregroundStyle(.secondary)
              }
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
            if state.ready {
              Button {
                state.browsing = true
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: "list.bullet")
                  Text(state.features[state.selection.id].title).lineLimit(1)
                  if state.features[state.selection.id].location != nil {
                    Text("Area only").font(.caption).foregroundStyle(.secondary)
                  }
                  Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }.font(.subheadline.weight(.medium))
                  .padding(.horizontal, 14).padding(.vertical, 9)
                  .background(.regularMaterial, in: Capsule())
              }.accessibilityLabel("Browse pistes and lifts")
                .accessibilityValue(state.features[state.selection.id].title)
            }
          }.buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 8)
        }
        .sheet(isPresented: Bindable(state).showingHut) {
          KristallhuetteView()
            #if os(macOS)
              .frame(
                width: min(440, max(320, geo.size.width - 24)),
                height: min(700, max(300, geo.size.height - 30))
              )
              .presentationSizing(.fitted)
            #endif
        }
      }.tint(.gray).preferredColorScheme(.light)
        .sheet(isPresented: Bindable(state).browsing) { ResortDirectory(state: state) }
    }

    private var badges: some View {
      ZStack(alignment: .topLeading) {
        Color.clear
        ForEach(state.labels.badges) { badge in
          let selected = badge.id == state.selection.id
          let material = state.selection.materials[badge.id]
          Group {
            if badge.number == "lift" {
              Image(systemName: "cablecar.fill")
            } else if badge.number == "flag" {
              Image(systemName: "flag.fill")
            } else if state.resort == .kaltenbach {
              Text(verbatim: badge.number)
                .lineLimit(1).minimumScaleFactor(0.65)
                .padding(.horizontal, 2)
            } else {
              Text(verbatim: badge.number)
            }
          }
          .font(.system(size: 13, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(material.badgeInk(active: selected))
          .frame(width: PisteBadge.diameter, height: PisteBadge.diameter)
          .background(
            selected ? material.selected : material.idle,
            in: Circle()
          )
          .overlay {
            Circle().strokeBorder(.white, lineWidth: 1.5)
            if selected && state.resort == .kaltenbach {
              Circle().stroke(material.selected, lineWidth: 2).padding(-1)
            }
          }
          .shadow(color: .black.opacity(0.16), radius: 1.5, y: 1)
          // Follow the curve immediately. Only visibility is animated.
          .animation(.easeInOut(duration: 0.14)) { view in
            view.opacity(badge.visible ? 1 : 0)
          }
          .position(badge.center)
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  private struct ResortDirectory: View {
    let state: CeramicStudyState
    @State private var lifts = false
    @State private var search = ""
    private var sectors: [String] {
      state.features.reduce(into: []) { seen, feature in
        if !seen.contains(feature.sector) { seen.append(feature.sector) }
      }
    }

    var body: some View {
      NavigationStack {
        VStack(spacing: 8) {
          Picker("Features", selection: $lifts) {
            Text("Pistes").tag(false)
            Text("Lifts").tag(true)
          }.pickerStyle(.segmented)
          TextField("Search by number, name or mountain", text: $search).autocorrectionDisabled()
            .textFieldStyle(
              .roundedBorder)
        }.padding(.horizontal)
        List {
          ForEach(sectors, id: \.self) { sector in
            let matches = state.features.indices.filter { i in
              let feature = state.features[i]
              return (i >= state.pisteCount) == lifts && feature.sector == sector
                && (search.isEmpty
                  || (feature.title + " " + sector).localizedStandardContains(search))
            }
            if !matches.isEmpty {
              Section {
                if search.isEmpty {
                  Button("Show mountain on map") { state.visit(sector) }
                    .accessibilityLabel("Show " + sector + " on map")
                }
                ForEach(matches, id: \.self) { i in
                  Button {
                    state.visit(i)
                  } label: {
                    HStack {
                      if let difficulty = state.features[i].difficulty {
                        Circle().fill(state.selection.materials[i].idle)
                          .frame(width: 9, height: 9)
                          .accessibilityLabel(difficulty.label)
                      }
                      Text(state.features[i].title)
                      Spacer()
                      if state.features[i].location != nil {
                        Text("Area only").font(.caption).foregroundStyle(.secondary)
                      }
                      if i == state.selection.id { Image(systemName: "checkmark") }
                    }.contentShape(Rectangle())
                  }.buttonStyle(.plain).accessibilityIdentifier("resort-feature-\(i)")
                }
              } header: {
                Text(sector)
              }
            }
          }
        }.navigationTitle(state.resort.name)
          .toolbar {
            ToolbarItem(placement: .confirmationAction) {
              Button("Done") { state.browsing = false }
            }
          }
      }
      #if os(macOS)
        .frame(minWidth: 360, minHeight: 430)
      #endif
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
          HStack(spacing: 12) {
            ForEach(PisteDifficulty.allCases, id: \.self) { grade in
              HStack(spacing: 4) {
                Circle().fill(grade.material(for: state.resort).idle).frame(width: 9, height: 9)
                Text(grade.label)
              }
            }
          }
          Text("Terrain grid")
          Picker("Terrain grid", selection: $state.resolution) {
            ForEach([169, 321, 513], id: \.self) { Text("\($0)²").tag($0) }
          }.pickerStyle(.segmented).labelsHidden()
          let schematic = state.resort == .kaltenbach
          let widthLabel =
            schematic
            ? String(format: "%.0f%%", (previewWidth / 24).squareRoot() * 100)
            : String(format: "%.1f m", previewWidth)
          slider("Piste width", $previewWidth, 14...80, widthLabel) { editing in
            if !editing { state.width = previewWidth }
          }
          if !schematic {
            slider(
              "Surface offset", $state.offset, 0...0.5,
              String(format: "%.0f cm", state.offset * 100))
          }
          HStack {
            Text("Map color")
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
          Divider()
          Link(
            "Terrain · Land Tirol, CC BY 4.0",
            destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
          if state.resort == .zellGerlos {
            Link(
              "Border terrain · Copernicus DEM GLO-30",
              destination: URL(
                string:
                  "https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM"
              )!)
          }
          Link(
            "Pistes and lifts · © OpenStreetMap contributors, ODbL",
            destination: URL(string: "https://www.openstreetmap.org/copyright")!)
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
