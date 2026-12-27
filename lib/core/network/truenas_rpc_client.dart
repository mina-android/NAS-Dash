import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/models/server_profile.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../constants/api_endpoints.dart';
import 'truenas_tls_factory.dart';

/// Exception thrown for JSON-RPC 2.0 protocol, authentication, or transport
/// failures on the TrueNAS WebSocket client.
class TruenasRpcException implements Exception {
  final int? code;
  final String message;
  final String? reason;
  final dynamic data;

  const TruenasRpcException({
    this.code,
    required this.message,
    this.reason,
    this.data,
  });

  factory TruenasRpcException.fromRpcError(dynamic errorObj) {
    if (errorObj is Map) {
      final map = Map<String, dynamic>.from(errorObj);
      final code = (map['code'] as num?)?.toInt();
      final message = map['message']?.toString() ?? 'Unknown RPC error';
      final data = map['data'];
      String? reason;
      if (data is Map && data['reason'] != null) {
        reason = data['reason'].toString();
      }
      return TruenasRpcException(
        code: code,
        message: message,
        reason: reason,
        data: data,
      );
    }
    return TruenasRpcException(message: errorObj?.toString() ?? 'RPC error');
  }

  bool get isAuthError =>
      code == -32001 ||
      code == 401 ||
      code == 403 ||
      message.toLowerCase().contains('not authenticated') ||
      message.toLowerCase().contains('authentication failed') ||
      (reason?.toLowerCase().contains('not authenticated') ?? false);

  @override
  String toString() {
    final codePrefix = code != null ? '[$code] ' : '';
    final detail = (reason != null && reason!.trim().isNotEmpty)
        ? ' (${reason!.trim()})'
        : '';
    return 'TruenasRpcException: $codePrefix$message$detail';
  }
}

/// Connection lifecycle states for [TruenasRpcClient].
enum RpcSocketState {
  disconnected,
  connecting,
  authenticating,
  connected,
  paused,
  error,
}

class _SubscriptionEntry {
  final String name;
  final StreamController<Map<String, dynamic>> controller;
  dynamic remoteId;

  _SubscriptionEntry({
    required this.name,
    required this.controller,
  });
}

/// Shared TrueNAS SCALE 25.10.8 JSON-RPC 2.0 client over encrypted WebSocket
/// (`wss://<host>[:port]/api/current`).
class TruenasRpcClient {
  static const List<Duration> _backoffSchedule = [
    Duration(seconds: 3),
    Duration(seconds: 6),
    Duration(seconds: 12),
    Duration(seconds: 30),
    Duration(seconds: 60),
    Duration(minutes: 5),
  ];

  final ServerProfile profile;
  final ActiveRoute route;
  final void Function(String fingerprint)? _onCertObserved;
  final void Function(TlsCertMismatchException error)? _onCertMismatch;
  final bool _autoReconnect;

  final Random _random = Random();
  final StreamController<RpcSocketState> _stateController =
      StreamController<RpcSocketState>.broadcast();
  final Map<int, Completer<dynamic>> _pending = {};
  final Map<String, Future<dynamic>> _inflightCoalesced = {};
  final Map<String, _SubscriptionEntry> _subscriptions = {};

  RpcSocketState _socketState = RpcSocketState.disconnected;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _reconnectTimer;
  Future<void>? _connectFuture;

  int _nextId = 1;
  int _reconnectAttempt = 0;
  bool _paused = false;
  bool _disposed = false;
  bool _authFailed = false;

  String? _lastObservedCertFingerprint;
  TlsCertMismatchException? _lastCertMismatch;

  TruenasRpcClient(
    this.profile,
    this.route, {
    this._onCertObserved,
    this._onCertMismatch,
    this._autoReconnect = true,
  });

  RpcSocketState get socketState => _socketState;
  Stream<RpcSocketState> get socketStateStream => _stateController.stream;
  String? get lastObservedCertFingerprint => _lastObservedCertFingerprint;
  TlsCertMismatchException? get lastCertMismatch => _lastCertMismatch;

  void _setState(RpcSocketState next) {
    if (_socketState == next || _disposed) return;
    _socketState = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  /// Opens the encrypted WebSocket connection and authenticates via JSON-RPC.
  /// Idempotent and single-flight: concurrent calls await the same future.
  Future<void> connect({Duration timeout = const Duration(seconds: 10)}) {
    if (_disposed) {
      return Future.error(
        const TruenasRpcException(message: 'RPC client has been disposed.'),
      );
    }
    if (_paused) {
      return Future.error(
        const TruenasRpcException(message: 'RPC client is paused.'),
      );
    }
    if (_socketState == RpcSocketState.connected &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      return Future.value();
    }
    if (_connectFuture != null) {
      return _connectFuture!;
    }

    final future = _doConnect(timeout: timeout);
    _connectFuture = future;
    future.whenComplete(() {
      if (identical(_connectFuture, future)) {
        _connectFuture = null;
      }
    });
    return future;
  }

  Future<void> _doConnect({required Duration timeout}) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _lastCertMismatch = null;
    _authFailed = false;

    _setState(RpcSocketState.connecting);

    final wsUrl = profile.wsUrlForRoute(route);
    final allowedHost = profile.hostNameForRoute(route);

    WebSocket? ws;
    try {
      final httpClient = TruenasTlsFactory.createHttpClient(
        allowedHost: allowedHost,
        allowSelfSigned: profile.allowSelfSigned,
        pinnedCertSha256: profile.pinnedCertSha256,
        onCertObserved: (fp) {
          _lastObservedCertFingerprint = fp;
          _onCertObserved?.call(fp);
        },
        onCertMismatch: (err) {
          _lastCertMismatch = err;
          _onCertMismatch?.call(err);
        },
      );

      try {
        ws = await WebSocket.connect(
          wsUrl,
          customClient: httpClient,
        ).timeout(timeout);
      } finally {
        // Close the temporary HttpClient used for the upgrade handshake once
        // the WebSocket upgrade settles (wait does not kill the upgraded socket).
        if (ws == null) {
          httpClient.close(force: true);
        }
      }

      if (_disposed || _paused) {
        await ws.close();
        return;
      }

      ws.pingInterval = const Duration(seconds: 30);
      _socket = ws;

      _socketSub = ws.listen(
        _handleMessage,
        onError: (Object error) => _handleDisconnect(error),
        onDone: () => _handleDisconnect(null),
        cancelOnError: false,
      );

      _setState(RpcSocketState.authenticating);
      await _authenticate(timeout: timeout);

      if (_disposed || _paused) {
        await _closeSocketSilently();
        return;
      }

      _reconnectAttempt = 0;
      _setState(RpcSocketState.connected);

      await _resubscribeAll();
    } catch (e) {
      await _closeSocketSilently();

      // Surface TlsCertMismatchException directly if the TLS callback flagged one.
      final effectiveError = _lastCertMismatch ?? e;
      if (effectiveError is TruenasRpcException && effectiveError.isAuthError) {
        _authFailed = true;
      }

      if (_disposed) {
        throw effectiveError;
      }
      if (_paused) {
        _setState(RpcSocketState.paused);
        return;
      }

      _setState(RpcSocketState.error);
      if (_autoReconnect && _lastCertMismatch == null && !_authFailed) {
        _scheduleReconnect();
      }
      throw effectiveError;
    }
  }

  Future<void> _authenticate({required Duration timeout}) async {
    final hasApiKey = profile.apiKey?.trim().isNotEmpty == true;
    final hasCreds = profile.username?.trim().isNotEmpty == true &&
        profile.password?.isNotEmpty == true;

    if (profile.authType == AuthType.apiKey && hasApiKey) {
      try {
        final res = await _sendRaw(
          TruenasRpcMethods.authLoginWithApiKey,
          [profile.apiKey!.trim()],
          timeout: timeout,
        );
        if (res == true) return;
      } catch (e) {
        // Allow a single fallback to username/password per socket if configured.
        if (!hasCreds) {
          throw TruenasRpcException(
            code: -32001,
            message: 'API key authentication failed.',
            reason: e is TruenasRpcException ? e.reason ?? e.message : null,
          );
        }
      }

      if (hasCreds) {
        final fallback = await _sendRaw(
          TruenasRpcMethods.authLogin,
          [profile.username!.trim(), profile.password!],
          timeout: timeout,
        );
        if (fallback == true) return;
      }

      throw const TruenasRpcException(
        code: -32001,
        message: 'Authentication failed: invalid API key or credentials.',
      );
    }

    if (hasCreds) {
      final res = await _sendRaw(
        TruenasRpcMethods.authLogin,
        [profile.username!.trim(), profile.password!],
        timeout: timeout,
      );
      if (res == true) return;
      throw const TruenasRpcException(
        code: -32001,
        message: 'Authentication failed: invalid username or password.',
      );
    }

    throw const TruenasRpcException(
      code: -32001,
      message: 'No API key or login credentials configured.',
    );
  }

  /// Sends a JSON-RPC 2.0 request and awaits its result.
  ///
  /// When [coalesceKey] is supplied and an identical request is already in
  /// flight, the existing future is returned instead of issuing a duplicate call.
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeoutOverride,
    // Named parameter signature handled via optional named args below.
  ]) =>
      _callInternal(
        method,
        params,
        timeout: timeoutOverride ?? const Duration(seconds: 20),
      );

  /// Sends a JSON-RPC 2.0 request with named [timeout] and [coalesceKey] options.
  Future<dynamic> invoke(
    String method, {
    List<dynamic> params = const [],
    Duration timeout = const Duration(seconds: 20),
    String? coalesceKey,
  }) =>
      _callInternal(
        method,
        params,
        timeout: timeout,
        coalesceKey: coalesceKey,
      );

  Future<dynamic> _callInternal(
    String method,
    List<dynamic> params, {
    required Duration timeout,
    String? coalesceKey,
  }) {
    if (coalesceKey != null) {
      final existing = _inflightCoalesced[coalesceKey];
      if (existing != null) return existing;
    }

    final future = () async {
      if (_disposed) {
        throw const TruenasRpcException(
          message: 'RPC client has been disposed.',
        );
      }
      if (_socketState != RpcSocketState.connected) {
        await connect(timeout: timeout < const Duration(seconds: 10) ? timeout : const Duration(seconds: 10));
      }
      return _sendRaw(method, params, timeout: timeout);
    }();

    if (coalesceKey != null) {
      _inflightCoalesced[coalesceKey] = future;
      future.whenComplete(() => _inflightCoalesced.remove(coalesceKey));
    }

    return future;
  }

  Future<dynamic> _sendRaw(
    String method,
    List<dynamic> params, {
    required Duration timeout,
  }) {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) {
      return Future.error(
        const TruenasRpcException(message: 'WebSocket is not connected.'),
      );
    }

    final id = _nextId++;
    final completer = Completer<dynamic>();
    _pending[id] = completer;

    try {
      final payload = jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      });
      socket.add(payload);
    } catch (e) {
      _pending.remove(id);
      return Future.error(
        TruenasRpcException(message: 'Failed to send RPC request: $e'),
      );
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException(
          'RPC call "$method" timed out after ${timeout.inSeconds}s.',
          timeout,
        );
      },
    );
  }

  /// Subscribes to a TrueNAS collection stream via `core.subscribe`.
  ///
  /// Multiple listeners share a single upstream subscription and are
  /// automatically re-subscribed after reconnects. Cancelling the last listener
  /// sends `core.unsubscribe`.
  Stream<Map<String, dynamic>> subscribe(String name) {
    final existing = _subscriptions[name];
    if (existing != null) {
      return existing.controller.stream;
    }

    late final _SubscriptionEntry entry;
    final controller = StreamController<Map<String, dynamic>>.broadcast(
      onListen: () {
        if (_disposed) return;
        if (_socketState == RpcSocketState.connected) {
          unawaited(_sendSubscribe(entry));
        } else if (!_paused && _lastCertMismatch == null && !_authFailed) {
          unawaited(connect().catchError((Object _) {}));
        }
      },
      onCancel: () {
        _subscriptions.remove(name);
        if (!_disposed &&
            entry.remoteId != null &&
            _socketState == RpcSocketState.connected) {
          unawaited(
            _sendRaw(
              TruenasRpcMethods.coreUnsubscribe,
              [entry.remoteId],
              timeout: const Duration(seconds: 5),
            ).catchError((Object _) => null),
          );
        }
        entry.remoteId = null;
        if (!entry.controller.isClosed) {
          unawaited(entry.controller.close());
        }
      },
    );

    entry = _SubscriptionEntry(name: name, controller: controller);
    _subscriptions[name] = entry;
    return controller.stream;
  }

  Future<void> _sendSubscribe(_SubscriptionEntry entry) async {
    if (_disposed || _socketState != RpcSocketState.connected) return;
    if (entry.remoteId != null) return;
    try {
      final subId = await _sendRaw(
        TruenasRpcMethods.coreSubscribe,
        [entry.name],
        timeout: const Duration(seconds: 10),
      );
      if (!_disposed && _subscriptions.containsKey(entry.name)) {
        entry.remoteId = subId;
      } else if (subId != null && _socketState == RpcSocketState.connected) {
        unawaited(
          _sendRaw(
            TruenasRpcMethods.coreUnsubscribe,
            [subId],
            timeout: const Duration(seconds: 5),
          ).catchError((Object _) => null),
        );
      }
    } catch (e) {
      debugPrint('TruenasRpcClient: subscribe(${entry.name}) failed: $e');
    }
  }

  Future<void> _resubscribeAll() async {
    final entries = _subscriptions.values.toList(growable: false);
    for (final entry in entries) {
      entry.remoteId = null;
      if (entry.controller.hasListener) {
        await _sendSubscribe(entry);
      }
    }
  }

  void _handleMessage(dynamic raw) {
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);

      // Response to a pending request.
      if (map.containsKey('id') && map['id'] != null) {
        final rawId = map['id'];
        final id = rawId is int ? rawId : int.tryParse(rawId.toString());
        if (id != null) {
          final completer = _pending.remove(id);
          if (completer != null && !completer.isCompleted) {
            if (map.containsKey('error') && map['error'] != null) {
              completer.completeError(
                TruenasRpcException.fromRpcError(map['error']),
              );
            } else {
              completer.complete(map['result']);
            }
          }
          return;
        }
      }

      // Subscription event notification.
      final method = map['method']?.toString();
      if (method == 'collection_update' ||
          method == 'changed' ||
          method == 'subscription.changed' ||
          method == 'core.subscribe') {
        final params = map['params'];
        if (params is Map) {
          final event = Map<String, dynamic>.from(params);
          final collection = event['collection']?.toString();
          if (collection == null || collection.isEmpty) return;

          _dispatchEvent(collection, event);
        }
      }
    } catch (e) {
      debugPrint('TruenasRpcClient: failed to decode incoming frame: $e');
    }
  }

  void _dispatchEvent(String collection, Map<String, dynamic> event) {
    final exact = _subscriptions[collection];
    if (exact != null && !exact.controller.isClosed) {
      exact.controller.add(event);
      return;
    }

    // Handle older servers that emit short collection names like "alert"
    // for an "alert.list" subscription.
    if (collection == 'alert') {
      final alertEntry = _subscriptions[TruenasRpcMethods.alertList];
      if (alertEntry != null && !alertEntry.controller.isClosed) {
        alertEntry.controller.add(event);
      }
    }
  }

  void _handleDisconnect(Object? error) {
    if (_disposed) return;

    _closeSocketSync();
    _failPending(
      TruenasRpcException(
        message: error != null
            ? 'WebSocket disconnected: $error'
            : 'WebSocket connection closed.',
      ),
    );

    if (_paused) {
      _setState(RpcSocketState.paused);
      return;
    }

    _setState(
      error != null ? RpcSocketState.error : RpcSocketState.disconnected,
    );

    if (_autoReconnect && _lastCertMismatch == null && !_authFailed) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed || _paused || !_autoReconnect) return;
    _reconnectTimer?.cancel();

    final index = min(_reconnectAttempt, _backoffSchedule.length - 1);
    final baseMs = _backoffSchedule[index].inMilliseconds;
    // Apply +/- 15% jitter to avoid synchronized reconnect bursts.
    final jitterFactor = 0.85 + (_random.nextDouble() * 0.30);
    final delay = Duration(milliseconds: (baseMs * jitterFactor).round());
    _reconnectAttempt++;

    _reconnectTimer = Timer(delay, () {
      if (_disposed || _paused) return;
      unawaited(connect().catchError((Object _) {}));
    });
  }

  void _failPending(Object error) {
    final pending = Map<int, Completer<dynamic>>.from(_pending);
    _pending.clear();
    for (final completer in pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  void _closeSocketSync() {
    final sub = _socketSub;
    _socketSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final ws = _socket;
    _socket = null;
    if (ws != null) {
      unawaited(ws.close().catchError((Object _) {}));
    }
    for (final entry in _subscriptions.values) {
      entry.remoteId = null;
    }
  }

  Future<void> _closeSocketSilently() async {
    final sub = _socketSub;
    _socketSub = null;
    if (sub != null) {
      await sub.cancel().catchError((Object _) {});
    }
    final ws = _socket;
    _socket = null;
    if (ws != null) {
      await ws.close().catchError((Object _) {});
    }
    for (final entry in _subscriptions.values) {
      entry.remoteId = null;
    }
  }

  /// Pauses the socket and cancels reconnect timers when backgrounded or offline.
  /// Passing `false` resumes and immediately reconnects if needed.
  void setPaused(bool paused) {
    if (_disposed || _paused == paused) return;
    _paused = paused;

    if (paused) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _closeSocketSync();
      _failPending(const TruenasRpcException(message: 'RPC client paused.'));
      _setState(RpcSocketState.paused);
    } else {
      _reconnectAttempt = 0;
      _authFailed = false;
      if (_lastCertMismatch == null) {
        unawaited(connect().catchError((Object _) {}));
      }
    }
  }

  /// Permanently shuts down the client, closing sockets, timers, and streams.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _closeSocketSync();
    _failPending(const TruenasRpcException(message: 'RPC client disposed.'));

    final entries = _subscriptions.values.toList(growable: false);
    _subscriptions.clear();
    for (final entry in entries) {
      if (!entry.controller.isClosed) {
        unawaited(entry.controller.close());
      }
    }

    if (!_stateController.isClosed) {
      unawaited(_stateController.close());
    }
  }

  /// Opens a short-lived one-shot WebSocket session (for route probes,
  /// connection tests, and WorkManager background workers), runs [action], and
  /// always disposes the socket afterwards.
  static Future<T> withOneShot<T>(
    ServerProfile profile,
    ActiveRoute route,
    Future<T> Function(TruenasRpcClient client) action, {
    Duration timeout = const Duration(seconds: 12),
    void Function(String fingerprint)? onCertObserved,
    void Function(TlsCertMismatchException error)? onCertMismatch,
  }) async {
    final client = TruenasRpcClient(
      profile,
      route,
      onCertObserved: onCertObserved,
      onCertMismatch: onCertMismatch,
      autoReconnect: false,
    );
    try {
      await client.connect(timeout: timeout);
      return await action(client).timeout(timeout);
    } finally {
      client.dispose();
    }
  }
}

/// Shared Riverpod provider exposing the active [TruenasRpcClient].
///
/// Selects only connection-target fields so benign metadata edits (such as
/// auto-discovered WoL MAC addresses or server display names) do NOT tear down
/// the live WebSocket session.
final truenasRpcClientProvider = Provider<TruenasRpcClient?>((ref) {
  final targetKey = ref.watch(
    activeServerProvider.select((s) => s?.connectionTargetKey),
  );
  final route = ref.watch(activeRouteProvider);

  if (targetKey == null) return null;
  final profile = ref.read(activeServerProvider);
  if (profile == null) return null;

  final client = TruenasRpcClient(profile, route);
  ref.onDispose(client.dispose);
  return client;
});
