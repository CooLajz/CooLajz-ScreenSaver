# Vydávání Atlasu pro macOS

## Distribuční podoba

Atlas 1.0.0 je první připravované veřejné vydání. Předchozí interní sestavení 0.1.0 neměla GitHub Release. Samotné zveřejnění zdrojových commitů není vydání aplikace. Aktuální nastavení se čte v současném formátu; převod starého rozsahu záře a přebírání záložky aplikace do spořiče byly před prvním vydáním odstraněny.

Veřejná distribuce obsahuje pouze:

- `Atlas-ScreenSaver-v1.0.0-macOS-universal.dmg`
- `Atlas-ScreenSaver-v1.0.0-macOS-universal.dmg.sha256`

Aplikace má vložené rozšíření spořiče pro macOS 14+ a kompatibilní klasický spořič pro macOS 13. Samostatný archiv `.saver` se nezveřejňuje. Neobsahuje updater, Sparkle, appcast ani automatickou kontrolu aktualizací.

## Sestavení a podpis

Vyžaduje Xcode, Python 3, dostupný certifikát **Developer ID Application** s privátním klíčem a profil `notarytool` uložený v Klíčence. Hesla, klíče a certifikáty nepatří do repozitáře. Skript využívá připravené místní přihlašovací údaje, neexportuje je.

```sh
python3 script/package_release.py \
  --identity "Developer ID Application: …" \
  --notary-profile "název-profilu"
```

Skript sestaví univerzální aplikaci, podepíše vnořené balíčky zevnitř ven, zapne hardened runtime a časové razítko. Zachová sandbox rozšíření. Podepisuje v `/private/tmp`, aby podpis nepoškodila metadata File Provideru. Odešle aplikaci Applu, připojí její ticket, sestaví DMG s rozložením Finderu, podepíše jej, notarizuje a připojí ticket i k DMG. Nakonec ověří Gatekeeper a vytvoří SHA-256 hotového souboru.

Bez `--notary-profile` vznikne jen podepsaný soubor s příponou `-candidate.dmg`, nikoli finální balíček pro zveřejnění. `--skip-build` použije již sestavený obsah `dist/`. `--resume` obnoví přípravu nad existující podepsanou aplikací v dočasném stagingu; nesmí se použít po změně zdrojů nebo verze. Po finálním podpisu nic znovu nesestavujte ani neupravujte uvnitř balíčku.

Příprava vzhledu DMG používá pouze při sestavení závislosti `ds-store==1.3.1` a `mac-alias==2.2.2` v místním virtuálním prostředí. Nejsou součástí instalované aplikace. JSON výsledky notarizace zůstávají v ignorované složce `.build/release/`.

## Ověření

```sh
./script/test_integration.sh
./script/build_and_run.sh --check
./script/build_and_run.sh --lighting-check
./script/build_and_run.sh --timing-check
node --test Tests/Web/core.mjs
```

Před zveřejněním ověřte podpisy všech tří vnořených balíčků, obě architektury, ticket aplikace i DMG, obsah připojeného DMG a jeho instalační rozložení. Ověření na Apple Silicon neznamená fyzické otestování Intelu nebo všech podporovaných verzí macOS.

Vytvořte GitHub Release jako **draft** u přesného commitu vydání. Přiložte pouze finální DMG a jeho kontrolní součet, doplňte dvojjazyčné poznámky. Zveřejnění draftu je samostatný krok. Podpis ani notarizace neopravňují k automatickému publikování.

## Známá omezení

Vložený spořič používá neveřejné systémové rozhraní stejně jako ARose; změny macOS mohou vyžadovat úpravu integrace. Živé pozadí běží na hlavním monitoru. macOS může za horní lištou nadále vykreslovat původní systémovou tapetu.
