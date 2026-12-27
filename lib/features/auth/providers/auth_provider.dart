import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/rpc_error_utils.dart';
import '../../../core/network/truenas_rpc_client.dart';
import '../../../core/network/truenas_tls_factory.dart';
import '../../../core/services/wake_on_lan_service.dart';
import '../models/server_profile.dart';

/// Shared `SharedPreferences` key for the active server profile ID.
const String kActiveServerIdPrefKey = 'nas_dash_active_server_id';

/// Shared `FlutterSecureStorage` key for the JSON-encoded server profiles list.
const String kServerProfilesStorageKey = 'nas_dash_server_profiles_v1';

/// Categorized result codes returned by [AuthNotifier.testConnection].
enum ConnectionTestErrorCode {
  none,
  insecureUrl,
  certMismatch,
  tlsHandshake,
  authFailed,
  networkUnreachable,
  timeout,
  rpcError,
  unknown,
}

/// Structured result of testing a TrueNAS SCALE WebSocket connection.
@immutable
class ConnectionTestResult {
  final bool ok;
  final ConnectionTestErrorCode errorCode;
  final String? message;
  final String? serverVersion;
  final String? hostname;
  final String? observedCertSha256;
  final String? expectedCertSha256;

  const ConnectionTestResult({
    required this.ok,
    this.errorCode = ConnectionTestErrorCode.none,
    this.message,
    this.serverVersion,
    this.hostname,
    this.observedCertSha256,
    this.expectedCertSha256,
  });
}

final secureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return kSecureStorage;
});

final authStateProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<List<ServerProfile>>>((ref) {
  final secureStorage = ref.watch(secureStorageProvider);
  return AuthNotifier(secureStorage, ref);
});

/// Alias for [authStateProvider] so callers using either name share the exact
/// same provider instance.
final authProvider = authStateProvider;

final activeServerIdProvider = StateProvider<String?>((ref) => null);

final activeRouteProvider = StateProvider<ActiveRoute>((ref) => ActiveRoute.lan);

final activeServerProvider = Provider<ServerProfile?>((ref) {
  final servers = ref.watch(authStateProvider).value ?? [];
  if (servers.isEmpty) return null;
  final activeId = ref.watch(activeServerIdProvider);
  if (activeId != null) {
    return servers.firstWhere(
      (s) => s.id == activeId,
      orElse: () => servers.first,
    );
  }
  return servers.first;
});

class AuthNotifier extends StateNotifier<AsyncValue<List<ServerProfile>>> {
  final FlutterSecureStorage _secureStorage;
  final Ref _ref;

  AuthNotifier(this._secureStorage, this._ref)
      : super(const AsyncValue.loading()) {
    loadProfiles();
  }

  Future<void> loadProfiles() async {
    try {
      final raw = await _secureStorage
          .read(key: kServerProfilesStorageKey)
          .timeout(const Duration(seconds: 4), onTimeout: () => null);
      if (!mounted) return;

      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> decoded = json.decode(raw) as List<dynamic>;
        final profiles = decoded
            .whereType<Map>()
            .map((m) => ServerProfile.fromMap(Map<String, dynamic>.from(m)))
            .toList();
        state = AsyncValue.data(profiles);

        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        final savedId = prefs.getString(kActiveServerIdPrefKey);
        ServerProfile? selected;
        if (savedId != null) {
          for (final p in profiles) {
            if (p.id == savedId) {
              selected = p;
              break;
            }
          }
        }
        if (selected == null && profiles.isNotEmpty) {
          selected = profiles.first;
          await prefs.setString(kActiveServerIdPrefKey, selected.id);
        }
        if (!mounted) return;
        if (selected != null) {
          _ref.read(activeServerIdProvider.notifier).state = selected.id;
          _ref.read(activeRouteProvider.notifier).state = selected.activeRoute;
        }
      } else {
        // No pre-seeded profile: user must go through Onboarding.
        state = const AsyncValue.data([]);
      }
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> setActiveServer(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActiveServerIdPrefKey, id);
    if (!mounted) return;
    _ref.read(activeServerIdProvider.notifier).state = id;

    final profiles = state.value ?? [];
    for (final p in profiles) {
      if (p.id == id) {
        _ref.read(activeRouteProvider.notifier).state = p.activeRoute;
        break;
      }
    }
  }

  /// Tests connectivity and authentication over `wss://<host>[:port]/api/current`
  /// using a one-shot [TruenasRpcClient], returning structured diagnostics and
  /// the observed TLS certificate SHA-256 fingerprint.
  Future<ConnectionTestResult> testConnection(
    ServerProfile profile, {
    ActiveRoute? route,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final targetRoute = route ?? profile.activeRoute;
    final rawHost = profile.hostForRoute(targetRoute);
    if (rawHost.isEmpty) {
      return const ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.networkUnreachable,
        message: 'Server host is empty.',
      );
    }

    String? observedFingerprint;
    TlsCertMismatchException? mismatch;

    try {
      final info = await TruenasRpcClient.withOneShot<dynamic>(
        profile,
        targetRoute,
        (client) => client.invoke(
          TruenasRpcMethods.systemInfo,
          timeout: timeout,
        ),
        timeout: timeout,
        onCertObserved: (fp) => observedFingerprint = fp,
        onCertMismatch: (err) => mismatch = err,
      );

      String? version;
      String? hostname;
      if (info is Map) {
        version = info['version']?.toString();
        hostname = info['hostname']?.toString();
      }

      return ConnectionTestResult(
        ok: true,
        errorCode: ConnectionTestErrorCode.none,
        message: version != null
            ? 'Connected to TrueNAS $version'
            : 'Connected to TrueNAS',
        serverVersion: version,
        hostname: hostname,
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    } on TlsCertMismatchException catch (e) {
      return ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.certMismatch,
        message: formatRpcError(e),
        observedCertSha256: e.actualSha256,
        expectedCertSha256: e.expectedSha256,
      );
    } on TimeoutException catch (e) {
      return ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.timeout,
        message: formatRpcError(e),
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    } on HandshakeException catch (e) {
      if (mismatch != null) {
        return ConnectionTestResult(
          ok: false,
          errorCode: ConnectionTestErrorCode.certMismatch,
          message: formatRpcError(mismatch!),
          observedCertSha256: mismatch!.actualSha256,
          expectedCertSha256: mismatch!.expectedSha256,
        );
      }
      return ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.tlsHandshake,
        message: formatRpcError(e),
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    } on SocketException catch (e) {
      return ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.networkUnreachable,
        message: formatRpcError(e),
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    } on TruenasRpcException catch (e) {
      return ConnectionTestResult(
        ok: false,
        errorCode: e.isAuthError
            ? ConnectionTestErrorCode.authFailed
            : ConnectionTestErrorCode.rpcError,
        message: formatRpcError(e),
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    } catch (e) {
      if (mismatch != null) {
        return ConnectionTestResult(
          ok: false,
          errorCode: ConnectionTestErrorCode.certMismatch,
          message: formatRpcError(mismatch!),
          observedCertSha256: mismatch!.actualSha256,
          expectedCertSha256: mismatch!.expectedSha256,
        );
      }
      return ConnectionTestResult(
        ok: false,
        errorCode: ConnectionTestErrorCode.unknown,
        message: formatRpcError(e),
        observedCertSha256: observedFingerprint,
        expectedCertSha256: profile.pinnedCertSha256,
      );
    }
  }

  Future<void> _saveProfiles(List<ServerProfile> profiles) async {
    final raw = json.encode(profiles.map((p) => p.toMap()).toList());
    await _secureStorage.write(key: kServerProfilesStorageKey, value: raw);
  }

  Future<void> saveProfile(ServerProfile profile) async {
    final current = state.value ?? [];
    final index = current.indexWhere((p) => p.id == profile.id);
    List<ServerProfile> updated;
    if (index >= 0) {
      updated = List.from(current)..[index] = profile;
    } else {
      updated = [...current, profile];
    }
    state = AsyncValue.data(updated);
    await _saveProfiles(updated);
    await setActiveServer(profile.id);
  }

  /// Updates (or clears when [sha256] is null/empty) the TOFU pinned TLS
  /// certificate SHA-256 fingerprint for [serverId].
  Future<void> updateProfilePin(String serverId, String? sha256) async {
    final current = state.value ?? [];
    final idx = current.indexWhere((p) => p.id == serverId);
    if (idx < 0) return;

    final normalized = (sha256 != null && sha256.trim().isNotEmpty)
        ? TruenasTlsFactory.normalizeFingerprint(sha256)
        : null;

    final updated = List<ServerProfile>.from(current)
      ..[idx] = normalized == null
          ? current[idx].copyWith(clearPinnedCert: true)
          : current[idx].copyWith(pinnedCertSha256: normalized);

    state = AsyncValue.data(updated);
    await _saveProfiles(updated);
  }

  Future<void> deleteProfile(String id) async {
    final current = state.value ?? [];
    final updated = current.where((p) => p.id != id).toList();
    state = AsyncValue.data(updated);
    await _saveProfiles(updated);
    if (!mounted) return;
    if (updated.isNotEmpty) {
      await setActiveServer(updated.first.id);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(kActiveServerIdPrefKey);
      if (!mounted) return;
      _ref.read(activeServerIdProvider.notifier).state = null;
      _ref.read(activeRouteProvider.notifier).state = ActiveRoute.lan;
    }
  }

  Future<void> toggleRoute(String profileId, ActiveRoute newRoute) async {
    final current = state.value ?? [];
    final updated = current.map((p) {
      if (p.id == profileId) {
        return p.copyWith(activeRoute: newRoute);
      }
      return p;
    }).toList();
    state = AsyncValue.data(updated);
    if (_ref.read(activeServerIdProvider) == profileId) {
      _ref.read(activeRouteProvider.notifier).state = newRoute;
    }
    await _saveProfiles(updated);
  }

  /// Auto-saves a discovered NIC MAC address only when the profile does not
  /// already have a user-configured WoL MAC address.
  Future<void> updateWolMacIfEmpty(String profileId, String macAddress) async {
    final normalized = WakeOnLanService.normalizeMac(macAddress);
    if (normalized == null) return;
    final current = state.value ?? [];
    final idx = current.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    final target = current[idx];
    if (target.hasWolMac) return;

    final updated = List<ServerProfile>.from(current)
      ..[idx] = target.copyWith(wolMacAddress: normalized);
    state = AsyncValue.data(updated);
    await _saveProfiles(updated);
  }

  /// Probes LAN (`primaryHost`) first, then VPN (`secondaryHost`) if configured
  /// and [ServerProfile.useSecondaryAsFallback] is enabled.
  /// Returns the reachable [ActiveRoute], or `null` if unreachable.
  Future<ActiveRoute?> probeServerRoutes(
    ServerProfile profile, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final lanOk =
        await _pingProfileHost(profile, ActiveRoute.lan, timeout: timeout);
    if (lanOk) return ActiveRoute.lan;

    if (profile.useSecondaryAsFallback && profile.hasSecondaryHost) {
      final vpnOk =
          await _pingProfileHost(profile, ActiveRoute.vpn, timeout: timeout);
      if (vpnOk) return ActiveRoute.vpn;
    }
    return null;
  }

  Future<bool> _pingProfileHost(
    ServerProfile profile,
    ActiveRoute route, {
    required Duration timeout,
  }) async {
    try {
      final res = await TruenasRpcClient.withOneShot<dynamic>(
        profile,
        route,
        (client) => client.invoke(
          TruenasRpcMethods.corePing,
          timeout: timeout,
        ),
        timeout: timeout,
      );
      return res == 'pong' || res == true || res != null;
    } catch (_) {
      return false;
    }
  }
}
