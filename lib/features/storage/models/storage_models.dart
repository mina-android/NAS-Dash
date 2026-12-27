import 'package:flutter/foundation.dart';

DateTime? _parseTrueNasDate(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map && raw[r'$date'] is num) {
    final ms = (raw[r'$date'] as num).toInt();
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (raw is num) {
    final val = raw.toInt();
    if (val <= 0) return null;
    // Heuristic: values < 1e12 are epoch seconds, otherwise milliseconds.
    return val < 1000000000000
        ? DateTime.fromMillisecondsSinceEpoch(val * 1000)
        : DateTime.fromMillisecondsSinceEpoch(val);
  }
  if (raw is String && raw.trim().isNotEmpty) {
    return DateTime.tryParse(raw.trim());
  }
  return null;
}

int? _parseParsedInt(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toInt();
  if (raw is Map) {
    final parsed = raw['parsed'];
    if (parsed is num) return parsed.toInt();
    final rawValue = raw['rawvalue'];
    if (rawValue is num) return rawValue.toInt();
    if (rawValue is String) return int.tryParse(rawValue.trim());
  }
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

String? _parseStringValue(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map) {
    final v = raw['value'] ?? raw['rawvalue'];
    final s = v?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }
  final s = raw.toString().trim();
  return s.isNotEmpty ? s : null;
}

@immutable
class VdevDiskMember {
  final String name;
  final String? disk;
  final String status;
  final int size;
  final int readErrors;
  final int writeErrors;
  final int checksumErrors;

  const VdevDiskMember({
    required this.name,
    this.disk,
    required this.status,
    required this.size,
    this.readErrors = 0,
    this.writeErrors = 0,
    this.checksumErrors = 0,
  });

  factory VdevDiskMember.fromJson(Map<String, dynamic> json) {
    final stats = json['stats'] is Map
        ? Map<String, dynamic>.from(json['stats'] as Map)
        : const <String, dynamic>{};
    final diskName = json['disk']?.toString().trim();
    final fallbackName = (json['name'] ?? json['device'] ?? json['path'])
            ?.toString()
            .trim() ??
        '';
    return VdevDiskMember(
      name: (diskName != null && diskName.isNotEmpty) ? diskName : fallbackName,
      disk: (diskName != null && diskName.isNotEmpty) ? diskName : null,
      status: json['status']?.toString() ?? 'ONLINE',
      size: (stats['size'] as num?)?.toInt() ??
          (json['size'] as num?)?.toInt() ??
          0,
      readErrors: (stats['read_errors'] as num?)?.toInt() ?? 0,
      writeErrors: (stats['write_errors'] as num?)?.toInt() ?? 0,
      checksumErrors: (stats['checksum_errors'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class VdevInfo {
  final String name;
  final String type;
  final String status;
  final int size;
  final int allocated;
  final int free;
  final int readErrors;
  final int writeErrors;
  final int checksumErrors;
  final List<VdevDiskMember> children;

  const VdevInfo({
    required this.name,
    required this.type,
    required this.status,
    required this.size,
    this.allocated = 0,
    this.free = 0,
    this.readErrors = 0,
    this.writeErrors = 0,
    this.checksumErrors = 0,
    this.children = const [],
  });

  factory VdevInfo.fromJson(Map<String, dynamic> json) {
    final stats = json['stats'] is Map
        ? Map<String, dynamic>.from(json['stats'] as Map)
        : const <String, dynamic>{};
    final rawChildren = json['children'];
    final children = rawChildren is List
        ? rawChildren
            .whereType<Map>()
            .map((c) => VdevDiskMember.fromJson(Map<String, dynamic>.from(c)))
            .toList(growable: false)
        : const <VdevDiskMember>[];

    final type = (json['type']?.toString().trim().toUpperCase());
    return VdevInfo(
      name: (json['name'] ?? json['disk'] ?? json['device'])?.toString() ?? '',
      type: (type != null && type.isNotEmpty) ? type : 'DISK',
      status: json['status']?.toString() ?? 'ONLINE',
      size: (stats['size'] as num?)?.toInt() ??
          (json['size'] as num?)?.toInt() ??
          0,
      allocated: (stats['allocated'] as num?)?.toInt() ?? 0,
      free: (stats['free'] as num?)?.toInt() ?? 0,
      readErrors: (stats['read_errors'] as num?)?.toInt() ?? 0,
      writeErrors: (stats['write_errors'] as num?)?.toInt() ?? 0,
      checksumErrors: (stats['checksum_errors'] as num?)?.toInt() ?? 0,
      children: children,
    );
  }
}

@immutable
class ZfsPool {
  final int id;
  final String name;
  final String status;
  final bool healthy;
  final int size; // Raw aggregate size reported by pool.query
  final int allocated;
  final int free;
  final String raidType; // RAIDZ1, RAIDZ2, RAIDZ3, MIRROR, STRIPE
  final int diskCount;
  final List<String> diskNames;
  final int usableSize;
  final int usableAllocated;
  final int usableFree;
  final String? scanFunction;
  final double? scanPercentage;
  final String? scrubState;
  final int? scrubErrors;
  final DateTime? lastScrub;
  final int? fragmentation;
  final String? statusDetail;
  final List<VdevInfo> vdevs;
  final List<VdevInfo> cacheVdevs;
  final List<VdevInfo> logVdevs;
  final List<VdevInfo> spareVdevs;

  const ZfsPool({
    required this.id,
    required this.name,
    required this.status,
    required this.healthy,
    required this.size,
    required this.allocated,
    required this.free,
    this.raidType = 'STRIPE',
    this.diskCount = 1,
    this.diskNames = const [],
    int? usableSize,
    int? usableAllocated,
    int? usableFree,
    this.scanFunction,
    this.scanPercentage,
    this.scrubState,
    this.scrubErrors,
    this.lastScrub,
    this.fragmentation,
    this.statusDetail,
    this.vdevs = const [],
    this.cacheVdevs = const [],
    this.logVdevs = const [],
    this.spareVdevs = const [],
  })  : usableSize = usableSize ?? size,
        usableAllocated = usableAllocated ?? allocated,
        usableFree = usableFree ?? free;

  bool get isMultiVdev => vdevs.length > 1;

  String get topologySummary {
    if (vdevs.length > 1) {
      return '${vdevs.length}× $raidType ($diskCount disks)';
    }
    return '$raidType ($diskCount ${diskCount == 1 ? 'disk' : 'disks'})';
  }

  static int _computeVdevUsableBytes(VdevInfo vdev) {
    final type = vdev.type.toUpperCase();
    final childSizes = vdev.children
        .map((c) => c.size)
        .where((s) => s > 0)
        .toList(growable: false);
    final n = vdev.children.isNotEmpty ? vdev.children.length : 1;

    if (type.contains('MIRROR')) {
      if (childSizes.isNotEmpty) {
        return childSizes.reduce((a, b) => a < b ? a : b);
      }
      return n > 0 ? vdev.size ~/ n : vdev.size;
    } else if (type.contains('RAIDZ3')) {
      final base = childSizes.isNotEmpty
          ? childSizes.fold<int>(0, (s, e) => s + e)
          : vdev.size;
      return n > 3 ? (base * (n - 3)) ~/ n : 0;
    } else if (type.contains('RAIDZ2')) {
      final base = childSizes.isNotEmpty
          ? childSizes.fold<int>(0, (s, e) => s + e)
          : vdev.size;
      return n > 2 ? (base * (n - 2)) ~/ n : 0;
    } else if (type.contains('RAIDZ')) {
      final base = childSizes.isNotEmpty
          ? childSizes.fold<int>(0, (s, e) => s + e)
          : vdev.size;
      return n > 1 ? (base * (n - 1)) ~/ n : 0;
    } else {
      // STRIPE / DISK
      if (childSizes.isNotEmpty) {
        return childSizes.fold<int>(0, (s, e) => s + e);
      }
      return vdev.size;
    }
  }

  static List<VdevInfo> _parseVdevList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((v) => VdevInfo.fromJson(Map<String, dynamic>.from(v)))
        .toList(growable: false);
  }

  factory ZfsPool.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? rootDataset,
  }) {
    final scan = json['scan'] is Map
        ? Map<String, dynamic>.from(json['scan'] as Map)
        : null;
    final rawSize = (json['size'] as num?)?.toInt() ?? 0;
    final rawAllocated = (json['allocated'] as num?)?.toInt() ?? 0;
    final rawFree = (json['free'] as num?)?.toInt() ?? 0;

    final topology = json['topology'] is Map
        ? Map<String, dynamic>.from(json['topology'] as Map)
        : null;
    final dataVdevs = _parseVdevList(topology?['data']);
    final cacheVdevs = _parseVdevList(topology?['cache']);
    final logVdevs = _parseVdevList(topology?['log']);
    final spareVdevs = _parseVdevList(topology?['spare']);

    String detectedRaid = 'STRIPE';
    final disks = <String>[];

    if (dataVdevs.isNotEmpty) {
      final type = dataVdevs.first.type.toUpperCase();
      if (type.contains('RAIDZ3')) {
        detectedRaid = 'RAIDZ3';
      } else if (type.contains('RAIDZ2')) {
        detectedRaid = 'RAIDZ2';
      } else if (type.contains('RAIDZ')) {
        detectedRaid = 'RAIDZ1';
      } else if (type.contains('MIRROR')) {
        detectedRaid = 'MIRROR';
      } else if (type.contains('STRIPE') || type == 'DISK') {
        detectedRaid = 'STRIPE';
      } else {
        detectedRaid = type;
      }

      for (final vdev in dataVdevs) {
        if (vdev.children.isNotEmpty) {
          for (final c in vdev.children) {
            final dName = c.disk ?? c.name;
            if (dName.isNotEmpty && !disks.contains(dName)) {
              disks.add(dName);
            }
          }
        } else if (vdev.name.isNotEmpty && !disks.contains(vdev.name)) {
          disks.add(vdev.name);
        }
      }
    }

    final int diskCount = disks.isNotEmpty ? disks.length : 1;

    int usableAllocated = rawAllocated;
    int usableFree = rawFree;
    int usableSize = rawSize;

    if (rootDataset != null) {
      final u = _parseParsedInt(rootDataset['used']);
      final a = _parseParsedInt(rootDataset['available']);
      if (u != null && a != null) {
        usableAllocated = u;
        usableFree = a;
        usableSize = usableAllocated + usableFree;
      }
    } else if (dataVdevs.isNotEmpty) {
      // Compute usable capacity across ALL data vdevs (handles e.g. 2x2 mirror correctly).
      final computedUsable = dataVdevs.fold<int>(
        0,
        (sum, vdev) => sum + _computeVdevUsableBytes(vdev),
      );
      if (computedUsable > 0) {
        usableSize = computedUsable;
      } else if (rawSize > 0) {
        // Fallback when vdev/child stats omit sizes: apply redundancy ratios to rawSize.
        final totalWeight = dataVdevs.fold<int>(
          0,
          (sum, v) => sum + (v.children.isNotEmpty ? v.children.length : 1),
        );
        if (totalWeight > 0) {
          usableSize = dataVdevs.fold<int>(0, (sum, vdev) {
            final n = vdev.children.isNotEmpty ? vdev.children.length : 1;
            final vdevRaw = (rawSize * n) ~/ totalWeight;
            final type = vdev.type.toUpperCase();
            if (type.contains('MIRROR')) {
              return sum + (vdevRaw ~/ n);
            } else if (type.contains('RAIDZ3')) {
              return sum + (n > 3 ? (vdevRaw * (n - 3)) ~/ n : 0);
            } else if (type.contains('RAIDZ2')) {
              return sum + (n > 2 ? (vdevRaw * (n - 2)) ~/ n : 0);
            } else if (type.contains('RAIDZ')) {
              return sum + (n > 1 ? (vdevRaw * (n - 1)) ~/ n : 0);
            }
            return sum + vdevRaw;
          });
        }
      }
      usableAllocated = rawAllocated.clamp(0, usableSize);
      usableFree = (usableSize - usableAllocated).clamp(0, usableSize);
    }

    int? fragmentation;
    final rawFrag = json['fragmentation'];
    if (rawFrag is num) {
      fragmentation = rawFrag.toInt();
    } else if (rawFrag is String) {
      fragmentation = int.tryParse(rawFrag.replaceAll('%', '').trim());
    }

    final rawStatusDetail = json['status_detail']?.toString().trim();

    return ZfsPool(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      status: json['status']?.toString() ?? 'ONLINE',
      healthy: json['healthy'] as bool? ?? true,
      size: rawSize,
      allocated: rawAllocated,
      free: rawFree,
      raidType: detectedRaid,
      diskCount: diskCount,
      diskNames: List.unmodifiable(disks),
      usableSize: usableSize,
      usableAllocated: usableAllocated,
      usableFree: usableFree,
      scanFunction: scan?['function']?.toString(),
      scanPercentage: (scan?['percentage'] as num?)?.toDouble(),
      scrubState: scan?['state']?.toString(),
      scrubErrors: (scan?['errors'] as num?)?.toInt(),
      lastScrub: _parseTrueNasDate(scan?['end_time']),
      fragmentation: fragmentation,
      statusDetail: (rawStatusDetail != null && rawStatusDetail.isNotEmpty)
          ? rawStatusDetail
          : null,
      vdevs: dataVdevs,
      cacheVdevs: cacheVdevs,
      logVdevs: logVdevs,
      spareVdevs: spareVdevs,
    );
  }
}

@immutable
class PhysicalDisk {
  final String name;
  final String model;
  final int size;
  final String type; // SSD or HDD
  final double? temperature;
  final String? serial;
  final String? bus;
  final int? rotationRate;
  final int? enclosureSlot;
  final String? poolName;
  final String? subsystem;
  final String? description;

  const PhysicalDisk({
    required this.name,
    required this.model,
    required this.size,
    required this.type,
    this.temperature,
    this.serial,
    this.bus,
    this.rotationRate,
    this.enclosureSlot,
    this.poolName,
    this.subsystem,
    this.description,
  });

  PhysicalDisk copyWith({
    double? temperature,
    String? poolName,
  }) {
    return PhysicalDisk(
      name: name,
      model: model,
      size: size,
      type: type,
      temperature: temperature ?? this.temperature,
      serial: serial,
      bus: bus,
      rotationRate: rotationRate,
      enclosureSlot: enclosureSlot,
      poolName: poolName ?? this.poolName,
      subsystem: subsystem,
      description: description,
    );
  }

  factory PhysicalDisk.fromJson(
    Map<String, dynamic> json, {
    double? temp,
    String? poolName,
  }) {
    String? nonEmpty(dynamic v) {
      final s = v?.toString().trim();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    final enclosure = json['enclosure'] is Map
        ? Map<String, dynamic>.from(json['enclosure'] as Map)
        : null;

    return PhysicalDisk(
      name: json['name']?.toString() ?? '',
      model: nonEmpty(json['model']) ?? 'Disk',
      size: (json['size'] as num?)?.toInt() ?? 0,
      type: nonEmpty(json['type']) ?? 'HDD',
      temperature: temp,
      serial: nonEmpty(json['serial']),
      bus: nonEmpty(json['bus']),
      rotationRate: (json['rotationrate'] as num?)?.toInt(),
      enclosureSlot: (enclosure?['slot'] as num?)?.toInt(),
      poolName: poolName ?? nonEmpty(json['pool']),
      subsystem: nonEmpty(json['subsystem']),
      description: nonEmpty(json['description']),
    );
  }
}

@immutable
class ZfsDataset {
  final String id;
  final String name;
  final String pool;
  final String mountpoint;
  final String type;
  final int used;
  final int available;
  final String compression;
  final String compressRatio;
  final bool encrypted;
  final String? recordsize;
  final String? sync;
  final int? quota;
  final int? reservation;
  final int snapshotCount;
  final String? comments;

  const ZfsDataset({
    required this.id,
    required this.name,
    required this.pool,
    required this.mountpoint,
    required this.type,
    required this.used,
    required this.available,
    required this.compression,
    required this.compressRatio,
    required this.encrypted,
    this.recordsize,
    this.sync,
    this.quota,
    this.reservation,
    this.snapshotCount = 0,
    this.comments,
  });

  ZfsDataset copyWith({int? snapshotCount}) {
    return ZfsDataset(
      id: id,
      name: name,
      pool: pool,
      mountpoint: mountpoint,
      type: type,
      used: used,
      available: available,
      compression: compression,
      compressRatio: compressRatio,
      encrypted: encrypted,
      recordsize: recordsize,
      sync: sync,
      quota: quota,
      reservation: reservation,
      snapshotCount: snapshotCount ?? this.snapshotCount,
      comments: comments,
    );
  }

  factory ZfsDataset.fromJson(
    Map<String, dynamic> json, {
    int snapshotCount = 0,
  }) {
    final quotaVal = _parseParsedInt(json['quota']);
    final reservationVal = _parseParsedInt(json['reservation']);

    return ZfsDataset(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      pool: json['pool']?.toString() ?? '',
      mountpoint: json['mountpoint']?.toString() ?? '',
      type: json['type']?.toString() ?? 'FILESYSTEM',
      used: _parseParsedInt(json['used']) ?? 0,
      available: _parseParsedInt(json['available']) ?? 0,
      compression: _parseStringValue(json['compression']) ?? 'LZ4',
      compressRatio: _parseStringValue(json['compressratio']) ?? '1.00x',
      encrypted: json['encrypted'] as bool? ?? false,
      recordsize: _parseStringValue(json['recordsize']),
      sync: _parseStringValue(json['sync']),
      quota: (quotaVal != null && quotaVal > 0) ? quotaVal : null,
      reservation:
          (reservationVal != null && reservationVal > 0) ? reservationVal : null,
      snapshotCount: snapshotCount,
      comments: _parseStringValue(json['comments']),
    );
  }
}

@immutable
class SnapshotSummary {
  final int totalCount;
  final Map<String, int> countByDataset;
  final DateTime? latestSnapshotTime;
  final String? latestSnapshotName;

  const SnapshotSummary({
    required this.totalCount,
    this.countByDataset = const {},
    this.latestSnapshotTime,
    this.latestSnapshotName,
  });

  factory SnapshotSummary.fromSnapshotList(List<Map<String, dynamic>> raw) {
    final counts = <String, int>{};
    DateTime? latestTime;
    String? latestName;

    for (final snap in raw) {
      final ds = snap['dataset']?.toString().trim() ?? '';
      if (ds.isNotEmpty) {
        counts[ds] = (counts[ds] ?? 0) + 1;
      }

      final props = snap['properties'];
      DateTime? created;
      if (props is Map) {
        created = _parseTrueNasDate(props['creation']);
      } else {
        created = _parseTrueNasDate(snap['properties.creation']);
      }
      if (created != null &&
          (latestTime == null || created.isAfter(latestTime))) {
        latestTime = created;
        latestName = (snap['name'] ?? snap['id'])?.toString();
      }
    }

    return SnapshotSummary(
      totalCount: raw.length,
      countByDataset: Map.unmodifiable(counts),
      latestSnapshotTime: latestTime,
      latestSnapshotName: latestName,
    );
  }
}

@immutable
class SnapshotTask {
  final int id;
  final String dataset;
  final bool recursive;
  final String state;
  final String? lastSnapshot;

  const SnapshotTask({
    required this.id,
    required this.dataset,
    required this.recursive,
    required this.state,
    this.lastSnapshot,
  });

  factory SnapshotTask.fromJson(Map<String, dynamic> json) {
    final st = json['state'] is Map
        ? Map<String, dynamic>.from(json['state'] as Map)
        : null;
    return SnapshotTask(
      id: (json['id'] as num?)?.toInt() ?? 0,
      dataset: json['dataset']?.toString() ?? '',
      recursive: json['recursive'] as bool? ?? true,
      state: st?['state']?.toString() ?? 'FINISHED',
      lastSnapshot: st?['last_snapshot']?.toString(),
    );
  }
}
