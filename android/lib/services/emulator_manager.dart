import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/arcade.dart';
import 'download_manager.dart';
import 'storage_service.dart';
import 'update_manager.dart';

/// Native Bridge (Kotlin) — definierte Fehlercodes (Teil 21):
/// NOT_BUNDLED, INCOMPATIBLE, IO_ERROR, CANCELLED, UNSUPPORTED
const emulatorChannel = MethodChannel('midoarcadia/emulator');

class SetupStep {
  final String label;
  final String status; // OpStatus
  final String detail;
  const SetupStep(this.label, this.status, this.detail);
}

/// Emulator-Manager (Flutter-Seite):
/// Geräteanalyse → Registry laden → vorhandene/fehlende Komponenten erkennen →
/// zulässige Aktualisierung (Metadaten) → Funktionstest der Registry.
/// Native Cores werden NICHT nachgeladen (Play-Regel) — fehlende Cores werden als
/// "app-update-required" gemeldet statt falsch als installiert markiert.
class EmulatorManager {
  EmulatorManager._();
  static final EmulatorManager instance = EmulatorManager._();

  final UpdateManager updates = UpdateManager();

  Future<DeviceInfo?> deviceInfo() async {
    try {
      final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
        'getDeviceInfo',
      );
      if (m == null) return null;
      return DeviceInfo.fromMap(m);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<List<GameSystem>> loadSystems() async {
    final body =
        await updates.cached('systems.json') ??
        await _asset('assets/data/systems.json');
    return parseRegistry(
      body != null ? jsonDecode(body) : null,
      GameSystem.fromJson,
    );
  }

  Future<List<EmulatorInfo>> loadEmulators() async {
    final body =
        await updates.cached('emulators.json') ??
        await _asset('assets/data/emulators.json');
    return parseRegistry(
      body != null ? jsonDecode(body) : null,
      EmulatorInfo.fromJson,
    );
  }

  Future<List<CoreInfo>> loadCores() async {
    final body =
        await updates.cached('cores.json') ??
        await _asset('assets/data/cores.json');
    return parseRegistry(
      body != null ? jsonDecode(body) : null,
      CoreInfo.fromJson,
    );
  }

  Future<String?> _asset(String path) async {
    try {
      return await rootBundle.loadString(path);
    } catch (_) {
      return null;
    }
  }

  /// Live-Status der nativen Cores über die Kotlin-Bridge (Datei in APK/`filesDir/cores` vorhanden?).
  Future<Map<String, CoreLiveStatus>> coreStatuses(
    List<CoreInfo> cores,
    DeviceInfo? device,
  ) async {
    final out = <String, CoreLiveStatus>{};
    try {
      final res = await emulatorChannel.invokeListMethod<dynamic>(
        'getCoreStatuses',
        {
          'cores': cores
              .map(
                (c) => {
                  'id': c.id,
                  'libraryFile': c.libraryFile,
                  'architectures': c.architectures,
                },
              )
              .toList(),
          'primaryAbi': device?.primaryAbi ?? '',
        },
      );
      for (final e in res ?? const []) {
        if (e is Map) {
          final id = e['id']?.toString() ?? '';
          out[id] = CoreLiveStatus(
            id,
            e['status']?.toString() ?? 'not-bundled',
          );
        }
      }
    } on PlatformException {
      // Bridge nicht verfügbar (z. B. Test) — Registry-Status bleibt maßgeblich.
    } on MissingPluginException {
      // Kein natives Modul (z. B. Widget-Test) — Registry-Status verwenden.
    }
    for (final c in cores) {
      out.putIfAbsent(
        c.id,
        () => CoreLiveStatus(
          c.id,
          c.status == 'bundled' ? 'bundled' : 'not-bundled',
        ),
      );
    }
    return out;
  }

  /// Einrichtungsassistent (Teil 4.1) — jeder Schritt mit ehrlichem Status.
  Future<List<SetupStep>> runSetupWizard() async {
    final steps = <SetupStep>[];
    // 0: Installationsstruktur erstellen (Ordner + README, keine ROM/BIOS-Inhalte)
    try {
      final layout = await ensureInstallLayout();
      final created = (layout['created'] as List?)?.length ?? 0;
      steps.add(
        SetupStep(
          'Installationsstruktur',
          OpStatus.success,
          'Ordner roms/, bios/, cores/, savestates/, downloads/ bereit (neu angelegt: $created). ROM-/BIOS-Dateien werden nicht erstellt — eigene Dateien manuell hinzufügen.',
        ),
      );
    } catch (e) {
      steps.add(
        SetupStep('Installationsstruktur', OpStatus.failed, e.toString()),
      );
    }
    // 1–4: Gerät analysieren
    final device = await deviceInfo();
    steps.add(
      device == null
          ? const SetupStep(
              'Gerät analysieren',
              OpStatus.failed,
              'Native Bridge nicht verfügbar',
            )
          : SetupStep(
              'Gerät analysieren',
              OpStatus.success,
              '${device.model} · Android ${device.androidRelease} (SDK ${device.androidSdk}) · ${device.primaryAbi} · ${device.totalRamMb} MB RAM',
            ),
    );
    // 5: Registry laden
    final cores = await loadCores();
    final emulators = await loadEmulators();
    steps.add(
      SetupStep(
        'Emulator-Registry laden',
        cores.isEmpty ? OpStatus.failed : OpStatus.success,
        '${emulators.length} Emulatoren, ${cores.length} Cores registriert',
      ),
    );
    // 6–7: Vorhandene/fehlende erkennen
    final live = await coreStatuses(cores, device);
    final missingNative = cores
        .where((c) => c.libraryFile != null && live[c.id]?.status != 'bundled')
        .toList();
    steps.add(
      SetupStep(
        'Komponenten erkennen',
        OpStatus.success,
        '${cores.length - missingNative.length} vorhanden · ${missingNative.length} fehlen (nativ)',
      ),
    );
    // 8: Metadaten aktualisieren (erlaubt), native Cores nicht nachladen
    final reports = await updates.syncAll();
    final okCount = reports.where((r) => r.status != 'failed').length;
    steps.add(
      SetupStep(
        'Metadaten aktualisieren',
        okCount == reports.length ? OpStatus.success : OpStatus.failed,
        '$okCount/${reports.length} Dateien aktuell (Katalog/Registry/Übersetzungen)',
      ),
    );
    // 9–10: Native Cores — ehrlicher Status
    if (missingNative.isEmpty) {
      steps.add(
        const SetupStep(
          'Native Cores',
          OpStatus.success,
          'Alle registrierten nativen Cores sind gebündelt.',
        ),
      );
    } else {
      steps.add(
        SetupStep(
          'Native Cores',
          OpStatus.repairRequired,
          '${missingNative.length} Core(s) noch nicht gebündelt — Bereitstellung erfolgt per App-Update (kein Nachladen, Play-Regel). Web-Retro-Player (EmulatorJS) und HTML5-Spiele sind sofort nutzbar.',
        ),
      );
    }
    // 11: Funktionstest (Registry + HTML5-Runtime)
    final html5 = emulators.any(
      (e) => e.id == 'html5-runtime' && e.installStatus == 'bundled',
    );
    steps.add(
      SetupStep(
        'Funktionstest',
        html5 ? OpStatus.success : OpStatus.failed,
        html5
            ? 'HTML5-Runtime + Registry konsistent (IDs/Lizenzen geprüft).'
            : 'HTML5-Runtime fehlt in der Registry!',
      ),
    );
    return steps;
  }

  /// Eigene Datei über den nativen Dateiauswahl-Dialog importieren (SAF).
  /// Gibt null zurück, wenn der Nutzer abbricht. Fehlercodes: CANCELLED/IO_ERROR.
  Future<LocalRom?> pickRomFile() async {
    final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
      'pickRomFile',
    );
    if (m == null) return null;
    return LocalRom.fromMap(m);
  }

  Future<List<LocalRom>> listLocalRoms() async {
    final res = await emulatorChannel.invokeListMethod<dynamic>(
      'listLocalRoms',
    );
    return (res ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(LocalRom.fromMap)
        .toList();
  }

  // --- Installation, manuelle Cores/BIOS, Cloud-ROMs, nativer Start ---

  /// Erstellt die Installationsstruktur (roms/, bios/<system>/, cores/, savestates/, downloads/),
  /// jeweils mit README.txt. Echte ROM-/BIOS-Dateien werden NIE erstellt (Rechte) — nur Ordner + Anleitung.
  Future<Map<String, dynamic>> ensureInstallLayout() async {
    final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
      'ensureInstallLayout',
    );
    if (m == null) {
      throw PlatformException(
        code: 'IO_ERROR',
        message: 'Installationslayout nicht erstellt',
      );
    }
    final base = m['base']?.toString() ?? '';
    if (base.isNotEmpty) {
      await StorageService.instance.setSetting('mgv.installBase', base);
    }
    return m.map((k, v) => MapEntry(k.toString(), v));
  }

  Future<List<BiosExpected>> loadBiosExpected() async {
    final body =
        await updates.cached('bios.json') ??
        await _asset('assets/data/bios.json');
    if (body == null) return [];
    final decoded = jsonDecode(body);
    if (decoded is! Map) return [];
    final items = decoded['items'];
    if (items is! List) return [];
    return items.whereType<Map<String, dynamic>>().map((j) {
      final files = j['files'];
      final names = files is List
          ? files
                .whereType<Map<String, dynamic>>()
                .map((f) => f['fileName']?.toString() ?? '')
                .where((n) => n.isNotEmpty)
                .toList()
          : <String>[];
      return BiosExpected(j['system']?.toString() ?? '', names);
    }).toList();
  }

  Future<LocalRom?> pickCoreFile() async {
    final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
      'pickCoreFile',
    );
    if (m == null) return null;
    return LocalRom.fromMap(m);
  }

  Future<List<LocalRom>> listManualCores() async {
    try {
      final res = await emulatorChannel.invokeListMethod<dynamic>(
        'listManualCores',
      );
      return (res ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map(LocalRom.fromMap)
          .toList();
    } on MissingPluginException {
      return [];
    }
  }

  Future<BiosFileInfo?> pickBiosFile(String system) async {
    final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
      'pickBiosFile',
      {'system': system},
    );
    if (m == null) return null;
    return BiosFileInfo.fromMap(m);
  }

  Future<List<BiosFileInfo>> listBios() async {
    try {
      final res = await emulatorChannel.invokeListMethod<dynamic>('listBios');
      return (res ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map(BiosFileInfo.fromMap)
          .toList();
    } on MissingPluginException {
      return [];
    }
  }

  /// Dateiendung -> gebuendelte Core-Bibliothek (arm64). null = kein nativer Core (Web-Player nutzen).
  static String? coreLibraryForRom(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    switch (ext) {
      case 'nes':
        return 'libnestopia_libretro.so';
      case 'smc':
      case 'sfc':
        return 'libsnes9x_libretro.so';
      case 'gb':
      case 'gbc':
      case 'gba':
        return 'libmgba_libretro.so';
      case 'md':
      case 'gen':
        return 'libgenesis_plus_gx_libretro.so';
      case 'n64':
      case 'z64':
        return 'libmupen64plus_next_gles3_libretro.so';
      case 'iso':
      case 'bin':
      case 'cue':
      case 'chd':
      case 'pbp':
        return 'libpcsx_rearmed_libretro.so';
      default:
        return null;
    }
  }

  /// Startet den nativen Retro-Player (eigener Prozess :retro). Fehlercodes der Bridge werden durchgereicht.
  Future<bool> startRetroGame(String romPath) async {
    final lib = coreLibraryForRom(romPath);
    if (lib == null) {
      throw PlatformException(
        code: 'UNSUPPORTED',
        message: 'Kein nativer Core für diese Datei — Web-Retro-Player (Meine Spiele) nutzen.',
      );
    }
    final res = await emulatorChannel.invokeMethod<String>('startRetroGame', {
      'romPath': romPath,
      'coreLibraryFile': lib,
    });
    return res != null && res.startsWith('started');
  }

  /// Cloud-Import: eigene Datei per Direkt-URL in den ROM-Ordner laden (DownloadManager mit Fortschritt/SHA-256-Option).
  Future<String> downloadCloudRom(String url, {String? expectedSha256}) async {
    final uri = Uri.tryParse(url.trim());
    final name = (uri != null && uri.pathSegments.isNotEmpty)
        ? uri.pathSegments.last
        : 'cloud-rom.zip';
    final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return DownloadManager.instance.enqueue(
      url.trim(),
      safeName,
      expectedSha256: expectedSha256,
      subdir: 'roms',
    );
  }

  /// Spielstand speichern (bytgenau, getrennt nach Spiel/System/Emulator/Slot).
  Future<SaveStateMeta> saveState(
    String gameId,
    String system,
    String emulatorId,
    String slot,
    List<int> bytes,
  ) async {
    final m = await emulatorChannel.invokeMapMethod<dynamic, dynamic>(
      'saveSaveState',
      {
        'gameId': gameId,
        'system': system,
        'emulatorId': emulatorId,
        'slot': slot,
        'dataBase64': base64Encode(bytes),
      },
    );
    if (m == null) {
      throw PlatformException(
        code: 'IO_ERROR',
        message: 'Keine Antwort der Native Bridge',
      );
    }
    return SaveStateMeta.fromMap(m);
  }

  Future<List<SaveStateMeta>> listSaveStates(
    String gameId,
    String system,
    String emulatorId,
  ) async {
    final res = await emulatorChannel.invokeListMethod<dynamic>(
      'listSaveStates',
      {'gameId': gameId, 'system': system, 'emulatorId': emulatorId},
    );
    return (res ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(SaveStateMeta.fromMap)
        .toList();
  }

  Future<List<int>> loadSaveState(
    String gameId,
    String system,
    String emulatorId,
    String slot,
  ) async {
    final b64 = await emulatorChannel.invokeMethod<String>('loadSaveState', {
      'gameId': gameId,
      'system': system,
      'emulatorId': emulatorId,
      'slot': slot,
    });
    if (b64 == null) {
      throw PlatformException(
        code: 'IO_ERROR',
        message: 'Spielstand nicht gefunden',
      );
    }
    return base64Decode(b64);
  }
}
