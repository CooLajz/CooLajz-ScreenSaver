# Atlas pro web a ChatGPT Sites

Web zobrazuje živou kresbu přes celou plochu stránky a nabízí pauzu, novou kresbu, celou obrazovku a nastavení vzhledu. Menu se při pohybu myši zobrazí a po 10 sekundách nečinnosti plynule zmizí. V nastavení můžete zvolit 30 nebo 60 FPS a rovnou spustit hodiny s místním časem a datem nebo ukázku vánoční scény. Ve výchozím stavu web používá 60 FPS, automatické hodiny po 150 až 490 sekundách a vánoční scénu od 1. do 30. prosince.

## Místní sestavení

Použijte odpovídající verze [kompilátoru Swift a Swift SDK pro WebAssembly](https://www.swift.org/documentation/articles/wasm-getting-started.html), [WASI SDK](https://github.com/WebAssembly/wasi-sdk) a Python 3. Sestavení bylo ověřeno se Swift 6.4.2 a WASI SDK 34.

Z kořene repozitáře spusťte

```sh
ATLAS_SWIFT_SDK=/cesta/k/wasm32-unknown-wasip1 \
ATLAS_WASI_CLANG=/cesta/k/wasi-sdk/bin/clang++ \
./script/build_web.sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory web/atlas-sites/dist
```

Otevřete <http://localhost:8765>. Pokud kompilátor není v cestě, nastavte `ATLAS_SWIFTC`. Skript vygeneruje `atlas.wasm` a `atlas-shader.js`. Hotovou složku `dist` obslouží běžný statický hosting bez serverové aplikace. Modul v Node.js ověříte příkazem `node Tests/Web/core.mjs`.

## Společné jádro

Swiftový adresář `Sources/AtlasCore` obsahuje generátor tvarů, čas kresby, společné nastavení, přechody hodin a vánoční scény a definici kresby pro GPU. `Sources/Web/AtlasWasm.swift` zpřístupňuje jádro prohlížeči přes malé C ABI. JavaScript předává místní čas, velikost obrazu a nastavení, čte parametry snímku a řídí WebGL 2. Dvě obrazové textury uchovávají stopy, menší textury vytvářejí záři.

Při podpoře plovoucích renderovacích textur a jejich blendování se používá HDR akumulace. Ostatní GPU používají omezený jasový rozsah RGBA8. Rozlišení vykreslování je omezené na přibližně 3,7 milionu pixelů. Podoba čar a záře může záviset na GPU. Přepnutí na celou obrazovku vyžaduje kliknutí nebo klávesovou zkratku uživatele.

Nastavení a průběh se uchovávají v místním úložišti prohlížeče (`localStorage`) pod klíčem `atlas.web.v1`, samostatně pro každý profil a adresu webu. Uložené hodnoty mají přednost a nové volby se doplní z výchozího nastavení. Nepodporovaný formát se ohlásí a zachová bez přepsání.

## Nasazení na Sites

Soubor `.openai/hosting.json` obsahuje identifikátor vytvořeného projektu a nastavení statického hostingu. Publikuje se složka `dist` včetně vygenerovaného modulu a shaderu. Při vytváření vlastní kopie použijte identifikátor svého projektu Sites. Publikaci provedete nástroji Sites nad uloženou verzí zdrojového kódu a archivem s manifestem a složkou `dist`.

Licence MIT je přiložená v `dist/LICENSE.txt`.
