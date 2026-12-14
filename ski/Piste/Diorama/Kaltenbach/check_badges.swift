// Compile with the app's map types from test_overview.py. A known projection
// lets us isolate label movement from perspective and camera inertia.
import Foundation
import simd

@main
struct CheckBadges {
  static func main() throws {
    let source = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let surface = try JSONDecoder().decode(ResortSurface.self, from: source)
    let terrain = TerrainMesh(321, surface: surface)
    let features = surface.runs + surface.lifts
    let anchors = features.map { feature in
      feature.mapLines.map { line in line.map { terrain.sample(at: $0).point } }
    }
    let area = CGRect(x: 0, y: 54, width: 1376, height: 818)
    let viewport = CGSize(width: area.width, height: 968)
    let selected = surface.runs.firstIndex { $0.name == "Neuhütte" }!
    var previous = [PisteBadge]()
    var compared = 0

    func frame(angle: CGFloat, pan: CGFloat) {
      let c = cos(angle)
      let s = sin(angle)
      let guide = KaltenbachGuide(
        anchors: anchors, features: features, pisteCount: surface.runs.count,
        selected: selected, viewport: viewport, area: area, metresPerPoint: 10,
        terrain: terrain
      ) { p in
        let x = CGFloat(p.x)
        let z = CGFloat(p.z)
        return CGPoint(
          x: area.midX + (x * c - z * s) / 10 + pan,
          y: area.midY + (x * s + z * c) / 14 - (CGFloat(p.y) - 1050) / 15)
      }
      let badges = guide.badges(area: area, town: nil, previous: previous)
      let shown = badges.filter(\.visible)
      precondition(shown.contains { $0.id == selected }, "Selected number disappeared")
      if previous.isEmpty {
        // Move the map edge back and forth across a number. Once hidden, it
        // should need a little more clearance before returning to the same pin.
        let pin = shown.first { $0.id != selected }!
        var layout = badges
        func checkEdge(_ clearance: CGFloat, visible: Bool) {
          let edge = pin.center.x - PisteBadge.diameter / 2 - clearance
          let bounds = CGRect(x: edge, y: area.minY, width: area.maxX - edge, height: area.height)
          layout = guide.badges(area: bounds, town: nil, previous: layout)
          let badge = layout.first { $0.id == pin.id }!
          precondition(badge.center == pin.center, "Edge moved a number along its piste")
          precondition(badge.visible == visible, "Number flickered near the edge")
        }
        checkEdge(2, visible: true)
        checkEdge(-1, visible: false)
        checkEdge(2, visible: false)
        checkEdge(10, visible: true)
      }
      for badge in shown {
        for other in shown where other.id != badge.id {
          precondition(
            hypot(other.center.x - badge.center.x, other.center.y - badge.center.y)
              > PisteBadge.diameter, "Numbers overlap")
        }
        guard let last = previous.first(where: { $0.id == badge.id && $0.visible }) else {
          continue
        }
        let dx = badge.center.x - last.center.x
        let dy = badge.center.y - last.center.y
        if pan > 0 {
          precondition(abs(dx - 1) < 0.001 && abs(dy) < 0.001, "Number slid during a pan")
        } else {
          // A half-degree turn moves even the farthest guide point under 6 pt.
          precondition(hypot(dx, dy) < 6, "Number jumped during rotation")
        }
        compared += 1
      }
      previous = badges
    }

    for step in 0...720 { frame(angle: CGFloat(step) * .pi / 360, pan: 0) }
    for step in 1...400 { frame(angle: 2 * .pi, pan: CGFloat(step)) }
    precondition(compared > 10000, "Too few numbers remained visible to check continuity")
  }
}
