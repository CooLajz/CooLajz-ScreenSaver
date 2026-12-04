import {loadAtlasCore} from './core.js';
import {AtlasRenderer} from './renderer.js';

const canvas = document.querySelector('#atlas');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const pauseButton = document.querySelector('#pause');
const defaults = {
  speed: 1, shapeDuration: 8, trail: 0.55, luminosity: 1.35, lineWidth: 0.6, glow: 0.55,
  earliest: 300, latest: 440, clockDuration: 15
};
const toggles = {clockEnabled: true, holidaysEnabled: false};
const settings = {...defaults, ...toggles};
const storageKey = 'atlas.web.v1';
let saveAllowed = true;
let elapsed = 0, shapeElapsed = 0, seed;
function randomSeed() {
  const words = crypto.getRandomValues(new Uint32Array(2));
  return ((BigInt(words[0]) << 32n) | BigInt(words[1])).toString();
}
seed = randomSeed();
try {
  const raw = localStorage.getItem(storageKey);
  let saved;
  try { saved = JSON.parse(raw); }
  catch { saved = {version: null}; }
  if (raw !== null && saved?.version !== 1) {
    saveAllowed = false;
    const notice = document.querySelector('#notice');
    notice.textContent = 'Uložená data mají nepodporovaný formát. Kresba používá výchozí nastavení, uložená data jsou zachována.';
    notice.hidden = false;
  }
  if (saved?.version === 1) {
    for (const key of Object.keys(defaults)) {
      const input = document.getElementById(key), value = saved.settings?.[key];
      if (typeof value === 'number' && Number.isFinite(value)) settings[key] = Math.min(Number(input.max), Math.max(Number(input.min), value));
    }
    for (const key of Object.keys(toggles)) {
      if (typeof saved.settings?.[key] === 'boolean') settings[key] = saved.settings[key];
    }
    settings.latest = Math.max(settings.earliest, settings.latest);
    if (/^\d{1,20}$/.test(saved.seed) && BigInt(saved.seed) < (1n << 64n)) seed = saved.seed;
    if (Number.isFinite(saved.elapsed) && saved.elapsed >= 0 && saved.elapsed < 1e10) elapsed = saved.elapsed;
    if (Number.isFinite(saved.shapeElapsed) && saved.shapeElapsed >= 0 && saved.shapeElapsed < 1e10) shapeElapsed = saved.shapeElapsed;
  }
} catch { /* Prohlížeč může místní úložiště blokovat. Kresba funguje i bez něj. */ }
function save() {
  if (!saveAllowed) return;
  try { localStorage.setItem(storageKey, JSON.stringify({version: 1, seed, elapsed: core?.elapsed ?? elapsed, shapeElapsed: core?.shapeElapsed ?? shapeElapsed, settings})); }
  catch { /* Soukromé prohlížení a plné úložiště nebrání vykreslování. */ }
}
let core, renderer, frameId = null, previousTime = null;
let paused = matchMedia('(prefers-reduced-motion: reduce)').matches;
let contextLost = false, drawOnce = true;
let idleTimer;
let keyboardNavigation = false;
function showControls() {
  document.body.classList.remove('idle');
  clearTimeout(idleTimer);
  idleTimer = setTimeout(() => {
    if (panel.hidden && !keyboardNavigation) {
      if (document.querySelector('#controls').contains(document.activeElement)) document.activeElement.blur();
      document.body.classList.add('idle');
    }
  }, 10000);
}
function fail(error) {
  cancelAnimationFrame(frameId); frameId = null;
  const message = document.querySelector('#error');
  message.textContent = error.message || 'Kresbu se nepodařilo zobrazit. Obnovte prosím stránku.';
  message.hidden = false;
  showControls();
}
function schedule() {
  if (frameId === null && !document.hidden && !contextLost && renderer) frameId = requestAnimationFrame(frame);
}
function frame(time) {
  frameId = null;
  try {
    const resized = renderer.resize();
    const delta = previousTime === null ? 1/30 : Math.min(1/15, Math.max(0, (time - previousTime)/1000));
    previousTime = time;
    const advance = !paused || drawOnce || resized;
    const uniforms = core.frame(paused ? 0 : delta, canvas.width, canvas.height, canvas.height/innerHeight);
    renderer.render(uniforms, advance);
    drawOnce = false;
    if (!paused) schedule();
  } catch (error) { fail(error); }
}
function togglePause() {
  paused = !paused;
  refreshPause(); previousTime = null; schedule(); save();
}
function refreshPause() {
  pauseButton.textContent = paused ? 'Pokračovat' : 'Pozastavit';
  pauseButton.setAttribute('aria-label', paused ? 'Pokračovat v kresbě' : 'Pozastavit kresbu');
  pauseButton.title = `${paused ? 'Pokračovat' : 'Pozastavit'} · mezerník`;
}
function restart() {
  seed = randomSeed(); elapsed = 0; shapeElapsed = 0;
  core?.reset(seed, elapsed, shapeElapsed); renderer?.clear();
  drawOnce = true; previousTime = null; schedule(); save();
  status.textContent = 'Nová kresba.';
}
function setPanel(open) {
  panel.hidden = !open;
  document.querySelector('#settings').setAttribute('aria-expanded', String(open));
  showControls();
  if (open) document.querySelector('#close').focus();
  else document.querySelector('#settings').focus();
}
async function fullscreen() {
  try {
    const active = document.fullscreenElement || document.webkitFullscreenElement;
    if (active) await (document.exitFullscreen?.() ?? document.webkitExitFullscreen?.());
    else {
      const root = document.documentElement;
      const request = root.requestFullscreen || root.webkitRequestFullscreen;
      if (!request) { status.textContent = 'Použijte celou obrazovku v nabídce prohlížeče.'; return; }
      await request.call(root);
    }
  } catch { status.textContent = 'Celou obrazovku se nepodařilo zapnout. Použijte nabídku prohlížeče.'; }
}
document.querySelector('#pause').addEventListener('click', togglePause);
document.querySelector('#new').addEventListener('click', restart);
document.querySelector('#fullscreen').addEventListener('click', fullscreen);
document.querySelector('#settings').addEventListener('click', () => setPanel(panel.hidden));
document.querySelector('#close').addEventListener('click', () => setPanel(false));
function showScene(scene) {
  if (!core) return;
  setPanel(false);
  if (paused) togglePause();
  scene();
  status.textContent = 'Spouští se ukázka.';
}
document.querySelector('#showClock').addEventListener('click', () => showScene(() => core.showClock()));
document.querySelector('#showChristmas').addEventListener('click', () => showScene(() => core.showChristmas()));
document.addEventListener('fullscreenchange', () => {
  document.querySelector('#fullscreen').textContent = document.fullscreenElement ? 'Zpět do okna' : 'Celá obrazovka';
});
const format = (key, value) => {
  if (key === 'speed') return value.toLocaleString('cs-CZ', {maximumFractionDigits: 1}) + '×';
  if (['shapeDuration', 'trail', 'earliest', 'latest', 'clockDuration'].includes(key)) return value.toLocaleString('cs-CZ', {maximumFractionDigits: 2}) + ' s';
  if (key === 'lineWidth') return value.toLocaleString('cs-CZ', {maximumFractionDigits: 2});
  return Math.round(value*100) + ' %';
};
function refreshInputs() {
  for (const key of Object.keys(defaults)) {
    document.getElementById(key).value = settings[key];
    document.getElementById(key + '-value').value = format(key, settings[key]);
  }
  for (const key of Object.keys(toggles)) document.getElementById(key).checked = settings[key];
  document.getElementById('clockOptions').hidden = !settings.clockEnabled;
  document.getElementById('showClock').disabled = !settings.clockEnabled;
}
for (const key of Object.keys(defaults)) {
  const input = document.getElementById(key);
  input.addEventListener('input', () => {
    settings[key] = Number(input.value);
    if (key === 'earliest') settings.latest = Math.max(settings.latest, settings.earliest);
    if (key === 'latest') settings.earliest = Math.min(settings.latest, settings.earliest);
    refreshInputs();
    core?.configure(settings);
    save(); schedule();
  });
}
for (const key of Object.keys(toggles)) {
  const input = document.getElementById(key);
  input.addEventListener('change', () => {
    settings[key] = input.checked;
    refreshInputs();
    core?.configure(settings);
    save(); schedule();
  });
}
refreshInputs();
document.addEventListener('keydown', event => {
  if (event.key === 'Tab') keyboardNavigation = true;
  showControls();
  if (event.key === 'Escape' && !panel.hidden) { setPanel(false); return; }
  if (event.target.closest('input') || event.metaKey || event.ctrlKey || event.altKey || event.repeat) return;
  if (event.target.closest('button, a') && (event.key === ' ' || event.key === 'Enter')) return;
  switch (event.key.toLowerCase()) {
    case ' ': event.preventDefault(); togglePause(); break;
    case 'n': restart(); break;
    case 'f': fullscreen(); break;
    case 'escape': if (!panel.hidden) setPanel(false); break;
  }
});
function pointerActivity() { keyboardNavigation = false; showControls(); }
document.addEventListener('pointermove', pointerActivity, {passive: true});
document.addEventListener('pointerdown', pointerActivity, {passive: true});
document.querySelector('#controls').addEventListener('focusin', showControls);
document.addEventListener('visibilitychange', () => {
  previousTime = null;
  if (document.hidden) { cancelAnimationFrame(frameId); frameId = null; save(); }
  else schedule();
});
window.addEventListener('pagehide', save);
window.addEventListener('resize', schedule);
canvas.addEventListener('webglcontextlost', event => {
  event.preventDefault(); contextLost = true;
  cancelAnimationFrame(frameId); frameId = null;
  status.textContent = 'Obnovuje se grafické vykreslování.';
});
canvas.addEventListener('webglcontextrestored', () => {
  try {
    renderer = new AtlasRenderer(canvas); contextLost = false;
    previousTime = null; drawOnce = true; schedule();
    status.textContent = 'Grafické vykreslování bylo obnoveno.';
  } catch (error) { fail(error); }
});
setInterval(save, 15000);
refreshPause(); showControls();
try {
  core = await loadAtlasCore();
  core.reset(seed, elapsed, shapeElapsed);
  core.configure(settings);
  renderer = new AtlasRenderer(canvas);
  schedule();
}
catch (error) { fail(error); }
