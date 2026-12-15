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
    let titles = LiftTitle.catalogue(surface)
    precondition(titles.count == surface.lifts.count, "Missing lift name or type")
    let summit = surface.lifts.first { $0.name == "8er Kristall-Express" }!.mapLines[0].last!
    precondition(simd_distance(summit, Kristallhuette.location) < 100, "Hut is far from the summit")
    var previous = MapLabels()
    var compared = 0
    var seen = Set<String>()

    func projectedGuide(selected: Int, angle: CGFloat, pan: CGFloat) -> KaltenbachGuide {
      let c = cos(angle)
      let s = sin(angle)
      return KaltenbachGuide(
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
    }

    // Even the short or parallel lifts omitted at this scale get a name
    // when selected from the directory. Don't repeat it as a round badge.
    for (id, title) in titles {
      let guide = projectedGuide(selected: id, angle: 0, pan: 0)
      let labels = guide.labels(area: area, town: nil, titles: titles, previous: MapLabels())
      precondition(labels.lifts.contains { $0.visible && $0.id == id }, "No name for \(title.text)")
      precondition(!labels.badges.contains { $0.visible && $0.id == id }, "Duplicate lift badge")
      let ends = guide.routes.first { $0.id == id }!.stations
      let halfway = CGPoint(x: (ends[0].x + ends[1].x) / 2, y: (ends[0].y + ends[1].y) / 2)
      precondition(guide.pick(halfway) == id, "Could not pick the topmost cable")
    }

    func frame(angle: CGFloat, pan: CGFloat) {
      let guide = projectedGuide(selected: selected, angle: angle, pan: pan)
      let labels = guide.labels(area: area, town: nil, titles: titles, previous: previous)
      let shown = labels.badges.filter(\.visible)
      let signs = labels.lifts.filter(\.visible)
      precondition(shown.contains { $0.id == selected }, "Selected number disappeared")
      if let hut = labels.hut {
        precondition(hut.contains(hut.center) && hut.contains(hut.anchor), "Hut is not tappable")
        precondition(!shown.contains { hut.contains($0.center) }, "Hut intercepts a piste tap")
        precondition(
          !signs.contains { $0.overlaps(hut.bounds, margin: 1) }, "Hut covers a lift name")
        if let last = previous.hut, pan > 0 {
          precondition(
            abs(hut.anchor.x - last.anchor.x - 1) < 0.001 && hut.anchor.y == last.anchor.y,
            "Hut slid during a pan")
        }
      }
      for sign in signs {
        seen.insert(sign.title.text)
        precondition(area.contains(sign.bounds), "Lift name extends under a toolbar")
        precondition(abs(sign.angle) < .pi / 2 + 0.08, "Upside-down lift name")
        let route = guide.routes.first { $0.id == sign.id }!
        for station in route.stations {
          let across =
            (station.x - sign.center.x) * sin(sign.angle)
            - (station.y - sign.center.y) * cos(sign.angle)
          precondition(abs(across) < 0.01, "Name no longer follows its cable")
        }
        precondition(
          !shown.contains { sign.contains($0.center, margin: PisteBadge.diameter / 2) },
          "Lift name covers a piste number")
        precondition(
          !signs.contains { $0.id != sign.id && sign.overlaps($0, margin: 1) },
          "Lift names overlap")
        // A tap on either end of the rotated sign must select the same cable.
        for offset in [3 - sign.width / 2, sign.width / 2 - 3] {
          let tap = CGPoint(
            x: sign.center.x + cos(sign.angle) * offset,
            y: sign.center.y + sin(sign.angle) * offset)
          precondition(labels.lift(at: tap) == sign.id, "Incorrect lift hit")
        }
        if let last = previous.lifts.first(where: { $0.id == sign.id && $0.visible }) {
          let motion = hypot(sign.center.x - last.center.x, sign.center.y - last.center.y)
          precondition(motion < (pan > 0 ? 1.5 : 9), "Lift name jumped along its cable")
        }
      }
      if previous.badges.isEmpty {
        precondition(labels.hut?.compact == false, "Missing restaurant name in the overview")
        let landscape = CGRect(x: 0, y: 54, width: 812, height: 204)
        let restaurant = HutMarker.Placement.place(
          at: CGPoint(x: 403, y: 67), in: landscape, town: nil, guide: guide, labels: MapLabels(),
          previous: nil)
        precondition(restaurant != nil, "Landscape toolbar hid the restaurant")
        // Move the map edge back and forth across a number. Once hidden, it
        // should need a little more clearance before returning to the same pin.
        let pin = shown.first { $0.id != selected }!
        var layout = labels
        func checkEdge(_ clearance: CGFloat, visible: Bool) {
          let edge = pin.center.x - PisteBadge.diameter / 2 - clearance
          let bounds = CGRect(x: edge, y: area.minY, width: area.maxX - edge, height: area.height)
          layout = guide.labels(area: bounds, town: nil, titles: titles, previous: layout)
          let badge = layout.badges.first { $0.id == pin.id }!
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
        guard let last = previous.badges.first(where: { $0.id == badge.id && $0.visible }) else {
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
      previous = labels
    }

    for step in 0...720 { frame(angle: CGFloat(step) * .pi / 360, pan: 0) }
    for step in 1...400 { frame(angle: 2 * .pi, pan: CGFloat(step)) }
    precondition(compared > 10000, "Too few numbers remained visible to check continuity")
    for name in ["Hochzillertal III", "Wedelexpress", "Zillertal Shuttle", "Holzalm"] {
      precondition(seen.contains(name), "Missing \(name) in the overview")
    }
  }
}
