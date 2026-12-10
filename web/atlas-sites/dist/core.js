const uniformNames = [
  'viewport', 'style', 'phase', 'sourceShape', 'targetShape', 'sourceFrame', 'targetFrame',
  'morph', 'weave', 'harmonicsA', 'harmonicsB', 'weights', 'detail', 'orbit', 'layoutFrame',
  'tint', 'clock', 'clockDigits', 'christmas', 'treeFrame'
];

export async function loadAtlasCore() {
  let api;
  const decoder = new TextDecoder();
  const unsupported = () => 8; // WASI EBADF, browser exposes no file descriptors.
  const emptyList = (count, size) => {
    const view = new DataView(api.memory.buffer);
    view.setUint32(count, 0, true);
    view.setUint32(size, 0, true);
    return 0;
  };
  const imports = {wasi_snapshot_preview1: {
    args_get: () => 0, args_sizes_get: emptyList,
    environ_get: () => 0, environ_sizes_get: emptyList,
    fd_close: unsupported, fd_fdstat_get: unsupported, fd_prestat_get: unsupported,
    fd_prestat_dir_name: unsupported, fd_read: unsupported, fd_seek: unsupported,
    path_open: unsupported,
    random_get(pointer, count) {
      crypto.getRandomValues(new Uint8Array(api.memory.buffer, pointer, count));
      return 0;
    },
    fd_write(fd, vectors, count, written) {
      if (fd !== 1 && fd !== 2) return unsupported();
      const view = new DataView(api.memory.buffer);
      let bytes = 0, message = '';
      for (let i = 0; i < count; i++) {
        const pointer = view.getUint32(vectors+i*8, true);
        const length = view.getUint32(vectors+i*8+4, true);
        message += decoder.decode(new Uint8Array(api.memory.buffer, pointer, length), {stream: true});
        bytes += length;
      }
      message += decoder.decode();
      (fd === 2 ? console.error : console.info)(message);
      view.setUint32(written, bytes, true);
      return 0;
    },
    proc_exit(code) { throw new Error(`Jádro Atlasu se ukončilo (kód ${code}).`); }
  }};
  const result = await fetch(new URL('./atlas.wasm', import.meta.url));
  if (!result.ok) throw new Error('Jádro Atlasu se nepodařilo načíst. Obnovte prosím stránku.');
  const {instance} = await WebAssembly.instantiate(await result.arrayBuffer(), imports);
  api = instance.exports;
  api._initialize();
  return {
    reset(seed, elapsed, shapeElapsed) {
      if (![elapsed, shapeElapsed].every(value => Number.isFinite(value) && value >= 0 && value <= 1e10)) {
        throw new Error('Uložená pozice kresby má neplatný čas. Původní data zůstala zachována.');
      }
      api.atlas_reset(BigInt(seed), elapsed, shapeElapsed);
    },
    configure(s) {
      api.atlas_configure(s.speed, s.shapeDuration, s.trail, s.luminosity, s.lineWidth, s.glow,
        Number(s.clockEnabled), Number(s.holidaysEnabled), s.earliest, s.latest, s.clockDuration);
    },
    showClock() { api.atlas_show_clock(); },
    showChristmas() { api.atlas_show_christmas(); },
    get elapsed() { return api.atlas_elapsed(); },
    get shapeElapsed() { return api.atlas_shape_elapsed(); },
    frame(delta, width, height, backing, now = new Date()) {
      const minuteID = BigInt(Math.floor(now.getTime()/60000));
      const pointer = api.atlas_frame(delta, width, height, backing, minuteID, now.getFullYear(),
        now.getMonth()+1, now.getDate(), now.getHours(), now.getMinutes());
      const buffer = api.memory.buffer;
      return Object.fromEntries(uniformNames.map((name, i) => {
        const Type = name === 'clockDigits' ? Uint32Array : Float32Array;
        return [name, new Type(buffer, pointer + i*16, 4)];
      }));
    }
  };
}
