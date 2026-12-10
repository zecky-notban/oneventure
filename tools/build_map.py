#!/usr/bin/env python3
"""Convert a raw Overpass OSM XML extract into the compact binary the SmarTour
Flutter app loads.

The source extract (``map``) is ~119 MB of XML covering the whole Philippines.
Almost none of that is cartography: it is per-element version/timestamp/
changeset/user metadata plus 101,500 ways of which only a few tag classes are
drawable. This script clips it to the region the app is about, keeps only
drawable geometry, projects to Web Mercator, quantises to a normalised int32
grid, simplifies it, delta+varint encodes it, and writes a blob small enough to
bundle as a Flutter asset.

Rebuilding the shipped asset
----------------------------

    python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \\
        --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0

``--bounds`` is not optional in practice. The extract's own declared bounds run
~10 km further south than SmarTour covers, into Santa Maria and Ilocos Sur
South, and without an explicit box those towns are paid for in asset size,
decode time and every frame of panning. The shipped box covers Vigan, Bantay,
Caoayan, San Vicente, San Ildefonso, Santo Domingo, Magsingal, San Juan,
Cabugao and Sinait.

It is a rectangle, not a district outline: the extract carries no admin
boundaries (4 ways, 0 multipolygons), so an inland municipality surrounded by
wanted ones — Santo Tomas — stays in. Cutting that out needs polygon clipping
against boundary data the extract does not contain.

``--bounds-margin 0`` matters. The margin is added on top of ``--bounds``, so
leaving it at the 0.01 default silently re-widens the box you just set.

Binary format (little-endian). Reader: lib/core/map/map_data.dart

    magic        4 bytes  b'STMP'
    version      u8
    bounds       4 x f64  minLon, minLat, maxLon, maxLat (degrees)
    stringCount  u32
    strings      stringCount x (u16 byteLen + utf8)
    layerCount   u8
    layers       layerCount x layerHeader followed by featureCount features
    pointCount   u32
    points       pointCount x (varint dx, varint dy)  zigzag, delta encoded
    poiCount     u32
    pois         poiCount x (varint pointIdx, u8 class, u16 labelStrIdx)

layerHeader::

    u16         nameStrIdx
    u32         featureCount
    u8          classCount
    classCount  x u8 minZoom      absolute slippy zoom, class is hidden below it

feature record::

    u8          class
    u8          flags    bit0 closed(area), bit1 labelled
    u16         labelStrIdx   0xFFFF = none
    varint      pointCount
    varint      pointStart    index into the shared point pool

Coordinates in the pool are normalised int32: x spans 0..2^31-1 left-to-right
across the longitude range, y spans 0..2^31-1 top-to-bottom across the
Mercator latitude range. Flutter only needs ``screen = world * scale + offset``.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import struct
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Iterator

MAGIC = b"STMP"
VERSION = 1
INT_MAX = 2**31 - 1
NO_LABEL = 0xFFFF

# Draw order, back to front.
LAYER_ORDER = ["landuse", "green", "water", "building", "waterway", "highway"]

# Absolute slippy-map zoom levels, matching lib/core/map/map_camera.dart where
# `scale = 2**zoom` pixels per world unit and one world unit is the whole
# extract (~20 km across). On a ~390 px phone that gives roughly:
#
#   z8   whole district      z13  ~1 km (neighbourhood)
#   z11  ~4 km (town)        z14  ~500 m   -> buildings switch on here
#
# Layers must be visible at low zoom or the district overview renders blank.
Z_AREA = 8
Z_PRIMARY = 9
Z_SECONDARY = 10
Z_TERTIARY = 10
Z_RESIDENTIAL = 11
Z_MINOR = 12
Z_SERVICE = 13
Z_WATERWAY = 10
Z_CREEK = 12
Z_BUILDING = 14

# highway value -> (class id, minimum zoom)
HIGHWAY_CLASSES = {
    "motorway": (0, Z_AREA),
    "trunk": (1, Z_AREA),
    "primary": (2, Z_PRIMARY),
    "secondary": (3, Z_SECONDARY),
    "tertiary": (4, Z_TERTIARY),
    "residential": (5, Z_RESIDENTIAL),
    "unclassified": (6, Z_MINOR),
    "living_street": (7, Z_MINOR),
    "pedestrian": (8, Z_MINOR),
    "service": (9, Z_SERVICE),
    "footway": (10, Z_SERVICE),
    "track": (11, Z_SERVICE),
    "path": (11, Z_SERVICE),
    "steps": (11, Z_SERVICE),
    "cycleway": (11, Z_SERVICE),
    "bridleway": (11, Z_SERVICE),
}

WATERWAY_CLASSES = {
    "river": (0, Z_WATERWAY),
    "canal": (1, Z_RESIDENTIAL),
    "stream": (2, Z_CREEK),
    "ditch": (2, Z_CREEK),
    "drain": (2, Z_CREEK),
}

GREEN_LEISURE = {"park", "garden", "pitch", "playground", "recreation_ground",
                 "golf_course", "nature_reserve", "dog_park"}
WATER_NATURAL = {"water", "bay", "wetland", "strait"}
WATER_LANDUSE = {"reservoir", "basin"}
GREEN_LANDUSE = {"forest", "grass", "meadow", "village_green",
                 "recreation_ground", "allotments", "orchard", "vineyard"}

POI_KEYS = ("place", "tourism", "historic", "amenity", "shop", "leisure",
            "natural", "man_made", "office", "public_transport", "craft")


# --------------------------------------------------------------------------- #
# Geometry
# --------------------------------------------------------------------------- #

def mercator_y(lat: float) -> float:
    lat = max(min(lat, 85.05112878), -85.05112878)
    return math.log(math.tan(math.pi / 4 + math.radians(lat) / 2)) * 6378137.0


def to_mercator(lon: float, lat: float) -> tuple[float, float]:
    return lon * 6378137.0 * math.pi / 180.0, mercator_y(lat)


def _perp_distance(px, py, ax, ay, bx, by) -> float:
    dx, dy = bx - ax, by - ay
    if dx == 0 and dy == 0:
        return math.hypot(px - ax, py - ay)
    t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def douglas_peucker(points, tolerance):
    """Iterative DP. Recursion overflows on the long coastline and river ways
    in this extract, so this keeps an explicit stack."""
    if len(points) < 3:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        if last <= first + 1:
            continue
        ax, ay = points[first]
        bx, by = points[last]
        best_i, best_d = -1, -1.0
        for i in range(first + 1, last):
            d = _perp_distance(points[i][0], points[i][1], ax, ay, bx, by)
            if d > best_d:
                best_i, best_d = i, d
        if best_d > tolerance and best_i != -1:
            keep[best_i] = True
            stack.append((first, best_i))
            stack.append((best_i, last))
    return [p for p, k in zip(points, keep) if k]


def drop_close_points(points, epsilon):
    if len(points) < 2:
        return list(points)
    out = [points[0]]
    for p in points[1:]:
        if math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) > epsilon:
            out.append(p)
    return out


def polygon_area(points) -> float:
    total = 0.0
    n = len(points)
    for i in range(n):
        x1, y1 = points[i]
        x2, y2 = points[(i + 1) % n]
        total += x1 * y2 - x2 * y1
    return total / 2.0


def ring_length(points, closed: bool) -> float:
    if len(points) < 2:
        return 0.0
    total = sum(math.hypot(points[i + 1][0] - points[i][0],
                           points[i + 1][1] - points[i][1])
                for i in range(len(points) - 1))
    if closed:
        total += math.hypot(points[0][0] - points[-1][0],
                            points[0][1] - points[-1][1])
    return total


# --------------------------------------------------------------------------- #
# Varint
# --------------------------------------------------------------------------- #

def write_varint(out: bytearray, value: int) -> None:
    if value < 0:
        raise ValueError("varint must be non-negative; zigzag first")
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return


def zigzag(value: int) -> int:
    """Zigzag so small negatives stay small.

    The usual ``(v << 1) ^ (v >> 31)`` only holds inside 32 bits. Python ints
    are arbitrary precision and map coordinates here span the full +/-2**31
    range, so a delta can exceed 2**32 and that form silently corrupts it.
    """
    return (value << 1) if value >= 0 else ((-value << 1) - 1)


# --------------------------------------------------------------------------- #
# Streaming parse
# --------------------------------------------------------------------------- #

def read_declared_bounds(path: Path) -> tuple[float, float, float, float] | None:
    """Pull the <bounds .../> the Overpass query declared.

    Essential, because the extract contains a small number of stray nodes up to
    ~150 km outside the query box (relations pulled in other regions). Taking
    min/max over every node would stretch the normalisation frame across half of
    the southern Philippines and destroy coordinate precision for the district.
    """
    head = path.open("r", encoding="utf-8", errors="replace").read(4096)
    m = re.search(
        r'<bounds\s+minlat="([-\d.]+)"\s+minlon="([-\d.]+)"'
        r'\s+maxlat="([-\d.]+)"\s+maxlon="([-\d.]+)"', head)
    if not m:
        return None
    return (float(m.group(2)), float(m.group(1)),
            float(m.group(4)), float(m.group(3)))   # lon/lat order


def iter_elements(path: Path, wanted: set[str]) -> Iterator[tuple[str, ET.Element]]:
    """Yield (tag, element) for tags in ``wanted``.

    Uses iterparse and clears both the element and the root each time so the
    113 MB file is never materialised as a tree.
    """
    context = ET.iterparse(str(path), events=("start", "end"))
    _, root = next(context)
    for event, elem in context:
        if event != "end" or elem.tag not in wanted:
            continue
        yield elem.tag, elem
        elem.clear()
        root.clear()


def classify(tags: dict[str, str]) -> tuple[str, int, int] | None:
    """Map tags to (layer, class, min_zoom), or None when not drawable."""
    if "building" in tags:
        return ("building", 0, Z_BUILDING)

    hw = tags.get("highway")
    if hw is not None:
        entry = HIGHWAY_CLASSES.get(hw)
        return None if entry is None else ("highway", entry[0], entry[1])

    if "waterway" in tags:
        entry = WATERWAY_CLASSES.get(tags["waterway"])
        return None if entry is None else ("waterway", entry[0], entry[1])

    if tags.get("natural") in WATER_NATURAL:
        return ("water", 0, Z_AREA)
    if tags.get("landuse") in WATER_LANDUSE:
        return ("water", 0, Z_AREA)
    water = tags.get("water")
    if water is not None and water not in ("ditch", "drain", "flowline"):
        return ("water", 0, Z_AREA)

    if tags.get("leisure") in GREEN_LEISURE:
        return ("green", 0, Z_AREA)
    if tags.get("landuse") in GREEN_LANDUSE:
        return ("green", 0, Z_AREA)
    if tags.get("landuse") is not None:
        return ("landuse", 0, Z_AREA)

    return None


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Convert an Overpass OSM XML extract to the SmarTour .stmp map blob.")
    ap.add_argument("source", type=Path)
    ap.add_argument("-o", "--output", type=Path, required=True)
    ap.add_argument("--building-tolerance", type=float, default=0.7,
                    help="DP tolerance in metres for building footprints")
    ap.add_argument("--line-tolerance", type=float, default=2.5,
                    help="DP tolerance in metres for lines")
    ap.add_argument("--area-tolerance", type=float, default=4.0,
                    help="DP tolerance in metres for area polygons")
    ap.add_argument("--min-building-area", type=float, default=20.0,
                    help="drop building footprints smaller than this (m^2)")
    ap.add_argument("--min-line-length", type=float, default=8.0,
                    help="drop line features shorter than this (m)")
    ap.add_argument("--bounds", default=None,
                    help="override the clip box as minLon,minLat,maxLon,maxLat; "
                         "defaults to the <bounds> the extract declares")
    ap.add_argument("--bounds-margin", type=float, default=0.01,
                    help="degrees to pad the clip box by")
    ap.add_argument("--layers", default="all",
                    help="comma-separated layers to keep, or 'all'. "
                         "Available: " + ",".join(LAYER_ORDER) +
                         ". Dropping 'building' cuts the asset by ~90%% and is "
                         "the fastest map; it also removes the ability to show "
                         "individual footprints at street zoom.")
    ap.add_argument("--building-filter", choices=("named", "all"), default="named",
                    help="'named' (default) keeps only building footprints that "
                         "carry a `name` tag, i.e. places actually registered in "
                         "OSM. The 1st District has ~90k building footprints but "
                         "only ~400 with a name, so this drops the asset from "
                         "~3.8 MB to ~0.6 MB, cuts decode time to match, and "
                         "leaves nothing unnamed to draw or tap. 'all' keeps "
                         "every footprint.")
    ap.add_argument("--edits", default=None,
                    help="edits.json written by the map editor "
                         "(tools/map_editor). Applies layer exclusions, feature "
                         "and POI removals, and extra POIs. Lets the curated map "
                         "be rebuilt from the raw OSM extract instead of from a "
                         "hand-edited binary.")
    args = ap.parse_args()

    edits = {"excludedLayers": [], "removedFeatures": {}, "removedPois": [],
             "addedPois": []}
    if args.edits:
        with open(args.edits, "r", encoding="utf-8") as fh:
            loaded = json.load(fh)
        if loaded.get("format") != "smartour-map-edits":
            print(f"error: {args.edits} is not a smartour-map-edits file",
                  file=sys.stderr)
            return 1
        edits = loaded
        print(f"      edits: excluding {edits.get('excludedLayers') or 'none'}, "
              f"removing {sum(len(v) for v in edits.get('removedFeatures', {}).values()):,} "
              f"feature(s), {len(edits.get('removedPois') or []):,} poi(s), "
              f"adding {len(edits.get('addedPois') or [])} poi(s)",
              file=sys.stderr)

    wanted_layers = (
        list(LAYER_ORDER)
        if args.layers.strip().lower() == "all"
        else [s.strip() for s in args.layers.split(",") if s.strip()]
    )
    unknown = [s for s in wanted_layers if s not in LAYER_ORDER]
    if unknown:
        print(f"error: unknown layer(s) {unknown}; "
              f"choose from {LAYER_ORDER} or 'all'", file=sys.stderr)
        return 1
    if not wanted_layers:
        print("error: --layers selected nothing", file=sys.stderr)
        return 1

    # An excluded layer is dropped outright, regardless of --layers.
    excluded = set(edits.get("excludedLayers") or [])
    for name in excluded:
        if name in wanted_layers:
            wanted_layers.remove(name)
    removed_features = {
        k: set(v) for k, v in (edits.get("removedFeatures") or {}).items()
    }
    removed_pois = set(edits.get("removedPois") or [])
    print(f"      keeping layers: {', '.join(wanted_layers)}", file=sys.stderr)
    if excluded:
        print(f"      excluded by edits: {', '.join(sorted(excluded))}",
              file=sys.stderr)

    if not args.source.is_file():
        print(f"error: {args.source} not found", file=sys.stderr)
        return 1

    if args.bounds:
        try:
            min_lon, min_lat, max_lon, max_lat = (
                float(v) for v in args.bounds.split(","))
        except ValueError:
            print("error: --bounds must be minLon,minLat,maxLon,maxLat",
                  file=sys.stderr)
            return 1
    else:
        declared = read_declared_bounds(args.source)
        if declared is None:
            print("warning: no <bounds> in the extract; falling back to all "
                  "nodes. Stray nodes may wreck coordinate precision.",
                  file=sys.stderr)
        min_lon, min_lat, max_lon, max_lat = declared or (
            float("inf"), float("inf"), float("-inf"), float("-inf"))

    m = args.bounds_margin
    clip_min_lon, clip_min_lat = min_lon - m, min_lat - m
    clip_max_lon, clip_max_lat = max_lon + m, max_lat + m

    # ---- pass 1: every node inside the clip box ---------------------------
    print(f"[1/3] nodes from {args.source}", file=sys.stderr)
    node_xy: dict[int, tuple[float, float]] = {}
    stray_nodes = 0
    for tag, elem in iter_elements(args.source, {"node"}):
        lat = float(elem.get("lat"))
        lon = float(elem.get("lon"))
        if not (clip_min_lon <= lon <= clip_max_lon
                and clip_min_lat <= lat <= clip_max_lat):
            stray_nodes += 1
            continue
        node_xy[int(elem.get("id"))] = (lon, lat)
    if not node_xy:
        print("error: no nodes parsed inside the bounds -- is this OSM XML?",
              file=sys.stderr)
        return 1
    print(f"      {len(node_xy):,} nodes kept, {stray_nodes:,} stray dropped",
          file=sys.stderr)
    print(f"      bounds {clip_min_lon:.4f},{clip_min_lat:.4f} .. "
          f"{clip_max_lon:.4f},{clip_max_lat:.4f}", file=sys.stderr)

    # Normalisation frame in Mercator metres, anchored on the clip box rather
    # than the data extent so stray nodes cannot cost precision.
    #
    # Both spans are positive magnitudes. x runs west to east; y is flipped
    # (north to south) so that y=0 is the top of the map and matches screen
    # space, which keeps the Flutter side a plain scale-and-offset.
    origin_x = clip_min_lon * 6378137.0 * math.pi / 180.0
    span_x = (clip_max_lon - clip_min_lon) * 6378137.0 * math.pi / 180.0
    origin_y = mercator_y(clip_max_lat)
    span_y = origin_y - mercator_y(clip_min_lat)

    if span_x <= 0 or span_y <= 0:
        print(f"error: degenerate bounds -- span_x={span_x} span_y={span_y}",
              file=sys.stderr)
        return 1

    def quantise(mx: float, my: float) -> tuple[int, int]:
        fx = (mx - origin_x) / span_x
        fy = (origin_y - my) / span_y
        # A fraction outside [0,1] means the point fell outside the clip box,
        # which would blow up the int32 grid. Catch it here rather than writing
        # a silently corrupt blob.
        if not (-0.02 <= fx <= 1.02) or not (-0.02 <= fy <= 1.02):
            raise ValueError(
                f"point escaped the clip box: mercator=({mx:.1f}, {my:.1f}) "
                f"fraction=({fx:.4f}, {fy:.4f})")
        x = int(round(fx * 2 * INT_MAX)) - INT_MAX
        y = int(round(fy * 2 * INT_MAX)) - INT_MAX
        return x, y

    # ---- pass 2: ways, relations, POIs ----------------------------------
    print("[2/3] ways, relations, points of interest", file=sys.stderr)
    layers: dict[str, list[tuple[int, int, bool, str | None, list]]] = {
        name: [] for name in LAYER_ORDER
    }
    class_zoom: dict[str, dict[int, int]] = {name: {} for name in LAYER_ORDER}
    pois: list[tuple[str, str | None, tuple[int, int]]] = []
    member_nodes: dict[int, list[int]] = {}
    multipolygons: list[tuple[dict[str, str], list[int]]] = []

    n_ways = 0
    n_rels = 0
    dropped_building = 0
    dropped_unnamed = 0
    dropped_short = 0
    clipped_ways = 0
    labelled = 0
    edited_out = 0
    poi_ordinal = 0
    layer_ordinal = {name: 0 for name in LAYER_ORDER}
    named_only = args.building_filter == "named"

    for tag, elem in iter_elements(args.source, {"way", "relation", "node"}):
        if tag == "node":
            tags = {t.get("k"): t.get("v") for t in elem.findall("tag")}
            if not tags:
                continue
            key = next((k for k in POI_KEYS if k in tags), None)
            if key is None:
                continue
            lat = float(elem.get("lat"))
            lon = float(elem.get("lon"))
            if not (clip_min_lon <= lon <= clip_max_lon
                    and clip_min_lat <= lat <= clip_max_lat):
                continue
            # Store the tag *key* itself, not an index into a private namespace.
            # The reader resolves the POI class through the shared string table
            # (see the POI section in the header docs), so writing a local index
            # here made every POI report the wrong kind -- `place` came back as
            # whichever layer name happened to sit at that offset.
            # A dedicated counter, not `len(pois)`: skipping a removed POI would
            # otherwise leave the list length unchanged, so the next POI would
            # be tested against the same removed index and dropped too,
            # cascading through the whole list.
            ordinal = poi_ordinal
            poi_ordinal += 1
            if ordinal not in removed_pois:
                pois.append((key, tags.get("name"),
                             quantise(*to_mercator(lon, lat))))
            continue

        if tag == "relation":
            n_rels += 1
            tags = {t.get("k"): t.get("v") for t in elem.findall("tag")}
            if tags.get("type") != "multipolygon":
                continue
            info = classify(tags)
            if info is None or info[0] not in wanted_layers:
                continue
            outer = [int(m.get("ref")) for m in elem.findall("member")
                     if m.get("type") == "way" and m.get("role") in ("outer", "")]
            if outer:
                multipolygons.append((tags, outer))
            continue

        n_ways += 1
        refs = [int(nd.get("ref")) for nd in elem.findall("nd")]
        if len(refs) >= 2:
            # Needed by the multipolygon resolver later.
            member_nodes[int(elem.get("id"))] = refs
        tags = {t.get("k"): t.get("v") for t in elem.findall("tag")}
        if not tags:
            continue
        info = classify(tags)
        if info is None or len(refs) < 2:
            continue
        layer, cls, min_zoom = info
        if layer not in wanted_layers:
            continue

        # Drop the whole way if any node fell outside the clip box. Partially
        # resolving it would silently reshape the feature.
        if any(r not in node_xy for r in refs):
            clipped_ways += 1
            continue
        raw = [node_xy[r] for r in refs]
        if len(raw) < 2:
            continue

        is_area = layer in ("landuse", "green", "water", "building")
        tol = (args.building_tolerance if layer == "building"
               else args.area_tolerance if is_area else args.line_tolerance)
        pts = drop_close_points([to_mercator(lo, la) for lo, la in raw], tol)

        closed = False
        if is_area:
            # OSM repeats the first node to close a ring; drop it and let the
            # reader re-close via the flag. Saves one point per building.
            while len(pts) > 3 and math.hypot(pts[0][0] - pts[-1][0],
                                              pts[0][1] - pts[-1][1]) <= tol:
                closed = True
                pts.pop()
            if len(pts) < 3:
                continue
            if layer == "building" and abs(polygon_area(pts)) < args.min_building_area:
                dropped_building += 1
                continue
            simplified = douglas_peucker(pts, tol)
            if len(simplified) < 3:
                continue
            pts = simplified
        else:
            pts = douglas_peucker(pts, tol)
            if len(pts) < 2:
                continue
            if ring_length(pts, False) < args.min_line_length:
                dropped_short += 1
                continue

        label = tags.get("name")
        if label:
            labelled += 1

        # Editor deletions address features by position within the layer, in the
        # order they are emitted — the same ordering the blob stores and the
        # editor lists. Counted here, after every other filter has run, so the
        # indices line up with what the editor saw.
        ordinal = layer_ordinal[layer]
        layer_ordinal[layer] = ordinal + 1
        if ordinal in removed_features.get(layer, ()):
            edited_out += 1
            continue

        # Applied after the ordinal is taken so a rebuild with the editor's
        # removals addresses the same features it saw in the unfiltered blob.
        if layer == "building" and named_only and not label:
            dropped_unnamed += 1
            continue

        layers[layer].append((cls, min_zoom, closed, label,
                              [quantise(mx, my) for mx, my in pts]))
        class_zoom[layer][cls] = min_zoom

    # Resolve multipolygon relations (coastline, river basins).
    if multipolygons:
        print(f"      resolving {len(multipolygons):,} multipolygons",
              file=sys.stderr)
        for tags, member_refs in multipolygons:
            layer, cls, min_zoom = classify(tags)
            if layer not in wanted_layers:
                continue
            merged: list[tuple[float, float]] = []
            for ref in member_refs:
                seg = [node_xy[r] for r in member_nodes.get(ref, ())
                       if r in node_xy]
                if len(seg) < 2:
                    continue
                merc = [to_mercator(lo, la) for lo, la in seg]
                # Stitch only contiguous members; skip across a discontinuity.
                if merged and math.hypot(merged[-1][0] - merc[0][0],
                                         merged[-1][1] - merc[0][1]) > 1.0:
                    continue
                merged.extend(merc)
            if len(merged) < 3:
                continue
            tol = args.area_tolerance
            while len(merged) > 3 and math.hypot(merged[0][0] - merged[-1][0],
                                                 merged[0][1] - merged[-1][1]) <= tol:
                merged.pop()
            merged = douglas_peucker(merged, tol)
            if len(merged) < 3:
                continue
            # Multipolygons land after the ways in the same layer's ordering, so
            # they share the counter.
            ordinal = layer_ordinal[layer]
            layer_ordinal[layer] = ordinal + 1
            if ordinal in removed_features.get(layer, ()):
                edited_out += 1
                continue
            mp_label = tags.get("name")
            if layer == "building" and named_only and not mp_label:
                dropped_unnamed += 1
                continue
            layers[layer].append((cls, min_zoom, True, mp_label,
                                  [quantise(mx, my) for mx, my in merged]))
            class_zoom[layer][cls] = min_zoom

    print(f"      {n_ways:,} ways, {n_rels:,} relations, {len(pois):,} pois",
          file=sys.stderr)

    # Extra places added in the editor. These carry real coordinates, so they go
    # through the same projection as everything else.
    for extra in edits.get("addedPois") or []:
        lon = float(extra.get("lon", 0.0))
        lat = float(extra.get("lat", 0.0))
        if not (clip_min_lon <= lon <= clip_max_lon
                and clip_min_lat <= lat <= clip_max_lat):
            print(f"      warning: added poi '{extra.get('label')}' is outside "
                  f"the map bounds and was skipped", file=sys.stderr)
            continue
        pois.append((extra.get("kind") or "place", extra.get("label") or "",
                     quantise(*to_mercator(lon, lat))))
    if edits.get("addedPois"):
        print(f"      added {len(edits['addedPois'])} place(s) from edits",
              file=sys.stderr)
    if edited_out:
        print(f"      removed {edited_out:,} feature(s) per edits",
              file=sys.stderr)

    # ---- encode ----------------------------------------------------------
    print("[3/3] encoding", file=sys.stderr)

    # Emit only the requested layers, preserving draw order.
    out_layers = [n for n in LAYER_ORDER if n in wanted_layers]

    strings: list[str] = []
    string_index: dict[str, int] = {}

    def intern(text: str | None) -> int:
        if not text:
            return NO_LABEL
        idx = string_index.get(text)
        if idx is None:
            idx = len(strings)
            string_index[text] = idx
            strings.append(text)
        return idx

    # Intern the distinct POI tag keys *first*. The POI class field is a u8, so
    # their indices must stay below 256; interning them after ~1,600 layer and
    # feature labels would overflow it.
    poi_kind_idx: dict[str, int] = {}
    for kind, _label, _xy in pois:
        if kind not in poi_kind_idx:
            poi_kind_idx[kind] = intern(kind)
    overflow = [k for k, v in poi_kind_idx.items() if v > 0xFF]
    if overflow:
        raise ValueError(
            f"too many distinct POI tag keys for the u8 class field: {overflow}")

    layer_name_idx = [intern(n) for n in out_layers]
    pool: list[tuple[int, int]] = []

    layer_blocks: list[bytes] = []
    for li, name in enumerate(out_layers):
        feats = layers[name]
        zooms = class_zoom[name]
        block = bytearray()
        block += struct.pack("<H", layer_name_idx[li])
        block += struct.pack("<I", len(feats))
        if feats:
            max_cls = max(c for c, *_ in feats)
            block += struct.pack("<B", max_cls + 1)
            for c in range(max_cls + 1):
                block += struct.pack("<B", zooms.get(c, Z_BUILDING))
        else:
            block += struct.pack("<B", 0)
        for cls, _mz, closed, label, pts in feats:
            flags = (1 if closed else 0) | (2 if label else 0)
            block += struct.pack("<BBH", cls, flags, intern(label))
            write_varint(block, len(pts))
            write_varint(block, len(pool))
            pool.extend(pts)
        layer_blocks.append(bytes(block))

    poi_block = bytearray()
    poi_block += struct.pack("<I", len(pois))
    for kind, label, xy in pois:
        pool.append(xy)
        write_varint(poi_block, len(pool) - 1)
        poi_block += struct.pack("<BH", poi_kind_idx[kind], intern(label))

    point_block = bytearray()
    point_block += struct.pack("<I", len(pool))
    px = py = 0
    for x, y in pool:
        write_varint(point_block, zigzag(x - px))
        write_varint(point_block, zigzag(y - py))
        px, py = x, y

    header = bytearray()
    header += MAGIC
    header += struct.pack("<B", VERSION)
    header += struct.pack("<4d", clip_min_lon, clip_min_lat,
                          clip_max_lon, clip_max_lat)
    header += struct.pack("<I", len(strings))
    for text in strings:
        enc = text.encode("utf-8")
        header += struct.pack("<H", len(enc)) + enc
    header += struct.pack("<B", len(out_layers))

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with open(args.output, "wb") as fh:
        fh.write(header)
        for block in layer_blocks:
            fh.write(block)
        fh.write(point_block)
        fh.write(poi_block)

    size = args.output.stat().st_size
    out = sys.stderr
    print("", file=out)
    print(f"  source  {args.source.stat().st_size / 1e6:>10.1f} MB", file=out)
    print(f"  output  {size / 1e6:>10.2f} MB  {args.output}", file=out)
    print(f"  points  {len(pool):>10,}", file=out)
    print(f"  labels  {len(strings):>10,}", file=out)
    print(f"  pois    {len(pois):>10,}", file=out)
    print(f"  dropped tiny buildings {dropped_building:,}", file=out)
    if dropped_unnamed:
        print(f"  dropped unnamed bldgs  {dropped_unnamed:,}", file=out)
    print(f"  dropped short lines    {dropped_short:,}", file=out)
    print(f"  dropped clipped ways   {clipped_ways:,}", file=out)
    for name in out_layers:
        print(f"    {name:<9} {len(layers[name]):>8,}", file=out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
