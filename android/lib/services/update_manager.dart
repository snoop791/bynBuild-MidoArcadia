import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_service.dart';

class SyncReport {
  final String file;
  final String status; // success | failed | unchanged
  final String detail;
  const SyncReport(this.file, this.status, this.detail);
}

/// Automatische Inhaltsaktualisierung (Teil 14):
/// Lädt Katalog/Registry/Translations/Fallback-Daten von der konfigurierten Katalog-Basis,
/// vergleicht Versionen (schemaVersion + updatedAt), speichert nur bei Erfolg (Offline-Schutz),
/// protokolliert jede Datei. Native Cores werden hier **nicht** heruntergeladen.
class UpdateManager {
  static const files = [
    'games.json',
    'categories.json',
    'systems.json',
    'emulators.json',
    'cores.json',
    'compatibility.json',
    'translations.json',
    'homepage.json',
    'settings.json',
  ];
  static const _prefix = 'mgv.remote.';

  Future<String> _baseDir() async {
    final url = await StorageService.instance.catalogUrl();
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final path = uri.path;
    final slash = path.lastIndexOf('/');
    if (slash < 0) return url;
    return uri.replace(path: path.substring(0, slash + 1)).toString();
  }

  Future<String?> cached(String file) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_prefix$file');
  }

  Future<void> cache(String file, String body) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefix$file', body);
  }

  String? _fingerprint(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final v = decoded['schemaVersion'];
        final u = decoded['updatedAt'];
        return '${v ?? ''}|${u ?? ''}';
      }
      if (decoded is List) return 'list:${decoded.length}';
    } catch (_) {}
    return null;
  }

  Future<List<SyncReport>> syncAll() async {
    final base = await _baseDir();
    final reports = <SyncReport>[];
    await StorageService.instance.setSetting(
      'mgv.lastSync',
      DateTime.now().toIso8601String(),
    );
    for (final f in files) {
      try {
        final uri = Uri.parse('$base$f');
        final res = await http.get(uri).timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) {
          reports.add(SyncReport(f, 'failed', 'HTTP ${res.statusCode}'));
          continue;
        }
        final body = utf8.decode(res.bodyBytes);
        final fp = _fingerprint(body);
        if (fp == null) {
          reports.add(
            SyncReport(
              f,
              'failed',
              'Ungültiges Format (kein JSON mit Version)',
            ),
          );
          continue;
        }
        final old = await cached(f);
        if (old != null && _fingerprint(old) == fp) {
          reports.add(SyncReport(f, 'unchanged', fp));
        } else {
          await cache(f, body);
          reports.add(SyncReport(f, 'success', fp));
        }
      } catch (e) {
        reports.add(SyncReport(f, 'failed', e.toString()));
      }
    }
    return reports;
  }
}
