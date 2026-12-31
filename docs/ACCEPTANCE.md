# Abnahme-Matrix (Masterprompt §23) — ehrlicher Stand

Legende: ✅ implementiert & getestet · 🟡 implementiert, braucht externe Voraussetzung (Account/Secret/Freigabe) · ℹ️ Hinweis

| Kriterium | Status | Nachweis / Anmerkung |
|---|---|---|
| Website funktioniert (Build, Routing, Suche, Filter, Detail, Player) | ✅ | `pnpm build` grün; lokaler Smoke-Test (200 für `/`, `/data/games.json`, `/games-local/*`, `sw.js`, `sitemap.xml`); Vitest 6/6 |
| Website auf Netlify bereitstellbar | 🟡 | `netlify.toml` (Build/Publish/Redirects/Header) + Functions gebaut. Live-Deploy braucht dein Netlify-Konto — Anleitung INSTALLATION.md |
| GitHub-Integration (Lesen) | ✅ | Katalog/Settings werden aus `data/*.json` im Repo ausgeliefert (CDN + raw.githubusercontent für Android) |
| GitHub-Integration (Schreiben) | 🟡 | `github-content` Function + GitHub-App-Token-Code implementiert & lokal getestet (Session/Allowlist-Pfade). Aktiv wird es erst mit OAuth-App/GitHub-App-Env in Netlify (CONFIGURATION.md). Ohne Konfiguration: ehrlicher Demo-Modus (LocalStorage + JSON-Export) |
| Administration geschützt | 🟡/✅ | OAuth + Allowlist + signierte Session gebaut & getestet (401/403/400-Pfade lokal verifiziert). Scharf geschaltet erst mit Env-Variablen. Demo-Modus ist als solcher gekennzeichnet und nicht für Produktion gedacht |
| Spieleverwaltung (CRUD, Massenbearbeitung, Veröffentlichen) | ✅ | Admin → Spiele (lokal sofort wirksam; Server-Modus committet nach GitHub) |
| Import-System (JSON/CSV, 50/100/200/custom, Duplikate, Lizenzwarnung, Vorschau, Fehlerbericht, ZIP-Prüfung) | ✅ | Browser-Import + `scripts/generate-catalog.mjs`; Parser-Tests grün; ZIP wird geprüft (Dateien danach ins Repo committen — dokumentiert) |
| Spielinhalte korrekt angezeigt | ✅ | 12 lokale Spiele werden statisch ausgeliefert und sind spielbar; externe mit Fehler-Fallback „Extern öffnen“ |
| 1.000 Spiele im Startkatalog | 🟡 | 18 geprüfte veröffentlichte Spiele (12 eigene + 6 externe, URLs HTTP-geprüft). **Keine Fake-Einträge.** Der Weg auf 1.000 ist der dokumentierte Import-Prozess mit lizenzgeprüften Quelllisten (docs/GAMES.md) — braucht deine lizenzierte Quelldatei als externe Voraussetzung |
| Android-Projekt vollständig | ✅ (Code) | Komplette Flutter-App (Screens, Player mit Allowlist, Services, Tests) + natives Scaffold + Wrapper + Icons. Lokal per `dart format` Syntax-geprüft; Voll-Analyse/Test läuft in CI (kein Flutter-SDK in dieser Build-Umgebung) |
| APK erfolgreich gebaut | 🟡 | `android-build.yml` baut Debug immer; Release signiert mit Secrets bzw. markiert als Debug-Signatur. Erster echter Build erfolgt nach Repo-Push in GitHub Actions (Artefakt) |
| Tests erfolgreich | ✅ (teilw. lokal) | Website: Vitest 6/6 + TypeScript + Build lokal grün. Flutter: Unit-Tests (Modelle/Suche/Sortierung) + Widget-Test vorhanden, Ausführung in CI. Functions: Session/Auth/Allowlist lokal per Node verifiziert |
| Dokumentation vorhanden | ✅ | README, INSTALLATION, CONFIGURATION, SECURITY, docs/ARCHITECTURE, docs/GAMES, diese Matrix |
| ZIP vollständig erstellt | ✅ | `MidoArcadia-Complete.zip` (ohne `node_modules`) |

## Externe Voraussetzungen (vom Betreiber zu erledigen)

1. GitHub-Repo öffentlich anlegen + Code pushen; Netlify-Site verbinden.
2. OAuth-App + GitHub-App (oder PAT) anlegen, Env-Variablen in Netlify setzen, `ADMIN_GITHUB_LOGINS` pflegen.
3. Für signierte Release-APKs: Keystore erzeugen + als GitHub-Secrets hinterlegen.
4. Rechtliche Pflichtangaben (Impressum/Datenschutz, ggf. Werbe-Consent) mit echten Betreiber-/Anbieter-Daten befüllen.
5. Lizenzgeprüfte Spielliste für den Ausbau Richtung 1.000 bereitstellen/importieren.

## Bekannte Grenzen

- WebView-HTML5-Fullscreen externer Spiele hängt von der Quelle ab; die App bietet immersive System-UI + Landscape als Ersatz und „Extern öffnen“ als Fallback.
- Werbecode-Rendering (dangerouslySetInnerHTML) ist nur dem allowlist-geprüften Admin vorbehalten; AdSense-Freischaltung/Datenschutz obliegt dem Betreiber.
- Ohne Server-Konfiguration ist der Admin ein lokaler Zustand (Export für GitHub-Commit im System-Tab) — bewusst ehrlich statt Fake-Erfolg.

---

## Arcade-Erweiterung (Masterprompt Teil 25) — Status je Funktion

| Funktion | IMPLEMENTIERT | GETESTET | EXTERN ABHÄNGIG |
|---|---|---|---|
| System-/Emulator-/Core-/Compatibility-Registry (`data/*.json` + Validierung) | ✅ | ✅ (`validate-data.mjs` grün, CI) | — |
| Website: Systeme, Emulator-Zentrale, Meine Spiele, Downloads (Nav §12) | ✅ | ✅ (Build + Vitest; Smoke lokal) | EmulatorJS-CDN zur Laufzeit |
| Web-Retro-Player (EmulatorJS, eigene ROMs lokal im Browser, Save-States in IndexedDB) | ✅ | 🟡 (Code gebaut; Spieltest nur mit eigener Datei des Nutzers möglich — keine ROMs im Projekt) | Nutzer stellt eigene Datei bereit |
| HTML5-Player (bestehend) | ✅ | ✅ | — |
| Android: Emulator-Zentrale (Geräteinfo, Setup-Wizard mit ehrlichen Statusschritten) | ✅ | 🟡 (CI: Analyze/Tests; Wizard-Logik code-geprüft) | Gerätetest auf physischem Android-Gerät |
| Kotlin-Bridge: Geräteinfo, Core-Status, SAF-Import (+SHA-256), Save-State-Dateien, Installationslayout, BIOS-Verwaltung, Retro-Start | ✅ | 🟡 (Compile per CI-APK; Laufzeit auf Gerät ausstehend) | Gerätetest |
| Native Libretro-Frontends (mgvretro C++/JNI + RetroPlayerActivity, eigener Prozess) | ✅ | 🟡 (CI-Kompilierung ausstehend bei erstem Lauf mit NDK/CMake) | Gerätetest (Bild/Ton/Input/Save-State) |
| Gebündelte Cores arm64 (Nestopia, Snes9x, mGBA, Genesis GX, Mupen64Plus-Next, PCSX ReARMed; offizielle Buildbot-Artefakte, SHA-256 in cores.json) | ✅ | 🟡 (Hashes lokal verifiziert) | Gerätetest |
| Manueller Core-Import (.so via SAF) + manuelle BIOS-Verwaltung je System | ✅ | 🟡 | Gerätetest |
| ROM-Import lokal (SAF) + Cloud (Direkt-URL via DownloadManager, Fortschritt/SHA-256) | ✅ | 🟡 | Gerätetest / CORS bei Web |
| Installationsstruktur bei Ersteinrichtung (Ordner roms/bios/cores/savestates/downloads + README) | ✅ | 🟡 | Gerätetest |
| Download-Manager (Queue/Pause/Resume/Cancel/SHA-256/Repair) | ✅ | 🟡 (Code + CI-Compile; Netztest auf Gerät ausstehend) | Gerätetest |
| Update-Manager (Katalog-Sync mit Versionsvergleich, Offline-Cache) | ✅ | 🟡 (Code; Live-Sync nach Netlify-Deploy prüfbar) | Dein Netlify-/GitHub-Deploy |
| Admin: Emulatoren-Tab (Registry/Lizenzen/Export) | ✅ | ✅ (Build) | — |
| dependency-check Workflow (Deps, Artefakt-Scan, Registry-Lizenzen) | ✅ | 🟡 (YAML geprüft; erster Lauf im Repo ausstehend) | Repo-Push |
| 1.000 Spiele | 🟡 | ❌ | Lizenzgeprüfte Quellliste (Import-System vorhanden) |
| Gamepad (Web: Gamepad-API via Browser/EmulatorJS; Android: Quelle/KeyEvents) | 🟡 | ❌ | Physischer Controller-Test |
