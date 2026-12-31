/// Arcade-Datenmodelle passend zu data/systems.json, emulators.json, cores.json, compatibility.json.
class GameSystem {
  final String id;
  final Map<String, String> name;
  final String category;
  final List<String> emulatorIds;
  final List<String> romFormats;
  final bool biosRequired;
  final String status;
  const GameSystem(
    this.id,
    this.name,
    this.category,
    this.emulatorIds,
    this.romFormats,
    this.biosRequired,
    this.status,
  );
  factory GameSystem.fromJson(Map<String, dynamic> j) => GameSystem(
    j['id']?.toString() ?? '',
    (j['name'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
        {},
    j['category']?.toString() ?? '',
    _strs(j['emulatorIds']),
    _strs(j['romFormats']),
    j['biosRequired'] == true,
    j['status']?.toString() ?? '',
  );
  String label(String lang) => name[lang] ?? name['de'] ?? id;
}

class EmulatorInfo {
  final String id;
  final String name;
  final String kind;
  final String license;
  final List<String> systems;
  final String installStatus;
  final String compatibilityStatus;
  final bool commercialUse;
  final String notes;
  const EmulatorInfo(
    this.id,
    this.name,
    this.kind,
    this.license,
    this.systems,
    this.installStatus,
    this.compatibilityStatus,
    this.commercialUse,
    this.notes,
  );
  factory EmulatorInfo.fromJson(Map<String, dynamic> j) => EmulatorInfo(
    j['id']?.toString() ?? '',
    j['name']?.toString() ?? '',
    j['kind']?.toString() ?? '',
    j['license']?.toString() ?? '',
    _strs(j['systems']),
    j['installStatus']?.toString() ?? '',
    j['compatibilityStatus']?.toString() ?? '',
    j['commercialUse'] == true,
    j['notes']?.toString() ?? '',
  );
}

class CoreInfo {
  final String id;
  final String emulatorId;
  final String? libraryFile;
  final List<String> architectures;
  final String status;
  const CoreInfo(
    this.id,
    this.emulatorId,
    this.libraryFile,
    this.architectures,
    this.status,
  );
  factory CoreInfo.fromJson(Map<String, dynamic> j) => CoreInfo(
    j['id']?.toString() ?? '',
    j['emulatorId']?.toString() ?? '',
    j['libraryFile']?.toString(),
    _strs(j['architectures']),
    j['status']?.toString() ?? '',
  );
}

List<String> _strs(dynamic v) =>
    v is List ? v.map((e) => e.toString()).toList() : <String>[];

List<T> parseRegistry<T>(
  dynamic decoded,
  T Function(Map<String, dynamic>) from,
) {
  if (decoded is Map && decoded['items'] is List) {
    return (decoded['items'] as List)
        .whereType<Map<String, dynamic>>()
        .map(from)
        .toList();
  }
  if (decoded is List) {
    return decoded.whereType<Map<String, dynamic>>().map(from).toList();
  }
  return [];
}

class DeviceInfo {
  final String primaryAbi;
  final List<String> allAbis;
  final int androidSdk;
  final String androidRelease;
  final String model;
  final int totalRamMb;
  const DeviceInfo(
    this.primaryAbi,
    this.allAbis,
    this.androidSdk,
    this.androidRelease,
    this.model,
    this.totalRamMb,
  );
  factory DeviceInfo.fromMap(Map<dynamic, dynamic> m) => DeviceInfo(
    m['primaryAbi']?.toString() ?? '',
    _strs(m['allAbis']),
    (m['androidSdk'] as num?)?.toInt() ?? 0,
    m['androidRelease']?.toString() ?? '',
    m['model']?.toString() ?? '',
    (m['totalRamMb'] as num?)?.toInt() ?? 0,
  );
}

class CoreLiveStatus {
  final String coreId;
  final String status; // bundled | not-bundled | incompatible
  const CoreLiveStatus(this.coreId, this.status);
}

class LocalRom {
  final String name;
  final String path;
  final int size;
  final String sha256;
  const LocalRom(this.name, this.path, this.size, this.sha256);
  factory LocalRom.fromMap(Map<dynamic, dynamic> m) => LocalRom(
    m['name']?.toString() ?? '',
    m['path']?.toString() ?? '',
    (m['size'] as num?)?.toInt() ?? 0,
    m['sha256']?.toString() ?? '',
  );
}

class SaveStateMeta {
  final String gameId;
  final String system;
  final String emulatorId;
  final String slot;
  final int size;
  final String updatedAt;
  const SaveStateMeta(
    this.gameId,
    this.system,
    this.emulatorId,
    this.slot,
    this.size,
    this.updatedAt,
  );
  factory SaveStateMeta.fromMap(Map<dynamic, dynamic> m) => SaveStateMeta(
    m['gameId']?.toString() ?? '',
    m['system']?.toString() ?? '',
    m['emulatorId']?.toString() ?? '',
    m['slot']?.toString() ?? '',
    (m['size'] as num?)?.toInt() ?? 0,
    m['updatedAt']?.toString() ?? '',
  );
}

class BiosFileInfo {
  final String system;
  final String name;
  final String path;
  final int size;
  final String sha256;
  const BiosFileInfo(this.system, this.name, this.path, this.size, this.sha256);
  factory BiosFileInfo.fromMap(Map<dynamic, dynamic> m) => BiosFileInfo(
    m['system']?.toString() ?? '',
    m['name']?.toString() ?? '',
    m['path']?.toString() ?? '',
    (m['size'] as num?)?.toInt() ?? 0,
    m['sha256']?.toString() ?? '',
  );
}

class BiosExpected {
  final String system;
  final List<String> fileNames;
  const BiosExpected(this.system, this.fileNames);
}
