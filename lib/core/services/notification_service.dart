import 'dart:collection';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/format_utils.dart';

/// Shared SharedPreferences key for the ZFS pool capacity warning threshold (%).
const String kPoolWarningThresholdKey = 'nas_dash_pool_warning_threshold';

const String _kSeenAlertUuidsKey = 'nas_dash_seen_alert_uuids';
const int _kMaxSeenAlertUuids = 200;

@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse details) async {
  if (details.actionId == NotificationService.dismissActionId) {
    final payload = details.payload;
    if (payload != null && payload.isNotEmpty) {
      try {
        final data = json.decode(payload) as Map<String, dynamic>;
        final uuid = data['uuid'] as String?;
        if (uuid != null && uuid.isNotEmpty) {
          await NotificationService.instance.initialize();
          await NotificationService.instance.cancelNotificationByUuid(uuid);
        }
      } catch (e) {
        debugPrint('notificationTapBackground error: $e');
      }
    }
  }
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const String dismissActionId = 'dismiss_alert';
  static const String _alertChannelId = 'truenas_alerts_channel';
  static const String _alertChannelName = 'TrueNAS Server Alerts';
  static const String _alertChannelDescription =
      'Notifications for TrueNAS SCALE warnings, hardware alerts, and updates';
  static const Color _accentColor = Color(0xFF0095D5);

  static const AndroidNotificationChannel _alertChannel = AndroidNotificationChannel(
    _alertChannelId,
    _alertChannelName,
    description: _alertChannelDescription,
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static const List<AndroidNotificationAction> _defaultActions = [
    AndroidNotificationAction(
      dismissActionId,
      'Dismiss',
      showsUserInterface: false,
      cancelNotification: true,
    ),
  ];

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  SharedPreferences? _prefs;
  LinkedHashSet<String>? _seenAlertUuids;
  Future<void>? _seenLoadFuture;

  /// Deterministic 31-bit FNV-1a hash for stable Android notification IDs
  /// across isolates, restarts, and platforms.
  static int notificationIdForKey(String key) {
    var hash = 0x811c9dc5;
    final bytes = utf8.encode(key);
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  /// Clears cached preferences and seen-alert state (intended for unit tests).
  @visibleForTesting
  void resetCacheForTesting() {
    _prefs = null;
    _seenAlertUuids = null;
    _seenLoadFuture = null;
  }

  Future<SharedPreferences> _getPrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  Future<LinkedHashSet<String>> _getSeenAlerts() async {
    if (_seenAlertUuids != null) return _seenAlertUuids!;
    _seenLoadFuture ??= _loadSeenAlerts();
    await _seenLoadFuture;
    return _seenAlertUuids ??= LinkedHashSet<String>();
  }

  Future<void> _loadSeenAlerts() async {
    try {
      final prefs = await _getPrefs();
      final list = prefs.getStringList(_kSeenAlertUuidsKey) ?? const <String>[];
      _seenAlertUuids = LinkedHashSet<String>.from(list);
    } catch (e) {
      debugPrint('NotificationService failed to load seen alerts: $e');
      _seenAlertUuids = LinkedHashSet<String>();
    }
  }

  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      const androidSettings = AndroidInitializationSettings('ic_notification');
      const initSettings = InitializationSettings(android: androidSettings);

      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse details) {},
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );

      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_alertChannel);

      _isInitialized = true;
    } catch (e) {
      debugPrint('NotificationService init error with background handler: $e');
      // Fallback without background response handler
      try {
        const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
        const initSettings = InitializationSettings(android: androidSettings);
        await _plugin.initialize(settings: initSettings);
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(_alertChannel);
        _isInitialized = true;
      } catch (e2) {
        debugPrint('NotificationService fallback init error: $e2');
      }
    }
  }

  Future<bool> areNotificationsEnabled() async {
    await initialize();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.areNotificationsEnabled() ?? false;
    } catch (e) {
      debugPrint('NotificationService areNotificationsEnabled error: $e');
      return false;
    }
  }

  Future<bool> requestPermissions() async {
    await initialize();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? false;
    } catch (e) {
      debugPrint('NotificationService requestPermissions error: $e');
      return false;
    }
  }

  Future<bool> hasAlertBeenSeen(String uuid) async {
    final seen = await _getSeenAlerts();
    return seen.contains(uuid);
  }

  Future<void> markAlertSeen(String uuid) async {
    final seen = await _getSeenAlerts();
    if (!seen.add(uuid)) return;
    while (seen.length > _kMaxSeenAlertUuids) {
      seen.remove(seen.first);
    }
    try {
      final prefs = await _getPrefs();
      await prefs.setStringList(_kSeenAlertUuidsKey, seen.toList(growable: false));
    } catch (e) {
      debugPrint('NotificationService markAlertSeen persist error: $e');
    }
  }

  Future<void> cancelNotificationByUuid(String uuid) async {
    final id = notificationIdForKey(uuid);
    await _plugin.cancel(id: id);
  }

  Future<void> cancelAllNotifications() async {
    await _plugin.cancelAll();
  }

  AndroidNotificationDetails _buildAndroidDetails({
    required String body,
    required String icon,
  }) {
    return AndroidNotificationDetails(
      _alertChannelId,
      _alertChannelName,
      channelDescription: _alertChannelDescription,
      importance: Importance.max,
      priority: Priority.high,
      icon: icon,
      color: _accentColor,
      playSound: true,
      enableVibration: true,
      styleInformation: BigTextStyleInformation(body),
      actions: _defaultActions,
    );
  }

  Future<void> showPoolCapacityWarning({
    required String poolName,
    required double usedPercent,
    required int threshold,
    bool force = false,
  }) async {
    final now = DateTime.now();
    final dayKey =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final dedupeKey = 'pool_capacity:$poolName:$threshold:$dayKey';

    await showAlertNotification(
      uuid: dedupeKey,
      title: 'Pool Capacity Warning: $poolName',
      body:
          'Pool "$poolName" is at ${FormatUtils.formatPercent(usedPercent)} '
          'capacity (threshold: $threshold%).',
      level: 'WARNING',
      force: force,
    );
  }

  Future<void> showAlertNotification({
    required String uuid,
    required String title,
    required String body,
    String level = 'INFO',
    bool force = false,
  }) async {
    await initialize();

    if (!force) {
      final seen = await hasAlertBeenSeen(uuid);
      if (seen) return;
      await markAlertSeen(uuid);
    }

    final id = notificationIdForKey(uuid);
    final payload = json.encode({'uuid': uuid, 'level': level});

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: _buildAndroidDetails(body: body, icon: 'ic_notification'),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('NotificationService show error with ic_notification: $e');
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: _buildAndroidDetails(
            body: body,
            icon: '@drawable/ic_notification',
          ),
        ),
        payload: payload,
      );
    }
  }
}
