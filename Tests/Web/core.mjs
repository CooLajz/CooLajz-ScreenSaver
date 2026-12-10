import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {loadAtlasCore} from '../../web/atlas-sites/dist/core.js';

// Load the same browser adapter and module using local filesystem bytes.
globalThis.fetch = async url => new Response(await readFile(url));
const core = await loadAtlasCore();
const settings = {
  speed: 1, shapeDuration: 8, trail: 0.55, luminosity: 1.35, lineWidth: 0.6,
  glow: 0.55, clockEnabled: true, holidaysEnabled: true, earliest: 30,
  latest: 30, clockDuration: 15
};
const seed = '18345678901234567890';
const winter = new Date(2026, 11, 12, 21, 37);
const january = new Date(2026, 0, 12, 21, 37);
const frame = (delta, now = winter) => core.frame(delta, 1280, 720, 1, now);
const run = (seconds, now) => {
  let uniforms;
  for (let i = 0; i < seconds*30; i++) uniforms = frame(1/30, now);
  return uniforms;
};
const reset = (appearance = settings) => {
  core.reset(seed, 0, 0);
  core.configure(appearance);
};
reset();
let uniforms = frame(0);
assert.deepEqual([...uniforms.sourceShape], [0, 5, 1, 0]);
assert.equal(uniforms.weave[0], 14);
assert.equal(core.elapsed, 0);
assert.ok([...uniforms.layoutFrame].every(Number.isFinite));
run(1);
assert.ok(Math.abs(core.elapsed - 6) < 1e-10);
assert.ok(Math.abs(core.shapeElapsed - 3) < 1e-10);
core.reset(seed, 101, 51);
frame(0);
assert.equal(core.elapsed, 101);
assert.equal(core.shapeElapsed, 51);

reset();
core.showClock();
uniforms = run(5);
assert.equal(uniforms.clock[0], 1);
assert.equal(uniforms.clock[1], 1);
assert.deepEqual([...uniforms.clockDigits], [0x2137, 0x12122026, 0x2137, 0x12122026]);
core.showChristmas();
uniforms = run(15);
assert.equal(uniforms.clock[0], 0);
assert.equal(uniforms.christmas[0], 1);
assert.equal(uniforms.christmas[3], 1);

reset();
assert.equal(run(29).clock[0], 0);
assert.equal(run(5).clock[0], 1);

function seasonalPeak(now) {
  reset({...settings, clockEnabled: false});
  let peak = 0;
  for (let second = 0; second < 1100; second++) {
    peak = Math.max(peak, run(1, now).christmas[0]);
  }
  return peak;
}
assert.equal(seasonalPeak(january), 0);
assert.equal(seasonalPeak(winter), 1);
console.log('WebAssembly zachovává uložené časy, vykresluje místní datum a spouští hodiny i vánoční scénu.');

const unchangedTime = core.elapsed;
for (const bad of [NaN, Infinity, -Infinity, -1, 1e30]) {
  assert.throws(() => core.reset(seed, bad, 0), /neplatný čas/);
  assert.throws(() => core.reset(seed, 0, bad), /neplatný čas/);
  assert.equal(core.elapsed, unchangedTime);
}
console.log('Webový adaptér odmítá neplatné uložené časy bez změny rozběhnutého jádra.');
