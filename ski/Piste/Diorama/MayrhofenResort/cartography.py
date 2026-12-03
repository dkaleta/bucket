"""Generalize the piste network in projected metres before it is draped on the DEM."""

from collections import defaultdict
from itertools import combinations, pairwise

import numpy as np
from scipy.interpolate import CubicHermiteSpline
from scipy.ndimage import gaussian_filter1d
from scipy.spatial import KDTree
from shapely import STRtree, line_merge
from shapely.geometry import LineString, MultiLineString, Point


def distances(points):
    return np.r_[0, np.linalg.norm(np.diff(points, axis=0), axis=1).cumsum()]


def unit(vector):
    return vector / max(0.001, np.linalg.norm(vector))


def retained_paths(runs, lifts):
    paths, owners = [], []
    for owner, run in enumerate(runs):
        if not run["lines"]:
            continue
        merged = line_merge(MultiLineString(run["lines"]))
        parts = merged.geoms if merged.geom_type == "MultiLineString" else [merged]
        for part in sorted(parts, key=lambda p: -p.length):
            if part.length > 0.1:
                owners.append(owner)
                paths.append(part)
    transfers = {i for i, r in enumerate(runs) if r["name"] == "Connecting pistes"}
    stations = STRtree(
        [
            Point(line[end])
            for lift in lifts
            for line in lift["lines"]
            for end in (0, -1)
        ]
    )
    tree = STRtree(paths)
    kept = []
    for i, line in enumerate(paths):
        owner = owners[i]
        # Keep the principal alignment of every named facility, including short practice pistes.
        if owner not in transfers and i == owners.index(owner):
            kept.append(i)
            continue
        ends = [Point(p) for p in (line.coords[0], line.coords[-1])]
        linked = [
            any(
                j != i and (owners[j] not in transfers or paths[j].length >= 80)
                for j in tree.query(p, predicate="dwithin", distance=26)
            )
            for p in ends
        ]
        station = [
            stations.geometries[stations.nearest(p)].distance(p) < 65 for p in ends
        ]
        if owner in transfers:
            # Long station approaches matter. Tiny service-area loops and one-ended
            # connecting traces add clutter and imply a choice with no destination.
            if (
                line.length < 55
                or line.is_ring
                or not all(a or b for a, b in zip(linked, station))
                or not any(linked)
            ):
                continue
            trunk = [
                paths[j]
                for j in tree.query(line, predicate="dwithin", distance=15)
                if owners[j] not in transfers
            ]
            if trunk and line.difference(MultiLineString(trunk).buffer(15)).length < 25:
                continue
        elif line.length < 125 and (not all(linked) or line.length < 32):
            continue
        kept.append(i)
    # Protect direct transfers between named pistes. A 13 m branch may be
    # their only shared junction even when the rest of each descent is long.
    named_nodes = defaultdict(set)
    for i, line in enumerate(paths):
        if owners[i] not in transfers:
            for point in line.coords:
                named_nodes[point].add(i)
    retained = set(kept)
    meetings = defaultdict(list)
    for indices in named_nodes.values():
        for i in indices:
            for j in indices:
                if owners[i] < owners[j]:
                    meetings[owners[i], owners[j]].append((i, j))
    for options in meetings.values():
        if not any(i in retained and j in retained for i, j in options):
            chosen = min(
                options,
                key=lambda pair: (
                    sum(paths[i].length for i in pair if i not in retained),
                    pair,
                ),
            )
            retained.update(chosen)
    kept = sorted(retained)
    return [paths[i] for i in kept], [owners[i] for i in kept]


def junction_stops(paths, elevation):
    tree = STRtree(paths)
    neighbours = defaultdict(set)
    for line in paths:
        for a, b in pairwise(line.coords):
            if a != b:
                neighbours[a].add(b)
                neighbours[b].add(a)

    # Insert missing junction vertices into the host line. Only close loose ends;
    # parallel runs and genuine base/station termini retain their own alignment.
    junctions = {p for p, adjacent in neighbours.items() if len(adjacent) > 2}
    stops = [{} for _ in paths]
    for i, line in enumerate(paths):
        for end, measure in [(0, 0.0), (-1, line.length)]:
            xy = line.coords[end]
            junctions.add(xy)
            if len(neighbours[xy]) != 1:
                continue
            point = Point(xy)
            forward = unit(
                np.array(xy)
                - np.array(
                    line.interpolate(
                        min(22, line.length / 2)
                        if end == 0
                        else max(0, line.length - 22)
                    ).coords[0]
                )
            )
            candidates = []
            for j in tree.query(point, predicate="dwithin", distance=28):
                if j == i or paths[j].length < 65:
                    continue
                host = paths[j]
                along = host.project(point)
                hit = host.interpolate(along)
                gap = hit.distance(point)
                if gap < 0.05 or min(along, host.length - along) < 1:
                    continue
                target = np.array(hit.coords[0])
                if np.dot(forward, unit(target - xy)) < 0.22:
                    continue
                if abs(elevation(target) - elevation(xy)) > 8:
                    continue
                candidates.append((gap, j, along, tuple(target)))
            if candidates:
                _, j, along, target = min(candidates)
                stops[i][round(measure, 5)] = target
                stops[j][round(along, 5)] = target

    return junctions, stops


def join_close_forks(paths, owners, junctions, stops):
    sections = []
    clusters = {}
    short_links = []
    for i, line in enumerate(paths):
        coords = np.array(line.coords)
        axis = distances(coords)
        pins = {
            round(s, 5): tuple(p) for s, p in zip(axis, coords) if tuple(p) in junctions
        }
        pins.update(stops[i])
        cuts = sorted(pins.items())
        sections.append((coords, axis, cuts))
        for (lo, a), (hi, b) in pairwise(cuts):
            for p in (a, b):
                clusters.setdefault(p, {p})
            if hi - lo <= 30:
                short_links.append((hi - lo, a, b))

    # Contract only survey-connected knots into a single fork. Nearby
    # independent traverses on the same hillside must stay separate.
    protected = {
        p
        for i, line in enumerate(paths)
        if line.length < 45 and owners.count(owners[i]) == 1
        for p in (line.coords[0], line.coords[-1])
    }
    for _, a, b in sorted(short_links):
        if clusters[a] is clusters[b] or a in protected or b in protected:
            continue
        combined = clusters[a] | clusters[b]
        if any(
            np.linalg.norm(np.subtract(p, q)) > 38
            for p in clusters[a]
            for q in clusters[b]
        ):
            continue
        for p in combined:
            clusters[p] = combined
    centers = {
        p: tuple(np.mean(sorted(group), axis=0)) for p, group in clusters.items()
    }
    return sections, centers


def round_sections(sections, centers, elevation):
    arcs, incident = [], defaultdict(list)
    for i, (coords, axis, cuts) in enumerate(sections):
        for (lo, a), (hi, b) in pairwise(cuts):
            a, b = centers[a], centers[b]
            if a == b and hi - lo < 60:
                continue
            middle = coords[(axis > lo + 0.1) & (axis < hi - 0.1)]
            raw = np.vstack([a, middle, b])
            if np.linalg.norm(np.diff(raw, axis=0), axis=1).sum() < 1:
                continue
            # Generalize GPS corners, then round them over a physical distance.
            raw = np.asarray(LineString(raw).simplify(4).coords)
            d = distances(raw)
            step = np.linspace(0, d[-1], max(3, int(np.ceil(d[-1] / 7)) + 1))
            pts = np.column_stack([np.interp(step, d, col) for col in raw.T])
            smooth = gaussian_filter1d(
                pts, min(20, d[-1] / 5) / (step[1] - step[0]), axis=0, mode="nearest"
            )
            # Keep every surveyed junction exact and preserve the local tangent.
            for end, dist in [(0, step), (-1, step[-1] - step)]:
                smooth += np.outer(
                    np.maximum(0, 1 - dist / (d[-1] * 0.5)) ** 2, pts[end] - smooth[end]
                )
            idx = len(arcs)
            arcs.append((i, smooth))
            for end, key in [(0, a), (-1, b)]:
                away = smooth if end == 0 else smooth[::-1]
                look = away[min(len(away) - 1, 4)]
                incident[key].append(
                    (idx, end, unit(look - away[0]), elevation(look) - elevation(key))
                )

    return arcs, incident


def blend_forks(arcs, incident):
    # Keep the through-piste tangent continuous even at a four-way junction.
    # A terminating branch can then join that through-line from uphill.
    for branches in incident.values():
        for idx, end, heading, _ in branches:
            same = [
                other
                for other in branches
                if other[0] != idx and arcs[other[0]][0] == arcs[idx][0]
            ]
            if len(same) != 1 or np.dot(heading, same[0][2]) > 0.35:
                continue
            points = arcs[idx][1] if end == 0 else arcs[idx][1][::-1]
            d = distances(points)
            target = unit(heading - same[0][2])
            weight = np.maximum(0, 1 - d / min(64, d[-1] * 0.45)) ** 2
            points += np.outer(d * weight, target - heading)

    # Ease an incoming fork into its downhill continuation over the final few
    # metres. Preserve the surveyed bend on hairpins and the angle of crossings.
    for branches in incident.values():
        if len(branches) != 3:
            continue
        downhill = [branch for branch in branches if branch[3] < -0.35]
        if len(downhill) != 1:
            continue
        tangent = -downhill[0][2]
        for idx, end, heading, rise in branches:
            if rise <= 0 or np.dot(heading, tangent) < 0.15:
                continue
            points = arcs[idx][1] if end == 0 else arcs[idx][1][::-1]
            d = distances(points)
            reach = min(48, d[-1] * 0.45)
            weight = np.maximum(0, 1 - d / reach) ** 2
            points += np.outer(d * weight, tangent - heading)


def style_runs(runs, lifts, elevation):
    paths, owners = retained_paths(runs, lifts)
    junctions, stops = junction_stops(paths, elevation)
    sections, centers = join_close_forks(paths, owners, junctions, stops)
    arcs, incident = round_sections(sections, centers, elevation)
    blend_forks(arcs, incident)
    result = defaultdict(list)
    for i, points in arcs:
        result[i].append(points)
    for r in runs:
        r["lines"] = []
    for i, pieces in result.items():
        # Reassemble each original alignment for stable label placement and end caps.
        points = np.vstack([pieces[0]] + [p[1:] for p in pieces[1:]]).round(2)
        if elevation(points[0]) < elevation(points[-1]):
            points = points[::-1]
        runs[owners[i]]["lines"].append(points.tolist())
    runs[:] = [r for r in runs if r["lines"] or r["name"] != "Connecting pistes"]


def simplify_practice_areas(runs, elevation):
    """Draw one representative trail through each learning area at resort scale."""
    contacts = defaultdict(set)
    for owner, run in enumerate(runs):
        for line in run["lines"]:
            for point in line:
                contacts[tuple(point)].add(owner)

    for owner, run in enumerate(runs):
        if run["name"] not in {"Übungsland Penken", "Ahorn Übungsgelände"}:
            continue
        candidates = []
        for line in run["lines"]:
            # A junction in the interior of a trace can be a better terminus
            # than the short spur beyond it. Never bridge between source traces.
            joins = [i for i, p in enumerate(line) if contacts[tuple(p)] - {owner}]
            ends = sorted({0, len(line) - 1, *joins})
            for start, end in combinations(ends, 2):
                points = line[start : end + 1]
                path = LineString(points)
                if path.is_ring or not path.is_simple or path.length < 40:
                    continue
                fall = elevation(points[0]) - elevation(points[-1])
                if fall < 1:
                    continue
                # Prefer a through connection, then a substantial descent,
                # penalizing repeated uphill travel and tight detours.
                heights = np.array([elevation(p) for p in points])
                climb = np.maximum(np.diff(heights), 0).sum()
                directness = (
                    np.linalg.norm(np.subtract(points[0], points[-1])) / path.length
                )
                entry = contacts[tuple(points[0])] - {owner}
                exit_runs = contacts[tuple(points[-1])] - {owner}
                rank = (
                    bool(entry and exit_runs and len(entry | exit_runs) > 1),
                    bool(entry or exit_runs),
                    (fall - climb) * directness,
                    path.length,
                )
                candidates.append((rank, points))
        if not candidates:
            raise ValueError(f"No continuous practice descent for {run['name']}")
        run["lines"] = [max(candidates, key=lambda candidate: candidate[0])[1]]
        run["practiceArea"] = True


def remove_small_return_loops(runs):
    """Clip short excursions that return to the same vertex and serve no junction."""
    owners = defaultdict(set)
    for i, run in enumerate(runs):
        for j, line in enumerate(run["lines"]):
            for p in line:
                owners[tuple(p)].add((i, j))
    for i, run in enumerate(runs):
        for j, line in enumerate(run["lines"]):
            kept = []
            seen = {}
            for pt in line:
                point = tuple(pt)
                start = seen.get(point)
                if start is not None:
                    loop = kept[start:] + [point]
                    if (
                        len(loop) > 1
                        and LineString(loop).length <= 75
                        and not any(owners[q] - {(i, j)} for q in loop[1:-1])
                        and len(loop) < len(line)
                    ):
                        for q in kept[start + 1 :]:
                            seen.pop(q, None)
                        del kept[start + 1 :]
                        continue
                seen[point] = len(kept)
                kept.append(point)
            if len(kept) > 1:
                line[:] = kept


def terminal_curve(knots, incoming):
    """Interpolate through the station joins, matching the upstream ribbon tangent."""
    arc = distances(knots)
    if min(np.diff(arc)) < 0.2:
        return None
    tangents = [
        incoming,
        *map(unit, knots[2:] - knots[:-2]),
        unit(knots[-1] - knots[-2]),
    ]
    spline = CubicHermiteSpline(arc, knots, tangents)
    # Include the knots themselves so adjacent piste meshes meet exactly.
    samples = np.unique(
        np.r_[arc, np.linspace(0, arc[-1], int(np.ceil(arc[-1] / 5)) + 1)]
    )
    return spline(samples).round(2)


def straighten_end(points, joins, siblings, station_ends, elevation, movable, edits):
    """Inspect one end. points[0] is the tip, with distance increasing into the run."""
    axis = distances(points)
    window = np.flatnonzero((axis >= 24) & (axis <= min(145, axis[-1] * 0.39)))
    if not len(window):
        return points
    station_distance = station_ends.query(points[0])[0]
    if not joins[0] and station_distance > 65:
        return points
    tip_heading = unit(points[np.argmin(abs(axis - 18))] - points[0])
    directions = np.diff(points[: window[-1] + 1], axis=0)
    turns = np.minimum.accumulate([np.dot(unit(v), tip_heading) for v in directions])
    heights = np.array([elevation(p) for p in points[: window[-1] + 1]])
    relief = np.maximum.accumulate(heights) - np.minimum.accumulate(heights)
    chord = np.linalg.norm(points[window] - points[0], axis=1)
    # A tight reversal and excess travel in a low-relief arrival area distinguish
    # station circulation from a skiable switchback descending a steep face.
    folds = window[
        (chord <= 65)
        & (chord <= 0.76 * axis[window])
        & (axis[window] - chord >= 18)
        & (turns[window - 1] < -0.36)
        & (relief[window] <= 9)
    ]
    if not len(folds):
        return points

    # If the tip returns to an already reached piste, finish at the earlier fork.
    # Keep other transfer points in the approach so their runs stay connected.
    redundant = [
        k
        for k in folds
        if joins[0] and (joins[0].issubset(joins[k]) or joins[0] & joins[k] & siblings)
    ]
    # A teaching or boarding turn can curl back from a piste junction to the
    # lift marker. Use the junction as the mapped end within the same landing.
    if not joins[0] and station_distance <= 5:
        redundant = [
            k
            for k in range(1, folds[-1] + 1)
            if joins[k] and np.linalg.norm(points[k] - points[0]) <= 30
        ]
    finish = redundant[-1] if redundant else 0
    if finish and not any(joins[1:finish]):
        return points[finish:]
    start = np.searchsorted(axis, axis[finish] + 70 if finish else axis[folds[-1]] + 30)
    if start >= len(points) - 1:
        return points
    pins = [k for k in range(start - 1, 0, -1) if joins[k] and k != finish]
    moves = {}
    station_merge = (
        finish
        and pins
        and all(k < finish and tuple(points[k]) in movable for k in pins)
    )
    if station_merge:
        # Follow the incoming descent into a busy landing. Stop extending upstream
        # at the first independent junction or when leaving the station area.
        for k in range(start + 1, len(points) - 1):
            if (
                axis[k] - axis[finish] > 200
                or joins[k]
                or station_ends.query(points[k])[0] > 60
            ):
                break
            heading = unit(points[k] - points[k + 1])
            if np.dot(heading, unit(points[finish] - points[k])) > 0.55:
                start = k
        replacement = terminal_curve(
            points[[start, finish]], unit(points[start] - points[start + 1])
        )
        if replacement is None:
            return points
        along = distances(replacement)
        sites = replacement[(along >= 12) & (along <= along[-1] - 15)]
        if not len(sites):
            return points
        for k in pins:
            target = sites[np.argmin(np.linalg.norm(sites - points[k], axis=1))]
            if (
                np.linalg.norm(target - points[k]) > 52
                or abs(elevation(target) - elevation(points[k])) > 6
            ):
                return points
            moves[tuple(points[k])] = target
    else:
        if finish:
            heading = unit(points[finish] - points[start])
            pins.sort(key=lambda k: np.dot(points[k] - points[start], heading))
        replacement = terminal_curve(
            points[[start, *pins, finish]], unit(points[start] - points[start + 1])
        )
    if replacement is None:
        return points
    smooth = LineString(replacement)
    old = LineString(points[: start + 1])
    if (
        not smooth.is_simple
        or old.length - smooth.length < 12
        or smooth.hausdorff_distance(old) > (85 if station_merge else 45)
    ):
        return points
    old_heights = [elevation(p) for p in points[: start + 1]]
    new_heights = [elevation(p) for p in replacement]
    if (
        min(new_heights) < min(old_heights) - 2
        or max(new_heights) > max(old_heights) + 2
    ):
        return points
    edits.update(moves)
    return np.vstack((replacement[::-1], points[start + 1 :]))


def simplify_terminal_hooks(runs, lifts, elevation):
    lines = [line for run in runs for line in run["lines"]]
    run_ids = [i for i, run in enumerate(runs) for _ in run["lines"]]
    owners = defaultdict(set)
    for i, line in enumerate(lines):
        for p in line:
            owners[tuple(p)].add(i)
    stations = KDTree(
        [p for lift in lifts for line in lift["lines"] for p in (line[0], line[-1])]
    )
    ends = defaultdict(set)
    for i, line in enumerate(lines):
        for point in (line[0], line[-1]):
            ends[tuple(point)].add(i)
    edits = {}
    for i, line in enumerate(lines):
        movable = {
            p for p in ends if owners[p] - ends[p] == {i} and stations.query(p)[0] > 12
        }
        points = np.asarray(line)
        siblings = {
            j for j, owner in enumerate(run_ids) if owner == run_ids[i] and j != i
        }
        for _ in range(2):
            joins = [owners.get(tuple(p), set()) - {i} for p in points]
            points = straighten_end(
                points, joins, siblings, stations, elevation, movable, edits
            )[::-1]
        line[:] = points.tolist()
    # Ease each incident endpoint onto its relocated junction. The influence
    # stops before the next shared vertex, even on very short transfer lines.
    for line in lines:
        points = np.asarray(line)
        for _ in range(2):
            target = edits.get(tuple(points[0]))
            if target is not None:
                arc = distances(points)
                stop = next(
                    (
                        k
                        for k, p in enumerate(points[1:], 1)
                        if len(owners.get(tuple(p), ())) > 1
                    ),
                    len(points) - 1,
                )
                radius = min(60, arc[stop], arc[-1] * 0.5)
                if radius > 0:
                    points += np.outer(
                        np.maximum(0, 1 - arc / radius) ** 2, target - points[0]
                    )
            points = points[::-1]
        line[:] = points.round(2).tolist()


def place_numbers(runs, lifts):
    """Offer the renderer label sites away from forks, crossings and lift terminals."""
    lift_lines = MultiLineString([p for lift in lifts for p in lift["lines"]])
    for run in runs:
        if not run["number"]:
            continue
        other_runs = [
            LineString(p) for other in runs if other is not run for p in other["lines"]
        ]
        tree = STRtree(other_runs)
        anchors = []
        for coords in run["lines"][:4]:
            line = LineString(coords)
            for lo, hi in [(0.32, 0.68), (0.68, 0.86), (0.14, 0.32)]:
                sites = [
                    line.interpolate(f, normalized=True)
                    for f in np.linspace(lo, hi, 13)
                ]

                nearby = tree.nearest(sites)
                clearance = [
                    min(110, site.distance(other_runs[j]))
                    + 0.2 * min(60, site.distance(lift_lines))
                    for site, j in zip(sites, nearby)
                ]
                site = sites[np.argmax(clearance)]
                anchors.append(np.round(site.coords[0], 2).tolist())
        run["labelSites"] = anchors
