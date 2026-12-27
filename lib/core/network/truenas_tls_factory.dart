import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Shared Android options for `flutter_secure_storage` v11.2+.
///
/// Uses the modern defaults (`RSA_ECB_OAEPwithSHA_256andMGF1Padding` +
/// `AES_GCM_NoPadding`); deprecated `encryptedSharedPreferences` is removed.
const AndroidOptions kSecureStorageAndroidOptions = AndroidOptions(
  resetOnError: true,
  migrateOnAlgorithmChange: true,
);

/// Shared [FlutterSecureStorage] instance used by both the main isolate and
/// WorkManager background isolates so they read/write the exact same store.
const FlutterSecureStorage kSecureStorage = FlutterSecureStorage(
  aOptions: kSecureStorageAndroidOptions,
);

/// Thrown when a server's TLS certificate SHA-256 fingerprint does not match
/// the user's pinned (TOFU) fingerprint.
class TlsCertMismatchException implements Exception {
  final String host;
  final String expectedSha256;
  final String actualSha256;

  const TlsCertMismatchException({
    required this.host,
    required this.expectedSha256,
    required this.actualSha256,
  });

  @override
  String toString() {
    return 'TLS certificate mismatch for $host '
        '(expected ${TruenasTlsFactory.formatFingerprint(expectedSha256)}, '
        'got ${TruenasTlsFactory.formatFingerprint(actualSha256)})';
  }
}

/// Centralized TLS client factory implementing scoped self-signed handling and
/// Trust-On-First-Use (TOFU) SHA-256 certificate pinning.
class TruenasTlsFactory {
  TruenasTlsFactory._();

  /// Strips colons, hyphens, and whitespace and returns lowercase hex.
  static String normalizeFingerprint(String fingerprint) {
    return fingerprint
        .replaceAll(':', '')
        .replaceAll('-', '')
        .replaceAll(' ', '')
        .trim()
        .toLowerCase();
  }

  /// Computes the lowercase 64-character hex SHA-256 digest of [cert.der].
  static String computeCertFingerprint(X509Certificate cert) {
    return sha256.convert(cert.der).toString().toLowerCase();
  }

  /// Formats a SHA-256 hex digest as uppercase colon-separated byte pairs
  /// (e.g. `AA:BB:CC:...`) for user display.
  static String formatFingerprint(String fingerprint) {
    final normalized = normalizeFingerprint(fingerprint).toUpperCase();
    if (normalized.isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = 0; i < normalized.length; i += 2) {
      if (i > 0) buffer.write(':');
      final end = (i + 2 <= normalized.length) ? i + 2 : normalized.length;
      buffer.write(normalized.substring(i, end));
    }
    return buffer.toString();
  }

  static String _normalizeHost(String host) {
    var trimmed = host.trim().toLowerCase();
    if (trimmed.startsWith('[') && trimmed.endsWith(']') && trimmed.length > 2) {
      trimmed = trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Creates an [HttpClient] whose `badCertificateCallback` is strictly scoped
  /// to [allowedHost] (case-insensitive) and enforces [pinnedCertSha256] when
  /// present.
  static HttpClient createHttpClient({
    required String allowedHost,
    required bool allowSelfSigned,
    String? pinnedCertSha256,
    void Function(String fingerprint)? onCertObserved,
    void Function(TlsCertMismatchException error)? onCertMismatch,
  }) {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);

    final targetHost = _normalizeHost(allowedHost);
    final normalizedPin =
        (pinnedCertSha256 != null && pinnedCertSha256.trim().isNotEmpty)
            ? normalizeFingerprint(pinnedCertSha256)
            : null;

    client.badCertificateCallback =
        (X509Certificate cert, String host, int port) {
      final certHost = _normalizeHost(host);
      // Never bypass certificate verification for unrelated hosts.
      if (targetHost.isEmpty || certHost != targetHost) {
        return false;
      }

      final observed = computeCertFingerprint(cert);
      onCertObserved?.call(observed);

      if (normalizedPin != null && observed != normalizedPin) {
        final mismatch = TlsCertMismatchException(
          host: certHost,
          expectedSha256: normalizedPin,
          actualSha256: observed,
        );
        onCertMismatch?.call(mismatch);
        return false;
      }

      if (!allowSelfSigned) {
        return false;
      }

      return true;
    };

    return client;
  }
}
