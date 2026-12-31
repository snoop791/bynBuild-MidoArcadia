import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../models/arcade.dart';
import '../services/download_manager.dart';
import '../services/emulator_manager.dart';

/// Emulator-Zentrale: Geräteanalyse, Einrichtungsassistent, Core-Registry (live),
/// eigene ROMs (SAF-Import), Download-/Update-Status. Ehrliche Statusanzeige.
class EmulatorCenterScreen extends StatefulWidget {
  final AppStrings strings;
  const EmulatorCenterScreen({super.key, required this.strings});

  @override
  State<EmulatorCenterScreen> createState() => _EmulatorCenterScreenState();
}

class _EmulatorCenterScreenState extends State<EmulatorCenterScreen> {
  DeviceInfo? _device;
  List<CoreInfo> _cores = [];
  List<EmulatorInfo> _emulators = [];
  Map<String, CoreLiveStatus> _live = {};
  List<LocalRom> _roms = [];
  List<BiosExpected> _biosExpected = [];
  List<BiosFileInfo> _biosFiles = [];
  List<LocalRom> _manualCores = [];
  final _cloudController = TextEditingController();
  String? _cloudTaskId;
  List<SetupStep> _steps = [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    DownloadManager.instance.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _cloudController.dispose();
    super.dispose();
  }

  Future<void> _importCore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final core = await EmulatorManager.instance.pickCoreFile();
      if (core != null) {
        _manualCores = await EmulatorManager.instance.listManualCores();
        _live = await EmulatorManager.instance.coreStatuses(_cores, _device);
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('${core.name} ✓')));
        }
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _importBios(String system) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bios = await EmulatorManager.instance.pickBiosFile(system);
      if (bios != null) {
        _biosFiles = await EmulatorManager.instance.listBios();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('${bios.name} ✓')));
        }
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cloudDownload() async {
    final url = _cloudController.text.trim();
    if (url.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _cloudTaskId = await EmulatorManager.instance.downloadCloudRom(url);
      final task = DownloadManager.instance.taskById(_cloudTaskId!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${task?.fileName} — ${widget.strings.t('emuCloud')}',
            ),
          ),
        );
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _playRom(LocalRom rom) async {
    try {
      final started = await EmulatorManager.instance.startRetroGame(rom.path);
      if (!started && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(widget.strings.t('error'))));
      }
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${e.code}: ${e.message ?? ''}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final mgr = EmulatorManager.instance;
      _device = await mgr.deviceInfo();
      _cores = await mgr.loadCores();
      _emulators = await mgr.loadEmulators();
      _live = await mgr.coreStatuses(_cores, _device);
      _roms = await mgr.listLocalRoms();
      _biosExpected = await mgr.loadBiosExpected();
      _biosFiles = await mgr.listBios();
      _manualCores = await mgr.listManualCores();
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _runWizard() async {
    setState(() => _busy = true);
    try {
      _steps = await EmulatorManager.instance.runSetupWizard();
      await _load();
    } catch (e) {
      _error = e.toString();
      setState(() => _busy = false);
    }
  }

  Future<void> _importRom() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final rom = await EmulatorManager.instance.pickRomFile();
      if (rom != null) {
        _roms = await EmulatorManager.instance.listLocalRoms();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('${rom.name} ✓')));
        }
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _busy = false);
  }

  Chip _statusChip(String status) {
    final color = status == 'bundled' || status == OpStatus.success
        ? const Color(0xFF10B981)
        : status == OpStatus.failed || status == 'incompatible'
        ? Colors.redAccent
        : Colors.amber;
    return Chip(
      label: Text(status, style: const TextStyle(fontSize: 11)),
      backgroundColor: color.withValues(alpha: .2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final emuById = {for (final e in _emulators) e.id: e};
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            s.t('emuTitle'),
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            s.t('emuSubtitle'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Card(
              color: Colors.red.withValues(alpha: .12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🖥️ ${s.t('emuDevice')}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _device == null
                        ? '—'
                        : '${_device!.model}\nAndroid ${_device!.androidRelease} (SDK ${_device!.androidSdk}) · ${_device!.primaryAbi} · ${_device!.totalRamMb} MB RAM',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _runWizard,
            icon: const Icon(Icons.auto_fix_high),
            label: Text(s.t('emuRunSetup')),
          ),
          if (_steps.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final step in _steps)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _statusChip(step.status),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    step.label,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    step.detail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            '🎮 ${s.t('emuCores')}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final c in _cores)
            Card(
              child: ListTile(
                leading: const Icon(Icons.memory),
                title: Text(c.libraryFile ?? c.id),
                subtitle: Text(
                  '${emuById[c.emulatorId]?.name ?? c.emulatorId} · ${c.architectures.join(', ')}',
                ),
                trailing: _statusChip(_live[c.id]?.status ?? c.status),
              ),
            ),
          const SizedBox(height: 20),
          Text(
            '🧩 ${s.t('emuManualCores')}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _importCore,
            icon: const Icon(Icons.memory),
            label: Text(s.t('emuCoreImport')),
          ),
          const SizedBox(height: 8),
          if (_manualCores.isEmpty)
            Text(
              '—',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final c in _manualCores)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.memory),
                  title: Text(c.name),
                  subtitle: Text(
                    '${(c.size / 1024).toStringAsFixed(0)} KB · ${c.sha256.substring(0, 12)}…',
                  ),
                ),
              ),
          const SizedBox(height: 20),
          Text(
            '🔑 ${s.t('emuBios')}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final b in _biosExpected) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            b.system.toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _busy ? null : () => _importBios(b.system),
                          icon: const Icon(Icons.upload_file),
                          label: Text(s.t('emuBiosImport')),
                        ),
                      ],
                    ),
                    Text(
                      b.fileNames.join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    for (final f in _biosFiles.where(
                      (x) => x.system == b.system,
                    ))
                      Text(
                        '✓ ${f.name}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF10B981),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          Text(
            '☁️ ${s.t('emuCloud')}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cloudController,
            decoration: InputDecoration(
              labelText: s.t('emuCloud'),
              hintText: s.t('emuCloudHint'),
              border: const OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _cloudDownload,
            icon: const Icon(Icons.cloud_download),
            label: Text(s.t('emuCloud')),
          ),
          if (_cloudTaskId != null)
            for (final t in DownloadManager.instance.tasks.where(
              (x) => x.id == _cloudTaskId,
            ))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      value: (t.total != null && t.total! > 0)
                          ? t.received / t.total!
                          : null,
                    ),
                    Text(
                      '${t.fileName}: ${t.status} ${t.received}/${t.total ?? '?'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                '📁 ${s.t('emuRoms')}',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _busy ? null : _importRom,
                icon: const Icon(Icons.file_open),
                label: Text(s.t('emuImport')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_roms.isEmpty)
            Text(
              s.t('emuNoRoms'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final r in _roms)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.sports_esports),
                  title: Text(
                    r.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${(r.size / 1024).toStringAsFixed(0)} KB · ${r.sha256.substring(0, 12)}…',
                  ),
                  trailing: EmulatorManager.coreLibraryForRom(r.name) != null
                      ? IconButton(
                          icon: const Icon(Icons.play_circle_fill, size: 32),
                          tooltip: s.t('emuPlayNative'),
                          onPressed: () => _playRom(r),
                        )
                      : null,
                ),
              ),
          const SizedBox(height: 12),
          Text(
            s.t('emuNativeNote'),
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
