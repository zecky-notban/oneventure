#!/usr/bin/env python3
"""Fork the OpenFreeMap `dark` style and retune it to the oneVenture palette.

Run this to refresh the bundled style after an upstream change::

    python tools/build_map_style.py

Writes ``frontend/assets/map/style/oneventure_dark.json``.

The upstream style is a neutral grey basemap. It looks good but reads as a
pasted-in foreign object next to the app's navy palette, so the layer paints
are remapped onto the tokens in ``core/theme/app_colors.dart``.

Two things are deliberately NOT touched:

* ``sources`` / ``glyphs`` / ``sprite`` — these stay pointed at OpenFreeMap. Only
  the *painting* is ours; the tile data is theirs.
* The layer list and its filters — i.e. what gets drawn and at which zoom. That
  is OpenFreeMap's cartographic judgement and re-deriving it by hand is how maps
  end up looking wrong at zoom 13.
"""

from __future__ import annotations

import json
import urllib.request
from pathlib import Path

SOURCE = "https://tiles.openfreemap.org/styles/dark"
REPO = Path(__file__).resolve().parent.parent
OUTPUT = REPO / "frontend" / "assets" / "map" / "style" / "oneventure_dark.json"

# Palette, mirroring core/theme/app_colors.dart and the old map road ramp.
BACKDROP = "rgb(13,19,29)"          # AppColors.background   #0D131D
SURFACE = "rgb(27,39,57)"          # AppColors.surfaceAlt  #1B2739
BORDER = "rgb(36,51,74)"           # AppColors.surfaceBorder #24334A
LANDUSE = "rgb(24,34,49)"          # landuse fill          #182231
GREEN = "rgb(22,44,36)"            # parks / wood          #162C24
WATER = "rgb(18,41,61)"            # water fill            #12293D
WATERLINE = "rgb(42,95,133)"       # rivers / streams
CYAN = "rgb(0,201,219)"            # AppColors.cyan — the one accent road class
CYAN_DIM = "rgb(42,127,140)"
TEXT = "rgb(147,161,181)"          # AppColors.textSecondary #93A1B5
TEXT_FAINT = "rgb(124,138,160)"    # AppColors.textFaint   #7C8AA0
DIVIDER = "rgb(30,42,58)"

# layer id -> {paint property: value}. Anything not listed keeps the upstream
# value, so an upstream restyle cannot silently drop a layer's colour.
OVERRIDES: dict[str, dict[str, str]] = {
    "background": {"background-color": BACKDROP},

    # Water
    "water": {"fill-color": WATER},
    "waterway": {"line-color": WATERLINE},
    "water_name": {
        "text-color": TEXT,
        "text-halo-color": BACKDROP,
    },

    # Land cover
    "landcover_ice_shelf": {"fill-color": BACKDROP},
    "landcover_glacier": {"fill-color": BACKDROP},
    "landuse_residential": {"fill-color": LANDUSE},
    "landcover_wood": {"fill-color": GREEN},
    "landuse_park": {"fill-color": GREEN},

    # Buildings kept, but given contrast against the backdrop. Upstream drew
    # them at rgb(10,10,10) on rgb(12,12,12) — nearly invisible. This lifts
    # them just enough to read as town texture at street zoom.
    "building": {
        "fill-color": SURFACE,
        "fill-outline-color": BORDER,
    },

    # Aeroway / piers — present but recessive
    "aeroway-taxiway": {"line-color": SURFACE},
    "aeroway-runway-casing": {"line-color": BORDER},
    "aeroway-area": {"fill-color": BACKDROP},
    "aeroway-runway": {"line-color": BACKDROP},
    "road_area_pier": {"fill-color": BACKDROP},
    "road_pier": {"line-color": BORDER},

    # Roads. The ramp climbs in lightness with importance, and motorway is the
    # one class allowed to take the accent colour.
    "highway_path": {"line-color": "rgb(42,55,67)"},
    "highway_minor": {"line-color": "rgb(43,59,73)"},
    "highway_major_casing": {"line-color": BORDER},
    "highway_major_inner": {"line-color": "rgb(60,80,100)"},
    "highway_major_subtle": {"line-color": "rgb(42,58,76)"},
    "highway_motorway_casing": {"line-color": BORDER},
    "highway_motorway_inner": {"line-color": CYAN},
    "highway_motorway_subtle": {"line-color": CYAN_DIM},

    # Railway
    "railway": {"line-color": "rgb(45,58,74)"},
    "railway_dashline": {"line-color": BACKDROP},
    "railway_minor": {"line-color": "rgb(45,58,74)"},
    "railway_minor_dashline": {"line-color": BACKDROP},
    "railway_transit": {"line-color": "rgb(45,58,74)"},
    "railway_transit_dashline": {"line-color": BACKDROP},

    # Labels
    "highway_name_other": {
        "text-color": TEXT_FAINT,
        "text-halo-color": BACKDROP,
    },
    "highway_name_motorway": {"text-color": TEXT},

    # Administrative boundaries
    "boundary_state": {"line-color": DIVIDER},
    "boundary_country_z0-4": {"line-color": DIVIDER},
    "boundary_country_z5-": {"line-color": DIVIDER},

    # Places
    "place_other": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_suburb": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_village": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_town": {"text-color": TEXT, "text-halo-color": BACKDROP},
    "place_city": {"text-color": TEXT, "text-halo-color": BACKDROP},
    "place_city_large": {"text-color": TEXT, "text-halo-color": BACKDROP},
    "place_state": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_country_other": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_country_minor": {"text-color": TEXT_FAINT, "text-halo-color": BACKDROP},
    "place_country_major": {"text-color": TEXT, "text-halo-color": BACKDROP},
}


def main() -> int:
    print(f"fetching {SOURCE}", flush=True)
    req = urllib.request.Request(SOURCE, headers={"User-Agent": "oneVenture/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        style = json.loads(resp.read().decode("utf-8"))

    applied, unknown = 0, []
    for layer in style.get("layers", []):
        lid = layer.get("id")
        paint = layer.get("paint")
        if not isinstance(paint, dict):
            continue
        for prop, value in OVERRIDES.get(lid, {}).items():
            if prop in paint:
                paint[prop] = value
                applied += 1
            else:
                unknown.append(f"{lid}.{prop}")

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(style, indent=2) + "\n", encoding="utf-8")

    size = OUTPUT.stat().st_size
    print(f"wrote {OUTPUT.relative_to(REPO)}  ({size / 1024:.1f} KB)")
    print(f"  layers      {len(style.get('layers', []))}")
    print(f"  overrides   {applied} paint properties")
    if unknown:
        # Usually means the upstream style renamed a property. Worth surfacing
        # rather than failing, because the rest of the retune still applied.
        print(f"  WARNING: no such paint property upstream: {sorted(set(unknown))}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
