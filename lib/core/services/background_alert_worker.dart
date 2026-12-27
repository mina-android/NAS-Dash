import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import '../../features/auth/models/server_profile.dart';
import '../constants/api_endpoints.dart';
import '../network/truenas_rpc_client.dart';
import '../network/truenas_tls_factory.dart';
import 'notification_service.dart';

const String kAlertCheckPeriodicTask = 'com.ma.nasdash.alertCheckPeriodic';
const String _kActiveServerIdPrefKey = 'nas_dash_active_server_id';
const String _kServerProfilesStorageKey = 'nas_dash_server_profiles_v1';
const int _kDefaultPoolWarningThreshold = 85;

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await NotificationService.instance.initialize();
      final enabled = await NotificationService.instance.areNotificationsEnabled();
      if (!enabled) {
        debugPrint('[BackgroundAlertWorker] Notifications disabled; skipping check.');
        return true;
      }

      final raw = await kSecureStorage
          .read(key: _kServerProfilesStorageKey)
          .timeout(const Duration(seconds: 5), onTimeout: () => null);
      if (raw == null || raw.isEmpty) {
        debugPrint('[BackgroundAlertWorker] No saved server profiles found.');
        return true;
      }

      final decoded = json.decode(raw);
      if (decoded is! List || decoded.isEmpty) {
        debugPrint('[BackgroundAlertWorker] Saved profiles payload empty or invalid.');
        return true;
      }

      final profiles = <ServerProfile>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          try {
            profiles.add(ServerProfile.fromMap(item));
          } catch (e) {
            debugPrint('[BackgroundAlertWorker] Skipping malformed profile: $e');
          }
        }
      }
      if (profiles.isEmpty) return true;

      final prefs = await SharedPreferences.getInstance();
      final activeId = prefs.getString(_kActiveServerIdPrefKey);
      final profile = (activeId != null && activeId.isNotEmpty)
          ? profiles.firstWhere(
              (p) => p.id == activeId,
              orElse: () => profiles.first,
            )
          : profiles.first;

      final threshold = _readPoolWarningThreshold(prefs);
      final routes = <ActiveRoute>[
        ActiveRoute.lan,
        if (profile.secondaryHost != null && profile.secondaryHost!.trim().isNotEmpty)
          ActiveRoute.vpn,
      ];

      Object? lastError;
      for (final route in routes) {
        try {
          await TruenasRpcClient.withOneShot<void>(
            profile,
            route,
            (client) async {
              await _checkAlerts(client);
              await _checkPoolCapacities(client, threshold);
            },
            timeout: const Duration(seconds: 12),
          );
          return true;
        } catch (e) {
          lastError = e;
          debugPrint(
            '[BackgroundAlertWorker] Route ${route.name} failed for "${profile.name}": $e',
          );
        }
      }

      if (lastError != null) {
        debugPrint(
          '[BackgroundAlertWorker] All routes failed for "${profile.name}": $lastError',
        );
      }
      return true;
    } catch (e, stack) {
      debugPrint('[BackgroundAlertWorker] Unexpected task failure: $e\n$stack');
      return true;
    }
  });
}

int _readPoolWarningThreshold(SharedPreferences prefs) {
  final raw = prefs.get(kPoolWarningThresholdKey);
  if (raw is num && raw.isFinite) {
    return raw.round().clamp(50, 99);
  }
  return _kDefaultPoolWarningThreshold;
}

Future<void> _checkAlerts(TruenasRpcClient client) async {
  final result = await client.call(TruenasRpcMethods.alertList);
  if (result is! List) return;

  for (final item in result) {
    if (item is! Map) continue;
    final dismissed = item['dismissed'] == true;
    if (dismissed) continue;

    final uuid = item['uuid'] as String? ?? item['id']?.toString() ?? '';
    if (uuid.isEmpty) continue;
    final level = (item['level'] as String?)?.toUpperCase() ?? 'INFO';
    final formatted = item['formatted'] as String? ?? 'TrueNAS Alert';

    await NotificationService.instance.showAlertNotification(
      uuid: uuid,
      title: 'TrueNAS Alert ($level)',
      body: formatted,
      level: level,
    );
  }
}

Future<void> _checkPoolCapacities(TruenasRpcClient client, int threshold) async {
  final result = await client.call(TruenasRpcMethods.poolQuery);
  if (result is! List) return;

  for (final item in result) {
    if (item is! Map) continue;
    final name = item['name']?.toString();
    final size = item['size'];
    final allocated = item['allocated'];
    if (name == null || name.isEmpty) continue;
    if (size is! num || allocated is! num || size <= 0) continue;

    final usedPercent = (allocated / size) * 100.0;
    if (usedPercent >= threshold) {
      await NotificationService.instance.showPoolCapacityWarning(
        poolName: name,
        usedPercent: usedPercent,
        threshold: threshold,
      );
    }
  }
}
