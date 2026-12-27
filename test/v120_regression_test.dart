import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nasdash/core/network/truenas_rpc_client.dart';
import 'package:nasdash/core/network/truenas_tls_factory.dart';
import 'package:nasdash/core/services/notification_service.dart';
import 'package:nasdash/core/utils/format_utils.dart';
import 'package:nasdash/features/apps/models/app_model.dart';
import 'package:nasdash/features/apps/presentation/widgets/app_detail_sheet.dart';
import 'package:nasdash/features/auth/models/server_profile.dart';
import 'package:nasdash/features/dashboard/models/telemetry_models.dart';
import 'package:nasdash/features/dashboard/presentation/widgets/collapsible_dashboard_card.dart';
import 'package:nasdash/features/dashboard/presentation/widgets/cpu_widget.dart';
import 'package:nasdash/features/dashboard/presentation/widgets/memory_arc_widget.dart';
import 'package:nasdash/features/dashboard/providers/telemetry_provider.dart';
import 'package:nasdash/features/storage/models/storage_models.dart';

class _FakeX509Certificate implements X509Certificate {
  @override
  final Uint8List der;

  _FakeX509Certificate(this.der);

  @override
  DateTime get endValidity => DateTime(2030);

  @override
  String get issuer => 'CN=Test';

  @override
  String get pem => '';

  @override
  Uint8List get sha1 => Uint8List(0);

  @override
  DateTime get startValidity => DateTime(2020);

  @override
  String get subject => 'CN=Test';
}

ServerProfile _makeProfile({
  String id = 'srv-1',
  String name = 'Home NAS',
  String primaryHost = 'https://192.168.1.11',
  String? secondaryHost = 'https://100.102.141.91',
  bool useSecondaryAsFallback = true,
  AuthType authType = AuthType.apiKey,
  String? apiKey = 'secret-key',
  String? username,
  String? password,
  bool allowSelfSigned = true,
  String? pinnedCertSha256,
  ActiveRoute activeRoute = ActiveRoute.lan,
  String? wolMacAddress,
  int wolPort = 9,
}) {
  return ServerProfile(
    id: id,
    name: name,
    primaryHost: primaryHost,
    secondaryHost: secondaryHost,
    useSecondaryAsFallback: useSecondaryAsFallback,
    authType: authType,
    apiKey: apiKey,
    username: username,
    password: password,
    allowSelfSigned: allowSelfSigned,
    pinnedCertSha256: pinnedCertSha256,
    activeRoute: activeRoute,
    wolMacAddress: wolMacAddress,
    wolPort: wolPort,
  );
}

void main() {
  group('FormatUtils regression tests', () {
    test('formatBytes uses IEC binary units and handles invalid values', () {
      expect(FormatUtils.formatBytes(0), '0 B');
      expect(FormatUtils.formatBytes(512), '512 B');
      expect(FormatUtils.formatBytes(1024), '1.0 KiB');
      expect(FormatUtils.formatBytes(1536), '1.5 KiB');
      expect(FormatUtils.formatBytes(1024 * 1024), '1.0 MiB');
      expect(FormatUtils.formatBytes(1024 * 1024 * 1024), '1.0 GiB');
      expect(FormatUtils.formatBytes(1024 * 1024 * 1024 * 1024), '1.0 TiB');
      expect(FormatUtils.formatBytes(2048, decimals: 2), '2.00 KiB');

      expect(FormatUtils.formatBytes(null), '—');
      expect(FormatUtils.formatBytes(-1), '—');
      expect(FormatUtils.formatBytes(double.nan), '—');
      expect(FormatUtils.formatBytes(double.infinity), '—');
      expect(FormatUtils.formatBytes(double.negativeInfinity), '—');
    });

    test('formatBitRate and formatByteRate convert throughput accurately', () {
      // 1,000,000 B/s = 8,000,000 b/s = 8.0 Mb/s
      expect(FormatUtils.formatBitRate(1000000), '8.0 Mb/s');
      expect(FormatUtils.formatBitRate(100), '800 b/s');
      expect(FormatUtils.formatBitRate(1250), '10.0 Kb/s');
      expect(FormatUtils.formatBitRate(null), '—');
      expect(FormatUtils.formatBitRate(-5), '—');
      expect(FormatUtils.formatBitRate(double.nan), '—');
      expect(FormatUtils.formatBitRate(double.infinity), '—');

      // 1,048,576 B/s = 1.0 MiB/s
      expect(FormatUtils.formatByteRate(1048576), '1.0 MiB/s');
      expect(FormatUtils.formatByteRate(2048), '2.0 KiB/s');
      expect(FormatUtils.formatByteRate(512), '512 B/s');
      expect(FormatUtils.formatByteRate(null), '—');
      expect(FormatUtils.formatByteRate(-1), '—');
      expect(FormatUtils.formatByteRate(double.nan), '—');

      expect(FormatUtils.formatRate(1048576), '1.0 MiB/s');
      expect(FormatUtils.formatRate(1000000, asBits: true), '8.0 Mb/s');
    });

    test('stripUptimeDecimals and formatUptimeSeconds format cleanly', () {
      expect(FormatUtils.stripUptimeDecimals('14:22:10.482917'), '14:22:10');
      expect(FormatUtils.stripUptimeDecimals('  5:05:23  '), '5:05:23');
      expect(FormatUtils.stripUptimeDecimals('3 days, 12:00:01.999'), '3 days, 12:00:01');
      expect(FormatUtils.stripUptimeDecimals(null), '—');
      expect(FormatUtils.stripUptimeDecimals(''), '—');
      expect(FormatUtils.stripUptimeDecimals('   '), '—');

      expect(FormatUtils.formatUptimeSeconds(0), '0m');
      expect(FormatUtils.formatUptimeSeconds(59), '0m');
      expect(FormatUtils.formatUptimeSeconds(60), '1m');
      expect(FormatUtils.formatUptimeSeconds(3660), '1h 1m');
      expect(FormatUtils.formatUptimeSeconds(90060), '1d 1h 1m');
      expect(FormatUtils.formatUptimeSeconds(null), '—');
      expect(FormatUtils.formatUptimeSeconds(-10), '—');
      expect(FormatUtils.formatUptimeSeconds(double.nan), '—');
      expect(FormatUtils.formatUptimeSeconds(double.infinity), '—');
    });

    test('formatPercent and formatTempC return placeholder for invalid values', () {
      expect(FormatUtils.formatPercent(42.36), '42.4%');
      expect(FormatUtils.formatPercent(null), '—');
      expect(FormatUtils.formatPercent(double.nan), '—');
      expect(FormatUtils.formatPercent(double.infinity), '—');

      expect(FormatUtils.formatTempC(39.6), '40°C');
      expect(FormatUtils.formatTempC(null), '—');
      expect(FormatUtils.formatTempC(double.nan), '—');
      expect(FormatUtils.formatTempC(double.negativeInfinity), '—');
    });
  });

  group('ServerProfile security & serialization regression tests', () {
    test('detects insecure http/ws schemes and enforces https/wss', () {
      expect(ServerProfile.isInsecureHttp('http://192.168.1.11'), isTrue);
      expect(ServerProfile.isInsecureHttp('ws://192.168.1.11/api/current'), isTrue);
      expect(ServerProfile.isInsecureHttp('HTTP://nas.local'), isTrue);
      expect(ServerProfile.isInsecureHttp('https://192.168.1.11'), isFalse);
      expect(ServerProfile.isInsecureHttp('192.168.1.11'), isFalse);

      final profile = _makeProfile(
        primaryHost: 'http://192.168.1.11:8443/',
        secondaryHost: 'ws://100.102.141.91',
      );
      expect(profile.httpUrlForRoute(ActiveRoute.lan), 'https://192.168.1.11:8443');
      expect(profile.httpUrlForRoute(ActiveRoute.vpn), 'https://100.102.141.91');
      expect(
        profile.wsUrlForRoute(ActiveRoute.lan),
        'wss://192.168.1.11:8443/api/current',
      );
      expect(
        profile.wsUrlForRoute(ActiveRoute.vpn),
        'wss://100.102.141.91/api/current',
      );
      expect(profile.hostNameForRoute(ActiveRoute.lan), '192.168.1.11');
      expect(profile.hostNameForRoute(ActiveRoute.vpn), '100.102.141.91');
    });

    test('wsUrlForRoute formats IPv6 addresses with brackets', () {
      final defaultPortProfile = _makeProfile(primaryHost: 'https://[fd00::1]:443');
      expect(
        defaultPortProfile.wsUrlForRoute(ActiveRoute.lan),
        'wss://[fd00::1]/api/current',
      );
      expect(defaultPortProfile.hostNameForRoute(ActiveRoute.lan), 'fd00::1');

      final customPortProfile = _makeProfile(primaryHost: 'https://[fd00::1]:8443');
      expect(
        customPortProfile.wsUrlForRoute(ActiveRoute.lan),
        'wss://[fd00::1]:8443/api/current',
      );
      expect(customPortProfile.hostNameForRoute(ActiveRoute.lan), 'fd00::1');
    });

    test('sameConnectionTarget ignores WoL MAC, name, and route changes', () {
      final base = _makeProfile(wolMacAddress: null, wolPort: 9);
      final metadataChanged = base.copyWith(
        name: 'Renamed NAS',
        wolMacAddress: 'AA:BB:CC:DD:EE:FF',
        wolPort: 7,
        activeRoute: ActiveRoute.vpn,
      );
      expect(base.sameConnectionTarget(metadataChanged), isTrue);
      expect(base.connectionTargetKey, equals(metadataChanged.connectionTargetKey));

      final hostChanged = base.copyWith(primaryHost: 'https://192.168.1.20');
      final pinChanged = base.copyWith(pinnedCertSha256: 'ab' * 32);
      final keyChanged = base.copyWith(apiKey: 'new-key');
      final tlsChanged = base.copyWith(allowSelfSigned: false);

      expect(base.sameConnectionTarget(hostChanged), isFalse);
      expect(base.sameConnectionTarget(pinChanged), isFalse);
      expect(base.sameConnectionTarget(keyChanged), isFalse);
      expect(base.sameConnectionTarget(tlsChanged), isFalse);
    });

    test('pinnedCertSha256 round-trips JSON and clamps out-of-range enums', () {
      const pin = 'abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789';
      final profile = _makeProfile(pinnedCertSha256: pin);
      final decoded = ServerProfile.fromJson(profile.toJson());
      expect(decoded.pinnedCertSha256, equals(pin));

      final cleared = decoded.copyWith(clearPinnedCert: true);
      expect(cleared.pinnedCertSha256, isNull);
      expect(ServerProfile.fromJson(cleared.toJson()).pinnedCertSha256, isNull);

      final outOfBounds = ServerProfile.fromMap({
        'id': 'clamped',
        'name': 'Clamped',
        'primaryHost': 'https://192.168.1.11',
        'authType': 99,
        'activeRoute': -5,
        'wolPort': 70000,
        'pinnedCertSha256': '   ',
      });
      expect(outOfBounds.authType, equals(AuthType.credentials));
      expect(outOfBounds.activeRoute, equals(ActiveRoute.lan));
      expect(outOfBounds.wolPort, equals(9));
      expect(outOfBounds.pinnedCertSha256, isNull);
    });
  });

  group('TruenasTlsFactory regression tests', () {
    test('normalizeFingerprint and formatFingerprint handle separators and casing', () {
      const raw = 'AA:BB-cc dd:00:11';
      expect(TruenasTlsFactory.normalizeFingerprint(raw), 'aabbccdd0011');
      expect(
        TruenasTlsFactory.formatFingerprint('aabbccdd0011'),
        'AA:BB:CC:DD:00:11',
      );
      expect(TruenasTlsFactory.formatFingerprint('   '), '');
    });

    test('computeCertFingerprint matches SHA-256 of cert DER bytes', () {
      final der = Uint8List.fromList(utf8.encode('sample-der-payload'));
      final cert = _FakeX509Certificate(der);
      final expected = sha256.convert(der).toString().toLowerCase();
      expect(TruenasTlsFactory.computeCertFingerprint(cert), equals(expected));
    });

    test('createHttpClient builds scoped HttpClient and formats mismatch exception', () {
      final client = TruenasTlsFactory.createHttpClient(
        allowedHost: '192.168.1.11',
        allowSelfSigned: true,
        pinnedCertSha256: 'AA:BB:CC',
      );
      addTearDown(() => client.close(force: true));
      expect(client.connectionTimeout, equals(const Duration(seconds: 10)));

      const mismatch = TlsCertMismatchException(
        host: '192.168.1.11',
        expectedSha256: 'aabb',
        actualSha256: 'ccdd',
      );
      expect(mismatch.toString(), contains('192.168.1.11'));
      expect(mismatch.toString(), contains('AA:BB'));
      expect(mismatch.toString(), contains('CC:DD'));
    });
  });

  group('ZfsPool 2x2 mirror multi-vdev usable capacity regression', () {
    test('computes ~1.82 TiB usable for 4x 1TB disks in 2x2 mirror (not 1/4)', () {
      const oneTb = 1000000000000;
      final pool = ZfsPool.fromJson({
        'id': 10,
        'name': 'tank',
        'status': 'ONLINE',
        'healthy': true,
        'size': oneTb * 4,
        'allocated': 400000000000,
        'free': oneTb * 4 - 400000000000,
        'topology': {
          'data': [
            {
              'name': 'mirror-0',
              'type': 'MIRROR',
              'status': 'ONLINE',
              'stats': {'size': oneTb * 2},
              'children': [
                {'disk': 'sda', 'stats': {'size': oneTb}},
                {'disk': 'sdb', 'stats': {'size': oneTb}},
              ],
            },
            {
              'name': 'mirror-1',
              'type': 'MIRROR',
              'status': 'ONLINE',
              'stats': {'size': oneTb * 2},
              'children': [
                {'disk': 'sdc', 'stats': {'size': oneTb}},
                {'disk': 'sdd', 'stats': {'size': oneTb}},
              ],
            },
          ],
        },
      });

      expect(pool.isMultiVdev, isTrue);
      expect(pool.raidType, equals('MIRROR'));
      expect(pool.diskCount, equals(4));
      expect(pool.topologySummary, equals('2× MIRROR (4 disks)'));
      // 2 TB usable (~1.819 TiB), NOT 1 TB (1/4 of 4 TB).
      expect(pool.usableSize, equals(oneTb * 2));
      expect(pool.usableSize, isNot(equals(oneTb)));
      expect(pool.usableAllocated, equals(400000000000));
      expect(pool.usableFree, equals(oneTb * 2 - 400000000000));
      expect(FormatUtils.formatBytes(pool.usableSize, decimals: 2), '1.82 TiB');
    });
  });

  group('GpuData, TelemetrySnapshot & HealthLevel regression tests', () {
    const baseInfo = SystemInfoData(
      hostname: 'truenas',
      version: '25.10.8',
      model: 'Xeon',
      cores: 8,
      physicalCores: 4,
      physmem: 16 * 1024 * 1024 * 1024,
      uptime: '1:00:00',
    );

    test('GpuData.fromJson handles missing optional fields cleanly', () {
      final emptyGpu = GpuData.fromJson({});
      expect(emptyGpu.description, 'GPU');
      expect(emptyGpu.vendor, 'Unknown');
      expect(emptyGpu.pciSlot, '—');
      expect(emptyGpu.availableToHost, isTrue);

      final detailed = GpuData.fromJson({
        'description': 'Intel Arc A310',
        'vendor': 'INTEL',
        'addr': {'pci_slot': '0000:03:00.0'},
        'available_to_host': false,
      });
      expect(detailed.pciSlot, '0000:03:00.0');
      expect(detailed.availableToHost, isFalse);
    });

    test('TelemetrySnapshot keeps nullable metrics null instead of fake defaults', () {
      const snap = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 16 * 1024 * 1024 * 1024,
      );

      expect(snap.cpuUsage, isNull);
      expect(snap.cpuTemp, isNull);
      expect(snap.ramUsedBytes, isNull);
      expect(snap.ramFreeBytes, isNull);
      expect(snap.ramCachedBuffersBytes, isNull);
      expect(snap.arcSizeBytes, isNull);
      expect(snap.arcHitRatio, isNull);
      expect(snap.swapTotalBytes, isNull);
      expect(snap.swapUsedBytes, isNull);
      expect(snap.diskReadBytesPerSec, isNull);
      expect(snap.diskWriteBytesPerSec, isNull);
      expect(snap.ramUsagePercent, isNull);
      expect(snap.maxDiskTemp, isNull);
      expect(snap.totalNetRxBytesPerSec, isNull);
      expect(snap.totalNetTxBytesPerSec, isNull);
      expect(snap.maxPoolUsagePercent, isNull);
      expect(snap.overallHealth, equals(HealthLevel.healthy));
    });

    test('HealthLevel derives warning and critical states accurately', () {
      const dismissedCrit = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        alerts: [
          {'level': 'CRITICAL', 'dismissed': true},
        ],
      );
      expect(dismissedCrit.overallHealth, equals(HealthLevel.healthy));

      const warnAlert = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        alerts: [
          {'level': 'WARNING', 'dismissed': false},
        ],
      );
      expect(warnAlert.overallHealth, equals(HealthLevel.warning));

      const critAlert = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        alerts: [
          {'level': 'CRITICAL', 'dismissed': false},
        ],
      );
      expect(critAlert.overallHealth, equals(HealthLevel.critical));

      const degradedPool = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        pools: [
          {'status': 'DEGRADED', 'healthy': true, 'size': 100, 'allocated': 50},
        ],
      );
      expect(degradedPool.overallHealth, equals(HealthLevel.warning));

      const faultedPool = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        pools: [
          {'status': 'FAULTED', 'healthy': false, 'size': 100, 'allocated': 50},
        ],
      );
      expect(faultedPool.overallHealth, equals(HealthLevel.critical));

      const fullPool = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        pools: [
          {'status': 'ONLINE', 'healthy': true, 'size': 100, 'allocated': 90},
        ],
      );
      expect(fullPool.overallHealth, equals(HealthLevel.warning));

      const warmDisk = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        diskTemps: {'sda': 46.0},
      );
      expect(warmDisk.overallHealth, equals(HealthLevel.warning));

      const hotDisk = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        diskTemps: {'sda': 56.0},
      );
      expect(hotDisk.overallHealth, equals(HealthLevel.critical));

      const warmCpu = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        cpuTemp: 76.0,
      );
      expect(warmCpu.overallHealth, equals(HealthLevel.warning));

      const hotCpu = TelemetrySnapshot(
        systemInfo: baseInfo,
        ramTotalBytes: 1024,
        cpuTemp: 86.0,
      );
      expect(hotCpu.overallHealth, equals(HealthLevel.critical));
    });
  });

  group('parseAvailableUpgradeVersions regression tests', () {
    test('prefers explicit upgrade fields and falls back across nested maps', () {
      expect(
        parseAvailableUpgradeVersions({
          'upgrade_version': '2.0.0',
          'upgrade_human_version': 'v2.0.0',
          'latest_version': '1.9.0',
          'latest_human_version': 'v1.9.0',
        }),
        equals((version: '2.0.0', humanVersion: 'v2.0.0')),
      );

      expect(
        parseAvailableUpgradeVersions({
          'available_versions_for_upgrade': [
            {'version': '3.0.1', 'human_version': '3.0.1_app'},
          ],
        }),
        equals((version: '3.0.1', humanVersion: '3.0.1_app')),
      );

      expect(
        parseAvailableUpgradeVersions({
          'metadata': {'latest_version': '4.0.0', 'upgrade_version': '4.0.0_1'},
        }),
        equals((version: '4.0.0_1', humanVersion: '4.0.0')),
      );

      expect(
        parseAvailableUpgradeVersions({
          'chart_metadata': {'latest_chart_version': '5.1.0', 'version': '5.1.0'},
        }),
        equals((version: '5.1.0', humanVersion: '5.1.0')),
      );

      expect(
        parseAvailableUpgradeVersions({'upgrade_version': '   '}),
        equals((version: null, humanVersion: null)),
      );
    });
  });

  group('resolveAppPortalUrl regression tests', () {
    test('rewrites 0.0.0.0, localhost, 127.0.0.1, ::, ::1, and blank hosts on LAN and VPN', () {
      final lanProfile = _makeProfile(activeRoute: ActiveRoute.lan);
      final vpnProfile = _makeProfile(activeRoute: ActiveRoute.vpn);

      const wildcardUrls = [
        'http://0.0.0.0:30041/app',
        'http://localhost:30041/app',
        'http://127.0.0.1:30041/app',
        'http://[::]:30041/app',
        'http://[::1]:30041/app',
        'http://:30041/app',
      ];

      for (final raw in wildcardUrls) {
        expect(
          resolveAppPortalUrl(raw, lanProfile),
          equals('http://192.168.1.11:30041/app'),
          reason: 'LAN rewrite failed for $raw',
        );
        expect(
          resolveAppPortalUrl(raw, vpnProfile),
          equals('http://100.102.141.91:30041/app'),
          reason: 'VPN rewrite failed for $raw',
        );
      }

      // Explicit LAN host stays intact on LAN, rewrites to VPN host on VPN.
      expect(
        resolveAppPortalUrl('https://192.168.1.50:8443/', lanProfile),
        equals('https://192.168.1.50:8443/'),
      );
      expect(
        resolveAppPortalUrl('https://192.168.1.50:8443/', vpnProfile),
        equals('https://100.102.141.91:8443/'),
      );
    });

    test('rejects malformed and non-http(s) URLs', () {
      final profile = _makeProfile();
      expect(resolveAppPortalUrl('', profile), isNull);
      expect(resolveAppPortalUrl('   ', profile), isNull);
      expect(resolveAppPortalUrl('javascript:alert(1)', profile), isNull);
      expect(resolveAppPortalUrl('file:///etc/passwd', profile), isNull);
      expect(resolveAppPortalUrl('ftp://192.168.1.11/share', profile), isNull);
      expect(resolveAppPortalUrl('http://[::1', profile), isNull);
      expect(resolveAppPortalUrl('http://:8080', null), isNull);
    });
  });

  group('CollapsibleDashboardCard headerActions regression', () {
    testWidgets('headerActions button fires cleanly without toggling collapse',
        (tester) async {
      int actionTaps = 0;
      int collapseToggles = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CollapsibleDashboardCard(
              icon: Icons.memory_rounded,
              title: 'Memory',
              summary: '64%',
              isCollapsed: false,
              onToggleCollapse: () => collapseToggles++,
              headerActions: [
                IconButton(
                  tooltip: 'Info',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => actionTaps++,
                ),
              ],
              child: const SizedBox(height: 80, child: Text('Details')),
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('Info'));
      await tester.pump();
      expect(actionTaps, equals(1));
      expect(collapseToggles, equals(0));

      // Dedicated chevron button toggles collapse.
      await tester.tap(find.byTooltip('Collapse Memory'));
      await tester.pump();
      expect(collapseToggles, equals(1));
      expect(actionTaps, equals(1));

      // Tapping title also toggles collapse.
      await tester.tap(find.text('Memory'));
      await tester.pump();
      expect(collapseToggles, equals(2));
    });
  });

  group('NotificationService.notificationIdForKey regression', () {
    test('produces deterministic non-negative 31-bit FNV-1a IDs', () {
      const key = 'pool_capacity:data:85:2026-12-26';
      final id1 = NotificationService.notificationIdForKey(key);
      final id2 = NotificationService.notificationIdForKey(key);
      expect(id1, equals(id2));
      expect(id1, greaterThanOrEqualTo(0));
      expect(id1, lessThanOrEqualTo(0x7FFFFFFF));

      // Independent FNV-1a 32-bit masked to 31-bit verification.
      var expected = 0x811c9dc5;
      for (final b in utf8.encode(key)) {
        expected ^= b;
        expected = (expected * 0x01000193) & 0xFFFFFFFF;
      }
      expected &= 0x7FFFFFFF;
      expect(id1, equals(expected));

      final otherId = NotificationService.notificationIdForKey('alert-uuid-other');
      expect(otherId, isNot(equals(id1)));
      expect(otherId, greaterThanOrEqualTo(0));
      expect(otherId, lessThanOrEqualTo(0x7FFFFFFF));
    });
  });

  group('TrueNAS 25.10.8 live telemetry parsing & UI', () {
    const z400Physmem = 8315482112;
    const z400SystemInfo = SystemInfoData(
      hostname: 'truenas',
      version: '25.10.8',
      model: 'Intel(R) Xeon(R) CPU W3565 @ 3.20GHz',
      cores: 8,
      physicalCores: 4,
      physmem: z400Physmem,
      uptime: '2 days, 1:05:02',
      uptimeSeconds: 176702.654347783,
      loadavg: [0.04248046875, 0.07763671875, 0.0380859375],
    );

    // Verbatim HP Z400 (TrueNAS SCALE 25.10.8) reporting.realtime update 1
    Map<String, dynamic> z400RealtimeUpdate1() => {
          'zfs': {
            'demand_accesses_per_second': 69,
            'demand_data_accesses_per_second': 61,
            'demand_metadata_accesses_per_second': 7,
            'demand_data_hits_per_second': 61,
            'demand_data_io_hits_per_second': 0,
            'demand_data_misses_per_second': 0,
            'demand_data_hit_percentage': 0,
            'demand_data_io_hit_percentage': 0,
            'demand_data_miss_percentage': 0,
            'demand_metadata_hits_per_second': 7,
            'demand_metadata_io_hits_per_second': 0,
            'demand_metadata_misses_per_second': 0,
            'demand_metadata_hit_percentage': 0,
            'demand_metadata_io_hit_percentage': 0,
            'demand_metadata_miss_percentage': 0,
            'l2arc_hits_per_second': 0,
            'l2arc_misses_per_second': 0,
            'total_l2arc_accesses_per_second': 0,
            'l2arc_access_hit_percentage': 0,
            'l2arc_miss_percentage': 0,
            'bytes_read_per_second_from_the_l2arc': 0,
            'bytes_written_per_second_to_the_l2arc': 0,
          },
          'memory': {
            'arc_size': 3757174208,
            'arc_free_memory': 456814592,
            'arc_available_memory': 109419136,
            'physical_memory_total': 8315482112,
            'physical_memory_available': 599973888,
          },
          'cpu': {
            'cpu': {'usage': 9.0, 'temp': 36.0},
            'cpu0': {'usage': 5.0, 'temp': 36.0},
            'cpu1': {'usage': 0.0, 'temp': 37.0},
            'cpu2': {'usage': 1.0, 'temp': 37.0},
            'cpu3': {'usage': 0.0, 'temp': 35.0},
            'cpu4': {'usage': 1.0, 'temp': 36.0},
            'cpu5': {'usage': 57.0, 'temp': 37.0},
            'cpu6': {'usage': 6.0, 'temp': 37.0},
            'cpu7': {'usage': 1.0, 'temp': 35.0},
          },
          'disks': {
            'read_ops': 0.0,
            'read_bytes': 0,
            'write_ops': 0,
            'write_bytes': 0,
            'busy': 0.0,
          },
          'interfaces': {
            'enp1s0': {
              'link_state': 'LINK_STATE_UP',
              'speed': 1000,
              'received_bytes_rate': 1596,
              'sent_bytes_rate': 1733,
            },
            'wt0': {
              'link_state': 'LINK_STATE_DOWN',
              'speed': 0,
              'received_bytes': 0,
              'sent_bytes': 0,
              'received_bytes_rate': 0,
              'sent_bytes_rate': 0,
            },
          },
        };

    TelemetryNotifier createNotifier() {
      final container = ProviderContainer(
        overrides: [
          truenasRpcClientProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(telemetryProvider.notifier);
      notifier.setSystemInfoForTest(z400SystemInfo);
      return notifier;
    }

    test('parses fields.cpu aggregate and 8 per-core entries without cpu key', () {
      final notifier = createNotifier();
      notifier.applyRealtimeFieldsForTest({'cpu': z400RealtimeUpdate1()['cpu']});

      final snap = notifier.state.value!;
      expect(snap.cpuUsage, equals(9.0));
      expect(snap.cpuTemp, equals(36.0));
      expect(snap.perCoreTempsByKey.length, equals(8));
      expect(snap.perCoreTempsByKey.containsKey('cpu'), isFalse);
      expect(
        snap.perCoreTempsByKey.keys.toList(),
        equals(['cpu0', 'cpu1', 'cpu2', 'cpu3', 'cpu4', 'cpu5', 'cpu6', 'cpu7']),
      );
      expect(snap.perCoreUsageByKey.length, equals(8));
      expect(snap.perCoreUsageByKey.containsKey('cpu'), isFalse);
      expect(snap.perCoreUsageByKey['cpu5'], equals(57.0));
      expect(
        CpuWidget.formatSensorCountLabel(snap.perCoreTempsByKey.keys),
        equals('8 cores'),
      );
    });

    test('parses flat 5-key fields.memory without fabricating swap', () {
      final notifier = createNotifier();
      notifier.applyRealtimeFieldsForTest({
        'memory': z400RealtimeUpdate1()['memory'],
      });

      final snap = notifier.state.value!;
      expect(snap.ramFreeBytes, equals(599973888));
      expect(snap.ramUsedBytes, equals(8315482112 - 599973888));
      expect(snap.arcSizeBytes, equals(3757174208));
      expect(snap.arcFreeBytes, equals(456814592));
      expect(snap.arcAvailableBytes, equals(109419136));
      expect(snap.swapTotalBytes, isNull);
      expect(snap.swapUsedBytes, isNull);
    });

    test('computes fields.zfs arcHitRatio from counters and keeps idle null', () {
      final notifier = createNotifier();
      notifier.applyRealtimeFieldsForTest({
        'zfs': z400RealtimeUpdate1()['zfs'],
      });

      final snap = notifier.state.value!;
      expect(snap.arcHitRatio, equals(100.0));
      expect(snap.arcHitRatio, isNot(equals(0.0)));

      // When all counters and percentages are 0 on a fresh notifier, remain null.
      final idleNotifier = createNotifier();
      idleNotifier.applyRealtimeFieldsForTest({
        'zfs': {
          'demand_accesses_per_second': 0,
          'demand_data_accesses_per_second': 0,
          'demand_metadata_accesses_per_second': 0,
          'demand_data_hits_per_second': 0,
          'demand_data_io_hits_per_second': 0,
          'demand_data_misses_per_second': 0,
          'demand_data_hit_percentage': 0,
          'demand_data_io_hit_percentage': 0,
          'demand_data_miss_percentage': 0,
          'demand_metadata_hits_per_second': 0,
          'demand_metadata_io_hits_per_second': 0,
          'demand_metadata_misses_per_second': 0,
          'demand_metadata_hit_percentage': 0,
          'demand_metadata_io_hit_percentage': 0,
          'demand_metadata_miss_percentage': 0,
          'l2arc_hits_per_second': 0,
          'l2arc_misses_per_second': 0,
          'total_l2arc_accesses_per_second': 0,
          'l2arc_access_hit_percentage': 0,
          'l2arc_miss_percentage': 0,
          'bytes_read_per_second_from_the_l2arc': 0,
          'bytes_written_per_second_to_the_l2arc': 0,
        },
      });
      expect(idleNotifier.state.value!.arcHitRatio, isNull);
    });

    test('applyNetdataSeedForTest indexes legend columns and seeds history', () {
      final notifier = createNotifier();
      notifier.applyNetdataSeedForTest([
        {
          'name': 'cpu',
          'legend': [
            'time',
            'cpu',
            'cpu0',
            'cpu1',
            'cpu2',
            'cpu3',
            'cpu4',
            'cpu5',
            'cpu6',
            'cpu7',
          ],
          'data': [
            [1798307956, 1, 0, 0, 0, 0, 0, 0, 0, 99],
            [1798308016, 3, 5, 0, 0, 1, 5, 5, 6, 88],
          ],
        },
        {
          'name': 'cputemp',
          'legend': [
            'time',
            'cpu0',
            'cpu4',
            'cpu1',
            'cpu5',
            'cpu2',
            'cpu6',
            'cpu3',
            'cpu7',
            'cpu',
          ],
          'data': [
            [1798307956, 51, 36, 32, 32, 37, 37, 34, 34, 34],
            [1798308016, 52, 37, 33, 33, 37, 37, 34, 34, 35],
          ],
        },
        {
          'name': 'memory',
          'legend': ['time', 'available'],
          'data': [
            [1798307956, 638246900],
            [1798308016, 636387300],
          ],
        },
        {
          'name': 'arcsize',
          'legend': ['time', 'size'],
          'data': [
            [1798307957, 3757443000],
            [1798308017, 3758328000],
          ],
        },
      ]);

      final snap = notifier.state.value!;
      // cpu aggregate is index 1 (not index 9)
      expect(snap.cpuHistory, equals([1.0, 3.0]));
      expect(snap.cpuUsage, equals(3.0));
      // cputemp aggregate is index 9 (not index 1)
      expect(snap.cpuTemp, equals(35.0));
      // memory available -> usedPct = (physmem - available) / physmem * 100
      const expectedFirstUsedPct =
          (z400Physmem - 638246900) / z400Physmem * 100;
      const expectedLastUsedPct =
          (z400Physmem - 636387300) / z400Physmem * 100;
      expect(snap.ramHistory.length, equals(2));
      expect(snap.ramHistory[0], closeTo(expectedFirstUsedPct, 0.0001));
      expect(snap.ramHistory[1], closeTo(expectedLastUsedPct, 0.0001));
      expect(snap.ramFreeBytes, equals(636387300));
      expect(snap.ramUsedBytes, equals(z400Physmem - 636387300));
      expect(snap.arcSizeBytes, equals(3758328000));
    });

    test('fields.interfaces skips virtual wt0 and updates linkStatus; flat disks preserve partial rates', () {
      final notifier = createNotifier();
      notifier.setNetworkInterfacesForTest([
        const NetworkInterfaceTelemetry(
          id: 'enp1s0',
          name: 'enp1s0',
          ipAddress: '192.168.1.11/24',
          linkStatus: 'UNKNOWN',
          isLinkUp: false,
        ),
        const NetworkInterfaceTelemetry(
          id: 'wt0',
          name: 'wt0',
          ipAddress: '100.102.141.91/16',
          linkStatus: 'UP',
          isLinkUp: true,
        ),
      ]);

      notifier.applyRealtimeFieldsForTest({
        'interfaces': {
          'enp1s0': {
            'link_state': 'LINK_STATE_UP',
            'speed': 1000,
            'received_bytes_rate': 1596,
            'sent_bytes_rate': 1733,
          },
          'wt0': {
            'link_state': 'LINK_STATE_DOWN',
            'speed': 0,
            'received_bytes': 0,
            'sent_bytes': 0,
            'received_bytes_rate': 50000,
            'sent_bytes_rate': 60000,
          },
        },
        'disks': {
          'read_ops': 0.711096,
          'read_bytes': 2913,
          'write_ops': 3,
          'write_bytes': 16933,
          'busy': 0.0,
        },
      });

      var snap = notifier.state.value!;
      final enp = snap.networkInterfaces.firstWhere((i) => i.id == 'enp1s0');
      final wt = snap.networkInterfaces.firstWhere((i) => i.id == 'wt0');
      expect(enp.isLinkUp, isTrue);
      expect(enp.linkStatus, equals('UP • 1000Mb/s'));
      expect(wt.isLinkUp, isFalse);
      expect(wt.linkStatus, equals('DOWN'));

      // Virtual wt0 must be excluded from total throughput and sparkline history.
      expect(snap.totalNetRxBytesPerSec, closeTo(1596.0, 0.001));
      expect(snap.totalNetTxBytesPerSec, closeTo(1733.0, 0.001));
      expect(snap.netRxHistory.last, closeTo(1596.0, 0.001));
      expect(snap.netTxHistory.last, closeTo(1733.0, 0.001));

      expect(snap.diskReadBytesPerSec, equals(2913.0));
      expect(snap.diskWriteBytesPerSec, equals(16933.0));

      // Partial flat disks updates preserve the opposite rate.
      notifier.applyRealtimeFieldsForTest({
        'disks': {'write_bytes': 4096},
      });
      snap = notifier.state.value!;
      expect(snap.diskReadBytesPerSec, equals(2913.0));
      expect(snap.diskWriteBytesPerSec, equals(4096.0));

      notifier.applyRealtimeFieldsForTest({
        'disks': {'read_bytes': 1024},
      });
      snap = notifier.state.value!;
      expect(snap.diskReadBytesPerSec, equals(1024.0));
      expect(snap.diskWriteBytesPerSec, equals(4096.0));
    });

    testWidgets('CpuWidget Load mode renders loadavg pills and cpu0..cpu7 chips',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CpuWidget(
                cpuUsage: 9.0,
                loadavg: [0.04248046875, 0.07763671875, 0.0380859375],
                cpuHistory: [0.0, 3.0, 9.0],
                perCoreUsageByKey: {
                  'cpu0': 5.0,
                  'cpu1': 0.0,
                  'cpu2': 1.0,
                  'cpu3': 0.0,
                  'cpu4': 1.0,
                  'cpu5': 57.0,
                  'cpu6': 6.0,
                  'cpu7': 1.0,
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('9.0%'), findsOneWidget);
      expect(find.text('1m '), findsOneWidget);
      expect(find.text('5m '), findsOneWidget);
      expect(find.text('15m '), findsOneWidget);
      expect(find.text('0.04'), findsNWidgets(2));
      expect(find.text('0.08'), findsOneWidget);

      expect(find.text('cpu0: 5%'), findsOneWidget);
      expect(find.text('cpu1: 0%'), findsOneWidget);
      expect(find.text('cpu2: 1%'), findsOneWidget);
      expect(find.text('cpu3: 0%'), findsOneWidget);
      expect(find.text('cpu4: 1%'), findsOneWidget);
      expect(find.text('cpu5: 57%'), findsOneWidget);
      expect(find.text('cpu6: 6%'), findsOneWidget);
      expect(find.text('cpu7: 1%'), findsOneWidget);
    });

    testWidgets('CpuWidget Thermals mode renders 36°C, Normal, 8 cores and no No sensor badge',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CpuWidget(
                showThermalsOnly: true,
                cpuTemp: 36.0,
                perCoreTempsByKey: {
                  'cpu0': 36.0,
                  'cpu1': 37.0,
                  'cpu2': 37.0,
                  'cpu3': 35.0,
                  'cpu4': 36.0,
                  'cpu5': 37.0,
                  'cpu6': 37.0,
                  'cpu7': 35.0,
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('36°C'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('8 cores'), findsOneWidget);
      expect(find.text('No sensor'), findsNothing);
    });

    testWidgets('MemoryArcWidget renders ARC Free tile and no Cache / Swap label',
        (tester) async {
      const arcFree = 456814592;
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MemoryArcWidget(
                ramUsedBytes: z400Physmem - 599973888,
                ramTotalBytes: z400Physmem,
                ramFreeBytes: 599973888,
                arcSizeBytes: 3757174208,
                arcFreeBytes: arcFree,
                arcAvailableBytes: 109419136,
                arcHitRatio: 100.0,
                ramHistory: [92.3, 92.8],
              ),
            ),
          ),
        ),
      );

      expect(find.text('ARC Free'), findsOneWidget);
      expect(find.text(FormatUtils.formatBytes(arcFree)), findsOneWidget);
      expect(find.text('Cache / Swap'), findsNothing);
      expect(find.textContaining('Swap'), findsNothing);
    });
  });
}
