#if os(iOS) || os(macOS)
  import SwiftUI

  @Animatable struct HutMarker: View {
    static let ink = Color(red: 0.66, green: 0.27, blue: 0.10)
    static let height: CGFloat = 32
    static let width: CGFloat = 126

    struct Placement: Equatable {
      let anchor: CGPoint
      let center: CGPoint
      let compact: Bool
      let direction: UnitPoint

      var offset: CGPoint {
        CGPoint(x: center.x - anchor.x, y: center.y - anchor.y)
      }

      var bounds: CGRect {
        let width = compact ? HutMarker.height : HutMarker.width
        let height = HutMarker.height
        return CGRect(
          x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
      }

      func contains(_ point: CGPoint) -> Bool {
        bounds.insetBy(dx: -6, dy: -6).contains(point)
          || hypot(point.x - anchor.x, point.y - anchor.y) <= 8
      }

      // Never move a piste number or a lift name to make space for the hut.
      static func place(
        at anchor: CGPoint, in area: CGRect, town: CGRect?, guide: KaltenbachGuide,
        labels: MapLabels, previous: Self?
      ) -> Self? {
        // In landscape the summit is just under the empty middle of the toolbar.
        // Keep clear of the resort menu, camera buttons and system status bar.
        let top = max(0, area.minY - MapLabels.toolbarHeight)
        let viewport = CGRect(x: area.minX, y: top, width: area.width, height: area.maxY - top)
        guard viewport.insetBy(dx: 4, dy: 4).contains(anchor) else { return nil }
        var directions: [UnitPoint] = [
          .top, .leading, .trailing, .bottom, .topLeading, .topTrailing, .bottomLeading,
          .bottomTrailing,
        ]
        if let prior = previous?.direction {
          directions.removeAll { $0 == prior }
          directions.insert(prior, at: 0)
        }
        var fallback: Self?
        for compact in [false, true] {
          let half = (compact ? HutMarker.height : HutMarker.width) / 2
          for direction in directions {
            let dx = (2 * direction.x - 1) * (half + 20)
            let dy = (2 * direction.y - 1) * 36
            let center = CGPoint(
              x: min(max(anchor.x + dx, area.minX + half + 8), area.maxX - half - 8),
              y: min(max(anchor.y + dy, top + 24), area.maxY - 24))
            let candidate = Self(
              anchor: anchor, center: center, compact: compact, direction: direction)
            let gap: CGFloat =
              previous?.direction == direction && previous?.compact == compact ? 3 : 7
            let rect = candidate.bounds.insetBy(dx: -gap, dy: -gap)
            guard viewport.contains(rect), !rect.insetBy(dx: -6, dy: -6).contains(anchor),
              rect.minY >= area.minY
                || (rect.minX >= area.minX + 265 && rect.maxX <= area.maxX - 175),
              town?.intersects(rect) != true,
              !guide.places.contains(where: { rect.insetBy(dx: -44, dy: -10).contains($0.1) }),
              !labels.lifts.contains(where: { $0.visible && $0.overlaps(rect, margin: 0) }),
              !labels.badges.contains(where: {
                $0.visible && rect.insetBy(dx: -13, dy: -13).contains($0.center)
              })
            else { continue }
            // If all sides cross a route, keep a compact pin clear of other labels.
            if compact && fallback == nil { fallback = candidate }
            let box = CGPath(rect: rect, transform: nil)
            if guide.routes.contains(where: {
              $0.opacity > 0.2 && $0.path.boundingRect.insetBy(dx: -2, dy: -2).intersects(rect)
                && $0.path.strokedPath(.init(lineWidth: 4)).cgPath.intersects(box)
            }) {
              continue
            }
            return candidate
          }
        }
        return fallback
      }
    }

    var offset: CGPoint
    let compact: Bool
    let open: () -> Void

    var body: some View {
      ZStack {
        Circle()
          .fill(Self.ink)
          .frame(width: 9, height: 9)
          .overlay(Circle().stroke(.white, lineWidth: 2))
          .background {
            Path { p in
              p.move(to: CGPoint(x: 4.5, y: 4.5))
              p.addLine(to: CGPoint(x: 4.5 + offset.x, y: 4.5 + offset.y))
            }.stroke(Self.ink, lineWidth: 1.5)
          }
          .accessibilityHidden(true)
        HStack(spacing: 6) {
          Image(systemName: "fork.knife")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Self.ink, in: Circle())
          if !compact {
            Text(verbatim: Kristallhuette.name)
              .font(.system(size: 14, weight: .semibold, design: .serif))
              .foregroundStyle(Color(red: 0.25, green: 0.14, blue: 0.09))
              .padding(.trailing, 5)
          }
        }
        .frame(width: compact ? Self.height : Self.width, height: Self.height)
        .background(.white, in: Capsule())
        .overlay(Capsule().stroke(Self.ink.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kristallhütte restaurant")
        .accessibilityHint("Show the menu, music and events")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .offset(x: offset.x, y: offset.y)
      }
      // The renderer handles taps so a pan or rotation can start on the sign.
      .allowsHitTesting(false)
    }
  }
#endif
