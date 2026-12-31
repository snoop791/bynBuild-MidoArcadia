# core_registry/

Die Registry ist datengetrieben und liegt in `data/`:

- `emulators.json` — Emulatoren (ID, Version, Entwickler, Quelle, Lizenz, Systeme, Formate, ABI, minAndroid, Abhängigkeiten, Integrität, Installations-/Kompatibilitätsstatus)
- `cores.json` — Core-Binaries (`libraryFile`, Architekturen, `status`, `sha256`)
- `compatibility.json` — geprüfte Kombinationen (nur echte Tests ⇒ `tested-*`)

Validierung: `node scripts/validate-data.mjs` (IDs eindeutig, Referenzen existent, Lizenzfelder vorhanden, nicht-kommerzielle Komponenten nie als gebündelt markiert). Anzeige: Website `/emulators`, Android-Emulator-Zentrale, Admin-Tab „Emulatoren“.
