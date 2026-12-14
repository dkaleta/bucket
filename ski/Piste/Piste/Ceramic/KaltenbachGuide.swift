#if os(iOS) || os(macOS)
  import SwiftUI

  /// Project the same schematic curves at every scale. Zoom changes the visual
  /// weight of shorter pistes and how many labels fit, never their alignment.
  struct KaltenbachGuide {
    typealias Rank = ResortSurface.Guide.Rank

    // Two numbers may follow the same track for part of a descent. Reuse
    // both handles so different approaches never split the shared stroke.
    struct Segment: Hashable {
      let start: CGPoint
      let end: CGPoint

      func point(at t: CGFloat, handles: (CGPoint, CGPoint)) -> CGPoint {
        let u = 1 - t
        let a = u * u * u
        let b = 3 * t * u * u
        let c = 3 * t * t * u
        let d = t * t * t
        return CGPoint(
          x: a * start.x + b * handles.0.x + c * handles.1.x + d * end.x,
          y: a * start.y + b * handles.0.y + c * handles.1.y + d * end.y)
      }
    }

    struct Route {
      let id: Int
      let rank: Rank
      let path: Path
      let stations: [CGPoint]
      let lift: Bool
      let weight: CGFloat
      let opacity: Double

      init(
        id: Int, points: [CGPoint], lift: Bool, stations: [CGPoint], rank: Rank, detail: CGFloat,
        selected: Bool, curves: inout [Segment: (CGPoint, CGPoint)]
      ) {
        self.id = id
        self.lift = lift
        self.rank = rank
        self.stations = stations
        var line = Path()
        line.move(to: points[0])
        // Catmull-Rom interpolation passes through each junction exactly.
        for i in 1..<points.count {
          if lift {
            line.addLine(to: points[i])
            continue
          }
          let a = points[max(i - 2, 0)]
          let b = points[i - 1]
          let c = points[i]
          let d = points[min(i + 1, points.count - 1)]
          let segment = Segment(start: b, end: c)
          let handles =
            curves[segment] ?? (
              CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
              CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6)
            )
          curves[segment] = handles
          line.addCurve(to: c, control1: handles.0, control2: handles.1)
        }
        path = line
        if selected || rank == .main {
          weight = 1
          opacity = 1
        } else {
          switch rank {
          case .regular:
            weight = 0.64 + 0.34 * detail
            opacity = 0.72 + 0.28 * detail
          case .variant:
            weight = 0.44 + 0.40 * detail
            opacity = 0.5 + 0.45 * detail
          case .local where !lift:
            weight = 0.4 + 0.3 * detail
            opacity = 0.55 + 0.25 * detail
          default:
            weight = 0.7
            opacity = detail * 0.8
          }
        }
      }
    }

    let routes: [Route]
    private let selected: Int
    private let candidates: [PisteBadge]
    let places: [(String, CGPoint)]

    init(
      anchors: [[[SIMD3<Float>]]], features: [ResortSurface.Feature], pisteCount: Int,
      selected: Int, viewport: CGSize, area: CGRect, metresPerPoint: Float, terrain: TerrainMesh,
      project: (SIMD3<Float>) -> CGPoint?
    ) {
      self.selected = selected
      let detail = min(1, max(0, (10 - CGFloat(metresPerPoint)) / 8))
      let screen = CGRect(origin: .zero, size: viewport)
      // Check visibility once per shared junction.
      var projections = [SIMD3<Float>: CGPoint?]()
      func position(_ point: SIMD3<Float>) -> CGPoint? {
        if let cached = projections[point] { return cached }
        let projected = project(point)
        projections[point] = .some(projected)
        return projected
      }

      // If a ridge hides the next knot, keep drawing up to the silhouette.
      // Only real terminals get station dots, never the clipped ends.
      func clipped(_ line: [SIMD3<Float>]) -> [CGPoint?] {
        var result = [CGPoint?]()
        for i in line.indices {
          let point = position(line[i])
          if i > 0, let previous = result.last, (previous == nil) != (point == nil) {
            var visible = point == nil ? line[i - 1] : line[i]
            var hidden = point == nil ? line[i] : line[i - 1]
            var boundary: CGPoint?
            for _ in 0..<6 {
              let middle = (visible + hidden) * 0.5
              let sample = terrain.sample(at: [middle.x, middle.z]).point
              if let site = project(sample) {
                boundary = site
                visible = sample
              } else {
                hidden = sample
              }
            }
            if let boundary { result.append(boundary) }
          }
          result.append(point)
        }
        return result
      }
      var curves = [Segment: (CGPoint, CGPoint)]()
      var lines = [Route]()
      var labels = [(String, CGPoint)]()
      var pins = [Int: CGPoint]()
      for id in anchors.indices {
        guard let guide = features[id].guide else { continue }
        let rank = guide.rank
        let lift = id >= pisteCount
        // All pistes stay on the map. Group parallel lifts and fade in the
        // practice lifts as the stations separate, unless explicitly selected.
        if lift && id != selected && (rank == .twin || (rank == .local && detail == 0)) { continue }
        var canLabel = false
        for line in anchors[id] {
          let projected = clipped(line)
          if !lift, let end = projected.last ?? nil {
            switch features[id].name {
            case "Talabfahrt Aschau": labels.append(("Aschau", end))
            case "Zillertal Shuttle": labels.append(("Hochfügen", end))
            default: break
            }
          }
          for piece in projected.split(whereSeparator: { $0 == nil }) where piece.count >= 2 {
            let points = piece.compactMap { $0 }
            var stations: [CGPoint] = []
            if lift && piece.startIndex == 0 { stations.append(points[0]) }
            if lift && piece.endIndex == projected.count {
              stations.append(points[points.count - 1])
            }
            let route = Route(
              id: id, points: points, lift: lift, stations: stations,
              rank: rank, detail: detail, selected: id == selected, curves: &curves)
            let bounds = route.path.boundingRect
            guard bounds.insetBy(dx: -16, dy: -16).intersects(screen) else { continue }
            lines.append(route)
            // A number on a sliver above a ridge can hide the entire visible line.
            if id == selected || piece.count == projected.count
              || hypot(bounds.width, bounds.height) >= PisteBadge.diameter * 1.5
            {
              canLabel = true
            }
          }
        }

        // Projected length changes with foreshortening and clipping. Use the
        // same segment and Bézier parameter throughout the camera movement.
        guard canLabel, id == selected || (!lift && features[id].number?.isEmpty == false),
          let anchor = guide.labelAnchor,
          let line = anchors[id].first, let a = position(line[anchor.segment])
        else { continue }
        if anchor.t == 0 {
          pins[id] = a
        } else if let b = position(line[anchor.segment + 1]) {
          let span = Segment(start: a, end: b)
          if lift {
            pins[id] = CGPoint(x: a.x + anchor.t * (b.x - a.x), y: a.y + anchor.t * (b.y - a.y))
          } else if let handles = curves[span] {
            pins[id] = span.point(at: anchor.t, handles: handles)
          }
        }
      }
      // Draw the main lines above their variants and give them first choice of labels.
      routes = lines.sorted { lhs, rhs in
        if lhs.lift != rhs.lift { return lhs.lift }
        if lhs.id == selected || rhs.id == selected {
          return rhs.id == selected && lhs.id != selected
        }
        return lhs.weight < rhs.weight
      }
      var order = [selected]
      for rank in [Rank.main, .regular, .variant] {
        order += features.indices.filter { $0 != selected && features[$0].guide?.rank == rank }
      }
      candidates = order.compactMap { id in
        guard let point = pins[id] else { return nil }
        return PisteBadge(id: id, feature: features[id], pisteCount: pisteCount, center: point)
      }
      places = labels.compactMap { name, anchor in
        guard area.contains(anchor) else { return nil }
        let half: CGFloat = name == "Aschau" ? 30 : 44
        let x = min(max(anchor.x, half + 10), area.maxX - half - 10)
        for dy: CGFloat in [19, 32, 45, 58, 71, 84, -19, -32, -45] {
          let center = CGPoint(x: x, y: anchor.y + dy)
          let bounds = CGRect(x: x - half, y: center.y - 10, width: 2 * half, height: 20)
          if let pin = pins[selected], bounds.insetBy(dx: -16, dy: -16).contains(pin) { continue }
          if area.contains(bounds)
            && !lines.contains(where: {
              $0.path.cgPath.intersects(CGPath(rect: bounds, transform: nil))
            })
          {
            return (name, center)
          }
        }
        return nil
      }
    }

    func badges(area: CGRect, town: CGRect?, previous: [PisteBadge]) -> [PisteBadge] {
      let visible = Set(previous.lazy.filter(\.visible).map(\.id))
      let radius = PisteBadge.diameter / 2
      let stations = routes.filter { $0.lift && $0.rank == .main }.flatMap(\.stations)
      var badges = [PisteBadge]()
      for var badge in candidates {
        let point = badge.center
        let id = badge.id

        // Require more room to reappear than to stay. Small changes of angle
        // near a collision then cannot toggle the label on every frame.
        let keep = visible.contains(id)
        let margin = radius + (keep || id == selected ? 0 : 6)
        var show =
          area.insetBy(dx: margin, dy: margin).contains(point)
          && town?.insetBy(dx: -margin, dy: -margin).contains(point) != true
        if show && id != selected {
          show =
            !places.contains {
              abs($0.1.x - point.x) < 44 + margin && abs($0.1.y - point.y) < 10 + margin
            }
            && !badges.contains { other in
              guard other.visible else { return false }
              let spacing: CGFloat =
                other.number == badge.number ? (keep ? 112 : 150) : (keep ? 31 : 39)
              return hypot(other.center.x - point.x, other.center.y - point.y) < spacing
            } && !stations.contains { hypot($0.x - point.x, $0.y - point.y) < (keep ? 12 : 16) }
        }
        badge.visible = show
        badges.append(badge)
      }
      return badges
    }

    func pick(_ point: CGPoint) -> Int? {
      for width: CGFloat in [5, 12, 22] {
        for route in routes.reversed() where route.opacity > 0.15 {
          if route.path.strokedPath(.init(lineWidth: width, lineCap: .round)).contains(point) {
            return route.id
          }
        }
      }
      return nil
    }
  }

  struct GuideLines: View {
    let guide: KaltenbachGuide
    let selection: SelectionState
    let width: Float

    var body: some View {
      let selected = selection.id
      let materials = selection.materials
      Canvas { context, size in
        let scale =
          min(1, max(0.75, min(size.width, size.height) / 740)) * CGFloat(width / 24).squareRoot()
        let lifts = guide.routes.filter(\.lift)
        let runs = guide.routes.filter { !$0.lift }
        for route in lifts {
          let active = route.id == selected
          let ink = active ? materials[route.id].selected : Color(white: 0.32)
          context.stroke(
            route.path, with: .color(ink.opacity(route.opacity)),
            style: .init(lineWidth: active ? 2.5 : 1.4 * route.weight, dash: [4, 3]))
        }
        // Paint all white borders underneath all runs to keep junctions continuous.
        for border in [true, false] {
          for route in runs {
            let active = route.id == selected
            let material = materials[route.id]
            let color = active ? material.selected : material.idle
            let width = (active ? 5.5 : 3.8) * scale * route.weight
            context.stroke(
              route.path, with: .color((border ? Color.white : color).opacity(route.opacity)),
              style: .init(
                lineWidth: width + (border ? 2.5 * route.weight : 0), lineCap: .round,
                lineJoin: .round)
            )
          }
        }
        for (name, center) in guide.places {
          let label = Text(verbatim: name).font(
            .system(size: 14, weight: .semibold, design: .serif))
          context.draw(label.foregroundStyle(Color(white: 0.26)), at: center)
        }
        for route in lifts {
          let r = 3 * route.weight
          for end in route.stations {
            let dot = Path(
              ellipseIn: CGRect(x: end.x - r, y: end.y - r, width: r * 2, height: r * 2))
            context.stroke(dot, with: .color(.white.opacity(route.opacity)), lineWidth: 2)
            context.fill(dot, with: .color(Color(white: 0.24).opacity(route.opacity)))
          }
        }
      }
    }
  }

  @Animatable struct ValleyStation: View {
    struct Placement: Equatable {
      // Half the callout size plus clearance around the station dot.
      static let clearance = CGSize(width: 85, height: 40)
      let anchor: CGPoint
      let center: CGPoint
      var offset: CGPoint {
        CGPoint(x: center.x - anchor.x, y: center.y - anchor.y)
      }
      var side: Edge {
        if abs(offset.x) > Self.clearance.width { return offset.x < 0 ? .leading : .trailing }
        return offset.y < 0 ? .top : .bottom
      }
      var bounds: CGRect {
        CGRect(x: center.x - 75, y: center.y - 32, width: 150, height: 64)
      }

      init?(anchor: CGPoint, area: CGRect, guide: KaltenbachGuide?) {
        guard area.contains(anchor), area.width > 150 else { return nil }
        self.anchor = anchor
        let candidates = [(0.0, 43.0), (-90, 0), (90, 0), (0, -43)].map { dx, dy in
          CGPoint(
            x: min(max(anchor.x + dx, 75), area.maxX - 75),
            y: min(max(anchor.y + dy, area.minY + 32), area.maxY - 32))
        }.filter {
          abs($0.x - anchor.x) > Self.clearance.width
            || abs($0.y - anchor.y) > Self.clearance.height
        }
        guard let fallback = candidates.first else { return nil }
        center =
          candidates.first { point in
            let rect = CGRect(x: point.x - 75, y: point.y - 32, width: 150, height: 64)
            if guide?.places.contains(where: { rect.insetBy(dx: -40, dy: -10).contains($0.1) })
              == true
            {
              return false
            }
            return guide?.routes.contains {
              $0.path.cgPath.intersects(CGPath(rect: rect, transform: nil))
            } != true
          } ?? fallback
      }
    }

    var offset: CGPoint
    let showLift: () -> Void

    var body: some View {
      let ink = Color(red: 0.13, green: 0.18, blue: 0.23)
      // When changing sides, travel around the dot instead of covering it.
      let clearance = Placement.clearance
      let distance = max(abs(offset.x) / clearance.width, abs(offset.y) / clearance.height)
      let scale = 1 / min(1, max(0.5, distance))
      let tip = CGPoint(x: offset.x * scale, y: offset.y * scale)
      ZStack {
        Circle().fill(ink).frame(width: 14, height: 14)
          .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
          .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
          .background {
            Path { path in
              path.move(to: CGPoint(x: 7, y: 7))
              path.addLine(to: CGPoint(x: 7 + tip.x, y: 7 + tip.y))
            }.stroke(ink, lineWidth: 1.5)
          }
          .allowsHitTesting(false)
        Button(action: showLift) {
          VStack(spacing: 2) {
            Text("Kaltenbach").font(.system(size: 19, weight: .bold, design: .serif))
            Label("Valley station", systemImage: "cablecar.fill")
              .font(.system(size: 12, weight: .medium))
          }
          .fixedSize().padding(.horizontal, 12).padding(.vertical, 7)
          .foregroundStyle(ink)
          .background(.white, in: RoundedRectangle(cornerRadius: 12))
          .shadow(color: .black.opacity(0.13), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Kaltenbach valley station")
        .accessibilityHint("Show the Hochzillertal III gondola")
        .offset(x: tip.x, y: tip.y)
      }
    }
  }
#endif
