# emulator_engine/

Native Emulator-Schicht. Aufteilung im Projekt:

- **Registry (Single Source of Truth):** `data/emulators.json`, `data/cores.json`, `data/systems.json`, `data/compatibility.json`
- **Dart-Manager:** `android/lib/services/emulator_manager.dart`, `download_manager.dart`, `update_manager.dart`
- **Kotlin-Bridge:** `android/android/app/src/main/kotlin/com/midoarcadia/app/MainActivity.kt` (MethodChannel `midoarcadia/emulator`)
- **Web-Retro-Player:** EmulatorJS zur Laufzeit (CDN) für eigene Dateien der Nutzer (`website/src/pages/ArcadePages.tsx` → Meine Spiele)

Native Libretro-Binaries werden ausschließlich per App-Update gebündelt und erst nach Hash-/Lizenzprüfung in `cores.json` als `bundled` geführt (siehe `docs/LICENSES_EMULATORS.md`).
