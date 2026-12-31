# Emulator-Lizenzen — Prüfentscheidungen (Teil 18)

Vor Integration jeder Komponente geprüft. **Keine ungeprüften Binärdateien, keine unbekannten Download-Quellen.** Registry-Einträge ändern nichts an den Lizenzpflichten.

| Komponente | Lizenz (Quelle) | Kommerziell/ad-finanziert? | Entscheidung |
|---|---|---|---|
| HTML5 Runtime (eigene Spiele) | MIT (dieses Projekt) | ✅ | gebündelt, ausgeliefert |
| EmulatorJS (Web, CDN) | GPL-3.0 laut Projektseite — **vor kommerzieller Nutzung selbst prüfen** | ⚠️ klären | Nur als Laufzeit-Abhängigkeit im Browser für **eigene Dateien der Nutzer**; keine ROMs/BIOS im Projekt. Für werbefinanzierten Betrieb ist die GPL-Situation (Quellcode-Bereitstellung der Modifikationen) mit dem Betreiber zu klären. Bis dahin: `commercialUse=false` in der Registry |
| Nestopia (Libretro) | GPL-3.0 | ✅ mit GPL-Auflagen | Registry; Bündelung nur per App-Update + Quellcode-Angebot der Änderungen |
| Snes9x (Libretro) | GPL-3.0 + Snes9x-Bedingungen | ✅ mit Auflagen | Registry; wie oben |
| mGBA (Libretro) | MPL-2.0 | ✅ | Registry |
| Genesis Plus GX | GPL-2.0 | ✅ mit Auflagen | Registry |
| Mupen64Plus-Next | GPL-3.0 (modulabhängig) | ✅ mit Auflagen | Registry |
| Beetle PSX | GPL-2.0 | ✅ mit Auflagen | Registry; BIOS nie mitliefern |
| MAME (Libretro-Cores) | GPL-2.0 | ✅ mit Auflagen | Nur Registry; keine Arcade-ROMs fremder Titel |
| FBNeo | Eigene Lizenz: **nicht-kommerziell** | ❌ | **Nicht gebündelt** und für ad-finanzierte Plattform ausgeschlossen, solange keine Genehmigung vorliegt (`commercialUse=false`, in `libretro-multi` dokumentiert) |

## Pflichten bei künftiger Bündelung nativer Cores

1. Offizielle Quelle + Versionsstand dokumentieren (Registry-Felder `source`, `version`, `integrity`)
2. SHA-256 des Artefakts gegen die offizielle Signatur/Hash-Liste prüfen, Hash in `cores.json` eintragen
3. GPL: Quellcode des Cores + eigener Änderungen bereitstellen (Repo-Link/Release-Notes), Lizenztexte in der App anzeigen
4. Keine ROMs/BIOS mitliefern; BIOS nur durch Nutzer selbst einbinden (Anleitung in der App/Website)
5. Nach Bündelung: Gerätetest (Start, Eingabe, Audio/Video, Save-State) → erst dann `compatibility.json` auf `tested` heben
