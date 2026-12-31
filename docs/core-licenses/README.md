# Gebündelte Libretro-Cores (arm64-v8a) — Herkunft & Lizenzen

Alle Binaries stammen vom **offiziellen Libretro-Buildbot** (`buildbot.libretro.com/nightly/android/latest/arm64-v8a/`, Nightly-Stand 2026-12-31), SHA-256-Hashes stehen in `data/cores.json`. Sie liegen in `android/android/app/src/main/jniLibs/arm64-v8a/`.

| Datei | Core | Lizenz | Quelle |
|---|---|---|---|
| `libnestopia_libretro.so` | Nestopia | GPL-3.0 | https://github.com/libretro/nestopia |
| `libsnes9x_libretro.so` | Snes9x | GPL-3.0 + Snes9x-Bedingungen | https://github.com/libretro/snes9x |
| `libmgba_libretro.so` | mGBA | MPL-2.0 | https://github.com/libretro/mgba |
| `libgenesis_plus_gx_libretro.so` | Genesis Plus GX | GPL-2.0 | https://github.com/libretro/Genesis-Plus-GX |
| `libmupen64plus_next_gles3_libretro.so` | Mupen64Plus-Next (GLES3) | GPL-3.0 (modulabhängig) | https://github.com/libretro/mupen64plus-libretro-nx |
| `libpcsx_rearmed_libretro.so` | PCSX ReARMed | GPL-2.0 | https://github.com/libretro/pcsx_rearmed |

**GPL-Pflichten erfüllen:** Die vollständigen Lizenztexte sind über die Quell-URLs abrufbar; der Quellcode der Cores ist dort öffentlich (Buildbot-Artefakte werden aus diesen Repos gebaut). Änderungen an den Cores selbst macht dieses Projekt keine — das Frontend (`mgvretro`, `android/android/app/src/main/cpp/`) ist eine eigenständige Programmbibliothek dieses Repositories (Projektlizenz MIT) und lädt die Cores zur Laufzeit per `dlopen`. Beim Veröffentlichen eines Releases mit gebündelten Cores zusätzlich die Lizenztexte im Release mit ausliefern (siehe `docs/LICENSES_EMULATORS.md`).

**Nicht gebündelt:** FBNeo (nicht-kommerzielle Lizenz — für ad-finanzierte Plattform ausgeschlossen), Beetle PSX (kein offizielles Android-arm64-Artefakt im geprüften Buildbot-Stand; PCSX ReARMed wird stattdessen geführt), keine ROMs, keine BIOS-Dateien.

Manuelle Core-Importe (`.so`, z. B. für andere ABI oder neuere Versionen) landen im internen Ordner `cores/` der App und werden mit SHA-256 angezeigt; unsignierte Herkunft bleibt sichtbar (Registry-Status „manual“ in der Emulator-Zentrale).
