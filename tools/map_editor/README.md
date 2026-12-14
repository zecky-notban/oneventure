# oneVenture Map Editor

A standalone, offline tool for curating the map blob the Flutter app loads.
Completely separate from `frontend/` and `backend/` — it shares nothing with
the app except the `.stmp` file format.

```
tools/
  build_map.py            raw OSM XML  ->  .stmp        (the compiler)
  map_editor/
    index.html            the editor                   (open in a browser)
    stmp.js               .stmp reader/writer          (shared with tests)
    edits.json            your saved edits              (create via Save)
    test/
      stmp.test.mjs       codec + editing unit tests
      pipeline.test.mjs   editor -> edits.json -> build_map.py round trip
```

## Quick start

Double-click `tools/map_editor/index.html`. No server, no install, no
dependencies — it is a static page plus one JS file.

1. **Open .stmp** and pick `frontend/assets/map/ilocos_sur.stmp`
   (or drag it onto the map area)
2. Make your edits
3. **Save .stmp** and/or **Save edits.json**

## What you can do

### Remove places and municipalities

| Want to… | How |
|---|---|
| Remove one building or road | Click it, then **Delete** (or press <kbd>Delete</kbd>) |
| Remove everything in an area | **Box delete** tool, drag over the town |
| Remove only polygons in an area | **Box delete**, then OK when asked |
| Remove a whole municipality | Click any feature in it → **Delete all around (1 km)** |
| Remove all places in a radius | Right-hand **Places** panel, hover a row, click ✕ |
| Remove an entire layer | Layer row → **x** |

Deletions are staged until you save. **Restore all** undoes everything at once.

### Add locations

1. **Add place** tool
2. Click anywhere on the map
3. Enter a name and a category (`place`, `tourism`, `historic`, `amenity`,
   `shop`, `leisure`, `food`, …)

Added places appear on the right-hand list and in the saved map. They show up in
the app under whatever category you gave them.

### Navigate

Drag to pan · scroll to zoom · double-click to zoom in · **Fit** resets.

## Two ways to save

### Save .stmp — immediate

Downloads a rewritten map. Copy it over the app's asset:

```
copy edited.stmp frontend\assets\map\ilocos_sur.stmp
```

Fastest path. Good for iterating.

### Save edits.json — reproducible

Downloads a small text file listing only what you changed. The map is then
rebuilt from the raw OSM extract, so you never lose track of where the data came
from:

```
python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp --edits tools/map_editor/edits.json
```

**Prefer this one.** `edits.json` is a few KB of readable JSON, so it diffs and
merges in git, whereas a `.stmp` is an opaque 4 MB binary. Reapplying it after
you pull new OSM data brings your deletions and additions forward automatically.

Both paths are equivalent in output. `Load edits.json` applies a saved set to a
freshly opened blob.

## Driving the build

```bash
# the shipped asset — the box matters, see below
python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \
    --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0

# every building footprint, including the 70k unnamed ones — 0.42 MB -> 3.4 MB
python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \
    --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0 \
    --building-filter all

# roads and water only — the smoothest map to pan, but no buildings at all
python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \
    --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0 \
    --layers landuse,green,water,waterway,highway

# curated via the editor
python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp \
    --bounds 120.340,17.495,120.528,17.890 --bounds-margin 0 \
    --edits tools/map_editor/edits.json
```

Useful flags:

| Flag | Effect |
|---|---|
| `--bounds minLon,minLat,maxLon,maxLat` | **Pass this.** The raw extract spans the whole Philippines; without a box you pay for the entire country. See below. |
| `--bounds-margin D` | Padding added *on top of* `--bounds`. Pass `0` when you have set an exact box, or you silently re-widen it. |
| `--building-filter named\|all` | `named` (default) keeps only building footprints that carry a `name` tag. The district has ~90k footprints and ~340 names, so this is what keeps the asset at 0.42 MB instead of 3.4 MB. `all` keeps everything. |
| `--layers a,b,c` | Keep only these layers. Dropping `building` also removes street-level footprints. |
| `--edits FILE` | Apply `edits.json`. |
| `--min-building-area M2` | Drop building footprints smaller than this. |
| `--line-tolerance M` | Douglas-Peucker tolerance for lines. Raise it for smaller files. |

### Why `--bounds` is not optional

The extract's declared `<bounds>` run about 10 km further south than oneVenture
covers, putting Santa Maria and Ilocos Sur South in the asset. The shipped box,
`120.340,17.495,120.528,17.890`, covers the eleven municipalities the app is
about — Vigan, Bantay, Caoayan, San Vicente, San Ildefonso, Santo Domingo,
Magsingal, San Juan, Cabugao and Sinait — and cuts the asset from 0.52 MB to
0.42 MB and the point pool from 57k to 45k.

It is a rectangle, not a district outline. The extract has no admin boundaries
(4 ways, 0 multipolygons), so **Santo Tomas** — an inland municipality
surrounded on every side by wanted towns — stays in. Removing it would need
polygon clipping against boundary data the extract does not contain.

### A note on `--building-filter` and `edits.json`

`--building-filter` does **not** shift feature positions within a layer. The
filter is applied after each feature is assigned its ordinal, so removals
recorded in `edits.json` still address the same features they did when you made
them. The same is true of `--layers`: removal positions only line up if you
rebuild with the same `--layers` you had open in the editor. If you drop
`building` from the build, also open the roads-only blob in the editor before
saving edits. The simplest rule: **pick your build flags first, then edit.**

## Tests

```bash
node tools/map_editor/test/stmp.test.mjs      # codec + editing
node tools/map_editor/test/pipeline.test.mjs  # editor -> edits.json -> rebuild
```

Both work against the real generated blob and skip themselves if it (or, for the
second, the raw `map` extract) is missing. They need only Node, which is already
on your machine.

## The `.stmp` format

Documented in full at the top of `stmp.js`. Short version: a header, a
deduplicated string table, then layers of features that all index into one shared
point pool. Coordinates are Web Mercator quantised to a normalised int32 grid and
delta+varint encoded, which is why a 119 MB XML extract becomes 0.42 MB.

Three implementations read it — `stmp.js` here, `tools/build_map.py`, and
`frontend/lib/core/map/map_data.dart` — and the tests assert they agree.

## Licence note

The map data is © OpenStreetMap contributors, ODbL. Attribution is required if
you publish the app.
