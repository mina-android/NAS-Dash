import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/rpc_error_utils.dart';
import '../../../core/network/truenas_rpc_client.dart';
import '../../../core/utils/format_utils.dart';

class PowerCommandResult {
  final bool ok;
  final String? errorMessage;

  const PowerCommandResult({required this.ok, this.errorMessage});
}

@immutable
class SystemState {
  final List<Map<String, dynamic>> alerts;
  final List<Map<String, dynamic>> smbShares;
  final List<Map<String, dynamic>> services;
  final List<Map<String, dynamic>> jobs;
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> groups;
  final List<Map<String, dynamic>> auditEntries;
  final List<Map<String, dynamic>> authSessions;
  final Map<String, dynamic>? bootState;

  const SystemState({
    required this.alerts,
    required this.smbShares,
    this.services = const [],
    required this.jobs,
    required this.users,
    this.groups = const [],
    this.auditEntries = const [],
    this.authSessions = const [],
    this.bootState,
  });
}

final systemProvider =
    StateNotifierProvider<SystemNotifier, AsyncValue<SystemState>>((ref) {
  final client = ref.watch(truenasRpcClientProvider);
  return SystemNotifier(client);
});

List<Map<String, dynamic>> _parseMapList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList(growable: false);
}

int _compareJobsNewestFirst(Map<String, dynamic> a, Map<String, dynamic> b) {
  int stateRank(Map<String, dynamic> job) {
    final s = job['state']?.toString().toUpperCase() ?? '';
    if (s == 'RUNNING') return 0;
    if (s == 'WAITING') return 1;
    return 2;
  }

  final rankDiff = stateRank(a).compareTo(stateRank(b));
  if (rankDiff != 0) return rankDiff;

  int timeMs(Map<String, dynamic> job) {
    final ts = job['time_started'];
    if (ts is Map && ts[r'$date'] is num) return (ts[r'$date'] as num).toInt();
    if (ts is num) return ts.toInt();
    return 0;
  }

  final timeDiff = timeMs(b).compareTo(timeMs(a));
  if (timeDiff != 0) return timeDiff;

  final idA = (a['id'] as num?)?.toInt() ?? 0;
  final idB = (b['id'] as num?)?.toInt() ?? 0;
  return idB.compareTo(idA);
}

class SystemNotifier extends StateNotifier<AsyncValue<SystemState>> {
  final TruenasRpcClient? _client;
  bool _isFetching = false;

  SystemNotifier(this._client)
      : super(
          _client == null
              ? const AsyncValue.data(
                  SystemState(alerts: [], smbShares: [], jobs: [], users: []),
                )
              : const AsyncValue.loading(),
        ) {
    if (_client != null) {
      unawaited(fetchSystem());
    }
  }

  Future<void> fetchSystem() async {
    final client = _client;
    if (client == null || _isFetching) return;
    _isFetching = true;

    final prev = state.value;
    List<Map<String, dynamic>> alerts = prev?.alerts ?? const [];
    List<Map<String, dynamic>> smbShares = prev?.smbShares ?? const [];
    List<Map<String, dynamic>> services = prev?.services ?? const [];
    List<Map<String, dynamic>> jobs = prev?.jobs ?? const [];
    List<Map<String, dynamic>> users = prev?.users ?? const [];
    final List<Map<String, dynamic>> groups = prev?.groups ?? const [];
    List<Map<String, dynamic>> auditEntries = prev?.auditEntries ?? const [];
    List<Map<String, dynamic>> authSessions = prev?.authSessions ?? const [];
    Map<String, dynamic>? bootState = prev?.bootState;

    try {
      await Future.wait([
        () async {
          try {
            smbShares = _parseMapList(
              await client.call(TruenasRpcMethods.sharingSmbQuery),
            );
          } catch (e) {
            debugPrint('sharing.smb.query failed: $e');
          }
        }(),
        () async {
          try {
            alerts = _parseMapList(
              await client.call(TruenasRpcMethods.alertList),
            );
          } catch (e) {
            debugPrint('alert.list failed: $e');
          }
        }(),
        () async {
          try {
            final parsed = _parseMapList(
              await client.call(TruenasRpcMethods.coreGetJobs),
            ).toList()
              ..sort(_compareJobsNewestFirst);
            jobs = parsed.take(30).toList(growable: false);
          } catch (e) {
            debugPrint('core.get_jobs failed: $e');
          }
        }(),
        () async {
          try {
            users = _parseMapList(
              await client.call(TruenasRpcMethods.userQuery),
            );
          } catch (e) {
            debugPrint('user.query failed: $e');
          }
        }(),
        () async {
          try {
            services = _parseMapList(
              await client.call(TruenasRpcMethods.serviceQuery),
            );
          } catch (e) {
            debugPrint('service.query failed: $e');
          }
        }(),
        () async {
          try {
            final raw = await client.call(TruenasRpcMethods.bootGetState);
            if (raw is Map) {
              bootState = Map<String, dynamic>.from(raw);
            }
          } catch (e) {
            debugPrint('boot.get_state failed: $e');
          }
        }(),
        () async {
          auditEntries = await fetchAuditLogs();
        }(),
        () async {
          authSessions = await fetchAuthSessions();
        }(),
      ]);

      if (!mounted) return;
      state = AsyncValue.data(
        SystemState(
          alerts: alerts,
          smbShares: smbShares,
          services: services,
          jobs: jobs,
          users: users,
          groups: groups,
          auditEntries: auditEntries,
          authSessions: authSessions,
          bootState: bootState,
        ),
      );
    } finally {
      _isFetching = false;
    }
  }

  Future<PowerCommandResult> reboot({String reason = 'Rebooted via NAS Dash'}) {
    return _dispatchPowerCommand(
      TruenasRpcMethods.systemReboot,
      reason: reason,
      defaultReason: 'Rebooted via NAS Dash',
    );
  }

  Future<PowerCommandResult> shutdown({
    String reason = 'Shut down via NAS Dash',
  }) {
    return _dispatchPowerCommand(
      TruenasRpcMethods.systemShutdown,
      reason: reason,
      defaultReason: 'Shut down via NAS Dash',
    );
  }

  Future<PowerCommandResult> _dispatchPowerCommand(
    String method, {
    required String reason,
    required String defaultReason,
  }) async {
    final client = _client;
    if (client == null) {
      return const PowerCommandResult(
        ok: false,
        errorMessage: 'No active server connected.',
      );
    }

    final trimmed = reason.trim();
    final effectiveReason = trimmed.isEmpty ? defaultReason : trimmed;

    try {
      await client.call(method, [effectiveReason]);
      return const PowerCommandResult(ok: true);
    } on TruenasRpcException catch (e) {
      if (_shouldFallbackToNoArgs(e)) {
        try {
          await client.call(method);
          return const PowerCommandResult(ok: true);
        } catch (fallbackError) {
          return PowerCommandResult(
            ok: false,
            errorMessage: formatRpcError(fallbackError),
          );
        }
      }
      return PowerCommandResult(ok: false, errorMessage: formatRpcError(e));
    } catch (e) {
      return PowerCommandResult(ok: false, errorMessage: formatRpcError(e));
    }
  }

  bool _shouldFallbackToNoArgs(TruenasRpcException error) {
    final text = '${error.message} ${error.reason ?? ''}'.toLowerCase();
    return text.contains('reason') &&
        (text.contains('unexpected') ||
            text.contains('unknown') ||
            text.contains('extra') ||
            text.contains('not allowed') ||
            text.contains('invalid'));
  }

  Future<Map<String, dynamic>?> getFilesystemAcl(String path) async {
    final client = _client;
    if (client == null) return null;
    try {
      final raw = await client.call(
        TruenasRpcMethods.filesystemGetAcl,
        [path, true, true],
      );
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {
      try {
        final raw = await client.call(
          TruenasRpcMethods.filesystemGetAcl,
          [path],
        );
        if (raw is Map) {
          return Map<String, dynamic>.from(raw);
        }
      } catch (e) {
        debugPrint('filesystem.getacl failed: $e');
      }
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> fetchPowerLogs() async {
    final client = _client;
    if (client == null) return const [];
    final results = <Map<String, dynamic>>[];

    try {
      final all = _parseMapList(await client.call(TruenasRpcMethods.coreGetJobs));
      final powerJobs = all.where((j) {
        final method = j['method']?.toString().toLowerCase() ?? '';
        return method.contains('reboot') ||
            method.contains('shutdown') ||
            method.contains('boot') ||
            method.contains('power');
      }).toList()
        ..sort(_compareJobsNewestFirst);
      results.addAll(powerJobs);
    } catch (e) {
      debugPrint('fetchPowerLogs core.get_jobs failed: $e');
    }

    try {
      final raw = await client.call(TruenasRpcMethods.systemInfo);
      if (raw is Map) {
        final info = Map<String, dynamic>.from(raw);
        final uptimeSeconds = (info['uptime_seconds'] as num?)?.toInt();
        if (uptimeSeconds != null && uptimeSeconds > 0) {
          final bootTime =
              DateTime.now().subtract(Duration(seconds: uptimeSeconds));
          final uptimeText = info['uptime'] != null
              ? FormatUtils.stripUptimeDecimals(info['uptime'].toString())
              : FormatUtils.formatUptimeSeconds(uptimeSeconds);
          results.add({
            'method': 'system.boot (Host Power-On)',
            'state': 'ONLINE',
            'time_started': {r'$date': bootTime.millisecondsSinceEpoch},
            'description': 'Current system boot session (Uptime: $uptimeText)',
          });
        }
      }
    } catch (e) {
      debugPrint('fetchPowerLogs system.info failed: $e');
    }

    return results;
  }

  Future<List<Map<String, dynamic>>> fetchActiveJobs() async {
    final client = _client;
    if (client == null) return const [];
    try {
      final list = _parseMapList(
        await client.call(TruenasRpcMethods.coreGetJobs),
      ).toList()
        ..sort(_compareJobsNewestFirst);
      return list.take(30).toList(growable: false);
    } catch (e) {
      debugPrint('fetchActiveJobs failed: $e');
      return const [];
    }
  }

  Future<Map<String, dynamic>?> fetchBootState() async {
    final client = _client;
    if (client == null) return null;
    try {
      final raw = await client.call(TruenasRpcMethods.bootGetState);
      return raw is Map ? Map<String, dynamic>.from(raw) : null;
    } catch (e) {
      debugPrint('boot.get_state failed: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> fetchAuditLogs() async {
    final client = _client;
    if (client == null) return const [];
    try {
      final raw = await client.call(
        TruenasRpcMethods.auditQuery,
        const [
          {
            'query-filters': <dynamic>[],
            'query-options': {
              'limit': 50,
              'order_by': ['-message_timestamp'],
            },
          },
        ],
      );
      return _parseMapList(raw);
    } catch (_) {
      try {
        final raw = await client.call(
          TruenasRpcMethods.auditQuery,
          const [
            {
              'query-filters': <dynamic>[],
              'query-options': {'limit': 50},
            },
          ],
        );
        return _parseMapList(raw);
      } catch (e) {
        debugPrint('audit.query failed: $e');
        return const [];
      }
    }
  }

  Future<List<Map<String, dynamic>>> fetchAuthSessions() async {
    final client = _client;
    if (client == null) return const [];
    try {
      return _parseMapList(await client.call(TruenasRpcMethods.authSessions));
    } catch (e) {
      debugPrint('auth.sessions failed: $e');
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchServices() async {
    final client = _client;
    if (client == null) return const [];
    try {
      return _parseMapList(await client.call(TruenasRpcMethods.serviceQuery));
    } catch (e) {
      debugPrint('service.query failed: $e');
      return const [];
    }
  }

  Future<bool> toggleShare(int id, bool enabled) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.call('sharing.smb.update', [id, {'enabled': enabled}]);
      await fetchSystem();
      return true;
    } catch (e) {
      debugPrint('sharing.smb.update failed: $e');
      return false;
    }
  }

  Future<bool> abortJob(int jobId) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.call('core.job_abort', [jobId]);
      return true;
    } catch (e) {
      debugPrint('core.job_abort failed: $e');
      return false;
    }
  }
}
