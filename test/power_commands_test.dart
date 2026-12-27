import 'package:flutter_test/flutter_test.dart';
import 'package:nasdash/core/constants/api_endpoints.dart';
import 'package:nasdash/core/network/truenas_rpc_client.dart';
import 'package:nasdash/features/system/providers/system_provider.dart';

import 'helpers/fake_rpc_client.dart';

void main() {
  group('SystemNotifier Power Commands (JSON-RPC 2.0)', () {
    test('reboot sends default reason when none provided', () async {
      final client = FakeTruenasRpcClient();
      addTearDown(client.dispose);
      final notifier = SystemNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);
      client.calls.clear();

      final result = await notifier.reboot();

      expect(result.ok, isTrue);
      expect(result.errorMessage, isNull);
      expect(client.calls.length, equals(1));
      expect(client.calls.first.method, equals(TruenasRpcMethods.systemReboot));
      expect(client.calls.first.params, equals(['Rebooted via NAS Dash']));
    });

    test('shutdown sends custom reason and trims whitespace', () async {
      final client = FakeTruenasRpcClient();
      addTearDown(client.dispose);
      final notifier = SystemNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);
      client.calls.clear();

      final result = await notifier.shutdown(reason: '  UPS maintenance  ');

      expect(result.ok, isTrue);
      expect(client.calls.length, equals(1));
      expect(client.calls.first.method, equals(TruenasRpcMethods.systemShutdown));
      expect(client.calls.first.params, equals(['UPS maintenance']));
    });

    test('empty reason falls back to default reason', () async {
      final client = FakeTruenasRpcClient();
      addTearDown(client.dispose);
      final notifier = SystemNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);
      client.calls.clear();

      final result = await notifier.shutdown(reason: '   ');

      expect(result.ok, isTrue);
      expect(client.calls.first.params, equals(['Shut down via NAS Dash']));
    });

    test('falls back to no-args RPC call if legacy server rejects reason',
        () async {
      int rebootCalls = 0;
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.systemReboot) {
            rebootCalls++;
            if (rebootCalls == 1) {
              throw const TruenasRpcException(
                code: -32602,
                message: 'Unexpected attribute: reason',
              );
            }
            return null;
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);
      final notifier = SystemNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);
      client.calls.clear();

      final result = await notifier.reboot(reason: 'Firmware update');

      expect(result.ok, isTrue);
      expect(client.calls.length, equals(2));
      expect(client.calls[0].params, equals(['Firmware update']));
      expect(client.calls[1].params, isEmpty);
    });

    test('returns formatted RPC error message on failure', () async {
      final client = FakeTruenasRpcClient(
        onCall: (method, params) async {
          if (method == TruenasRpcMethods.systemShutdown) {
            throw const TruenasRpcException(
              code: 403,
              message: 'Insufficient permissions',
            );
          }
          return <dynamic>[];
        },
      );
      addTearDown(client.dispose);
      final notifier = SystemNotifier(client);
      addTearDown(notifier.dispose);
      await Future<void>.delayed(Duration.zero);

      final result = await notifier.shutdown();

      expect(result.ok, isFalse);
      expect(result.errorMessage, equals('Insufficient permissions'));
    });
  });
}
