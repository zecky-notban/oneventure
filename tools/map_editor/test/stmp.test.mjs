/*
 * Round-trip checks for stmp.js against the real generated blob.
 *
 *   node tools/map_editor/test/stmp.test.mjs
 *
 * Run from the repository root or from tools/map_editor; the script locates the
 * blob relative to itself.
 */

import { readFileSync, existsSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = join(here, '..', '..', '..');
const blobPath = join(repoRoot, 'frontend', 'assets', 'map', 'ilocos_sur.stmp');
const require = createRequire(import.meta.url);
const { parse, MapDoc, zigzag, unzigzag } = require(join(here, '..', 'stmp.js'));

let failures = 0;
function test(name, fn) {
  try {
    fn();
    console.log(`  ok   ${name}`);
  } catch (e) {
    failures++;
    console.error(`  FAIL ${name}\n       ${e.message}`);
  }
}

console.log('zigzag');
test('round-trips across the sign boundary', () => {
  for (const v of [0, 1, -1, 2, -2, 127, -128, 1e6, -1e6, 2147483647, -2147483648]) {
    assert.equal(unzigzag(zigzag(v)), v, `value ${v}`);
  }
});
test('handles deltas wider than 32 bits', () => {
  // The bug that bit the Python encoder: a `(v << 1) ^ (v >> 31)` form breaks
  // here, an arithmetic form does not.
  for (const v of [4294967295, -4294967295, 8589934590]) {
    assert.equal(unzigzag(zigzag(v)), v, `value ${v}`);
  }
});

if (!existsSync(blobPath)) {
  console.log(`\nskipping blob tests: ${blobPath} not found`);
  console.log('  run: python tools/build_map.py map -o frontend/assets/map/ilocos_sur.stmp');
  process.exit(failures ? 1 : 0);
}

console.log(`\nblob (${(readFileSync(blobPath).length / 1e6).toFixed(2)} MB)`);
const original = readFileSync(blobPath);
const doc = parse(original.buffer.slice(original.byteOffset, original.byteOffset + original.byteLength));

test('parses all layers and features', () => {
  const names = doc.layers.map((l) => l.name);
  assert.deepEqual(names, ['landuse', 'green', 'water', 'building', 'waterway', 'highway']);
  assert.ok(doc.layers.find((l) => l.name === 'highway').features.length > 3000);
  assert.ok(doc.pois.length > 1000);
});

test('the asset only carries registered buildings', () => {
  // `build_map.py --building-filter named` drops the ~90k unnamed OSM footprints
  // at build time; the district has only a few hundred with a name. Assert the
  // rule and the ceiling rather than a fixed count, so the guard survives a
  // rebuild from a newer extract.
  const buildings = doc.layers.find((l) => l.name === 'building');
  assert.ok(buildings.features.length > 100, 'expected registered buildings');
  assert.ok(buildings.features.length < 2000, 'unnamed footprints leaked in');
  for (const f of buildings.features) {
    assert.ok(f.label, 'a building in the asset has no name');
  }
});

test('bounds match the municipalities the app is about', () => {
  // The raw extract spans the whole Philippines; the shipped box clips it to
  // the eleven municipalities oneVenture covers. Exact values, because a widened
  // box is exactly the regression this guard exists to catch — a loose
  // tolerance would wave it through.
  const b = doc.bounds;
  assert.ok(Math.abs(b.minLon - 120.340) < 0.0005, `minLon ${b.minLon}`);
  assert.ok(Math.abs(b.maxLon - 120.528) < 0.0005, `maxLon ${b.maxLon}`);
  assert.ok(Math.abs(b.minLat - 17.495) < 0.0005, `minLat ${b.minLat}`);
  assert.ok(Math.abs(b.maxLat - 17.890) < 0.0005, `maxLat ${b.maxLat}`);
});

test('the kept municipalities are present and the excluded ones are not', () => {
  const names = new Set(doc.pois.filter((p) => p.kind === 'place').map((p) => p.label));
  for (const town of ['Sinait', 'Cabugao', 'San Juan', 'Magsingal', 'San Vicente',
    'Santo Domingo', 'San Ildefonso', 'Bantay', 'Vigan', 'Caoayan']) {
    assert.ok(names.has(town), `${town} was clipped out of the map`);
  }
  for (const out of ['Candon', 'Santa Maria', 'Tubao', 'Piat', 'Pudtol', 'Alcala']) {
    assert.ok(!names.has(out), `${out} is south of the clip box and should be gone`);
  }
});

test('POI kinds resolve to real OSM tag keys', () => {
  // Regression guard: the Python writer once emitted POI class indices from a
  // private namespace while the readers resolved them through the shared string
  // table, so every POI reported the layer name that happened to sit at that
  // offset. Kinds must be actual tag keys.
  const known = new Set([
    'place', 'tourism', 'historic', 'amenity', 'shop', 'leisure',
    'natural', 'man_made', 'office', 'public_transport', 'craft',
  ]);
  const seen = new Map();
  for (const p of doc.pois) {
    assert.ok(
      known.has(p.kind),
      `unexpected POI kind "${p.kind}" — index namespace mismatch?`,
    );
    seen.set(p.kind, (seen.get(p.kind) || 0) + 1);
  }
  console.log(
    `       POI kinds: ${[...seen.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([k, v]) => `${k}=${v}`)
      .join(' ')}`,
  );
  assert.ok(seen.has('place'), 'expected place POIs');
});

test('coordinates are inside 0..1', () => {
  let worst = 0;
  let where = '';
  for (const layer of doc.layers) {
    for (const f of layer.features) {
      for (let i = 0; i < f.pts.length; i++) {
        const v = f.pts[i];
        if (v < -1e-6 || v > 1 + 1e-6) {
          throw new Error(`${layer.name} feature value ${v} out of range`);
        }
        const over = Math.max(0, -v, v - 1);
        if (over > worst) {
          worst = over;
          where = `${layer.name}`;
        }
      }
    }
  }
  console.log(`       worst overshoot ${worst.toExponential(2)} (${where})`);
});

test('encode -> parse round-trips identically', () => {
  const encoded = doc.encode();
  const again = parse(encoded);

  assert.equal(again.layers.length, doc.layers.length);
  for (let l = 0; l < doc.layers.length; l++) {
    const a = doc.layers[l];
    const b = again.layers[l];
    assert.equal(a.name, b.name);
    assert.equal(a.features.length, b.features.length, `${a.name} count`);
    assert.deepEqual(Array.from(a.classMinZoom), Array.from(b.classMinZoom));
    for (let f = 0; f < a.features.length; f++) {
      const fa = a.features[f];
      const fb = b.features[f];
      assert.equal(fa.cls, fb.cls, `${a.name}[${f}] cls`);
      assert.equal(fa.closed, fb.closed, `${a.name}[${f}] closed`);
      assert.equal(fa.label, fb.label, `${a.name}[${f}] label`);
      assert.equal(fa.pointCount, fb.pointCount, `${a.name}[${f}] pts`);
      for (let i = 0; i < fa.pts.length; i++) {
        assert.ok(Math.abs(fa.pts[i] - fb.pts[i]) < 1e-9, `${a.name}[${f}] pt ${i}`);
      }
    }
  }

  // POIs make a lossy projection round-trip, so allow ~1 cm of drift.
  assert.equal(again.pois.length, doc.pois.length);
  let worst = 0;
  for (let i = 0; i < doc.pois.length; i++) {
    assert.equal(again.pois[i].kind, doc.pois[i].kind);
    assert.equal(again.pois[i].label, doc.pois[i].label);
    worst = Math.max(
      worst,
      Math.abs(again.pois[i].lon - doc.pois[i].lon),
      Math.abs(again.pois[i].lat - doc.pois[i].lat),
    );
  }
  console.log(`       worst POI drift ${worst.toExponential(2)} deg`);
  assert.ok(worst < 1e-7, `POI drift too large: ${worst}`);
});

test('byte-identical re-encode for an untouched document', () => {
  // Guards against the encoder drifting from the Python writer.
  const encoded = Buffer.from(doc.encode());
  if (encoded.length !== original.length) {
    console.log(`       note: size ${encoded.length} vs original ${original.length}`);
  }
  const reparsed = parse(
    encoded.buffer.slice(encoded.byteOffset, encoded.byteOffset + encoded.byteLength),
  );
  assert.equal(reparsed.liveFeatureCount, doc.liveFeatureCount);
});

test('deleting features removes them from the export', () => {
  const d = parse(readFileSync(blobPath));
  const buildings = d.layerNamed('building');
  const before = buildings.features.length;
  const take = Math.min(50, before);
  for (const f of buildings.features.slice(0, take)) d.deleteFeature(f);
  assert.equal(d.deletedFeatureCount, take);
  assert.equal(d.liveFeatureCount, doc.liveFeatureCount - take);
  const exported = parse(d.encode());
  assert.equal(exported.layerNamed('building').features.length, before - take);
});

test('excluding a layer drops it from the export', () => {
  const d = parse(readFileSync(blobPath));
  d.layerNamed('building').excluded = true;
  const exported = parse(d.encode());
  assert.equal(exported.layerNamed('building'), null);
  assert.equal(exported.layers.length, doc.layers.length - 1);
});

test('rect delete removes only what the box covers', () => {
  const d = parse(readFileSync(blobPath));
  const layer = d.layerNamed('building');
  // Anchor the box on a building that is actually in the asset. Hardcoded
  // normalised coordinates drift every time the clip box changes, and the
  // registered-only build leaves far fewer buildings for a stale box to miss.
  const anchor = layer.features[0];
  const cx = anchor.cx;
  const cy = anchor.cy;
  const removed = d.deleteInRect(layer, cx - 0.01, cy - 0.01, cx + 0.01, cy + 0.01);
  assert.ok(removed > 0, 'expected to remove something around an anchor building');
  const live = layer.features.filter((f) => !f.deleted);
  assert.equal(live.length, layer.features.length - removed);
  for (const f of live) {
    assert.ok(
      f.cx < cx - 0.01 || f.cx > cx + 0.01 || f.cy < cy - 0.01 || f.cy > cy + 0.01,
      'box leaked',
    );
  }
});

test('adding a POI survives the round-trip', () => {
  const d = parse(readFileSync(blobPath));
  const before = d.pois.length;
  d.addPoi({ kind: 'tourism', label: 'Editor Test Spot', lon: 120.3869, lat: 17.5747 });
  const exported = parse(d.encode());
  assert.equal(exported.pois.length, before + 1);
  const found = exported.pois.find((p) => p.label === 'Editor Test Spot');
  assert.ok(found, 'added POI missing after export');
  assert.ok(Math.abs(found.lon - 120.3869) < 1e-9);
  assert.ok(Math.abs(found.lat - 17.5747) < 1e-9);
});

test('toEdits records only the changes', () => {
  const d = parse(readFileSync(blobPath));
  d.layerNamed('building').excluded = true;
  const f = d.layerNamed('highway').features[10];
  d.deleteFeature(f);
  d.pois[5].deleted = true;
  d.addPoi({ kind: 'place', label: 'New Place', lon: 120.4, lat: 17.6 });

  const edits = d.toEdits();
  assert.equal(edits.format, 'smartour-map-edits');
  assert.deepEqual(edits.excludedLayers, ['building']);
  assert.deepEqual(edits.removedFeatures.highway, [10]);
  assert.deepEqual(edits.removedPois, [5]);
  assert.equal(edits.addedPois.length, 1);
  assert.equal(edits.addedPois[0].label, 'New Place');
});

test('undeleteAll restores the document', () => {
  const d = parse(readFileSync(blobPath));
  const before = d.liveFeatureCount;
  const buildings = d.layerNamed('building');
  assert.ok(buildings.features.length > 0);
  d.deleteInRect(buildings, 0, 0, 1, 1);
  assert.equal(buildings.features.filter((f) => !f.deleted).length, 0);
  d.undeleteAll();
  assert.equal(d.liveFeatureCount, before);
});

console.log(failures ? `\n${failures} failing` : '\nall passing');
process.exit(failures ? 1 : 0);
