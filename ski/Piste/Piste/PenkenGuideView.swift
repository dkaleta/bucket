#if os(iOS) || os(macOS)
  import SwiftUI
  import simd

  private let ink = Color(red: 0.10, green: 0.18, blue: 0.23)

  struct PenkenGuideView: View {
    let openFullScale: () -> Void
    let openChalet: () -> Void
    let openTerrain: () -> Void
    let openCeramic: () -> Void
    @State private var guide = PenkenGuide()
    @State private var lifts = false
    @State private var showIndex = false
    @State private var showInfo = false

    var body: some View {
      GeometryReader { frame in
        let portrait = frame.size.height > frame.size.width * 1.18
        VStack(spacing: 0) {
          HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
              Text("ZILLERTAL  /  PENKEN").font(.caption2.bold()).tracking(2).foregroundStyle(
                .secondary)
              Text("Mayrhofen").font(.system(.largeTitle, design: .serif).weight(.semibold))
            }
            Spacer()
            Button {
              guide.toggleLocation()
            } label: {
              Label(
                guide.tracking ? "Locating" : "Locate",
                systemImage: guide.tracking ? "location.fill" : "location")
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            Menu {
              Button("Open 3D resort maps", action: openCeramic)
              Button("Open terrain study", action: openTerrain)
              Button("Open chalet preview", action: openChalet)
              Button("Map guide and sources") { showInfo = true }
              Button("Open full-scale Penkenbahn") { openFullScale() }
            } label: {
              Image(systemName: "ellipsis.circle").font(.title3).padding(6)
            }
            .accessibilityLabel("Map options").menuStyle(.borderlessButton).fixedSize()
          }.padding(.horizontal, 18).padding(.vertical, 8)
          ZStack(alignment: .bottomTrailing) {
            TrailMapSurface(guide: guide, showsLifts: lifts)
            HStack(spacing: 3) {
              Button {
                guide.dragMode = guide.dragMode == .pan ? .orbit : .pan
              } label: {
                Label(
                  guide.dragMode == .pan ? "Pan" : "Rotate",
                  systemImage: guide.dragMode == .pan ? "hand.draw" : "rotate.3d"
                )
                .padding(.horizontal, 8).frame(minHeight: 38)
              }.accessibilityHint("Switch drag mode")
              Divider().frame(height: 18)
              Button {
                guide.reset()
                guide.selected = nil
              } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 36, height: 38)
              }.accessibilityLabel("Fit ski area")
            }
            .font(.caption.bold()).buttonStyle(.plain)
            .padding(.horizontal, 3).background(.regularMaterial, in: Capsule()).padding(10)
          }
          .frame(height: portrait ? min(frame.size.height * 0.52, frame.size.width * 0.82) : nil)
          if let status = guide.status {
            HStack {
              Image(systemName: "location")
              Text(status)
              Spacer()
            }
            .font(.footnote.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 7)
          }
          if portrait {
            index
          } else {
            HStack {
              selectionSummary
              Spacer()
              Button("Pistes and lifts") { showIndex = true }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }.padding(.horizontal, 18).padding(.vertical, 7)
          }
        }
        .foregroundStyle(ink)
        .background(Color(red: 0.975, green: 0.974, blue: 0.95))
      }.tint(ink).preferredColorScheme(.light)
        .sheet(isPresented: $showIndex) {
          index.padding(.vertical).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showInfo) {
          VStack(alignment: .leading, spacing: 16) {
            HStack {
              Text("Penken piste map").font(.title2.bold())
              Spacer()
              Button("Done") { showInfo = false }
            }
            Text(
              "Tap a numbered piste or a lift to identify it. Pick one from the index to frame it. Drag to pan, switch to Rotate to explore in 3D, and pinch or ⌘-drag to zoom."
            )
            Text(
              "Locate compares your position with mapped piste centerlines on this device. At a junction, it shows nearby possibilities. Distances and buildings in the illustration are stylized."
            )
            Text("Selected pistes and lifts only. Check the resort map for current openings.").font(
              .footnote)
            Link(
              "Mayrhofner Bergbahnen · official pistes and openings",
              destination: URL(
                string: "https://www.mayrhofen.at/en/mountopolis/winter/piste-map-open-lifts")!)
            Link(
              "Lift and piste geometry © OpenStreetMap contributors · ODbL",
              destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            Link(
              "Modified elevation data · Land Tirol · CC BY 4.0",
              destination: URL(string: "https://data.tirol.gv.at")!)
          }.padding(24).frame(maxWidth: 550)
        }.onDisappear { guide.stopLocation() }
    }

    @ViewBuilder private var selectionSummary: some View {
      if let r = guide.network.runs.first(where: { $0.id == guide.selected }) {
        Label("\(r.number)  \(r.name) · \(r.grade.title)", systemImage: "circle.fill")
          .foregroundStyle(r.grade.color)
      } else if let l = guide.network.lifts.first(where: { $0.id == guide.selected }) {
        Label(l.name, systemImage: l.isGondola ? "cablecar.fill" : "chairlift")
      } else {
        Text("Penken–Horberg").font(.headline)
      }
    }
    private var index: some View {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Picker("Map index", selection: $lifts) {
            Text("Pistes").tag(false)
            Text("Lifts").tag(true)
          }
          .pickerStyle(.segmented).frame(maxWidth: 170)
          Spacer()
          if guide.selected != nil {
            Button {
              guide.selected = nil
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .accessibilityLabel("Clear selection")
          }
        }.padding(.horizontal, 16).padding(.vertical, 9)
        if guide.selected != nil {
          selectionSummary.font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18).padding(.bottom, 9)
        }
        Divider()
        ScrollView {
          LazyVStack(spacing: 0) {
            if lifts {
              ForEach(guide.network.lifts) { l in
                row(
                  id: l.id, title: l.name,
                  subtitle: l.isGondola
                    ? (l.kind == "mixed_lift" ? "Combined lift" : "Gondola") : "Chairlift"
                ) {
                  Image(systemName: l.isGondola ? "cablecar.fill" : "chairlift").frame(width: 35)
                }
              }
            } else {
              ForEach(guide.network.runs) { r in
                row(id: r.id, title: r.name, subtitle: r.grade.title) {
                  Text(r.number).font(.system(.subheadline, design: .rounded).bold())
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 27).background(r.grade.color, in: Capsule())
                }
              }
            }
          }
        }
      }
    }
    private func row<Badge: View>(
      id: String, title: String, subtitle: String, @ViewBuilder badge: () -> Badge
    ) -> some View {
      Button {
        guide.select(id, focus: true)
        showIndex = false
      } label: {
        HStack(spacing: 12) {
          badge()
          Text(title).font(.subheadline.weight(.semibold))
          Spacer()
          Text(subtitle).font(.caption).foregroundStyle(.secondary)
          Image(systemName: guide.selected == id ? "checkmark" : "chevron.right").font(.caption2)
        }.padding(.horizontal, 18).frame(minHeight: 46).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .background(guide.selected == id ? Color.teal.opacity(0.10) : Color.clear)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 65) }
    }
  }

  private struct MapBadge: Identifiable {
    let id, text: String
    let point: CGPoint
    let color: Color
    let lift: Bool
  }
  private struct TrailMapSurface: View {
    let guide: PenkenGuide
    let showsLifts: Bool
    private func badges(_ size: CGSize) -> [MapBadge] {
      var occupied = [CGRect]()
      var result = [MapBadge]()
      func add(_ id: String, _ text: String, _ paths: [[SIMD3<Float>]], _ color: Color, lift: Bool)
      {
        let width = lift ? CGFloat(text.count * 6 + 24) : 27
        for line in paths.sorted(by: { $0.count > $1.count }) where !line.isEmpty {
          for t in [0.52, 0.32, 0.72, 0.18, 0.85, 0.07, 0.95] {
            let p = guide.project(line[Int(Double(line.count - 1) * t)])
            let rect = CGRect(x: p.x - width / 2, y: p.y - 10, width: width, height: 20)
            guard CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 4).contains(rect),
              !occupied.contains(where: { $0.intersects(rect.insetBy(dx: -4, dy: -4)) })
            else { continue }
            occupied.append(rect)
            result.append(.init(id: id, text: text, point: p, color: color, lift: lift))
            return
          }
        }
      }
      func addRun(_ r: PenkenRun) {
        add(r.id, r.number, guide.art.runs[r.id] ?? [], r.grade.color, lift: false)
      }
      func addLift(_ l: PenkenLift) {
        add(l.id, l.name, [guide.art.lifts[l.id] ?? []], ink, lift: true)
      }
      for r in guide.network.runs where r.id == guide.selected { addRun(r) }
      for l in guide.network.lifts where l.id == guide.selected { addLift(l) }
      for l in guide.network.lifts.prefix(1) where l.id != guide.selected { addLift(l) }
      if showsLifts {
        for l in guide.network.lifts.dropFirst() where l.id != guide.selected { addLift(l) }
      }
      for r in guide.network.runs where r.id != guide.selected { addRun(r) }
      if !showsLifts {
        for l in guide.network.lifts.dropFirst() where l.id != guide.selected { addLift(l) }
      }
      return result
    }
    var body: some View {
      GeometryReader { frame in
        let size = frame.size
        ZStack(alignment: .topLeading) {
          OrbitTerrain(guide: guide).frame(width: size.width, height: size.height)
          Canvas { ctx, _ in
            if let id = guide.selected {
              let paths = guide.art.runs[id] ?? [guide.art.lifts[id] ?? []]
              let color = guide.network.runs.first(where: { $0.id == id })?.grade.color ?? ink
              for line in paths where !line.isEmpty {
                var path = Path()
                path.move(to: guide.project(line[0]))
                for p in line.dropFirst() { path.addLine(to: guide.project(p)) }
                ctx.stroke(
                  path, with: .color(.white.opacity(0.94)),
                  style: .init(lineWidth: 7, lineCap: .round, lineJoin: .round))
                ctx.stroke(
                  path, with: .color(color),
                  style: .init(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
              }
            }
            if let skier = guide.skier {
              let p = guide.project(skier)
              ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                with: .color(.white))
              ctx.fill(
                Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
                with: .color(.cyan))
            }
          }.allowsHitTesting(false)
          MapGestures(map: guide)
            .accessibilityHidden(true)
            .simultaneousGesture(SpatialTapGesture().onEnded { pick(at: $0.location) })
          ForEach(badges(size)) { b in
            Button {
              guide.select(b.id, focus: false)
            } label: {
              HStack(spacing: 3) {
                if b.lift {
                  Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold))
                }
                Text(b.text).font(.system(size: b.lift ? 10 : 12, weight: .bold, design: .rounded))
              }.foregroundStyle(.white).padding(.horizontal, b.lift ? 6 : 5).frame(
                minWidth: b.lift ? nil : 22, minHeight: 19
              )
              .background(b.color, in: Capsule()).overlay {
                Capsule().stroke(.white.opacity(0.9), lineWidth: 1.2)
              }
            }.buttonStyle(.plain).position(b.point)
              .accessibilityLabel(b.lift ? b.text : "Piste \(b.text)")
          }
        }
        .frame(width: size.width, height: size.height).clipped()
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: {
          guide.resize($0)
        }
      }
    }
    private func pick(at p: CGPoint) {
      var nearest: String?
      var best: CGFloat = 13
      func consider(_ id: String, _ line: [SIMD3<Float>]) {
        guard let first = line.first else { return }
        var a = guide.project(first)
        for sample in line.dropFirst() {
          let b = guide.project(sample)
          let x = b.x - a.x
          let y = b.y - a.y
          let t = min(1, max(0, ((p.x - a.x) * x + (p.y - a.y) * y) / max(0.00001, x * x + y * y)))
          let d = hypot(p.x - a.x - t * x, p.y - a.y - t * y)
          if d < best {
            best = d
            nearest = id
          }
          a = b
        }
      }
      for l in guide.network.lifts { consider(l.id, guide.art.lifts[l.id] ?? []) }
      for r in guide.network.runs {
        for line in guide.art.runs[r.id] ?? [] { consider(r.id, line) }
      }
      if let nearest { guide.select(nearest, focus: false) }
    }
  }
#endif
