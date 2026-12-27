import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../utils/format_utils.dart';

class WolSendResult {
  final bool ok;
  final String? errorMessage;
  final String? warningMessage;
  final List<String> targets;

  const WolSendResult({
    required this.ok,
    this.errorMessage,
    this.warningMessage,
    this.targets = const [],
  });
}

/// Sends Wake-on-LAN (WoL) UDP magic packets to wake a powered-off TrueNAS host.
class WakeOnLanService {
  const WakeOnLanService();

  static final RegExp _bareMacHexRegex = RegExp(r'^[0-9A-Fa-f]{12}$');
  static final RegExp _macSeparatorsRegex = RegExp(r'[:\-\.\s]');

  /// Normalizes a MAC address (colon, hyphen, dot, space, or bare hex) into
  /// uppercase `XX:XX:XX:XX:XX:XX`. Returns `null` if invalid.
  static String? normalizeMac(String raw) {
    final trimmed = raw.trim();
    if (FormatUtils.macAddressRegex.hasMatch(trimmed)) {
      return trimmed.replaceAll('-', ':').toUpperCase();
    }

    final cleaned = trimmed.replaceAll(_macSeparatorsRegex, '');
    if (!_bareMacHexRegex.hasMatch(cleaned)) return null;
    final upper = cleaned.toUpperCase();
    final buffer = StringBuffer();
    for (var i = 0; i < 12; i += 2) {
      if (i > 0) buffer.write(':');
      buffer.write(upper.substring(i, i + 2));
    }
    return buffer.toString();
  }

  /// Builds a standard 102-byte WoL magic packet (`6 x 0xFF` + `16 x 6-byte MAC`).
  static Uint8List buildMagicPacket(String macAddress) {
    final normalized = normalizeMac(macAddress);
    if (normalized == null) {
      throw ArgumentError.value(macAddress, 'macAddress', 'Invalid MAC address');
    }

    final macBytes = normalized
        .split(':')
        .map((hex) => int.parse(hex, radix: 16))
        .toList(growable: false);

    final packet = Uint8List(102);
    for (var i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (var rep = 0; rep < 16; rep++) {
      final offset = 6 + (rep * 6);
      for (var b = 0; b < 6; b++) {
        packet[offset + b] = macBytes[b];
      }
    }
    return packet;
  }

  /// Extracts host IP/hostname from a URL or raw host string.
  static String? _extractHost(String? hostUrl) {
    if (hostUrl == null || hostUrl.trim().isEmpty) return null;
    var raw = hostUrl.trim();
    if (!raw.startsWith('http://') &&
        !raw.startsWith('https://') &&
        !raw.startsWith('ws://') &&
        !raw.startsWith('wss://')) {
      raw = 'https://$raw';
    }
    final uri = Uri.tryParse(raw);
    final host = uri?.host;
    return (host != null && host.isNotEmpty) ? host : null;
  }

  static List<int>? _parseIpv4Octets(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return null;
      octets.add(value);
    }
    return octets;
  }

  /// Returns `true` for RFC 1918 private LAN IPv4 addresses (`10/8`, `172.16/12`, `192.168/16`).
  static bool isPrivateLanIpv4(String host) {
    final o = _parseIpv4Octets(host);
    if (o == null) return false;
    if (o[0] == 10) return true;
    if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return true;
    if (o[0] == 192 && o[1] == 168) return true;
    return false;
  }

  /// Returns `true` for CGNAT / overlay VPN IPv4 addresses (`100.64.0.0/10`, e.g. NetBird/Tailscale).
  static bool isCgnatVpnIpv4(String host) {
    final o = _parseIpv4Octets(host);
    if (o == null) return false;
    return o[0] == 100 && o[1] >= 64 && o[1] <= 127;
  }

  /// Derives a `/24` directed broadcast IPv4 address from a host or URL
  /// (e.g. `https://192.168.1.11` -> `192.168.1.255`).
  static String? deriveSubnetBroadcast(String? hostUrl) {
    final host = _extractHost(hostUrl);
    if (host == null) return null;
    final octets = _parseIpv4Octets(host);
    if (octets == null) return null;
    return '${octets[0]}.${octets[1]}.${octets[2]}.255';
  }

  Future<String?> _detectNonLanWarning({
    required bool isOnVpn,
    required String? lanHost,
    required String? explicitBroadcast,
  }) async {
    if (isOnVpn) {
      return 'Wake-on-LAN magic packets are Layer-2 LAN broadcasts and cannot cross VPN tunnels. '
          'Connect to the same local Wi-Fi/LAN as your server if it does not wake.';
    }

    final host = _extractHost(lanHost);
    if (host != null) {
      final octets = _parseIpv4Octets(host);
      if (octets != null) {
        if (isCgnatVpnIpv4(host)) {
          return 'Target host ($host) looks like a VPN address. '
              'Wake-on-LAN magic packets cannot cross VPN tunnels; use your server LAN address on local Wi-Fi.';
        }
        if (!isPrivateLanIpv4(host)) {
          return 'Target host ($host) is not a private LAN IPv4 address. '
              'Wake-on-LAN packets generally only work on your local network.';
        }

        // Check whether any active local IPv4 interface shares the target /24 subnet.
        if (explicitBroadcast == null || explicitBroadcast.trim().isEmpty) {
          try {
            final interfaces = await NetworkInterface.list(
              type: InternetAddressType.IPv4,
              includeLoopback: false,
            );
            final allAddrs = [
              for (final iface in interfaces)
                for (final addr in iface.addresses) addr.address,
            ];
            if (allAddrs.isNotEmpty) {
              final hasMatchingLan = allAddrs.any((ip) {
                final lo = _parseIpv4Octets(ip);
                return lo != null &&
                    lo[0] == octets[0] &&
                    lo[1] == octets[1] &&
                    lo[2] == octets[2];
              });
              final onlyVpnOrNonLan = allAddrs.every(
                (ip) => isCgnatVpnIpv4(ip) || !isPrivateLanIpv4(ip),
              );
              if (onlyVpnOrNonLan || !hasMatchingLan) {
                return 'This device does not appear to be on the ${octets[0]}.${octets[1]}.${octets[2]}.0/24 LAN subnet. '
                    'Magic packet was still broadcast, but WoL cannot cross VPNs or remote networks.';
              }
            }
          } catch (_) {
            // Non-fatal: proceed with broadcast silently if interface query fails.
          }
        }
      }
    }

    return null;
  }

  /// Broadcasts the WoL magic packet 3 times with short staggered delays.
  Future<WolSendResult> sendMagicPacket({
    required String macAddress,
    String? broadcastAddress,
    String? lanHost,
    int port = 9,
    bool isOnVpn = false,
  }) async {
    final normalizedMac = normalizeMac(macAddress);
    if (normalizedMac == null) {
      return const WolSendResult(
        ok: false,
        errorMessage: 'Invalid MAC address format. Expected XX:XX:XX:XX:XX:XX.',
      );
    }

    final warning = await _detectNonLanWarning(
      isOnVpn: isOnVpn,
      lanHost: lanHost,
      explicitBroadcast: broadcastAddress,
    );

    final effectivePort = (port >= 1 && port <= 65535) ? port : 9;
    final packet = buildMagicPacket(normalizedMac);

    final targetStrings = <String>{};
    final explicit = broadcastAddress?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      targetStrings.add(explicit);
    } else {
      final derived = deriveSubnetBroadcast(lanHost);
      if (derived != null) {
        targetStrings.add(derived);
      }
    }
    targetStrings.add('255.255.255.255');

    final resolvedTargets = <InternetAddress>[];
    for (final t in targetStrings) {
      final parsed = InternetAddress.tryParse(t);
      if (parsed != null) {
        resolvedTargets.add(parsed);
      } else {
        try {
          final lookedUp = await InternetAddress.lookup(t);
          if (lookedUp.isNotEmpty) {
            resolvedTargets.add(lookedUp.first);
          }
        } catch (_) {}
      }
    }

    if (resolvedTargets.isEmpty) {
      return const WolSendResult(
        ok: false,
        errorMessage: 'Could not resolve any broadcast address.',
      );
    }

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      for (var burst = 0; burst < 3; burst++) {
        for (final target in resolvedTargets) {
          socket.send(packet, target, effectivePort);
        }
        if (burst < 2) {
          await Future.delayed(const Duration(milliseconds: 150));
        }
      }

      return WolSendResult(
        ok: true,
        warningMessage: warning,
        targets: resolvedTargets.map((e) => e.address).toList(growable: false),
      );
    } catch (e) {
      return WolSendResult(
        ok: false,
        errorMessage: 'Failed to send WoL packet: $e',
        warningMessage: warning,
      );
    } finally {
      socket?.close();
    }
  }
}
