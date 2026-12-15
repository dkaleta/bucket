#if os(iOS) || os(macOS)
  import SwiftUI
  import simd

  struct MapLabels: Equatable {
    static let toolbarHeight: CGFloat = 54
    var badges: [PisteBadge] = []
    var lifts: [LiftLabel] = []
    var hut: HutMarker.Placement?

    func lift(at point: CGPoint) -> Int? {
      lifts.first { $0.visible && $0.contains(point, margin: 3) }?.id
    }
  }

  /// Measure the names once when loading the map, never during a camera gesture.
  struct LiftTitle: Equatable {
    #if os(macOS)
      static let font = NSFont.systemFont(ofSize: 12, weight: .semibold, width: .condensed)
    #else
      static let font = UIFont.systemFont(ofSize: 12, weight: .semibold, width: .condensed)
    #endif

    let text: String
    let type: ResortSurface.Guide.LiftType
    let width: CGFloat
    let fraction: CGFloat
    let length: Float

    static func catalogue(_ surface: ResortSurface) -> [Int: Self] {
      var result = [Int: Self]()
      for (index, lift) in surface.lifts.enumerated() {
        guard let guide = lift.guide, let type = guide.liftType,
          let cable = guide.paths.first, cable.count == 2
        else { continue }
        // Chair capacity stays in the directory. "8er Jet" is itself the name.
        let capacity =
          type == .chair && lift.name.first?.isNumber == true
          && lift.name.dropFirst().hasPrefix("er ")
        let text = capacity ? String(lift.name.dropFirst(4)) : lift.name
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        result[surface.runs.count + index] = Self(
          text: text, type: type, width: ceil(width) + 24, fraction: guide.labelAnchor?.t ?? 0.5,
          length: simd_distance(cable[0], cable[1]))
      }
      return result
    }
  }

  struct LiftLabel: Equatable, Identifiable {
    static let height: CGFloat = 19
    let id: Int
    let title: LiftTitle
    let center: CGPoint
    let width: CGFloat
    let angle: CGFloat
    let reversed: Bool
    var visible: Bool

    init?(
      route: KaltenbachGuide.Route, title: LiftTitle, area: CGRect, selected: Bool, previous: Self?
    ) {
      // Both terminals are real anchors. Never attach a name to a clipped end.
      guard route.stations.count == 2 else { return nil }
      let start = route.stations[0]
      let end = route.stations[1]
      let dx = end.x - start.x
      let dy = end.y - start.y
      let length = hypot(dx, dy)
      guard length > 0 else { return nil }
      id = route.id
      self.title = title
      // Condense a tight name around its pin before moving it toward midspan.
      let span = 2 * min(title.fraction, 1 - title.fraction) * length
      width = min(title.width, max(0.83 * title.width, span - 17))
      let space = length - width
      visible = selected || (space >= (previous?.visible == true ? 11 : 15) && route.opacity > 0.45)

      // Keep the text upright with a small dead band either side of vertical.
      let flip = abs(dx) < 0.07 * length ? previous?.reversed ?? (dx < 0) : dx < 0
      reversed = flip
      angle = flip ? atan2(-dy, -dx) : atan2(dy, dx)
      // Move a selected short lift's title just above the cable, leaving both dots visible.
      let offset = selected ? min(16, max(0, 17 - space)) : 0
      let x = dx / length
      let y = dy / length
      let origin = CGPoint(x: start.x + y * offset, y: start.y - x * offset)
      let inset = min(length / 2, width / 2 + 11)
      let pin = min(length - inset, max(inset, length * title.fraction))

      // The title stays at its pin until the map edge reaches it. Constrain
      // only the distance along the cable so a long lift stays identifiable.
      let safe = area.insetBy(
        dx: (width * abs(x) + Self.height * abs(y)) / 2 + 9,
        dy: (width * abs(y) + Self.height * abs(x)) / 2 + 9)
      func correction(_ base: CGFloat, _ step: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat
      {
        let value = base + pin * step
        let delta = min(high, max(low, value)) - value
        // For a nearly parallel edge, let the sign fade instead of dividing
        // by a tiny slope and sending the name racing along the cable.
        return delta * step / max(0.5, step * step)
      }
      let a = correction(origin.x, x, safe.minX, safe.maxX)
      let b = correction(origin.y, y, safe.minY, safe.maxY)
      let shift = max(0, a, b) + min(0, a, b)
      let distance = min(length - inset, max(inset, pin + shift))
      center = CGPoint(x: origin.x + distance * x, y: origin.y + distance * y)
    }

    private var frame: CGRect {
      CGRect(x: -width / 2, y: -Self.height / 2, width: width, height: Self.height)
    }
    private var transform: CGAffineTransform {
      CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
    }
    var bounds: CGRect { frame.applying(transform) }

    func contains(_ point: CGPoint, margin: CGFloat) -> Bool {
      let p = point.applying(transform.inverted())
      let x = max(0, abs(p.x) - width / 2)
      let y = max(0, abs(p.y) - Self.height / 2)
      return x * x + y * y <= margin * margin
    }

    private func outline(margin: CGFloat = 0) -> CGPath {
      var rotation = transform
      return CGPath(rect: frame.insetBy(dx: -margin, dy: -margin), transform: &rotation)
    }

    func overlaps(_ other: Self, margin: CGFloat) -> Bool {
      bounds.insetBy(dx: -margin, dy: -margin).intersects(other.bounds)
        && outline(margin: margin).intersects(other.outline())
    }

    func overlaps(_ rect: CGRect, margin: CGFloat) -> Bool {
      bounds.insetBy(dx: -margin, dy: -margin).intersects(rect)
        && outline(margin: margin).intersects(CGPath(rect: rect, transform: nil))
    }
  }

  struct LiftNameplate: View {
    let label: LiftLabel
    let selection: SelectionState

    var body: some View {
      let selected = selection.id == label.id
      let color = selected ? selection.materials[label.id].selected : GuideLines.cable
      HStack(spacing: 3) {
        Group {
          switch label.title.type {
          case .gondola: Image(systemName: "cablecar.fill")
          case .chair:
            Path { p in
              p.move(to: CGPoint(x: 0.5, y: 1.5))
              p.addLine(to: CGPoint(x: 10.5, y: 0.5))
              p.move(to: CGPoint(x: 5.5, y: 1))
              p.addLine(to: CGPoint(x: 5.5, y: 4))
              p.addRoundedRect(
                in: CGRect(x: 1, y: 4, width: 9, height: 6),
                cornerSize: CGSize(width: 1.5, height: 1.5))
              p.move(to: CGPoint(x: 1, y: 8))
              p.addLine(to: CGPoint(x: 10, y: 8))
              p.move(to: CGPoint(x: 5.5, y: 4))
              p.addLine(to: CGPoint(x: 5.5, y: 8))
            }.stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
          case .surface:
            Path { p in
              p.move(to: CGPoint(x: 1, y: 1))
              p.addLine(to: CGPoint(x: 10, y: 1))
              p.move(to: CGPoint(x: 5.5, y: 1))
              p.addLine(to: CGPoint(x: 5.5, y: 10))
              p.move(to: CGPoint(x: 2, y: 8.5))
              p.addQuadCurve(to: CGPoint(x: 9, y: 8.5), control: CGPoint(x: 5.5, y: 12))
            }.stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
          }
        }
        .font(.system(size: 10, weight: .medium))
        .frame(width: 11, height: 11)
        Text(verbatim: label.title.text).font(Font(LiftTitle.font)).fixedSize()
      }
      .foregroundStyle(selected ? Color.black : Color.white)
      .frame(width: label.title.width, height: LiftLabel.height)
      .background(color, in: RoundedRectangle(cornerRadius: 4))
      .overlay(RoundedRectangle(cornerRadius: 4).stroke(.white, lineWidth: 1.1))
      .shadow(color: .black.opacity(0.14), radius: 1, y: 1)
      .scaleEffect(x: label.width / label.title.width, y: 1)
      .rotationEffect(.radians(label.angle))
      .animation(.easeInOut(duration: 0.14)) { $0.opacity(label.visible ? 1 : 0) }
      // The canvas handles pointer taps so a drag can start anywhere on a cable.
      .allowsHitTesting(false)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Ski lift, \(label.title.text)")
      .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
      .accessibilityAction { selection.select(label.id) }
      .accessibilityHidden(!label.visible)
      .position(label.center)
    }
  }
#endif
