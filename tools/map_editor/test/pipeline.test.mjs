/*
 * End-to-end check of the editor <-> build pipeline.
 *
 *   node tools/map_editor/test/pipeline.test.mjs
 *
 * Makes a set of edits through the JS document model, writes edits.json,
 * shells out to tools/build_map.py --edits, and asserts the rebuilt blob
 * contains exactly the deletions and additions that were asked for.
 *
 * Skipped when the raw `map` extract is absent.
 */

import { readFileSync, existsSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { tmpdir } from 'node:os';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = join(here, '..', '..', '..');
const blobPath = join(repoRoot, 'frontend', 'assets', 'map', 'ilocos_sur.stmp');
const rawExtract = join(repoRoot, 'map');
const buildScript = join(repoRoot, 'tools', 'build_map.py');
const require = createRequire(import.meta.url);
const { parse } = require(join(here, '..', 'stmp.js'));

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

if (!existsSync(rawExtract)) {
  console.log(`skipping: ${rawExtract} not present`);
  process.exit(0);
}
if (!existsSync(blobPath)) {
  console.log(`skipping: ${blobPath} not present`);
  process.exit(0);
}

const tmp = mkdtempSync(join(tmpdir(), 'stmp-e2e-'));
const editsPath = join(tmp, 'edits.json');
const outPath = join(tmp, 'rebuilt.stmp');

// Must match how the shipped asset was built. Without these the rebuild falls
// back to the extract's own declared bounds, which reach ~10 km further south
// into Santa Maria and Ilocos Sur South, and every count below is off.
const BUILD_ARGS = [
  '--bounds', '120.340,17.495,120.528,17.890',
  '--bounds-margin', '0',
];

const base = parse(readFileSync(blobPath));
console.log(`base: ${base.liveFeatureCount} features, ${base.pois.length} pois\n`);

// --- make a representative set of edits -------------------------------
const doc = parse(readFileSync(blobPath));
const buildings = doc.layerNamed('building');
const roads = doc.layerNamed('highway');

// Drop the whole building layer from the export.
doc.layerNamed('building').excluded = true;

// Remove a few named roads. Names repeat — a route is split into many ways —
// so removal is tracked by identity, not by name.
const namedRoads = roads.features.filter((f) => f.labelled && f.label);
const picked = namedRoads.slice(0, 5);
const removedRoadLabels = picked.map((f) => f.label);
for (const f of picked) doc.deleteFeature(f);

// Remove every POI in a box over downtown Vigan.
const vx = doc.nxForLon(120.3869);
const vy = doc.nyForLat(17.5747);
const poisBefore = doc.pois.filter((p) => !p.deleted).length;
doc.deletePoisNear(vx, vy, 0.02);
const poisAfter = doc.pois.filter((p) => !p.deleted).length;

// Add two places of our own.
doc.addPoi({ kind: 'tourism', label: 'EDITOR ADDED: Test Landmark', lon: 120.3875, lat: 17.5750 });
doc.addPoi({ kind: 'food', label: 'EDITOR ADDED: Test Eatery', lon: 120.3890, lat: 17.5765 });

const edits = doc.toEdits();
writeFileSync(editsPath, JSON.stringify(edits, null, 2));
console.log(`edits.json: ${picked.length} roads, ` +
  `${poisBefore - poisAfter} pois removed, 2 added, building excluded\n`);

// --- rebuild through the Python pipeline ------------------------------
let built = true;
try {
  execFileSync(
    'python',
    [buildScript, rawExtract, '-o', outPath, ...BUILD_ARGS, '--edits', editsPath],
    { stdio: ['ignore', 'ignore', 'pipe'], encoding: 'utf8' },
  );
} catch (e) {
  built = false;
  console.error('  build failed:\n' + (e.stderr || e.message));
}

test('build_map.py --edits succeeds', () => {
  assert.ok(built, 'rebuild failed');
  assert.ok(existsSync(outPath));
});

if (built) {
  const rebuilt = parse(readFileSync(outPath));

  test('the excluded layer is gone', () => {
    assert.equal(rebuilt.layerNamed('building'), null);
  });

  test('every other layer survives intact', () => {
    for (const name of ['landuse', 'green', 'water', 'waterway', 'highway']) {
      const before = base.layerNamed(name).features.length;
      const after = rebuilt.layerNamed(name);
      assert.ok(after, `${name} missing`);
      // highway lost exactly the 5 named roads we deleted.
      assert.equal(after.features.length, name === 'highway' ? before - 5 : before,
        `${name} count`);
    }
  });

  test('exactly the picked road segments were removed', () => {
    // Road names repeat across segments, so compare per-label counts. The
    // labels are deduped first: the same name can appear on several of the
    // picked segments, and summing over duplicates would count one drop twice.
    const before = base.layerNamed('highway').features.filter((f) => f.label);
    const after = rebuilt.layerNamed('highway').features.filter((f) => f.label);
    const count = (list, label) => list.filter((f) => f.label === label).length;
    let removed = 0;
    for (const label of new Set(removedRoadLabels)) {
      const dropped = count(before, label) - count(after, label);
      assert.ok(dropped >= 1, `label "${label}" did not lose any segments`);
      removed += dropped;
    }
    assert.equal(removed, picked.length,
      `expected ${picked.length} segments gone, ${removed} were`);
    // And the total named-road population only shrank by that much.
    assert.equal(before.length - after.length, picked.length);
  });

  test('POI removals were applied', () => {
    assert.equal(rebuilt.pois.length, poisAfter + 2,
      `expected ${poisAfter + 2} pois, got ${rebuilt.pois.length}`);
  });

  test('added places survive with correct coordinates', () => {
    const a = rebuilt.pois.find((p) => p.label === 'EDITOR ADDED: Test Landmark');
    const b = rebuilt.pois.find((p) => p.label === 'EDITOR ADDED: Test Eatery');
    assert.ok(a, 'landmark missing');
    assert.ok(b, 'eatery missing');
    assert.equal(a.kind, 'tourism');
    assert.equal(b.kind, 'food');
    assert.ok(Math.abs(a.lon - 120.3875) < 1e-6, `lon drifted: ${a.lon}`);
    assert.ok(Math.abs(a.lat - 17.5750) < 1e-6, `lat drifted: ${a.lat}`);
    assert.ok(Math.abs(b.lon - 120.3890) < 1e-6);
    assert.ok(Math.abs(b.lat - 17.5765) < 1e-6);
  });

  test('POI kinds are still real tag keys after the rebuild', () => {
    const known = new Set(['place', 'tourism', 'historic', 'amenity', 'shop',
      'leisure', 'natural', 'man_made', 'office', 'public_transport', 'craft', 'food']);
    for (const p of rebuilt.pois) {
      assert.ok(known.has(p.kind), `bad kind "${p.kind}"`);
    }
  });

  test('rebuild shrinks the asset', () => {
    const size = readFileSync(outPath).length;
    const orig = readFileSync(blobPath).length;
    console.log(`       ${(size / 1e6).toFixed(2)} MB vs ${(orig / 1e6).toFixed(2)} MB`);
    // The building layer is only a few hundred named polygons now that
    // `--building-filter named` runs, so excluding it no longer buys the ~7x
    // drop it used to. All that is left is the geometry it contributed, and the
    // rebuild must still come out smaller than what it started from.
    assert.ok(size < orig, 'expected the rebuild to be smaller');
    assert.ok(
      orig - size > 0,
      'expected at least the excluded building geometry to be gone',
    );
  });
}

rmSync(tmp, { recursive: true, force: true });
console.log(failures ? `\n${failures} failing` : '\nall passing');
process.exit(failures ? 1 : 0);
