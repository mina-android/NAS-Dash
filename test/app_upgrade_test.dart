import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasdash/core/constants/api_endpoints.dart';
import 'package:nasdash/core/network/truenas_rpc_client.dart';
import 'package:nasdash/features/apps/models/app_model.dart';
import 'package:nasdash/features/apps/providers/apps_provider.dart';

import 'helpers/fake_rpc_client.dart';

void main() {
  group('AppsNotifier Upgrade & Lifecycle (JSON-RPC 2.0)', () {
    test('upgradeApp calls app.upgrade with options map and resolves via job stream',
        () async {
      late FakeTruenasRpcClient client;
      client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.appUpgrade) {
            // Emit running then success over the core.get_jobs subscription.
            scheduleMicrotask(() {
              client.emitEvent(TruenasRpcMethods.coreGetJobs, {
                'id': 42,
                'fields': {
                  'id': 42,
                  'state': 'RUNNING',
                  'progress': {'percent': 50, 'description': 'Pulling image'},
                },
              });
              scheduleMicrotask(() {
                client.emitEvent(TruenasRpcMethods.coreGetJobs, {
                  'id': 42,
                  'fields': {
                    'id': 42,
                    'state': 'SUCCESS',
                    'progress': {'percent': 100},
                  },
                });
              });
            });
            return 42;
          }
          if (method == TruenasRpcMethods.coreGetJobs) {
            // Simulate job still running when one-shot check executes.
            return [
              {
                'id': 42,
                'state': 'RUNNING',
                'progress': {'percent': 25},
              }
            ];
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final result = await notifier.upgradeApp('plex');

      expect(result.ok, isTrue);
      expect(result.jobId, equals(42));
      expect(result.errorMessage, isNull);

      final upgradeCall = client.calls.firstWhere(
        (c) => c.method == TruenasRpcMethods.appUpgrade,
      );
      expect(upgradeCall.params, equals(['plex', <String, dynamic>{}]));
    });

    test('upgradeApp surfaces TrueNAS middleware job error when job state is FAILED',
        () async {
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.appUpgrade) {
            return 77;
          }
          if (method == TruenasRpcMethods.coreGetJobs) {
            return [
              {
                'id': 77,
                'state': 'FAILED',
                'error': '[EFAULT] Failed to render compose templates',
              }
            ];
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final result = await notifier.upgradeApp('immich');

      expect(result.ok, isFalse);
      expect(result.jobId, equals(77));
      expect(result.errorMessage, contains('Failed to render compose templates'));
    });

    test('upgradeApp falls back to appName-only params when options map throws RPC error',
        () async {
      int upgradeAttempts = 0;
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.appUpgrade) {
            upgradeAttempts++;
            if (upgradeAttempts == 1) {
              throw const TruenasRpcException(
                code: -32602,
                message: 'Invalid params: options not allowed',
              );
            }
            return null;
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final result = await notifier.upgradeApp('pihole');

      expect(result.ok, isTrue);
      final upgradeCalls = client.calls
          .where((c) => c.method == TruenasRpcMethods.appUpgrade)
          .toList();
      expect(upgradeCalls.length, equals(2));
      expect(upgradeCalls[0].params, equals(['pihole', <String, dynamic>{}]));
      expect(upgradeCalls[1].params, equals(['pihole']));
    });

    test('startApp, stopApp, and restartApp dispatch JSON-RPC lifecycle methods',
        () async {
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async => null,
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final startRes = await notifier.startApp('plex');
      final stopRes = await notifier.stopApp('plex');
      final restartRes = await notifier.restartApp('plex');

      expect(startRes.ok, isTrue);
      expect(stopRes.ok, isTrue);
      expect(restartRes.ok, isTrue);

      final lifecycleCalls = client.calls
          .where((c) =>
              c.method == TruenasRpcMethods.appStart ||
              c.method == TruenasRpcMethods.appStop ||
              c.method == TruenasRpcMethods.appRestart)
          .toList();
      expect(lifecycleCalls.length, equals(3));
      expect(lifecycleCalls[0].method, equals(TruenasRpcMethods.appStart));
      expect(lifecycleCalls[0].params, equals(['plex']));
      expect(lifecycleCalls[1].method, equals(TruenasRpcMethods.appStop));
      expect(lifecycleCalls[1].params, equals(['plex']));
      expect(lifecycleCalls[2].method, equals(TruenasRpcMethods.appRestart));
      expect(lifecycleCalls[2].params, equals(['plex']));
    });

    test('fetchApps avoids N+1 app.upgrade_summary; fetchUpgradeSummary lazily enriches app',
        () async {
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.appQuery) {
            return [
              {
                'id': 'plex',
                'name': 'plex',
                'state': 'RUNNING',
                'version': '1.0.100',
                'human_version': '1.40.5',
                'upgrade_available': true,
              },
            ];
          }
          if (method == TruenasRpcMethods.appUpgradeSummary) {
            return {
              'latest_version': '1.0.111',
              'latest_human_version': '1.41.0',
              'upgrade_version': '1.0.111',
              'upgrade_human_version': '1.41.0',
              'changelog': 'Bug fixes and performance improvements.',
            };
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      // No N+1 upgrade_summary call during initial fetchApps().
      expect(
        client.calls.where((c) => c.method == TruenasRpcMethods.appUpgradeSummary),
        isEmpty,
      );

      final initialApps = notifier.state.value;
      expect(initialApps, isNotNull);
      expect(initialApps!.length, equals(1));
      expect(initialApps.first.upgradeHumanVersion, isNull);

      // Lazy enrichment on demand.
      final summary = await notifier.fetchUpgradeSummary('plex');
      expect(summary, isNotNull);
      expect(summary!.latestHumanVersion, equals('1.41.0'));
      expect(summary.changelog, contains('Bug fixes'));

      final updatedApps = notifier.state.value;
      expect(updatedApps!.first.upgradeHumanVersion, equals('1.41.0'));
      expect(updatedApps.first.upgradeVersion, equals('1.0.111'));
      expect(updatedApps.first.changelog, contains('Bug fixes'));
    });

    test('upgradeAllApps sequentially upgrades apps and reports mixed results',
        () async {
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.appUpgrade &&
              params.isNotEmpty &&
              params.first == 'broken-app') {
            throw const TruenasRpcException(
              code: -32000,
              message: 'Docker pull failed',
            );
          }
          return null;
        },
      );
      addTearDown(client.dispose);

      final notifier = AppsNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final batch = await notifier.upgradeAllApps(['plex', 'broken-app']);

      expect(batch.succeeded, equals(1));
      expect(batch.failed, equals(1));
      expect(batch.errors.length, equals(1));
      expect(batch.errors.first, contains('broken-app'));
      expect(batch.errors.first, contains('Docker pull failed'));
    });

    test('TrueNasApp.copyWith preserves fields and overrides target upgrade version',
        () {
      const app = TrueNasApp(
        id: 'plex',
        name: 'plex',
        state: 'RUNNING',
        version: '1.0.0',
        humanVersion: '1.40.5',
        upgradeAvailable: true,
      );

      final updated = app.copyWith(
        upgradeVersion: '1.0.1',
        upgradeHumanVersion: '1.41.0',
      );

      expect(updated.name, equals('plex'));
      expect(updated.upgradeVersion, equals('1.0.1'));
      expect(updated.upgradeHumanVersion, equals('1.41.0'));
    });
  });
}
