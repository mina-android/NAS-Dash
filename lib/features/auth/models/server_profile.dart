import 'dart:convert';
import '../../../core/constants/api_endpoints.dart';

enum AuthType {
  apiKey,
  credentials,
}

enum ActiveRoute {
  lan,
  vpn,
}

class ServerProfile {
  final String id;
  final String name;
  final String primaryHost; // LAN host, e.g. 192.168.1.11 or https://192.168.1.11
  final String? secondaryHost; // VPN host, e.g. 100.102.141.91
  final bool useSecondaryAsFallback;
  final AuthType authType;
  final String? username;
  final String? apiKey;
  final String? password;
  final bool allowSelfSigned;
  final String? pinnedCertSha256;
  final ActiveRoute activeRoute;
  final String? wolMacAddress;
  final String? wolBroadcastAddress;
  final int wolPort;

  ServerProfile({
    required this.id,
    required this.name,
    required this.primaryHost,
    this.secondaryHost,
    this.useSecondaryAsFallback = true,
    required this.authType,
    this.username,
    this.apiKey,
    this.password,
    this.allowSelfSigned = true,
    this.pinnedCertSha256,
    this.activeRoute = ActiveRoute.lan,
    this.wolMacAddress,
    this.wolBroadcastAddress,
    this.wolPort = 9,
  });

  bool get hasWolMac =>
      wolMacAddress != null && wolMacAddress!.trim().isNotEmpty;

  bool get hasSecondaryHost =>
      secondaryHost != null && secondaryHost!.trim().isNotEmpty;

  /// Returns `true` if [input] explicitly specifies an insecure `http://` or
  /// `ws://` scheme.
  static bool isInsecureHttp(String input) {
    final lower = input.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('ws://');
  }

  /// Normalizes any host or URL input into a strict `https://` base URL with
  /// no trailing slash.
  static String enforceHttps(String raw) {
    var host = raw.trim();
    if (host.isEmpty) return '';

    final lower = host.toLowerCase();
    if (lower.startsWith('http://')) {
      host = 'https://${host.substring(7)}';
    } else if (lower.startsWith('ws://')) {
      host = 'https://${host.substring(5)}';
    } else if (lower.startsWith('wss://')) {
      host = 'https://${host.substring(6)}';
    } else if (!lower.startsWith('https://')) {
      host = 'https://$host';
    }

    while (host.endsWith('/')) {
      host = host.substring(0, host.length - 1);
    }
    return host;
  }

  String hostForRoute(ActiveRoute route) {
    if (route == ActiveRoute.vpn && hasSecondaryHost) {
      return secondaryHost!.trim();
    }
    return primaryHost.trim();
  }

  String get currentHost => hostForRoute(activeRoute);

  /// Strict `https://` base URL for [route] (never `http://`).
  String httpUrlForRoute(ActiveRoute route) => enforceHttps(hostForRoute(route));

  /// Strict `https://` base URL for the active route (used for web portal URL
  /// rewriting and display).
  String get normalizedHttpUrl => httpUrlForRoute(activeRoute);

  /// Strict `wss://<host>[:port]/api/current` URL for [route].
  String wsUrlForRoute(ActiveRoute route) {
    final httpsUrl = httpUrlForRoute(route);
    final uri = Uri.tryParse(httpsUrl);
    if (uri != null && uri.host.isNotEmpty) {
      final formattedHost = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
      final portPart = uri.hasPort ? ':${uri.port}' : '';
      return 'wss://$formattedHost$portPart${TruenasRpcMethods.wsApiPath}';
    }
    final stripped = httpsUrl.startsWith('https://')
        ? httpsUrl.substring(8)
        : httpsUrl;
    return 'wss://$stripped${TruenasRpcMethods.wsApiPath}';
  }

  /// Strict `wss://<host>[:port]/api/current` URL for the active route.
  String get normalizedWsUrl => wsUrlForRoute(activeRoute);

  /// Returns just the hostname/IP for TLS `badCertificateCallback` scoping.
  String hostNameForRoute(ActiveRoute route) {
    final uri = Uri.tryParse(httpUrlForRoute(route));
    if (uri != null && uri.host.isNotEmpty) {
      return uri.host;
    }
    return hostForRoute(route)
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^wss?://', caseSensitive: false), '')
        .split('/')
        .first
        .split(':')
        .first;
  }

  /// Compares only connection-target fields (ignoring display name, WoL fields,
  /// and active route) so benign metadata updates do not tear down sockets or
  /// connection state machines.
  bool sameConnectionTarget(ServerProfile other) {
    return id == other.id &&
        primaryHost == other.primaryHost &&
        secondaryHost == other.secondaryHost &&
        useSecondaryAsFallback == other.useSecondaryAsFallback &&
        authType == other.authType &&
        apiKey == other.apiKey &&
        username == other.username &&
        password == other.password &&
        allowSelfSigned == other.allowSelfSigned &&
        pinnedCertSha256 == other.pinnedCertSha256;
  }

  /// Record key suitable for Riverpod `.select(...)` on connection target only.
  Object get connectionTargetKey => (
        id,
        primaryHost,
        secondaryHost,
        useSecondaryAsFallback,
        authType,
        apiKey,
        username,
        password,
        allowSelfSigned,
        pinnedCertSha256,
      );

  ServerProfile copyWith({
    String? id,
    String? name,
    String? primaryHost,
    String? secondaryHost,
    bool clearSecondaryHost = false,
    bool? useSecondaryAsFallback,
    AuthType? authType,
    String? username,
    String? apiKey,
    String? password,
    bool? allowSelfSigned,
    String? pinnedCertSha256,
    bool clearPinnedCert = false,
    ActiveRoute? activeRoute,
    String? wolMacAddress,
    String? wolBroadcastAddress,
    int? wolPort,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      primaryHost: primaryHost ?? this.primaryHost,
      secondaryHost:
          clearSecondaryHost ? null : (secondaryHost ?? this.secondaryHost),
      useSecondaryAsFallback:
          useSecondaryAsFallback ?? this.useSecondaryAsFallback,
      authType: authType ?? this.authType,
      username: username ?? this.username,
      apiKey: apiKey ?? this.apiKey,
      password: password ?? this.password,
      allowSelfSigned: allowSelfSigned ?? this.allowSelfSigned,
      pinnedCertSha256: clearPinnedCert
          ? null
          : (pinnedCertSha256 ?? this.pinnedCertSha256),
      activeRoute: activeRoute ?? this.activeRoute,
      wolMacAddress: wolMacAddress ?? this.wolMacAddress,
      wolBroadcastAddress: wolBroadcastAddress ?? this.wolBroadcastAddress,
      wolPort: wolPort ?? this.wolPort,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'primaryHost': primaryHost,
      'secondaryHost': secondaryHost,
      'useSecondaryAsFallback': useSecondaryAsFallback,
      'authType': authType.index,
      'username': username,
      'apiKey': apiKey,
      'password': password,
      'allowSelfSigned': allowSelfSigned,
      'pinnedCertSha256': pinnedCertSha256,
      'activeRoute': activeRoute.index,
      'wolMacAddress': wolMacAddress,
      'wolBroadcastAddress': wolBroadcastAddress,
      'wolPort': wolPort,
    };
  }

  Map<String, dynamic> toJsonMap() => toMap();

  factory ServerProfile.fromMap(Map<String, dynamic> map) {
    final parsedPort = (map['wolPort'] as num?)?.toInt();
    final rawAuthIndex = (map['authType'] as num?)?.toInt() ?? 0;
    final rawRouteIndex = (map['activeRoute'] as num?)?.toInt() ?? 0;
    final rawPin = map['pinnedCertSha256'] as String?;

    return ServerProfile(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      primaryHost: map['primaryHost']?.toString() ?? '',
      secondaryHost: map['secondaryHost'] as String?,
      useSecondaryAsFallback: map['useSecondaryAsFallback'] as bool? ?? true,
      authType: AuthType
          .values[rawAuthIndex.clamp(0, AuthType.values.length - 1)],
      username: map['username'] as String?,
      apiKey: map['apiKey'] as String?,
      password: map['password'] as String?,
      allowSelfSigned: map['allowSelfSigned'] as bool? ?? true,
      pinnedCertSha256:
          (rawPin != null && rawPin.trim().isNotEmpty) ? rawPin.trim() : null,
      activeRoute: ActiveRoute
          .values[rawRouteIndex.clamp(0, ActiveRoute.values.length - 1)],
      wolMacAddress: map['wolMacAddress'] as String?,
      wolBroadcastAddress: map['wolBroadcastAddress'] as String?,
      wolPort: (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535)
          ? parsedPort
          : 9,
    );
  }

  String toJson() => json.encode(toMap());

  factory ServerProfile.fromJson(String source) {
    final decoded = json.decode(source);
    return ServerProfile.fromMap(Map<String, dynamic>.from(decoded as Map));
  }
}
