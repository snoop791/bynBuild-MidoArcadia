import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Statuswerte jeder Operation (Teil 21 des Masterprompts) — nie falscher Erfolg.
class OpStatus {
  static const notStarted = 'not-started';
  static const queued = 'queued';
  static const running = 'running';
  static const paused = 'paused';
  static const success = 'success';
  static const failed = 'failed';
  static const cancelled = 'cancelled';
  static const repairRequired = 'repair-required';
}

class DownloadTask {
  final String id;
  final String url;
  final String fileName;
  final String? expectedSha256;
  final String subdir;
  String status = OpStatus.queued;
  int received = 0;
  int? total;
  String? error;
  DownloadTask(
    this.id,
    this.url,
    this.fileName,
    this.expectedSha256,
    this.subdir,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'fileName': fileName,
    'expectedSha256': expectedSha256,
    'status': status,
    'received': received,
    'total': total,
    'error': error,
    'subdir': subdir,
  };
}

/// Zentraler Download-Manager: Warteschlange, Fortschritt, Pause/Fortsetzen (Range),
/// Abbrechen, Wiederholen, Integritätsprüfung (SHA-256), Fehlerprotokoll.
/// Unvollständige Downloads werden nie als "installiert" registriert.
class DownloadManager {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  final List<DownloadTask> tasks = [];
  final List<String> log = [];
  final List<void Function()> _listeners = [];
  StreamSubscription<List<int>>? _sub;
  bool _processing = false;
  DownloadTask? _current;
  bool _cancelRequested = false;

  void addListener(void Function() fn) => _listeners.add(fn);
  void _notify() {
    for (final f in _listeners) {
      f();
    }
  }

  void _log(String msg) {
    log.insert(0, '${DateTime.now().toIso8601String()} $msg');
    if (log.length > 100) log.removeLast();
  }

  Future<String> enqueue(
    String url,
    String fileName, {
    String? expectedSha256,
    String subdir = 'downloads',
  }) async {
    final id = 'dl-${DateTime.now().millisecondsSinceEpoch}-${tasks.length}';
    tasks.add(DownloadTask(id, url, fileName, expectedSha256, subdir));
    _log('queued $fileName');
    _notify();
    unawaited(_process());
    return id;
  }

  Future<Directory> _destDir(String subdir) async {
    final prefs = await SharedPreferences.getInstance();
    final installBase = prefs.getString('mgv.installBase') ?? '';
    final Directory dir;
    if (installBase.isNotEmpty) {
      dir = Directory('$installBase/$subdir');
    } else {
      final docs = await getApplicationDocumentsDirectory();
      dir = Directory('${docs.path}/mgv/$subdir');
    }
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> pause(String id) async {
    if (_current?.id == id) {
      await _sub?.cancel();
      _sub = null;
      _current!.status = OpStatus.paused;
      _log('paused ${taskById(id)?.fileName}');
      _notify();
    }
  }

  void cancel(String id) {
    final t = taskById(id);
    if (t == null) return;
    if (_current?.id == id) _cancelRequested = true;
    t.status = OpStatus.cancelled;
    _sub?.cancel();
    _sub = null;
    _log('cancelled ${t.fileName}');
    _notify();
  }

  DownloadTask? taskById(String id) {
    for (final t in tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _process() async {
    if (_processing) return;
    _processing = true;
    try {
      while (true) {
        DownloadTask? next;
        for (final t in tasks) {
          if (t.status == OpStatus.queued || t.status == OpStatus.paused) {
            next = t;
            break;
          }
        }
        if (next == null) break;
        await _runTask(next);
      }
    } finally {
      _processing = false;
      _notify();
    }
  }

  Future<void> _runTask(DownloadTask task) async {
    _current = task;
    _cancelRequested = false;
    task.status = OpStatus.running;
    task.error = null;
    _notify();
    try {
      final dir = await _destDir(task.subdir);
      final part = File('${dir.path}/${task.fileName}.part');
      final dest = File('${dir.path}/${task.fileName}');
      final resumeFrom = await part.exists() ? await part.length() : 0;
      final headers = <String, String>{};
      if (resumeFrom > 0) headers['Range'] = 'bytes=$resumeFrom-';
      final req = http.StreamedRequest('GET', Uri.parse(task.url));
      req.headers.addAll(headers);
      final resp = await req.send().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      final contentRange = resp.headers['content-range'];
      int? totalFromRange;
      if (contentRange != null) {
        final parts = contentRange.split('/');
        if (parts.length == 2 && parts[1] != '*') {
          totalFromRange = int.tryParse(parts[1]);
        }
      }
      task.total = totalFromRange ?? (resumeFrom + (resp.contentLength ?? 0));
      final sink = part.openWrite(
        mode: resumeFrom > 0 && resp.statusCode == 206
            ? FileMode.append
            : FileMode.write,
      );
      task.received = resumeFrom;
      final completer = Completer<void>();
      _sub = resp.stream.listen(
        (chunk) {
          sink.add(chunk);
          task.received += chunk.length;
          _notify();
        },
        onError: (Object e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      await completer.future;
      await _sub?.cancel();
      _sub = null;
      await sink.flush();
      await sink.close();
      if (_cancelRequested) {
        task.status = OpStatus.cancelled;
        _log('cancelled ${task.fileName} (teilweise Datei bleibt .part)');
        _notify();
        return;
      }
      // Integritätsprüfung
      if (task.expectedSha256 != null) {
        final hash = await sha256.bind(part.openRead()).first;
        if (hash.toString().toLowerCase() !=
            task.expectedSha256!.toLowerCase()) {
          task.status = OpStatus.repairRequired;
          task.error =
              'SHA-256-Konflikt: erwartet ${task.expectedSha256}, erhalten $hash';
          _log('repair-required ${task.fileName}: ${task.error}');
          _notify();
          return;
        }
      }
      if (await dest.exists()) await dest.delete();
      await part.rename(dest.path);
      task.status = OpStatus.success;
      _log('success ${task.fileName} (${task.received} Bytes)');
    } catch (e) {
      task.status = OpStatus.failed;
      task.error = e.toString();
      _log('failed ${task.fileName}: $e');
    } finally {
      _current = null;
      _notify();
    }
  }

  Future<List<DownloadTask>> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('mgv.downloadLog');
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        for (final j in list) {
          if (j is Map<String, dynamic>) {
            final t = DownloadTask(
              j['id']?.toString() ?? '',
              j['url']?.toString() ?? '',
              j['fileName']?.toString() ?? '',
              j['expectedSha256']?.toString(),
              j['subdir']?.toString() ?? 'downloads',
            );
            t.status = j['status']?.toString() ?? OpStatus.queued;
            t.received = (j['received'] as num?)?.toInt() ?? 0;
            t.total = (j['total'] as num?)?.toInt();
            t.error = j['error']?.toString();
            if (t.status == OpStatus.running) t.status = OpStatus.paused;
            tasks.add(t);
          }
        }
      } catch (_) {}
    }
    return tasks;
  }

  Future<void> persistLog() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'mgv.downloadLog',
      jsonEncode(tasks.map((t) => t.toJson()).toList()),
    );
  }
}
