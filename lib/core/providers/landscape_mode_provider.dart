import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/format_utils.dart';

const String kLandscapeLockPrefsKey = 'nas_dash_landscape_lock';
const MethodChannel _deviceChannel = MethodChannel('com.ma.nasdash/device');

/// Queries the native Android app version (`v<versionName>+<versionCode>`).
Future<String> getAppVersion() async {
  try {
    final version = await _deviceChannel.invokeMethod<String>('getAppVersion');
    if (version != null && version.trim().isNotEmpty) {
      return version.trim();
    }
  } catch (_) {}
  return FormatUtils.placeholder;
}

class DeviceTelemetryStatus {
  final int batteryLevel;
  final bool hasBatteryReading;
  final bool isCharging;
  final String formattedTime;

  const DeviceTelemetryStatus({
    this.batteryLevel = 0,
    this.hasBatteryReading = false,
    this.isCharging = false,
    this.formattedTime = '--:--',
  });

  String get batteryDisplay =>
      hasBatteryReading ? '$batteryLevel%' : FormatUtils.placeholder;

  factory DeviceTelemetryStatus.fromMap(
    Map<dynamic, dynamic> map, {
    DateTime? now,
  }) {
    final dt = now ?? DateTime.now();
    final rawLevel = map['level'];
    final hasReading = rawLevel is num && rawLevel.isFinite;
    final level = hasReading ? rawLevel.toInt().clamp(0, 100) : 0;
    final charging = map['isCharging'] == true;
    return DeviceTelemetryStatus(
      batteryLevel: level,
      hasBatteryReading: hasReading,
      isCharging: charging,
      formattedTime: FormatUtils.formatClock(dt),
    );
  }

  DeviceTelemetryStatus copyWith({
    int? batteryLevel,
    bool? hasBatteryReading,
    bool? isCharging,
    String? formattedTime,
  }) {
    return DeviceTelemetryStatus(
      batteryLevel: batteryLevel ?? this.batteryLevel,
      hasBatteryReading: hasBatteryReading ?? this.hasBatteryReading,
      isCharging: isCharging ?? this.isCharging,
      formattedTime: formattedTime ?? this.formattedTime,
    );
  }
}

typedef DeviceTelemetryState = DeviceTelemetryStatus;

final landscapeModeProvider =
    StateNotifierProvider<LandscapeModeNotifier, bool>((ref) {
  return LandscapeModeNotifier();
});

class LandscapeModeNotifier extends StateNotifier<bool> {
  final bool applyPlatformEffects;

  LandscapeModeNotifier({this.applyPlatformEffects = true}) : super(false) {
    _loadSavedState();
  }

  Future<void> _loadSavedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final locked = prefs.getBool(kLandscapeLockPrefsKey) ?? false;
      if (!mounted) return;
      state = locked;
      if (applyPlatformEffects && locked) {
        await _applyHardwareMode(true);
      }
    } catch (_) {}
  }

  Future<void> toggleLandscapeLock() async {
    await setLandscapeLock(!state);
  }

  Future<void> setLandscapeLock(bool locked) async {
    state = locked;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kLandscapeLockPrefsKey, locked);
    } catch (_) {}
    if (applyPlatformEffects) {
      await _applyHardwareMode(locked);
    }
  }

  Future<void> _applyHardwareMode(bool locked) async {
    try {
      if (locked) {
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await _deviceChannel.invokeMethod('setKeepScreenOn', {'enable': true});
      } else {
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await _deviceChannel.invokeMethod('setKeepScreenOn', {'enable': false});
      }
    } catch (_) {}
  }
}

final deviceTelemetryProvider =
    StateNotifierProvider<DeviceTelemetryNotifier, DeviceTelemetryStatus>((ref) {
  return DeviceTelemetryNotifier();
});

class DeviceTelemetryNotifier extends StateNotifier<DeviceTelemetryStatus> {
  static const Duration pollInterval = Duration(seconds: 15);

  Timer? _timer;
  bool _isActive = false;

  DeviceTelemetryNotifier()
      : super(DeviceTelemetryStatus(
          batteryLevel: 0,
          hasBatteryReading: false,
          isCharging: false,
          formattedTime: FormatUtils.formatClock(DateTime.now()),
        ));

  /// Enables or pauses the 15-second battery/clock polling timer.
  ///
  /// Should be set to `true` only when the app is foregrounded AND in landscape.
  void setActive(bool active) {
    if (active == _isActive) return;
    _isActive = active;
    if (_isActive) {
      refresh();
      _timer?.cancel();
      _timer = Timer.periodic(pollInterval, (_) => refresh());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> refresh() async {
    final nowStr = FormatUtils.formatClock(DateTime.now());
    try {
      final res = await _deviceChannel.invokeMethod('getBatteryStatus');
      if (!mounted) return;
      if (res is Map) {
        state = DeviceTelemetryStatus.fromMap(res);
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    state = state.copyWith(formattedTime: nowStr);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
