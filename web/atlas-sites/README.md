# Atlas pro web a ChatGPT Sites

Samostatný statický web s WebGL 2. Otevře kresbu přes celou plochu stránky a nabízí pauzu, novou kresbu, celou obrazovku a nastavení rychlosti, délky tvaru, doznívání, světelnosti, síly čáry a záře. Menu se při pohybu myši zobrazí a po 10 sekundách nečinnosti plynule zmizí. Otevřené nastavení a ovládání klávesnicí zůstávají přístupné.

## Místní spuštění

Z kořene repozitáře spusťte

```sh
python3 -m http.server 8765 --directory web/atlas-sites/dist
```

Poté otevřete <http://localhost:8765>. Soubory ve složce `dist` jsou přímo zdrojovým kódem stránky. Web používá standardní JavaScriptové moduly a běží bez sestavování a bez instalace balíčků.

## Nasazení na Sites

Soubor `.openai/hosting.json` obsahuje identifikátor vytvořeného projektu a nastavení statického hostingu. Kořenem projektu Sites je tato složka a publikovaným adresářem je `dist`. Při vytváření vlastní kopie použijte identifikátor svého nového projektu Sites. Publikaci provedete nástroji Sites nad uloženou verzí zdrojového kódu a archivem obsahujícím `.openai/hosting.json` a `dist`.

## Převzetí do jiného projektu

- `dist/field.js` převádí generátor, pseudonáhodné cíle a řízení pohybu z `Sources/Core/AtlasField.swift`. Používá stejné 64bitové hashování přes `BigInt`.
- `dist/shaders.js` a `dist/renderer.js` převádějí geometrii a vykreslování vláken z Metalu do WebGL 2. Dvě obrazové textury uchovávají stopy, menší textury vytvářejí záři.
- `dist/app.js` obsahuje ovládání, automatické skrývání menu, pozastavení ve skryté kartě a místní ukládání nastavení a průběhu.

Webová verze převádí generativní kresbu se všemi 14 rodinami profilů. Automatické hodiny a vánoční scéna jsou zatím dostupné v nativní verzi pro macOS.

Na zařízení je potřeba WebGL 2 a zapnutá hardwarová akcelerace. Při podpoře plovoucích renderovacích textur a jejich blendování se používá HDR akumulace. Ostatní GPU používají omezený jasový rozsah RGBA8. Rozlišení vykreslování je omezené na přibližně 3,7 milionu pixelů. Podoba čar a záře může záviset na GPU. Přepnutí na celou obrazovku vyžaduje kliknutí nebo klávesovou zkratku uživatele.

Nastavení a průběh se uchovávají pouze v aktuálním prohlížeči. První webový formát má vlastní klíč `atlas.web.v1`. Nepodporovaný formát se ohlásí a zachová bez přepsání. Pokud prohlížeč blokuje místní ukládání, kresba pokračuje s nastavením pro aktuální relaci.

Licence MIT je přiložená v `dist/LICENSE.txt`.
