import {AtlasField} from './field.js';
import {AtlasRenderer} from './renderer.js';

const canvas = document.querySelector('#atlas');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const pauseButton = document.querySelector('#pause');
const defaults = {speed: 1, shapeDuration: 8, trail: 0.55, luminosity: 1.35, lineWidth: 0.6, glow: 0.55};
const settings = {...defaults};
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
    if (/^\d{1,20}$/.test(saved.seed) && BigInt(saved.seed) < (1n << 64n)) seed = saved.seed;
    if (Number.isFinite(saved.elapsed) && saved.elapsed >= 0 && saved.elapsed < 1e10) elapsed = saved.elapsed;
    if (Number.isFinite(saved.shapeElapsed) && saved.shapeElapsed >= 0 && saved.shapeElapsed < 1e10) shapeElapsed = saved.shapeElapsed;
  }
} catch { /* Prohlížeč může místní úložiště blokovat. Kresba funguje i bez něj. */ }
function save() {
  if (!saveAllowed) return;
  try { localStorage.setItem(storageKey, JSON.stringify({version: 1, seed, elapsed, shapeElapsed, settings})); }
  catch { /* Soukromé prohlížení a plné úložiště nebrání vykreslování. */ }
}
let field = new AtlasField(seed), renderer, frameId = null, previousTime = null;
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
function renderSettings() {
  return {...settings, speed: 0.1*settings.speed**2 + 0.9*settings.speed + 5,
    lineWidth: settings.lineWidth*canvas.height/innerHeight};
}
function frame(time) {
  frameId = null;
  try {
    const resized = renderer.resize();
    const delta = previousTime === null ? 1/30 : Math.min(1/15, Math.max(0, (time - previousTime)/1000));
    previousTime = time;
    const appearance = renderSettings();
    if (!paused) { elapsed += delta*appearance.speed; shapeElapsed += delta*24/settings.shapeDuration; }
    const advance = !paused || drawOnce || resized;
    const uniforms = field.uniforms(elapsed, shapeElapsed, canvas.width, canvas.height, appearance, delta);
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
  field = new AtlasField(seed); renderer?.clear();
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
document.addEventListener('fullscreenchange', () => {
  document.querySelector('#fullscreen').textContent = document.fullscreenElement ? 'Zpět do okna' : 'Celá obrazovka';
});
const format = (key, value) => {
  if (key === 'speed') return value.toLocaleString('cs-CZ', {maximumFractionDigits: 1}) + '×';
  if (key === 'shapeDuration' || key === 'trail') return value.toLocaleString('cs-CZ', {maximumFractionDigits: 2}) + ' s';
  if (key === 'lineWidth') return value.toLocaleString('cs-CZ', {maximumFractionDigits: 2});
  return Math.round(value*100) + ' %';
};
for (const key of Object.keys(defaults)) {
  const input = document.getElementById(key), output = document.getElementById(key + '-value');
  input.value = settings[key]; output.value = format(key, settings[key]);
  input.addEventListener('input', () => {
    settings[key] = Number(input.value); output.value = format(key, settings[key]);
    save(); schedule();
  });
}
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
try { renderer = new AtlasRenderer(canvas); schedule(); }
catch (error) { fail(error); }
