import 'dart:async';
import 'dart:io';
import 'truenas_rpc_client.dart';
import 'truenas_tls_factory.dart';

/// Converts low-level network, TLS, timeout, and JSON-RPC exceptions into
/// concise, user-friendly English messages.
String formatRpcError(Object error) {
  if (error is TlsCertMismatchException) {
    return 'TLS certificate changed for ${error.host}. '
        'Verify the server fingerprint before reconnecting.';
  }

  if (error is TruenasRpcException) {
    final reason = error.reason?.trim();
    if (reason != null && reason.isNotEmpty) {
      return reason;
    }
    if (error.code == -32601) {
      return 'This TrueNAS version does not support the requested operation.';
    }
    final msg = error.message.trim();
    if (msg.isNotEmpty) {
      return msg;
    }
    return 'TrueNAS returned an RPC error.';
  }

  if (error is TimeoutException) {
    return 'Connection timed out. Verify the server is powered on and reachable.';
  }

  if (error is HandshakeException) {
    return 'TLS handshake failed. Check the server certificate or enable '
        'self-signed certificates in server settings.';
  }

  if (error is WebSocketException) {
    final msg = error.message.trim();
    return msg.isNotEmpty
        ? 'WebSocket error: $msg'
        : 'Unable to establish encrypted WebSocket connection.';
  }

  if (error is SocketException) {
    final lower = error.message.toLowerCase();
    final osCode = error.osError?.errorCode;
    if (lower.contains('refused') || osCode == 111 || osCode == 61) {
      return 'Connection refused by the server.';
    }
    if (lower.contains('failed host lookup') ||
        lower.contains('no address associated')) {
      return 'Unable to resolve server hostname.';
    }
    if (lower.contains('network is unreachable') ||
        lower.contains('no route to host') ||
        osCode == 101 ||
        osCode == 113) {
      return 'Network unreachable. Check your LAN or VPN connection.';
    }
    if (lower.contains('timed out') || osCode == 110) {
      return 'Connection timed out.';
    }
    final msg = error.message.trim();
    return msg.isNotEmpty
        ? 'Network error: $msg'
        : 'Unable to reach the TrueNAS server.';
  }

  if (error is FormatException) {
    return 'Received an unexpected response format from TrueNAS.';
  }

  final raw = error.toString().trim();
  if (raw.startsWith('Exception: ')) {
    return raw.substring('Exception: '.length);
  }
  return raw.isNotEmpty ? raw : 'An unexpected connection error occurred.';
}
