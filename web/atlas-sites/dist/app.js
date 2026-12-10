const canvas = document.querySelector('#atlas');
const loading = document.querySelector('#loading');
const loadingMessage = document.querySelector('#loading-message');
const panel = document.querySelector('#panel');
const status = document.querySelector('#status');
const pauseButton = document.querySelector('#pause');
const ranges = panel.querySelectorAll('input[type="range"]');
const toggles = panel.querySelectorAll('input[type="checkbox"]');
const frameRate = document.querySelector('#frameRate');
const frameRates = Array.from(frameRate.options, option => Number(option.value));
const settings = Object.fromEntries([
  ...Array.from(ranges, input => [input.id, Number(input.defaultValue)]),
  ...Array.from(toggles, input => [input.id, input.defaultChecked]),
  [frameRate.id, Number(Array.from(frameRate.options).find(option => option.defaultSelected).value)]
]);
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
    for (const input of ranges) {
      const value = saved.settings?.[input.id];
      if (typeof value === 'number' && Number.isFinite(value)) settings[input.id] = Math.min(Number(input.max), Math.max(Number(input.min), value));
    }
    for (const input of toggles) {
      if (typeof saved.settings?.[input.id] === 'boolean') settings[input.id] = saved.settings[input.id];
    }
    if (frameRates.includes(saved.settings?.frameRate)) settings.frameRate = saved.settings.frameRate;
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
let AtlasRenderer, core, renderer, frameId = null, previousTime = null;
let nextFrameAt = null;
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
  loading.hidden = true;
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
  const interval = 1000 / settings.frameRate;
  if (!paused && !drawOnce && nextFrameAt !== null && time + 0.5 < nextFrameAt) {
    schedule();
    return;
  }
  // Keep the cadence on displays whose refresh rate is not a multiple of the
  // requested FPS. Start a fresh interval after a long gap.
  nextFrameAt = nextFrameAt === null || time - nextFrameAt >= interval
    ? time + interval : nextFrameAt + interval;
  try {
    const resized = renderer.resize();
    const delta = previousTime === null ? interval/1000 : Math.min(1/15, Math.max(0, (time - previousTime)/1000));
    previousTime = time;
    const advance = !paused || drawOnce || resized;
    const uniforms = core.frame(paused ? 0 : delta, canvas.width, canvas.height, canvas.height/innerHeight);
    renderer.render(uniforms, advance);
    if (!loading.hidden) loading.hidden = true;
    drawOnce = false;
    if (!paused) schedule();
  } catch (error) { fail(error); }
}
function togglePause() {
  paused = !paused;
  refreshPause(); previousTime = null; nextFrameAt = null; schedule(); save();
}
function refreshPause() {
  pauseButton.textContent = paused ? 'Pokračovat' : 'Pozastavit';
  pauseButton.setAttribute('aria-label', paused ? 'Pokračovat v kresbě' : 'Pozastavit kresbu');
  pauseButton.title = `${paused ? 'Pokračovat' : 'Pozastavit'} · mezerník`;
}
function restart() {
  seed = randomSeed(); elapsed = 0; shapeElapsed = 0;
  core?.reset(seed, elapsed, shapeElapsed); renderer?.clear();
  drawOnce = true; previousTime = null; nextFrameAt = null; schedule(); save();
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
  for (const input of ranges) {
    const key = input.id;
    input.value = settings[key];
    document.getElementById(key + '-value').value = format(key, settings[key]);
  }
  for (const input of toggles) input.checked = settings[input.id];
  frameRate.value = settings.frameRate;
  document.getElementById('clockOptions').hidden = !settings.clockEnabled;
  document.getElementById('showClock').disabled = !settings.clockEnabled;
}
for (const input of ranges) {
  const key = input.id;
  input.addEventListener('input', () => {
    settings[key] = Number(input.value);
    if (key === 'earliest') settings.latest = Math.max(settings.latest, settings.earliest);
    if (key === 'latest') settings.earliest = Math.min(settings.latest, settings.earliest);
    refreshInputs();
    core?.configure(settings);
    save(); schedule();
  });
}
for (const input of toggles) {
  input.addEventListener('change', () => {
    settings[input.id] = input.checked;
    refreshInputs();
    core?.configure(settings);
    save(); schedule();
  });
}
frameRate.addEventListener('change', () => {
  settings.frameRate = Number(frameRate.value);
  nextFrameAt = null;
  save(); schedule();
});
refreshInputs();
document.addEventListener('keydown', event => {
  if (event.key === 'Tab') keyboardNavigation = true;
  showControls();
  if (event.key === 'Escape' && !panel.hidden) { setPanel(false); return; }
  if (event.target.closest('input, select') || event.metaKey || event.ctrlKey || event.altKey || event.repeat) return;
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
  previousTime = null; nextFrameAt = null;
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
    previousTime = null; nextFrameAt = null; drawOnce = true; schedule();
    status.textContent = 'Grafické vykreslování bylo obnoveno.';
  } catch (error) { fail(error); }
});
setInterval(save, 15000);
refreshPause(); showControls();
try {
  const [coreModule, rendererModule] = await Promise.all([
    import('./core.js'),
    import('./renderer.js')
  ]).catch(cause => {
    throw new Error('Soubory Atlasu se nepodařilo načíst. Obnovte prosím stránku.', {cause});
  });
  AtlasRenderer = rendererModule.AtlasRenderer;
  core = await coreModule.loadAtlasCore();
  core.reset(seed, elapsed, shapeElapsed);
  core.configure(settings);
  loadingMessage.textContent = 'Příprava grafiky…';
  // Let the browser paint the status before synchronous shader compilation.
  await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
  renderer = new AtlasRenderer(canvas);
  schedule();
}
catch (error) { fail(error); }
