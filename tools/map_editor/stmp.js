/*
 * stmp.js — reader/writer for the oneVenture `.stmp` map blob.
 *
 * Shared by the browser map editor (index.html) and by the Node tests. No
 * dependencies and no build step: works as a plain <script> tag, an ES module
 * (module.exports guard at the bottom), or from Node.
 *
 * Format (little-endian), matching tools/build_map.py and
 * frontend/lib/core/map/map_data.dart:
 *
 *   magic        4 bytes  'STMP'
 *   version      u8
 *   bounds       4 x f64  minLon, minLat, maxLon, maxLat
 *   stringCount  u32
 *   strings      stringCount x (u16 byteLen + utf8)
 *   layerCount   u8
 *   layers       layerCount x (layerHeader followed by featureCount features)
 *   pointCount   u32
 *   points       pointCount x (varint dx, varint dy)   zigzag, delta encoded
 *   poiCount     u32
 *   pois         poiCount x (varint pointIdx, u8 class, u16 labelStrIdx)
 *
 *   layerHeader: u16 nameStrIdx, u32 featureCount, u8 classCount,
 *                classCount x u8 minZoom
 *   feature:     u8 class, u8 flags (bit0 closed, bit1 labelled),
 *                u16 labelStrIdx (0xFFFF = none), varint pointCount,
 *                varint pointStart
 *
 * Coordinates in the pool are normalised int32: x spans 0..2^31-1 west to east,
 * y spans 0..2^31-1 north to south across the Mercator-projected latitude
 * range. Working space is 0..1.
 */

const MAGIC = 0x504d5453; // 'STMP' little-endian
const VERSION = 1;
const INT_MAX = 0x7fffffff;
const NO_LABEL = 0xffff;

const FLAG_CLOSED = 1;
const FLAG_LABELLED = 2;

// ---------------------------------------------------------------- codec

/** Zigzag so small negatives stay small. The `^ (v >> 31)` form only holds
 *  inside 32 bits and would corrupt the wide deltas this format produces. */
function zigzag(value) {
  return value >= 0 ? value * 2 : -value * 2 - 1;
}

/**
 * Inverse of [zigzag].
 *
 * Uses division rather than `>>>` on purpose: JS bitwise operators coerce to
 * 32 bits, and this format produces varints well above 2^32 (coordinate deltas
 * reach ~2^32, whose zigzag encoding needs 34 bits).
 */
function unzigzag(u) {
  return u % 2 === 1 ? -Math.floor(u / 2) - 1 : Math.floor(u / 2);
}

class Reader {
  constructor(bytes) {
    this.b = bytes;
    this.p = 0;
    this.view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  }
  u8() {
    return this.b[this.p++];
  }
  u16() {
    const v = this.b[this.p] | (this.b[this.p + 1] << 8);
    this.p += 2;
    return v;
  }
  u32() {
    const v = this.view.getUint32(this.p, true);
    this.p += 4;
    return v;
  }
  f64() {
    const v = this.view.getFloat64(this.p, true);
    this.p += 8;
    return v;
  }
  /** LEB128. Uses multiplication rather than shifts so values above 2^31 are
   *  safe — JS bitwise operators truncate to 32 bits. */
  varint() {
    let result = 0;
    let scale = 1;
    while (true) {
      const byte = this.b[this.p++];
      result += (byte & 0x7f) * scale;
      if ((byte & 0x80) === 0) return result;
      scale *= 128;
      if (scale > 2 ** 56) throw new Error('varint too long');
    }
  }
}

class Writer {
  constructor(initial) {
    this.buf = new Uint8Array(initial || 1 << 16);
    this.p = 0;
    this.view = new DataView(this.buf.buffer);
  }
  _need(n) {
    if (this.p + n <= this.buf.length) return;
    let size = this.buf.length * 2;
    while (size < this.p + n) size *= 2;
    const next = new Uint8Array(size);
    next.set(this.buf);
    this.buf = next;
    this.view = new DataView(next.buffer);
  }
  u8(v) {
    this._need(1);
    this.buf[this.p++] = v & 0xff;
  }
  u16(v) {
    this._need(2);
    this.buf[this.p++] = v & 0xff;
    this.buf[this.p++] = (v >>> 8) & 0xff;
  }
  u32(v) {
    this._need(4);
    this.buf[this.p++] = v & 0xff;
    this.buf[this.p++] = (v >>> 8) & 0xff;
    this.buf[this.p++] = (v >>> 16) & 0xff;
    this.buf[this.p++] = (v >>> 24) & 0xff;
  }
  f64(v) {
    this._need(8);
    this.view.setFloat64(this.p, v, true);
    this.p += 8;
  }
  varint(v) {
    this._need(10);
    let value = v;
    while (value >= 0x80) {
      this.buf[this.p++] = (value % 128) | 0x80;
      value = Math.floor(value / 128);
    }
    this.buf[this.p++] = value;
  }
  bytes(arr) {
    this._need(arr.length);
    this.buf.set(arr, this.p);
    this.p += arr.length;
  }
  result() {
    return this.buf.slice(0, this.p);
  }
}

// -------------------------------------------------------------- mercator

function mercatorY(lat) {
  const clamped = Math.max(-85.05112878, Math.min(85.05112878, lat));
  return Math.log(Math.tan(Math.PI / 4 + (clamped * Math.PI) / 360)) * 6378137;
}

function invMercatorY(my) {
  return ((2 * Math.atan(Math.exp(my / 6378137)) - Math.PI / 2) * 180) / Math.PI;
}

function clamp01(v) {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

// ----------------------------------------------------------------- model

/** One editable feature. `pts` is a flat [x0,y0,x1,y1,...] Float64Array. */
class Feature {
  constructor({ cls = 0, closed = false, labelled = false, label = null, pts }) {
    this.cls = cls;
    this.closed = closed;
    this.labelled = labelled;
    this.label = label;
    this.pts = pts;
    this.deleted = false;
    this.computeBounds();
  }

  computeBounds() {
    let minX = Infinity;
    let minY = Infinity;
    let maxX = -Infinity;
    let maxY = -Infinity;
    const p = this.pts;
    for (let i = 0; i < p.length; i += 2) {
      if (p[i] < minX) minX = p[i];
      if (p[i] > maxX) maxX = p[i];
      if (p[i + 1] < minY) minY = p[i + 1];
      if (p[i + 1] > maxY) maxY = p[i + 1];
    }
    if (p.length === 0) {
      this.minX = this.minY = this.maxX = this.maxY = 0;
    } else {
      this.minX = minX;
      this.minY = minY;
      this.maxX = maxX;
      this.maxY = maxY;
    }
  }

  get cx() {
    return (this.minX + this.maxX) / 2;
  }
  get cy() {
    return (this.minY + this.maxY) / 2;
  }
  get pointCount() {
    return this.pts.length / 2;
  }
}

class Layer {
  constructor(name, classMinZoom) {
    this.name = name;
    this.classMinZoom = Array.from(classMinZoom || []);
    this.features = [];
    /** Editor-only: drawn or not. Does not affect the exported blob. */
    this.visible = true;
    /** Excluded from the exported blob. This is the persistent edit. */
    this.excluded = false;
  }
}

class Poi {
  constructor({ kind, label, lon, lat }) {
    this.kind = kind || 'place';
    this.label = label || '';
    this.lon = lon;
    this.lat = lat;
    this.deleted = false;
    /** Marked so toEdits() can distinguish new POIs from original ones. */
    this.added = false;
  }
}

class MapDoc {
  constructor() {
    this.bounds = {
      minLon: 120.326,
      minLat: 17.334,
      maxLon: 120.538,
      maxLat: 17.897,
    };
    this.layers = [];
    this.pois = [];
    this.sourceName = 'ilocos_sur';
  }

  layerNamed(name) {
    return this.layers.find((l) => l.name === name) || null;
  }

  get liveFeatureCount() {
    return this.layers.reduce(
      (n, l) => n + l.features.reduce((m, f) => m + (f.deleted ? 0 : 1), 0),
      0,
    );
  }

  get deletedFeatureCount() {
    return this.layers.reduce(
      (n, l) => n + l.features.reduce((m, f) => m + (f.deleted ? 1 : 0), 0),
      0,
    );
  }

  // ------------------------------------------------------------ projection

  nxForLon(lon) {
    const b = this.bounds;
    return clamp01((lon - b.minLon) / (b.maxLon - b.minLon));
  }

  nyForLat(lat) {
    const b = this.bounds;
    const top = mercatorY(b.maxLat);
    const span = top - mercatorY(b.minLat);
    if (span <= 0) return 0;
    return clamp01((top - mercatorY(lat)) / span);
  }

  lonForNx(nx) {
    const b = this.bounds;
    return b.minLon + nx * (b.maxLon - b.minLon);
  }

  latForNy(ny) {
    const b = this.bounds;
    const top = mercatorY(b.maxLat);
    const span = top - mercatorY(b.minLat);
    return invMercatorY(top - ny * span);
  }

  containsLonLat(lon, lat) {
    const b = this.bounds;
    return lon >= b.minLon && lon <= b.maxLon && lat >= b.minLat && lat <= b.maxLat;
  }

  // --------------------------------------------------------------- editing

  deleteFeature(feature) {
    if (feature.deleted) return 0;
    feature.deleted = true;
    return 1;
  }

  restoreFeature(feature) {
    if (!feature.deleted) return 0;
    feature.deleted = false;
    return 1;
  }

  /**
   * Deletes every live feature in [layer] whose bounding-box centre lies inside
   * the normalised rectangle. This is the "remove a municipality" primitive:
   * drag a box over a town and everything inside goes.
   */
  deleteInRect(layer, minX, minY, maxX, maxY, opts = {}) {
    const { areasOnly = false, linesOnly = false } = opts;
    const x0 = Math.min(minX, maxX);
    const x1 = Math.max(minX, maxX);
    const y0 = Math.min(minY, maxY);
    const y1 = Math.max(minY, maxY);
    let removed = 0;
    for (const f of layer.features) {
      if (f.deleted) continue;
      if (areasOnly && !f.closed) continue;
      if (linesOnly && f.closed) continue;
      if (f.cx < x0 || f.cx > x1 || f.cy < y0 || f.cy > y1) continue;
      f.deleted = true;
      removed++;
    }
    return removed;
  }

  /** Deletes every POI within [radius] normalised units of a point. */
  deletePoisNear(x, y, radius) {
    const r2 = radius * radius;
    let removed = 0;
    for (const p of this.pois) {
      if (p.deleted) continue;
      const dx = this.nxForLon(p.lon) - x;
      const dy = this.nyForLat(p.lat) - y;
      if (dx * dx + dy * dy <= r2) {
        p.deleted = true;
        removed++;
      }
    }
    return removed;
  }

  addPoi({ kind, label, lon, lat }) {
    const poi = new Poi({ kind, label, lon, lat });
    poi.added = true;
    this.pois.push(poi);
    return poi;
  }

  undeleteAll() {
    for (const l of this.layers) for (const f of l.features) f.deleted = false;
    for (const p of this.pois) p.deleted = false;
    for (const l of this.layers) l.excluded = false;
  }

  // ---------------------------------------------------------- serialising

  /**
   * Serialises the document back into a `.stmp` ArrayBuffer.
   *
   * Rebuilds the string table and the shared point pool from scratch, which is
   * why deletions and additions need no index bookkeeping here.
   */
  encode() {
    const outLayers = this.layers
      .filter((l) => !l.excluded)
      .map((layer) => ({
        layer,
        features: layer.features.filter((f) => !f.deleted && f.pointCount >= 2),
      }));
    const pois = this.pois.filter((p) => !p.deleted);

    // --- string table.
    //
    // Order matters: the POI class field is a u8, so POI tag keys must occupy
    // indices below 256. Interning them after the layer and feature labels
    // (of which there are ~1,600) silently wraps and resolves to whatever
    // string happens to sit at the truncated offset.
    const strings = [];
    const stringIndex = new Map();
    const intern = (text) => {
      if (!text) return NO_LABEL;
      if (stringIndex.has(text)) return stringIndex.get(text);
      const idx = strings.length;
      stringIndex.set(text, idx);
      strings.push(text);
      return idx;
    };

    const poiClassIdx = new Map();
    for (const p of pois) {
      if (!poiClassIdx.has(p.kind)) poiClassIdx.set(p.kind, intern(p.kind));
    }
    const overflow = [...poiClassIdx.entries()].filter(([, i]) => i > 0xff);
    if (overflow.length) {
      throw new Error(
        `too many distinct POI kinds for the u8 class field: ${overflow
          .map(([k]) => k)
          .join(', ')}`,
      );
    }

    for (const { layer } of outLayers) intern(layer.name);
    for (const { features } of outLayers) {
      for (const f of features) {
        if (f.labelled && f.label) intern(f.label);
      }
    }
    for (const p of pois) {
      if (p.label) intern(p.label);
    }

    // --- point pool
    const poolX = [];
    const poolY = [];
    const starts = new Array(outLayers.length);
    for (let li = 0; li < outLayers.length; li++) {
      const list = [];
      for (const f of outLayers[li].features) {
        list.push(poolX.length);
        for (let i = 0; i < f.pts.length; i += 2) {
          poolX.push(Math.round(f.pts[i] * 2 * INT_MAX) - INT_MAX);
          poolY.push(Math.round(f.pts[i + 1] * 2 * INT_MAX) - INT_MAX);
        }
      }
      starts[li] = list;
    }
    const poiPointIdx = new Array(pois.length);
    pois.forEach((p, i) => {
      poiPointIdx[i] = poolX.length;
      poolX.push(Math.round(this.nxForLon(p.lon) * 2 * INT_MAX) - INT_MAX);
      poolY.push(Math.round(this.nyForLat(p.lat) * 2 * INT_MAX) - INT_MAX);
    });
    const totalPool = poolX.length;

    // --- bytes
    const w = new Writer(1 << 21);
    w.bytes(new Uint8Array([0x53, 0x54, 0x4d, 0x50])); // 'STMP'
    w.u8(VERSION);
    const b = this.bounds;
    w.f64(b.minLon);
    w.f64(b.minLat);
    w.f64(b.maxLon);
    w.f64(b.maxLat);

    const enc = new TextEncoder();
    w.u32(strings.length);
    for (const s of strings) {
      const bytes = enc.encode(s);
      w.u16(bytes.length);
      w.bytes(bytes);
    }

    w.u8(outLayers.length);
    for (let li = 0; li < outLayers.length; li++) {
      const { layer, features } = outLayers[li];
      w.u16(stringIndex.get(layer.name));
      w.u32(features.length);
      let maxCls = 0;
      for (const f of features) maxCls = Math.max(maxCls, f.cls + 1);
      w.u8(maxCls);
      for (let c = 0; c < maxCls; c++) {
        w.u8(layer.classMinZoom[c] !== undefined ? layer.classMinZoom[c] : 14);
      }
      for (let fi = 0; fi < features.length; fi++) {
        const f = features[fi];
        const flags = (f.closed ? FLAG_CLOSED : 0) |
          (f.labelled ? FLAG_LABELLED : 0);
        w.u8(f.cls);
        w.u8(flags);
        w.u16(f.labelled && f.label ? stringIndex.get(f.label) : NO_LABEL);
        w.varint(f.pointCount);
        w.varint(starts[li][fi]);
      }
    }

    w.u32(totalPool);
    let px = 0;
    let py = 0;
    for (let i = 0; i < totalPool; i++) {
      w.varint(zigzag(poolX[i] - px));
      w.varint(zigzag(poolY[i] - py));
      px = poolX[i];
      py = poolY[i];
    }

    w.u32(pois.length);
    for (let i = 0; i < pois.length; i++) {
      w.varint(poiPointIdx[i]);
      w.u8(poiClassIdx.get(pois[i].kind));
      w.u16(pois[i].label ? stringIndex.get(pois[i].label) : NO_LABEL);
    }

    return w.result().buffer;
  }

  /**
   * Compact JSON of the edits only, rather than the whole map.
   *
   * This is what feeds `tools/build_map.py --edits`, so a rebuild from the raw
   * OSM extract reproduces the curated map exactly. Small, reviewable, and safe
   * to keep in version control — unlike a 3.6 MB binary.
   */
  toEdits() {
    const removedFeatures = {};
    for (const l of this.layers) {
      const ids = [];
      l.features.forEach((f, i) => {
        if (f.deleted) ids.push(i);
      });
      if (ids.length) removedFeatures[l.name] = ids;
    }
    return {
      format: 'smartour-map-edits',
      version: 1,
      excludedLayers: this.layers.filter((l) => l.excluded).map((l) => l.name),
      removedFeatures,
      removedPois: this.pois
        .map((p, i) => (p.deleted && !p.added ? i : -1))
        .filter((i) => i >= 0),
      addedPois: this.pois
        .filter((p) => p.added && !p.deleted)
        .map((p) => ({ kind: p.kind, label: p.label, lon: p.lon, lat: p.lat })),
    };
  }
}

// ----------------------------------------------------------------- parse

/**
 * Parses a `.stmp` blob into an editable [MapDoc].
 *
 * The feature section is walked twice — once to read the layer headers and
 * record where each block begins, once to fill preallocated typed arrays.
 * Cheaper than materialising 96k objects before the sizes are known.
 */
function parse(source) {
  const bytes = source instanceof Uint8Array
    ? source
    : new Uint8Array(source);

  const r = new Reader(bytes);
  const magic = r.u32();
  if (magic !== MAGIC) {
    throw new Error(`bad magic 0x${magic.toString(16)} — expected a .stmp blob`);
  }
  const version = r.u8();
  if (version !== VERSION) {
    throw new Error(`unsupported blob version ${version}`);
  }

  const doc = new MapDoc();
  doc.bounds = { minLon: r.f64(), minLat: r.f64(), maxLon: r.f64(), maxLat: r.f64() };

  const stringCount = r.u32();
  const strings = [];
  const decoder = new TextDecoder();
  for (let i = 0; i < stringCount; i++) {
    const len = r.u16();
    strings.push(decoder.decode(bytes.subarray(r.p, r.p + len)));
    r.p += len;
  }

  const layerCount = r.u8();
  const metas = [];
  const featureBlockOffsets = [];
  for (let l = 0; l < layerCount; l++) {
    const nameIdx = r.u16();
    const count = r.u32();
    const classCount = r.u8();
    const zooms = [];
    for (let c = 0; c < classCount; c++) zooms.push(r.u8());
    metas.push({ name: strings[nameIdx] || `layer${l}`, count, zooms });
    featureBlockOffsets.push(r.p);
    for (let f = 0; f < count; f++) {
      r.p += 4; // class, flags, labelStrIdx
      r.varint();
      r.varint();
    }
  }

  const totalFeatures = metas.reduce((n, m) => n + m.count, 0);
  const fClass = new Uint8Array(totalFeatures);
  const fFlags = new Uint8Array(totalFeatures);
  const fLabel = new Uint16Array(totalFeatures);
  const fStart = new Uint32Array(totalFeatures);
  const fCount = new Uint32Array(totalFeatures);

  let w = 0;
  for (let l = 0; l < layerCount; l++) {
    const fr = new Reader(bytes);
    fr.p = featureBlockOffsets[l];
    for (let f = 0; f < metas[l].count; f++) {
      fClass[w] = fr.u8();
      fFlags[w] = fr.u8();
      fLabel[w] = fr.u16();
      fCount[w] = fr.varint();
      fStart[w] = fr.varint();
      w++;
    }
  }

  const pointCount = r.u32();
  const nx = new Float64Array(pointCount);
  const ny = new Float64Array(pointCount);
  let ax = 0;
  let ay = 0;
  for (let i = 0; i < pointCount; i++) {
    ax += unzigzag(r.varint());
    ay += unzigzag(r.varint());
    nx[i] = (ax + INT_MAX) / (2 * INT_MAX);
    ny[i] = (ay + INT_MAX) / (2 * INT_MAX);
  }

  let fi = 0;
  for (let l = 0; l < layerCount; l++) {
    const layer = new Layer(metas[l].name, metas[l].zooms);
    for (let i = 0; i < metas[l].count; i++, fi++) {
      const c = fCount[fi];
      const s = fStart[fi];
      const pts = new Float64Array(c * 2);
      for (let k = 0; k < c; k++) {
        pts[k * 2] = nx[s + k];
        pts[k * 2 + 1] = ny[s + k];
      }
      layer.features.push(
        new Feature({
          cls: fClass[fi],
          closed: (fFlags[fi] & FLAG_CLOSED) !== 0,
          labelled: (fFlags[fi] & FLAG_LABELLED) !== 0,
          label: fLabel[fi] !== NO_LABEL ? strings[fLabel[fi]] : null,
          pts,
        }),
      );
    }
    doc.layers.push(layer);
  }

  const poiCount = r.u32();
  for (let i = 0; i < poiCount; i++) {
    const idx = r.varint();
    const c = r.u8();
    const l = r.u16();
    doc.pois.push(
      new Poi({
        kind: strings[c] || 'poi',
        label: l !== NO_LABEL ? strings[l] : '',
        lon: doc.lonForNx(nx[idx]),
        lat: doc.latForNy(ny[idx]),
      }),
    );
  }

  return doc;
}

// --------------------------------------------------------------- exports

const api = {
  parse,
  MapDoc,
  Layer,
  Feature,
  Poi,
  mercatorY,
  invMercatorY,
  zigzag,
  unzigzag,
  MAGIC,
  VERSION,
};

if (typeof module !== 'undefined' && module.exports) {
  module.exports = api;
}
if (typeof globalThis !== 'undefined') {
  globalThis.STMP = api;
}
