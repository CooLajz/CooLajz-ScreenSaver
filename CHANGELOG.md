# Historie změn

## Nevydané

- Samostatný výběr 60 FPS, 30 FPS a hodin pro baterii a napájení ze zdroje. Na baterii jsou hodiny mezi efekty statické, ze zdroje se vlákna pohybují při 30 FPS.

- Ochrana neplatných uložených časů a nečitelných nastavení bez přepsání původních dat; kompatibilita s nastavením 1.0.0.
- Řízené zastavení při chybě GPU a ukládání pouze potvrzeného vykresleného stavu.
- Okamžité překreslení pozastavených hodin po změně rozlišení, monitoru nebo DPI; jas stop nezávislý na kadenci.
- Vynechání skryté geometrie hodin, cache zmrazených uniformů a odstranění redundantních zápisů i části kontrol v uspání.
- Časově konzistentní zaokrouhlování útlumu ve webovém RGBA8 fallbacku.

- Volitelné úsporné hodiny na baterii v aplikaci, živém pozadí i systémovém spořiči.
- Plynulý morph při změně napájení, krátká proměna číslic po minutě a vláknový teleport každých pět minut; mezi efekty se nevykresluje.
- Ruční režim „Zobrazovat jen hodiny“ a položka „Změnit pozici hodin“ pro testování bez odpojování adaptéru.

## 1.0.0

První připravované veřejné vydání pro macOS. Univerzální balíček Apple Silicon/Intel, systémový spořič, živé pozadí, GPU kresba, vláknové hodiny a sváteční scény. Bez automatických aktualizací.

Starší interní sestavení 0.1.0 nebyla distribuována přes GitHub Releases.
