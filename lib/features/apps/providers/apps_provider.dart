import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/rpc_error_utils.dart';
import '../../../core/network/truenas_rpc_client.dart';
import '../models/app_model.dart';

enum AppJobAction {
  starting,
  stopping,
  restarting,
  upgrading;

  String get label {
    switch (this) {
      case AppJobAction.starting:
        return 'Starting';
      case AppJobAction.stopping:
        return 'Stopping';
      case AppJobAction.restarting:
        return 'Restarting';
      case AppJobAction.upgrading:
        return 'Upgrading';
    }
  }
}

class AppActionResult {
  final bool ok;
  final bool timedOut;
  final int? jobId;
  final String? errorMessage;

  const AppActionResult({
    required this.ok,
    this.timedOut = false,
    this.jobId,
    this.errorMessage,
  });
}

class BatchUpgradeResult {
  final int succeeded;
  final int failed;
  final List<String> errors;

  const BatchUpgradeResult({
    required this.succeeded,
    required this.failed,
    this.errors = const [],
  });

  bool get allOk => failed == 0 && succeeded > 0;
}

class AppJobProgress {
  final AppJobAction action;
  final int? jobId;
  final double? percent;
  final String? description;

  const AppJobProgress({
    required this.action,
    this.jobId,
    this.percent,
    this.description,
  });
}

final activeAppJobsProvider = StateProvider<Map<String, AppJobProgress>>((ref) {
  return const {};
});

final appsProvider =
    StateNotifierProvider<AppsNotifier, AsyncValue<List<TrueNasApp>>>((ref) {
  final client = ref.watch(truenasRpcClientProvider);
  final notifier = AppsNotifier(
    client,
    onJobsChanged: (jobs) {
      if (ref.mounted) {
        ref.read(activeAppJobsProvider.notifier).state = jobs;
      }
    },
  );
  // Reset active jobs cleanly on server switch or provider disposal.
  ref.onDispose(() {
    if (ref.mounted) {
      ref.read(activeAppJobsProvider.notifier).state = const {};
    }
  });
  return notifier;
});

class _PendingJobWaiter {
  final int jobId;
  final String appName;
  final AppJobAction action;
  final Completer<AppActionResult> completer = Completer<AppActionResult>();

  _PendingJobWaiter({
    required this.jobId,
    required this.appName,
    required this.action,
  });
}

class AppsNotifier extends StateNotifier<AsyncValue<List<TrueNasApp>>> {
  final TruenasRpcClient? _client;
  final Duration _jobTimeout;
  final void Function(Map<String, AppJobProgress>)? _onJobsChanged;
  final Map<String, AppJobProgress> _activeJobs = {};
  final Map<int, _PendingJobWaiter> _jobWaiters = {};
  StreamSubscription<Map<String, dynamic>>? _jobsSub;
  bool _isFetching = false;

  AppsNotifier(
    this._client, {
    this._jobTimeout = const Duration(minutes: 3),
    this._onJobsChanged,
  }) : super(
          _client == null
              ? const AsyncValue.data([])
              : const AsyncValue.loading(),
        ) {
    _onJobsChanged?.call(const {});
    if (_client != null) {
      _attachJobsSubscription();
      unawaited(fetchApps());
    }
  }

  Map<String, AppJobProgress> get activeJobs => Map.unmodifiable(_activeJobs);

  void _attachJobsSubscription() {
    final client = _client;
    if (client == null) return;
    _jobsSub = client
        .subscribe(TruenasRpcMethods.coreGetJobs)
        .listen(_handleJobUpdate, onError: (_) {});
  }

  void _handleJobUpdate(Map<String, dynamic> event) {
    if (!mounted) return;
    final rawFields = event['fields'];
    if (rawFields is! Map) return;
    final job = Map<String, dynamic>.from(rawFields);
    final jobId = _extractJobId(job['id'] ?? event['id']);
    if (jobId == null) return;

    final waiter = _jobWaiters[jobId];
    if (waiter == null) return;

    _applyJobSnapshot(waiter, job);
  }

  void _applyJobSnapshot(_PendingJobWaiter waiter, Map<String, dynamic> job) {
    final stateStr = job['state']?.toString().toUpperCase() ?? '';
    if (stateStr == 'SUCCESS') {
      if (!waiter.completer.isCompleted) {
        waiter.completer.complete(
          AppActionResult(ok: true, jobId: waiter.jobId),
        );
      }
      return;
    }
    if (stateStr == 'FAILED' || stateStr == 'ABORTED') {
      if (!waiter.completer.isCompleted) {
        waiter.completer.complete(
          AppActionResult(
            ok: false,
            jobId: waiter.jobId,
            errorMessage: _extractJobError(job, stateStr),
          ),
        );
      }
      return;
    }

    final progress = job['progress'];
    double? percent;
    String? description;
    if (progress is Map) {
      percent = (progress['percent'] as num?)?.toDouble();
      description = progress['description']?.toString();
    }
    _setAppJob(
      waiter.appName,
      AppJobProgress(
        action: waiter.action,
        jobId: waiter.jobId,
        percent: percent,
        description: description,
      ),
    );
  }

  void _setAppJob(String appName, AppJobProgress progress) {
    if (!mounted) return;
    _activeJobs[appName] = progress;
    _onJobsChanged?.call(Map.unmodifiable(_activeJobs));
  }

  void _clearAppJob(String appName) {
    if (!mounted) return;
    _activeJobs.remove(appName);
    _onJobsChanged?.call(Map.unmodifiable(_activeJobs));
  }

  @override
  void dispose() {
    unawaited(_jobsSub?.cancel());
    _jobsSub = null;
    for (final waiter in _jobWaiters.values) {
      if (!waiter.completer.isCompleted) {
        waiter.completer.complete(
          AppActionResult(
            ok: false,
            jobId: waiter.jobId,
            errorMessage: 'Connection switched before job finished.',
          ),
        );
      }
    }
    _jobWaiters.clear();
    _activeJobs.clear();
    _onJobsChanged?.call(const {});
    super.dispose();
  }

  /// Fetches installed apps from `app.query` only (no N+1 `app.upgrade_summary`).
  Future<void> fetchApps() async {
    final client = _client;
    if (client == null || _isFetching) return;
    _isFetching = true;

    try {
      final res = await client.call(TruenasRpcMethods.appQuery);
      if (!mounted) return;
      if (res is List) {
        final apps = res
            .whereType<Map>()
            .map((m) => TrueNasApp.fromJson(Map<String, dynamic>.from(m)))
            .toList(growable: false);
        state = AsyncValue.data(apps);
      }
    } catch (e, st) {
      if (mounted && state.value == null) {
        state = AsyncValue.error(e, st);
      }
    } finally {
      _isFetching = false;
    }
  }

  /// Lazily fetches `app.upgrade_summary` for a single app (e.g. detail sheet
  /// or upgrade confirmation dialog).
  Future<AppUpgradeSummary?> fetchUpgradeSummary(String appName) async {
    final client = _client;
    if (client == null) return null;
    try {
      final raw = await client.call(
        TruenasRpcMethods.appUpgradeSummary,
        [appName],
      );
      if (!mounted || raw is! Map) return null;
      final summary = AppUpgradeSummary.fromJson(
        appName,
        Map<String, dynamic>.from(raw),
      );

      // Enrich the matching app in local state if already loaded.
      final current = state.value;
      if (current != null) {
        state = AsyncValue.data(
          current.map((app) {
            if (app.name != appName) return app;
            return app.copyWith(
              upgradeVersion: summary.latestVersion ?? app.upgradeVersion,
              upgradeHumanVersion:
                  summary.latestHumanVersion ?? app.upgradeHumanVersion,
              changelog: summary.changelog ?? app.changelog,
            );
          }).toList(growable: false),
        );
      }
      return summary;
    } catch (_) {
      return null;
    }
  }

  Future<AppActionResult> startApp(String appName) {
    return _runLifecycleAction(
      appName: appName,
      action: AppJobAction.starting,
      method: TruenasRpcMethods.appStart,
    );
  }

  Future<AppActionResult> stopApp(String appName) {
    return _runLifecycleAction(
      appName: appName,
      action: AppJobAction.stopping,
      method: TruenasRpcMethods.appStop,
    );
  }

  Future<AppActionResult> restartApp(String appName) {
    return _runLifecycleAction(
      appName: appName,
      action: AppJobAction.restarting,
      method: TruenasRpcMethods.appRestart,
    );
  }

  Future<AppActionResult> _runLifecycleAction({
    required String appName,
    required AppJobAction action,
    required String method,
  }) async {
    final client = _client;
    if (client == null) {
      return const AppActionResult(
        ok: false,
        errorMessage: 'No active server connected.',
      );
    }
    if (_activeJobs.containsKey(appName)) {
      return AppActionResult(
        ok: false,
        errorMessage: 'Action already in progress for $appName',
      );
    }

    _setAppJob(appName, AppJobProgress(action: action));
    try {
      final raw = await client.call(method, [appName]);
      final jobId = _extractJobId(raw);
      if (jobId != null) {
        final jobResult = await _waitForJob(
          client,
          jobId,
          appName: appName,
          action: action,
        );
        if (mounted) await fetchApps();
        return jobResult;
      }

      if (mounted) await fetchApps();
      return const AppActionResult(ok: true);
    } catch (e) {
      return AppActionResult(ok: false, errorMessage: formatRpcError(e));
    } finally {
      _clearAppJob(appName);
    }
  }

  Future<AppActionResult> upgradeApp(String appName) async {
    final client = _client;
    if (client == null) {
      return const AppActionResult(
        ok: false,
        errorMessage: 'No active server connected.',
      );
    }
    if (_activeJobs.containsKey(appName)) {
      return AppActionResult(
        ok: false,
        errorMessage: 'Upgrade already in progress for $appName',
      );
    }

    _setAppJob(appName, const AppJobProgress(action: AppJobAction.upgrading));
    try {
      dynamic raw;
      try {
        raw = await client.call(
          TruenasRpcMethods.appUpgrade,
          [appName, const <String, dynamic>{}],
        );
      } on TruenasRpcException {
        raw = await client.call(TruenasRpcMethods.appUpgrade, [appName]);
      }

      final jobId = _extractJobId(raw);
      if (jobId != null) {
        final jobResult = await _waitForJob(
          client,
          jobId,
          appName: appName,
          action: AppJobAction.upgrading,
        );
        if (mounted) await fetchApps();
        return jobResult;
      }

      if (mounted) await fetchApps();
      return const AppActionResult(ok: true);
    } catch (e) {
      return AppActionResult(ok: false, errorMessage: formatRpcError(e));
    } finally {
      _clearAppJob(appName);
    }
  }

  Future<BatchUpgradeResult> upgradeAllApps(List<String> appNames) async {
    int succeeded = 0;
    int failed = 0;
    final errors = <String>[];

    for (final name in appNames) {
      final result = await upgradeApp(name);
      if (result.ok) {
        succeeded++;
      } else {
        failed++;
        errors.add('$name: ${result.errorMessage ?? 'Upgrade failed'}');
      }
    }

    return BatchUpgradeResult(
      succeeded: succeeded,
      failed: failed,
      errors: errors,
    );
  }

  Future<AppActionResult> _waitForJob(
    TruenasRpcClient client,
    int jobId, {
    required String appName,
    required AppJobAction action,
  }) async {
    final waiter = _PendingJobWaiter(
      jobId: jobId,
      appName: appName,
      action: action,
    );
    _jobWaiters[jobId] = waiter;
    _setAppJob(appName, AppJobProgress(action: action, jobId: jobId));

    // One-shot fallback check in case the job already completed before
    // the subscription delivered its update frame.
    unawaited(_checkJobOnce(client, waiter));

    try {
      return await waiter.completer.future.timeout(
        _jobTimeout,
        onTimeout: () => AppActionResult(
          ok: false,
          timedOut: true,
          jobId: jobId,
          errorMessage: 'Timed out waiting for job #$jobId',
        ),
      );
    } finally {
      _jobWaiters.remove(jobId);
    }
  }

  Future<void> _checkJobOnce(
    TruenasRpcClient client,
    _PendingJobWaiter waiter,
  ) async {
    try {
      final raw = await client.call(
        TruenasRpcMethods.coreGetJobs,
        [
          [
            ['id', '=', waiter.jobId],
          ],
        ],
      );
      if (!mounted || waiter.completer.isCompleted) return;
      if (raw is List && raw.isNotEmpty && raw.first is Map) {
        _applyJobSnapshot(
          waiter,
          Map<String, dynamic>.from(raw.first as Map),
        );
      } else if (raw is Map) {
        _applyJobSnapshot(waiter, Map<String, dynamic>.from(raw));
      }
    } catch (_) {
      // Rely on core.get_jobs subscription stream.
    }
  }

  int? _extractJobId(dynamic data) {
    if (data is int) return data;
    if (data is num) return data.toInt();
    if (data is String) return int.tryParse(data.trim());
    if (data is Map) {
      final raw = data['id'] ?? data['job_id'];
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
    }
    return null;
  }

  String _extractJobError(Map<String, dynamic> job, String stateStr) {
    final err = job['error']?.toString().trim();
    if (err != null && err.isNotEmpty) return err;
    final excInfo = job['exc_info'];
    if (excInfo is Map && excInfo['repr'] != null) {
      return excInfo['repr'].toString();
    }
    return 'TrueNAS job $stateStr';
  }
}
