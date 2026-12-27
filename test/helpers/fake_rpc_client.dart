import 'dart:async';
import 'package:nasdash/core/network/truenas_rpc_client.dart';
import 'package:nasdash/core/network/truenas_tls_factory.dart';
import 'package:nasdash/features/auth/models/server_profile.dart';

class RecordedRpcCall {
  final String method;
  final List<dynamic> params;

  const RecordedRpcCall(this.method, this.params);
}

/// Lightweight in-memory fake implementing [TruenasRpcClient] for unit and
/// widget tests (zero real sockets or network traffic).
class FakeTruenasRpcClient implements TruenasRpcClient {
  final List<RecordedRpcCall> calls = [];
  final Map<String, StreamController<Map<String, dynamic>>> _subscriptions = {};
  final StreamController<RpcSocketState> _stateController =
      StreamController<RpcSocketState>.broadcast();

  Future<dynamic> Function(String method, List<dynamic> params)? onCall;

  @override
  final ServerProfile profile;

  @override
  final ActiveRoute route;

  FakeTruenasRpcClient({
    ServerProfile? profile,
    this.route = ActiveRoute.lan,
    this.onCall,
  }) : profile = profile ??
            ServerProfile(
              id: 'test-srv',
              name: 'Test NAS',
              primaryHost: 'https://192.168.1.11',
              authType: AuthType.apiKey,
              apiKey: 'test-key',
            );

  @override
  RpcSocketState get socketState => RpcSocketState.connected;

  @override
  Stream<RpcSocketState> get socketStateStream => _stateController.stream;

  @override
  String? get lastObservedCertFingerprint => null;

  @override
  TlsCertMismatchException? get lastCertMismatch => null;

  @override
  Future<void> connect({Duration timeout = const Duration(seconds: 10)}) async {}

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeoutOverride,
  ]) async {
    calls.add(RecordedRpcCall(method, params));
    if (onCall != null) {
      return onCall!(method, params);
    }
    return <dynamic>[];
  }

  @override
  Future<dynamic> invoke(
    String method, {
    List<dynamic> params = const [],
    Duration timeout = const Duration(seconds: 20),
    String? coalesceKey,
  }) {
    return call(method, params, timeout);
  }

  @override
  Stream<Map<String, dynamic>> subscribe(String name) {
    final controller = _subscriptions.putIfAbsent(
      name,
      () => StreamController<Map<String, dynamic>>.broadcast(),
    );
    return controller.stream;
  }

  /// Emits a synthetic `collection_update` payload to listeners subscribed to
  /// [collection].
  void emitEvent(String collection, Map<String, dynamic> event) {
    final controller = _subscriptions[collection];
    if (controller != null && !controller.isClosed) {
      controller.add(event);
    }
  }

  @override
  void setPaused(bool paused) {}

  @override
  void dispose() {
    for (final c in _subscriptions.values) {
      if (!c.isClosed) c.close();
    }
    _subscriptions.clear();
    if (!_stateController.isClosed) _stateController.close();
  }
}
