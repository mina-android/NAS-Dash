import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/truenas_rpc_client.dart';
import '../models/storage_models.dart';

@immutable
class StorageState {
  final List<ZfsPool> pools;
  final List<PhysicalDisk> disks;
  final List<ZfsDataset> datasets;
  final List<SnapshotTask> snapshotTasks;
  final SnapshotSummary? snapshotSummary;
  final DateTime? lastUpdatedAt;

  const StorageState({
    required this.pools,
    required this.disks,
    required this.datasets,
    this.snapshotTasks = const [],
    this.snapshotSummary,
    this.lastUpdatedAt,
  });
}

final storageProvider =
    StateNotifierProvider<StorageNotifier, AsyncValue<StorageState>>((ref) {
  final client = ref.watch(truenasRpcClientProvider);
  return StorageNotifier(client);
});

/// Strictly READ-ONLY storage telemetry provider (no pool/dataset/snapshot mutations).
class StorageNotifier extends StateNotifier<AsyncValue<StorageState>> {
  final TruenasRpcClient? _client;
  bool _isFetching = false;

  StorageNotifier(this._client)
      : super(
          _client == null
              ? const AsyncValue.data(
                  StorageState(pools: [], disks: [], datasets: []),
                )
              : const AsyncValue.loading(),
        ) {
    if (_client != null) {
      unawaited(fetchStorage());
    }
  }

  Future<void> fetchStorage() async {
    final client = _client;
    if (client == null || _isFetching) return;
    _isFetching = true;

    try {
      // 1. Read-only snapshot summary (`pool.snapshot.query`) for dataset counts.
      SnapshotSummary? snapshotSummary;
      try {
        dynamic snapRaw;
        try {
          snapRaw = await client.call(
            TruenasRpcMethods.poolSnapshotQuery,
            const [
              <dynamic>[],
              {
                'select': ['id', 'dataset', 'name', 'properties.creation'],
              },
            ],
          );
        } on TruenasRpcException {
          snapRaw = await client.call(TruenasRpcMethods.poolSnapshotQuery);
        }
        if (snapRaw is List) {
          final maps = snapRaw
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(growable: false);
          snapshotSummary = SnapshotSummary.fromSnapshotList(maps);
        }
      } catch (e) {
        debugPrint('pool.snapshot.query failed: $e');
      }

      // 2. Datasets first to supply root dataset stats for usable pool capacity.
      final rawDatasets =
          await client.call(TruenasRpcMethods.poolDatasetQuery);
      if (!mounted) return;
      final datasetMaps = rawDatasets is List
          ? rawDatasets
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(growable: false)
          : const <Map<String, dynamic>>[];

      final countByDataset = snapshotSummary?.countByDataset ?? const {};
      final datasets = datasetMaps.map((m) {
        final id = m['id']?.toString() ?? '';
        return ZfsDataset.fromJson(
          m,
          snapshotCount: countByDataset[id] ?? 0,
        );
      }).toList(growable: false);

      final rootDatasets = <String, Map<String, dynamic>>{};
      for (final d in datasetMaps) {
        final id = d['id']?.toString() ?? '';
        if (id.isNotEmpty && !id.contains('/')) {
          rootDatasets[id] = d;
        }
      }

      // 3. Pools with nested vdevs, scrub metrics & usable capacity resolution.
      final rawPools = await client.call(TruenasRpcMethods.poolQuery);
      if (!mounted) return;
      final poolToDisks = <String, String>{};
      final pools = rawPools is List
          ? rawPools.whereType<Map>().map((entry) {
              final map = Map<String, dynamic>.from(entry);
              final poolName = map['name']?.toString() ?? '';
              final pool = ZfsPool.fromJson(
                map,
                rootDataset: rootDatasets[poolName],
              );
              for (final diskName in pool.diskNames) {
                if (poolName.isNotEmpty) {
                  poolToDisks[diskName] = poolName;
                }
              }
              return pool;
            }).toList(growable: false)
          : const <ZfsPool>[];

      // 4. Disk temperatures (best-effort).
      final diskTemps = <String, double>{};
      try {
        final tempRaw = await client.call(TruenasRpcMethods.diskTemperatures);
        if (tempRaw is Map) {
          tempRaw.forEach((k, v) {
            if (v is num && !v.isNaN && !v.isInfinite && v > 0) {
              diskTemps[k.toString()] = v.toDouble();
            }
          });
        }
      } catch (e) {
        debugPrint('disk.temperatures failed: $e');
      }

      // 5. Physical disks enriched with temperature and pool membership.
      final rawDisks = await client.call(TruenasRpcMethods.diskQuery);
      if (!mounted) return;
      final disks = rawDisks is List
          ? rawDisks.whereType<Map>().map((entry) {
              final map = Map<String, dynamic>.from(entry);
              final name = map['name']?.toString() ?? '';
              return PhysicalDisk.fromJson(
                map,
                temp: diskTemps[name],
                poolName: poolToDisks[name],
              );
            }).toList(growable: false)
          : const <PhysicalDisk>[];

      state = AsyncValue.data(
        StorageState(
          pools: pools,
          disks: disks,
          datasets: datasets,
          snapshotTasks: const [],
          snapshotSummary: snapshotSummary,
          lastUpdatedAt: DateTime.now(),
        ),
      );
    } catch (e, st) {
      // Preserve previously loaded storage state on transient refresh failures.
      if (mounted && state.value == null) {
        state = AsyncValue.error(e, st);
      }
    } finally {
      _isFetching = false;
    }
  }
}
