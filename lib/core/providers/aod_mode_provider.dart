import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kLandscapeAodEnabledPrefsKey = 'nas_dash_landscape_aod_enabled';
const String kAodTimeoutSecondsPrefsKey = 'nas_dash_aod_timeout_seconds';
const String kAodDimFactorPrefsKey = 'nas_dash_aod_dim_factor';
const String kAodNightTintPrefsKey = 'nas_dash_aod_night_tint';
const String kAodEnabledTilesPrefsKey = 'nas_dash_aod_enabled_tiles';

const MethodChannel _aodDeviceChannel = MethodChannel('com.ma.nasdash/device');

enum AodNightTint { neutral, amber, red }

enum AodMetricTile {
  cpu,
  ram,
  network,
  poolUsage,
  maxDiskTemp,
  runningApps,
}

@immutable
class AodModeState {
  static const List<int> allowedTimeoutSeconds = [15, 30, 60, 300];
  static const int defaultTimeoutSeconds = 30;
  static const double minDimFactor = 0.05;
  static const double maxDimFactor = 0.90;
  static const double defaultDimFactor = 0.90;
  static const Set<AodMetricTile> defaultEnabledTiles = {
    AodMetricTile.cpu,
    AodMetricTile.ram,
    AodMetricTile.network,
    AodMetricTile.poolUsage,
  };

  final bool enabled;
  final bool isActive;
  final bool isEligible;
  final int timeoutSeconds;
  final double dimFactor;
  final AodNightTint nightTint;
  final Set<AodMetricTile> enabledTiles;

  const AodModeState({
    this.enabled = true,
    this.isActive = false,
    this.isEligible = false,
    this.timeoutSeconds = defaultTimeoutSeconds,
    this.dimFactor = defaultDimFactor,
    this.nightTint = AodNightTint.neutral,
    this.enabledTiles = defaultEnabledTiles,
  });

  AodModeState copyWith({
    bool? enabled,
    bool? isActive,
    bool? isEligible,
    int? timeoutSeconds,
    double? dimFactor,
    AodNightTint? nightTint,
    Set<AodMetricTile>? enabledTiles,
  }) {
    return AodModeState(
      enabled: enabled ?? this.enabled,
      isActive: isActive ?? this.isActive,
      isEligible: isEligible ?? this.isEligible,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
      dimFactor: dimFactor ?? this.dimFactor,
      nightTint: nightTint ?? this.nightTint,
      enabledTiles: enabledTiles ?? this.enabledTiles,
    );
  }
}

final aodModeProvider =
    StateNotifierProvider<AodModeNotifier, AodModeState>((ref) {
  return AodModeNotifier();
});

class AodModeNotifier extends StateNotifier<AodModeState> {
  static const Duration defaultInactivityTimeout = Duration(seconds: 30);
  static const double aodBrightnessFactor = AodModeState.defaultDimFactor;
  static const double aodMinBrightness = 0.02;
  static const double systemScreenBrightness = -1.0;

  /// Optional test/override timeout. When null, `Duration(seconds: state.timeoutSeconds)` is used.
  final Duration? inactivityTimeout;
  final bool applyPlatformBrightness;
  Timer? _inactivityTimer;

  AodModeNotifier({
    this.inactivityTimeout,
    this.applyPlatformBrightness = true,
  }) : super(const AodModeState()) {
    _loadSavedPreferences();
  }

  Duration get _effectiveTimeout =>
      inactivityTimeout ?? Duration(seconds: state.timeoutSeconds);

  Future<void> _loadSavedPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;

      final savedEnabled = prefs.getBool(kLandscapeAodEnabledPrefsKey);
      final savedTimeout = prefs.getInt(kAodTimeoutSecondsPrefsKey);
      final savedDim = prefs.getDouble(kAodDimFactorPrefsKey);
      final savedTint = prefs.getString(kAodNightTintPrefsKey);
      final savedTiles = prefs.getStringList(kAodEnabledTilesPrefsKey);

      final timeout = (savedTimeout != null &&
              AodModeState.allowedTimeoutSeconds.contains(savedTimeout))
          ? savedTimeout
          : state.timeoutSeconds;

      final dim = (savedDim != null && savedDim.isFinite)
          ? savedDim.clamp(AodModeState.minDimFactor, AodModeState.maxDimFactor)
          : state.dimFactor;

      AodNightTint tint = state.nightTint;
      if (savedTint != null) {
        for (final candidate in AodNightTint.values) {
          if (candidate.name == savedTint) {
            tint = candidate;
            break;
          }
        }
      }

      Set<AodMetricTile> tiles = state.enabledTiles;
      if (savedTiles != null) {
        final parsed = <AodMetricTile>{};
        for (final name in savedTiles) {
          for (final candidate in AodMetricTile.values) {
            if (candidate.name == name) {
              parsed.add(candidate);
              break;
            }
          }
        }
        tiles = Set.unmodifiable(parsed);
      }

      final enabled = savedEnabled ?? state.enabled;
      state = state.copyWith(
        enabled: enabled,
        timeoutSeconds: timeout,
        dimFactor: dim,
        nightTint: tint,
        enabledTiles: tiles,
      );

      if (!enabled) {
        await _exitAod();
      } else if (state.isEligible && !state.isActive) {
        _armInactivityTimer();
      }
    } catch (_) {}
  }

  Future<void> setEnabled(bool enabled, {bool persist = true}) async {
    state = state.copyWith(enabled: enabled);
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(kLandscapeAodEnabledPrefsKey, enabled);
      } catch (_) {}
    }

    if (!enabled) {
      await _exitAod();
    } else if (state.isEligible) {
      _armInactivityTimer();
    }
  }

  Future<void> setTimeoutSeconds(int seconds, {bool persist = true}) async {
    final valid = AodModeState.allowedTimeoutSeconds.contains(seconds)
        ? seconds
        : _nearestAllowedTimeout(seconds);
    if (valid == state.timeoutSeconds) return;

    state = state.copyWith(timeoutSeconds: valid);
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(kAodTimeoutSecondsPrefsKey, valid);
      } catch (_) {}
    }

    if (state.enabled && state.isEligible && !state.isActive) {
      _armInactivityTimer();
    }
  }

  int _nearestAllowedTimeout(int value) {
    var best = AodModeState.allowedTimeoutSeconds.first;
    var bestDiff = (value - best).abs();
    for (final preset in AodModeState.allowedTimeoutSeconds.skip(1)) {
      final diff = (value - preset).abs();
      if (diff < bestDiff) {
        best = preset;
        bestDiff = diff;
      }
    }
    return best;
  }

  Future<void> setDimFactor(double factor, {bool persist = true}) async {
    if (!factor.isFinite) return;
    final clamped =
        factor.clamp(AodModeState.minDimFactor, AodModeState.maxDimFactor);
    if (clamped == state.dimFactor) return;

    state = state.copyWith(dimFactor: clamped);
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(kAodDimFactorPrefsKey, clamped);
      } catch (_) {}
    }

    if (state.isActive && applyPlatformBrightness) {
      await _dimBrightness(
        factor: clamped,
        minBrightness: aodMinBrightness,
      );
    }
  }

  Future<void> setNightTint(AodNightTint tint, {bool persist = true}) async {
    if (tint == state.nightTint) return;
    state = state.copyWith(nightTint: tint);
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(kAodNightTintPrefsKey, tint.name);
      } catch (_) {}
    }
  }

  Future<void> toggleMetricTile(AodMetricTile tile, {bool persist = true}) async {
    final next = Set<AodMetricTile>.from(state.enabledTiles);
    if (!next.remove(tile)) {
      next.add(tile);
    }
    final frozen = Set<AodMetricTile>.unmodifiable(next);
    state = state.copyWith(enabledTiles: frozen);
    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(
          kAodEnabledTilesPrefsKey,
          frozen.map((t) => t.name).toList(growable: false),
        );
      } catch (_) {}
    }
  }

  void updateEligibility({
    required bool isLandscape,
    required bool isDashboardTab,
    required bool isServerOnline,
  }) {
    final eligible = isLandscape && isDashboardTab && isServerOnline;
    if (eligible == state.isEligible) return;

    state = state.copyWith(isEligible: eligible);
    if (eligible && state.enabled) {
      if (!state.isActive && _inactivityTimer == null) {
        _armInactivityTimer();
      }
    } else {
      _exitAod();
    }
  }

  /// Called on any pointer/touch activity in the app shell or AOD overlay.
  void registerUserActivity() {
    if (!state.enabled || !state.isEligible) {
      if (state.isActive) {
        _exitAod();
      }
      return;
    }

    if (state.isActive) {
      _exitAod();
    }
    _armInactivityTimer();
  }

  void onAppPaused() {
    if (state.isActive) {
      _exitAod();
    } else {
      _inactivityTimer?.cancel();
      _inactivityTimer = null;
    }
  }

  void onAppResumed() {
    if (state.enabled && state.isEligible && !state.isActive) {
      _armInactivityTimer();
    }
  }

  void _armInactivityTimer() {
    _inactivityTimer?.cancel();
    if (!state.enabled || !state.isEligible) return;
    _inactivityTimer = Timer(_effectiveTimeout, _enterAod);
  }

  Future<void> _enterAod() async {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    if (!mounted || !state.enabled || !state.isEligible || state.isActive) {
      return;
    }

    state = state.copyWith(isActive: true);
    if (applyPlatformBrightness) {
      await _dimBrightness(
        factor: state.dimFactor,
        minBrightness: aodMinBrightness,
      );
    }
  }

  Future<void> _exitAod() async {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    if (!state.isActive) return;

    if (mounted) {
      state = state.copyWith(isActive: false);
    }
    if (applyPlatformBrightness) {
      await _setBrightness(systemScreenBrightness);
    }
  }

  Future<void> _dimBrightness({
    required double factor,
    required double minBrightness,
  }) async {
    try {
      await _aodDeviceChannel.invokeMethod('dimScreenBrightness', {
        'factor': factor,
        'minBrightness': minBrightness,
      });
    } catch (_) {}
  }

  Future<void> _setBrightness(double value) async {
    try {
      await _aodDeviceChannel.invokeMethod('setScreenBrightness', {
        'brightness': value,
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    if (state.isActive && applyPlatformBrightness) {
      _setBrightness(systemScreenBrightness);
    }
    super.dispose();
  }
}
