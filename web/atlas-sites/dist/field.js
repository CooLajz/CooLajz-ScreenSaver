// Matematika AtlasField.swift převedená pro web. Copyright 2026 CooLajz, MIT.
const TAU = Math.PI * 2;
const {sin, cos, sqrt, abs, min, max, floor, exp, log, atan2} = Math;
const smooth = x => x * x * x * (x * (x * 6 - 15) + 10);
const mix = (a, b, t) => a.map((v, i) => v * (1 - t) + b[i] * t);
const rotate = ([x, y], a) => [x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)];
const difference = a => atan2(sin(a), cos(a));
const clamp = x => min(1, max(0, x));
const mask = (1n << 64n) - 1n;
export function hash(input) {
  let x = (input + 0x9e3779b97f4a7c15n) & mask;
  x = ((x ^ (x >> 30n)) * 0xbf58476d1ce4e5b9n) & mask;
  x = ((x ^ (x >> 27n)) * 0x94d049bb133111ebn) & mask;
  return x ^ (x >> 31n);
}
export class AtlasField {
  constructor(seed) {
    this.seed = BigInt(seed);
    this.cache = new Map();
  }
  unit(node, channel) {
    const key = `${node}/${channel}`;
    if (!this.cache.has(key)) {
      if (this.cache.size > 4096) this.cache.clear();
      const input = this.seed ^ ((BigInt(max(0, node)) * 0xd1342543de82ef95n) & mask) ^ BigInt(channel);
      this.cache.set(key, Number(hash(input) >> 11n) / 9007199254740992);
    }
    return this.cache.get(key);
  }
  descriptor(node) {
    if (node === 0) return [0, 5, 1, 0];
    const u = channel => this.unit(node, channel);
    const family = floor(u(0x10) * 13), sides = 3 + floor(u(0x20) * 7), depth = u(0x30);
    if (u(0x91) < 0.12 && this.unit(node - 1, 0x91) >= 0.12) {
      return u(0x92) < 0.68 ? [9, 0, 0.19 + 0.12 * depth, 0]
        : [13, 1.13 + 0.45 * depth, 0.23 + 0.15 * depth, u(0x93) * TAU];
    }
    if (u(0x94) < 0.085) return [10, 0, 0.70 + 0.30 * depth, -Math.PI / 2];
    if (u(0x94) < 0.17) return [11, u(0x95) < 0.65 ? 3 : 5, 0.19 + 0.11 * depth, u(0x96) * TAU];
    if (u(0x94) < 0.24) return [12, 0, 0.78 + 0.22 * depth, 0];
    switch (family) {
      case 0: return [0, 5, 1, 0];
      case 1: case 2: return [1, max(4, sides), 0.32 + depth * 0.34, -Math.PI / 2];
      case 3: return [2, 4, 1, Math.PI / 4];
      case 4: return [3, 4, 0.72 + depth * 0.65, Math.PI / 4];
      case 5: return [2, 3, 1, -Math.PI / 2];
      case 6: return [2, sides, 1, -Math.PI / 2];
      case 7: return [4, 4, 0.72 + depth * 0.65, 0];
      case 8: case 9: return [5, u(0x40) * 0.4 - 0.2, 0.38 + depth * 0.28, family === 8 ? 0 : Math.PI / 2];
      case 10: return [6, min(8, sides), 0.18 + depth * 0.22, -Math.PI / 2];
      case 11: return [7, 4, 2.8 + depth * 3.6, 0];
      default: return [8, 4, 1, 0];
    }
  }
  harmonics(node) {
    const order = 2 + floor(this.unit(node, 0xa1) * 7);
    return [1, 2, 3].map((v, i) => 1 + (this.unit(node, 0xa2 + i) < 0.5 ? v : -v) * order).concat(order);
  }
  rotationAnchor(node) {
    const n = (node & 1) && this.unit(floor(node / 2), 0xe0) < 0.35 ? node - 1 : node;
    return n <= 0 ? 0 : this.unit(n, 0xe1) * TAU;
  }
  rotationDurations(block) {
    const durations = [], weights = [];
    for (let i = 0; i < 8; i++) {
      const node = block * 8 + i;
      durations.push(6 + 2.2 * abs(difference(this.rotationAnchor(node + 1) - this.rotationAnchor(node))) / 0.06);
      weights.push(exp(log(16) * this.unit(node, 0xe2)));
    }
    const remaining = 1024 - durations.reduce((a, b) => a + b, 0);
    const total = weights.reduce((a, b) => a + b, 0);
    return durations.map((v, i) => v + weights[i] * remaining / total);
  }
  rotation(time) {
    const block = floor(time / 1024), durations = this.rotationDurations(block);
    let start = block * 1024, i = 0;
    while (i < 7 && time >= start + durations[i]) start += durations[i++];
    const node = block * 8 + i, duration = durations[i], u = clamp((time - start) / duration);
    const a = this.rotationAnchor(node), b = this.rotationAnchor(node + 1), delta = difference(b - a);
    if (delta === 0) return a;
    const previous = i > 0 ? durations[i - 1] : block > 0 ? this.rotationDurations(block - 1)[7] : duration;
    const next = i < 7 ? durations[i + 1] : this.rotationDurations(block + 1)[0];
    const before = node > 0 ? difference(a - this.rotationAnchor(node - 1)) / previous : 0;
    const after = difference(this.rotationAnchor(node + 2) - b) / next;
    const tangent = (x, y) => x * y > 0 ? Math.sign(x) * 0.9 * min(abs(x), abs(y)) : 0;
    const v0 = tangent(before, delta / duration), v1 = tangent(delta / duration, after);
    return a + delta * smooth(u) + duration * (v0 * (u - 6*u**3 + 8*u**4 - 3*u**5) + v1 * (-4*u**3 + 7*u**4 - 3*u**5));
  }
  excursionAnchor(node) {
    const n = (node & 1) && this.unit(floor(node / 2), 0xd1) < 0.5 ? node - 1 : node;
    if (n === 0 || this.unit(n, 0xd2) < 0.32) return [0, 0, 0, 0];
    return [0.12 + 0.88 * this.unit(n, 0xd3), (this.unit(n, 0xd4) - 0.5) * 0.36, (this.unit(n, 0xd5) - 0.5) * 0.32, 0];
  }
  excursion(time) {
    const block = floor(time / 480);
    const weights = Array.from({length: 8}, (_, i) => exp(log(64) * this.unit(block * 8 + i, 0xd0)));
    const total = weights.reduce((a, b) => a + b, 0);
    const durations = weights.map(v => 4 + 448 * v / total);
    let start = block * 480, i = 0;
    while (i < 7 && time >= start + durations[i]) start += durations[i++];
    return mix(this.excursionAnchor(block * 8 + i), this.excursionAnchor(block * 8 + i + 1), smooth(clamp((time - start) / durations[i])));
  }
  uniforms(time, shapeTime, width, height, settings, delta) {
    const aspect = width / height, t = max(0, time), offset = Number(hash(this.seed) % 4096n) / 4096 * TAU;
    const clock = shapeTime / 24 + 0.13*sin(shapeTime*sqrt(2)/61) + 0.09*sin(shapeTime*sqrt(3)/103);
    const node = floor(clock), blend = smooth(max(0, (clock - node - 0.2) / 0.8));
    const source = this.descriptor(node), target = this.descriptor(node + 1);
    const rotation = this.rotation(t) % TAU;
    const wave = (rate, channel) => 0.5 + 0.5*sin(t*rate + this.unit(0, channel)*TAU);
    const motifClock = t/67 + 0.16*sin(t*sqrt(5)/157) + 0.11*sin(t*sqrt(7)/239) + this.unit(0, 0xb0);
    const motif = floor(motifClock);
    const powers = [0.15 + 0.85*wave(sqrt(3)/37, 0xb1), 0.08 + 0.72*wave(sqrt(5)/59, 0xb2), 0.04 + 0.52*wave(sqrt(7)/89, 0xb3)].map(v => v**3);
    const sum = powers.reduce((a, b) => a + b, 0);
    const sourceFrame = frame(source, aspect), targetFrame = frame(target, aspect);
    const phase = (t*0.035 + offset) % TAU;
    const a = bounds(source, sourceFrame, rotation, phase), b = bounds(target, targetFrame, rotation, phase);
    const box = mix(a, b, blend);
    const extent = [max(abs(box[0]), abs(box[2])), max(abs(box[1]), abs(box[3]))];
    const fit = 0.93*min(aspect/extent[0], 1/extent[1]);
    return {
      viewport: [width, height, aspect, delta],
      style: [settings.lineWidth, settings.trail, settings.speed, 96],
      phase: [(t*0.14 + 0.20*sin(t*0.16) + 0.10*sin(t/71) + offset) % TAU,
        0.8 + 0.7*sin(t*sqrt(7)/53 + offset) + 0.3*sin(t*sqrt(11)/173),
        (t*sqrt(2)*0.091 + 0.17*sin(t*sqrt(7)/211) + offset) % TAU, phase],
      sourceShape: source, targetShape: target, sourceFrame, targetFrame,
      morph: [blend, 0, 0, 0],
      weave: [14, 0.07 + 0.06*wave(sqrt(2)/41, 0xc1), 0.16 + 0.14*wave(sqrt(3)/73, 0xc2), 0.65 + 0.75*wave(sqrt(13)/113, 0xc3)],
      harmonicsA: this.harmonics(motif), harmonicsB: this.harmonics(motif + 1),
      weights: powers.map(v => v / sum).concat(smooth(motifClock - motif)),
      detail: [(-t*sqrt(3)*0.067 + 0.24*sin(t*sqrt(11)/173) + offset) % TAU,
        0.90 + 0.075*wave(sqrt(11)/71, 0xc4), 0.10 + 0.28*wave(sqrt(17)/137, 0xc5), 0.65 + 0.8*wave(sqrt(19)/197, 0xc6)],
      orbit: this.excursion(t), layoutFrame: [fit, rotation, 0, 0],
      tint: [(t*0.025 + offset) % TAU / TAU, settings.luminosity, settings.glow, 0]
    };
  }
}
export function frame(shape, aspect) {
  const [kind, order, parameter, orientation] = shape;
  let low = [-1, -1], high = [1, 1];
  if (kind === 9) return [aspect / 1.12, min(1, aspect), 0, 0];
  if (kind === 12) { high = [1, 1.05]; low = high.map(v => -v); }
  else if (kind === 13) { high = [1.12, 1.12]; low = [-1.12, -1.12]; }
  else if (kind === 5) {
    const c = abs(cos(orientation)), s = abs(sin(orientation)), h = parameter * (1 + abs(order));
    high = [c + h*s, s + h*c]; low = high.map(v => -v);
  } else if ([1, 2, 3].includes(kind)) {
    low = [Infinity, Infinity]; high = [-Infinity, -Infinity];
    const count = order * (kind === 1 ? 2 : 1);
    for (let i = 0; i < count; i++) {
      const angle = orientation + i * TAU / count, radius = kind === 1 && (i & 1) ? parameter : 1;
      const p = [cos(angle)*radius, sin(angle)*radius];
      low = low.map((v, j) => min(v, p[j])); high = high.map((v, j) => max(v, p[j]));
    }
  }
  const centre = low.map((v, i) => (v + high[i])/2), extent = low.map((v, i) => (high[i] - v)/2);
  let scale;
  if (kind === 3 || kind === 4) {
    const ratio = max(1.25, max(aspect, 1/aspect)*parameter);
    const target = aspect >= 1 ? [min(aspect, ratio), min(1, aspect/ratio)] : [min(aspect, 1/ratio), min(1, aspect*ratio)];
    scale = target.map((v, i) => v/extent[i]);
  } else scale = [min(aspect/extent[0], 1/extent[1]), min(aspect/extent[0], 1/extent[1])];
  return [...scale, ...centre.map((v, i) => -v*scale[i])];
}
// Konzervativní prostorové meze z nativního rendereru.
function bounds(shape, frame, rotation, phase) {
  const [kind, order, parameter, orientation] = shape;
  const [sx, sy, dx, dy] = frame, shift = rotate([dx, dy], rotation);
  const c = cos(rotation), s = sin(rotation), radius = 1.4;
  const extent = e => [...e.map((v, i) => shift[i] - v), ...e.map((v, i) => shift[i] + v)];
  const fromPoints = (points, margin = [0, 0]) => [
    ...[0, 1].map(i => min(...points.map(p => p[i])) + shift[i] - margin[i]),
    ...[0, 1].map(i => max(...points.map(p => p[i])) + shift[i] + margin[i])
  ];
  if (kind === 13) {
    const points = Array.from({length: 25}, (_, i) => {
      const f = i/24, angle = orientation + 0.32*sin(phase) + TAU*order*f;
      const r = parameter + (1 - parameter)*f;
      return rotate([cos(angle)*r*sx, sin(angle)*r*sy], rotation);
    });
    const margin = rotate([0, 0.17*sy], rotation).map(v => abs(v) + 0.14*max(sx, sy));
    return fromPoints(points, margin);
  }
  if ([0, 4, 6, 10, 11].includes(kind)) {
    const envelope = kind === 11 ? radius*(0.68 + parameter) : radius;
    return extent([sqrt((sx*c)**2 + (sy*s)**2)*envelope, sqrt((sx*s)**2 + (sy*c)**2)*envelope]);
  }
  if (kind === 8) return extent([max(abs(sx*c), abs(sy*s))*radius, max(abs(sx*s), abs(sy*c))*radius]);
  if (kind === 5) {
    const h = parameter*(1 + abs(order));
    const a = rotate([cos(orientation)*sx*radius, sin(orientation)*sy*radius], rotation);
    const b = rotate([-sin(orientation)*sx*radius*h, cos(orientation)*sy*radius*h], rotation);
    return extent(a.map((v, i) => min(abs(v) + abs(b[i]), 1.25*sqrt(v*v + b[i]*b[i]))));
  }
  if (kind === 7 || kind >= 9) {
    const e = kind === 9 ? [1.12/radius, 0.68/radius] : kind === 12 ? [1, 1.05] : [1, 1];
    return fromPoints([-1, 1].flatMap(x => [-1, 1].map(y => rotate([x*e[0]*radius*sx, y*e[1]*radius*sy], rotation))));
  }
  const count = order*(kind === 1 ? 2 : 1);
  return fromPoints(Array.from({length: count}, (_, i) => {
    const angle = orientation + i*TAU/count, r = radius*(kind === 1 && (i & 1) ? parameter : 1);
    return rotate([cos(angle)*r*sx, sin(angle)*r*sy], rotation);
  }));
}
