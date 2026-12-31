# Arcade-Architektur — MidoArcadia

Ergänzt `docs/ARCHITECTURE.md` um die Arcade-/Emulator-Schicht (Masterprompt Teil 2/3/4/8–10/16/21).

## Module & Verantwortlichkeiten

| Modul | Ort | Verantwortung | Kommuniziert mit |
|---|---|---|---|
| Website/UI | `website/src/` | Katalog, Suche, HTML5-Player, **Web-Retro-Player (EmulatorJS für eigene Dateien)**, Admin | `data/*.json` (Fetch), Netlify Functions |
| Android UI | `android/lib/screens/` | Navigation, Bibliothek, Suche, Favoriten, Verlauf, Einstellungen, **Emulator-Zentrale** | Services, Player (WebView) |
| EmulatorManager | `android/lib/services/emulator_manager.dart` | Geräteanalyse, Registry laden, fehlende/​vorhandene Cores erkennen, Setup-Wizard, ROM-Import, Save-States (über Bridge) | Kotlin-Bridge, UpdateManager |
| CoreRegistry (Daten) | `data/cores.json`, `data/emulators.json` | Jede Komponente mit ID, Lizenz, ABI, Status — keine Komponente ohne Registrierung | Manager (Flutter/Kotlin/Web), Validator |
| Native Bridge | `android/android/.../MainActivity.kt` | Geräteinfo, Core-Status (Dateiprüfung), SAF-ROM-Import + SHA-256, Save-State-Dateien, Fehlercodes | Flutter via MethodChannel `midoarcadia/emulator` |
| DownloadManager | `android/lib/services/download_manager.dart` | Queue, Fortschritt, Pause/Resume (Range), Cancel, Retry, SHA-256-Prüfung, `.part`-Dateien, Log | FS, Http |
| UpdateManager | `android/lib/services/update_manager.dart` | Katalog/Registry/Translations synchronisieren (Versionsvergleich schemaVersion+updatedAt), Cache, Offline-Schutz | CatalogService, SharedPreferences |
| GameCatalog | `data/games.json` + `CatalogService` | Gemeinsames Datenmodell Web+Android | beide Clients |
| SaveStateManager (Teil) | Kotlin `savestates/<system>/<emulator>/<game>/<slot>.state|json`, Dart `EmulatorManager.save/load/list…` | Getrennte Ablage je Spiel/System/Emulator, Metadaten (Zeitstempel, Größe) | Bridge |
| InputManager | WebView/EmulatorJS (Touch+Gamepad-API), Android-KeyEvents der Quelle | Controller-Erkennung pro Spiel/Emulator; nicht unterstützte Eingaben werden gemeldet | Player |
| ErrorManager-Konvention | Fehlercodes (PlatformException) + `OpStatus` | Einheitlich: `NOT_BUNDLED`, `INCOMPATIBLE`, `IO_ERROR`, `CANCELLED`, `UNSUPPORTED`, `INVALID_ARGUMENT`; Zustände: `not-started, queued, running, paused, success, failed, cancelled, repair-required` | alle Module |

## Gemeinsame Schnittstellen (Ein-/Ausgabe, Fehler)

- **EmulatorManager**: `deviceInfo(): DeviceInfo?` · `loadSystems/Emulators/Cores()` (Remote-Cache → Asset) · `coreStatuses(cores,device): Map<id,CoreLiveStatus>` · `runSetupWizard(): List<SetupStep>` · `pickRomFile(): LocalRom?` · Fehler: fehlende Bridge ⇒ `null`/Registry-Fallback (kein Fake-Erfolg).
- **DownloadManager**: `enqueue(url,file,sha256?)`, `pause(id)`, `cancel(id)`, Status je Task; unvollständige Dateien bleiben `.part` und werden nie registriert.
- **UpdateManager**: `syncAll(): List<SyncReport>`; bei Fehler bleibt Offline-Cache gültig.
- **SaveStateManager**: `saveState(game,system,emulator,slot,bytes)`, `list/load` — bytegenau, Sha-freie Ablage, Metadaten-Sidecar.

## Emulator-Auswahl (Teil 3.4)

Automatisch: Geräte-ABI (Kotlin) × Core-Registry (ABI-Listen) × Android-SDK × Registry-Status. Manuell: Core in der Emulator-Zentrale sichtbar; nicht gebündelte Cores sind als `not-bundled` markiert und starten **nicht** (keine Fake-Startmeldung).

## Bereitstellung nativer Cores (Teil 4.2)

Native Binaries werden ausschließlich per App-Update gebündelt (Google-Play-Regel: keine ausführbaren Dateien aus beliebigen externen Quellen nachladen). Aktuell gebündelt (arm64-v8a, offizielle Buildbot-Artefakte, SHA-256 in `cores.json`): Nestopia, Snes9x, mGBA, Genesis Plus GX, Mupen64Plus-Next (GLES3), PCSX ReARMed. Zusätzlich manuelle Core-Importe (`.so` via SAF → `cores/`, mit SHA-Anzeige). Metadaten/Katalog/Translations aktualisieren unabhängig. Zustand je Core: `bundled` (Datei vorhanden und Hash geprüft) / `not-bundled` / `incompatible`.

## Kompatibilitätsmatrix

Siehe `data/compatibility.json` + Emulator-Zentrale (Web). Statuswerte: `tested-web`, `user-rom`, `pending-device-test`, `untested-*`. Ungetestete Geräte werden **nicht** als unterstützt ausgegeben.

## Update-/Fehlerstrategie (Teil 14/15/21)

Katalogversion in `settings.json` (`catalogVersion`); Sync vergleicht `schemaVersion|updatedAt` je Datei; Offline: letzte erfolgreiche Kopie bleibt nutzbar; Reparatur: SHA-Mismatch ⇒ `repair-required` + Neu-Download statt stiller Erfolg; Save-States bleiben von Core-Updates unberührt (getrennte Ablage), inkompatible Stände werden beim Laden als Fehler mit Code gemeldet.

## Phasenstatus (Teil 22)

Phase 1 Architektur ✅ · Phase 2 Grundsystem ✅ · Phase 3 Emulator-Engine: Registry+Manager+Bridge+Web-EmulatorJS ✅, native Core-Frontends (mgvretro) ✅ implementiert, Cores arm64 gebündelt (SHA-256 in cores.json) — **Gerätetest = EXTERN ABHÄNGIG** · Phase 4 Player (HTML5+Web-Retro) ✅ · Phase 5 Update/Download/Offline ✅ (Kotlin-bridge-seitig Reparatur-Fluss via DownloadManager) · Phase 6 Admin ✅ · Phase 7 Qualität ✅ (CI) · Phase 8 Auslieferung ✅ (ZIP).
