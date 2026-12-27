import 'package:flutter/foundation.dart';
import '../../../core/utils/format_utils.dart';

enum HealthLevel {
  healthy,
  warning,
  critical,
}

@immutable
class SystemInfoData {
  final String hostname;
  final String version;
  final String model;
  final int cores;
  final int physicalCores;
  final int physmem;
  final String uptime;
  final num? uptimeSeconds;
  final List<double> loadavg;
  final String? systemProduct;
  final String? systemManufacturer;
  final bool eccMemory;

  const SystemInfoData({
    required this.hostname,
    required this.version,
    required this.model,
    required this.cores,
    required this.physicalCores,
    required this.physmem,
    required this.uptime,
    this.uptimeSeconds,
    this.loadavg = const [],
    this.systemProduct,
    this.systemManufacturer,
    this.eccMemory = false,
  });

  String get formattedUptime {
    if (uptimeSeconds != null &&
        !uptimeSeconds!.isNaN &&
        !uptimeSeconds!.isInfinite &&
        uptimeSeconds! >= 0) {
      return FormatUtils.formatUptimeSeconds(uptimeSeconds);
    }
    return uptime;
  }

  factory SystemInfoData.fromJson(Map<String, dynamic> json) {
    final rawLoad = json['loadavg'];
    final loadavg = rawLoad is List
        ? rawLoad
            .whereType<num>()
            .map((e) => e.toDouble())
            .where((e) => !e.isNaN && !e.isInfinite)
            .toList(growable: false)
        : const <double>[];

    final rawUptimeSec = json['uptime_seconds'];
    final uptimeSeconds = (rawUptimeSec is num &&
            !rawUptimeSec.isNaN &&
            !rawUptimeSec.isInfinite &&
            rawUptimeSec >= 0)
        ? rawUptimeSec
        : null;

    final rawHostname = json['hostname']?.toString().trim();
    final rawVersion = json['version']?.toString().trim();
    final rawModel = json['model']?.toString().trim();

    return SystemInfoData(
      hostname: (rawHostname != null && rawHostname.isNotEmpty)
          ? rawHostname
          : 'TrueNAS',
      version: (rawVersion != null && rawVersion.isNotEmpty)
          ? rawVersion
          : FormatUtils.placeholder,
      model: (rawModel != null && rawModel.isNotEmpty)
          ? rawModel
          : FormatUtils.placeholder,
      cores: (json['cores'] as num?)?.toInt() ?? 0,
      physicalCores: (json['physical_cores'] as num?)?.toInt() ?? 0,
      physmem: (json['physmem'] as num?)?.toInt() ?? 0,
      uptime: FormatUtils.stripUptimeDecimals(json['uptime']?.toString()),
      uptimeSeconds: uptimeSeconds,
      loadavg: loadavg,
      systemProduct: json['system_product']?.toString(),
      systemManufacturer: json['system_manufacturer']?.toString(),
      eccMemory: json['ecc_memory'] as bool? ?? false,
    );
  }
}

@immutable
class GpuData {
  final String description;
  final String vendor;
  final String pciSlot;
  final bool availableToHost;

  const GpuData({
    required this.description,
    required this.vendor,
    required this.pciSlot,
    required this.availableToHost,
  });

  factory GpuData.fromJson(Map<String, dynamic> json) {
    final addr = json['addr'] is Map
        ? Map<String, dynamic>.from(json['addr'] as Map)
        : null;
    final rawDesc = json['description']?.toString().trim();
    final rawVendor = json['vendor']?.toString().trim();
    final rawSlot =
        (addr?['pci_slot'] ?? json['pci_slot'])?.toString().trim();

    return GpuData(
      description:
          (rawDesc != null && rawDesc.isNotEmpty) ? rawDesc : 'GPU',
      vendor: (rawVendor != null && rawVendor.isNotEmpty)
          ? rawVendor
          : 'Unknown',
      pciSlot: (rawSlot != null && rawSlot.isNotEmpty)
          ? rawSlot
          : FormatUtils.placeholder,
      availableToHost: json['available_to_host'] as bool? ?? true,
    );
  }
}

@immutable
class NetworkInterfaceTelemetry {
  final String id;
  final String name;
  final String ipAddress;
  final String linkStatus;
  final bool isLinkUp;
  final String? macAddress;
  final double? rxKilobitsPerSec;
  final double? txKilobitsPerSec;

  const NetworkInterfaceTelemetry({
    required this.id,
    required this.name,
    required this.ipAddress,
    required this.linkStatus,
    this.isLinkUp = true,
    this.macAddress,
    this.rxKilobitsPerSec,
    this.txKilobitsPerSec,
  });

  double? get rxBytesPerSec =>
      rxKilobitsPerSec != null ? (rxKilobitsPerSec! * 1000) / 8 : null;

  double? get txBytesPerSec =>
      txKilobitsPerSec != null ? (txKilobitsPerSec! * 1000) / 8 : null;

  String get rxFormatted => FormatUtils.formatByteRate(rxBytesPerSec);

  String get txFormatted => FormatUtils.formatByteRate(txBytesPerSec);

  NetworkInterfaceTelemetry copyWith({
    String? ipAddress,
    String? linkStatus,
    bool? isLinkUp,
    String? macAddress,
    double? rxKilobitsPerSec,
    double? txKilobitsPerSec,
  }) {
    return NetworkInterfaceTelemetry(
      id: id,
      name: name,
      ipAddress: ipAddress ?? this.ipAddress,
      linkStatus: linkStatus ?? this.linkStatus,
      isLinkUp: isLinkUp ?? this.isLinkUp,
      macAddress: macAddress ?? this.macAddress,
      rxKilobitsPerSec: rxKilobitsPerSec ?? this.rxKilobitsPerSec,
      txKilobitsPerSec: txKilobitsPerSec ?? this.txKilobitsPerSec,
    );
  }
}

@immutable
class UpsData {
  final bool configured;
  final String? identifier;
  final String? driver;
  final String? port;
  final String? description;
  final String? mode;
  final double? batteryChargePercent;
  final double? loadPercent;
  final double? runtimeSeconds;
  final String? status;

  const UpsData({
    required this.configured,
    this.identifier,
    this.driver,
    this.port,
    this.description,
    this.mode,
    this.batteryChargePercent,
    this.loadPercent,
    this.runtimeSeconds,
    this.status,
  });

  static UpsData? fromConfig(
    Map<String, dynamic> json, {
    Map<String, dynamic>? live,
  }) {
    final identifier = json['identifier']?.toString().trim();
    final driver = json['driver']?.toString().trim();
    final port = json['port']?.toString().trim();
    final description = json['description']?.toString().trim();
    final mode = json['mode']?.toString().trim();

    final hasConfig = (identifier != null && identifier.isNotEmpty) ||
        (driver != null && driver.isNotEmpty) ||
        (port != null && port.isNotEmpty);
    final hasLive = live != null && live.isNotEmpty;

    if (!hasConfig && !hasLive) return null;

    double? readNum(Map<String, dynamic>? map, List<String> keys) {
      if (map == null) return null;
      for (final k in keys) {
        final v = map[k];
        if (v is num && !v.isNaN && !v.isInfinite) return v.toDouble();
      }
      return null;
    }

    final battery = readNum(live, const [
      'battery_charge',
      'battery.charge',
      'charge',
    ]);
    final load = readNum(live, const ['ups_load', 'ups.load', 'load']);
    final runtime = readNum(live, const [
      'battery_runtime',
      'battery.runtime',
      'runtime',
    ]);
    final status =
        (live?['status'] ?? live?['ups.status'])?.toString().trim();

    return UpsData(
      configured: hasConfig,
      identifier:
          (identifier != null && identifier.isNotEmpty) ? identifier : null,
      driver: (driver != null && driver.isNotEmpty) ? driver : null,
      port: (port != null && port.isNotEmpty) ? port : null,
      description:
          (description != null && description.isNotEmpty) ? description : null,
      mode: (mode != null && mode.isNotEmpty) ? mode : null,
      batteryChargePercent: battery,
      loadPercent: load,
      runtimeSeconds: runtime,
      status: (status != null && status.isNotEmpty) ? status : null,
    );
  }
}

@immutable
class ServiceItem {
  final int id;
  final String service;
  final String state;
  final bool enable;

  const ServiceItem({
    required this.id,
    required this.service,
    required this.state,
    required this.enable,
  });

  bool get isRunning => state.toUpperCase() == 'RUNNING';

  factory ServiceItem.fromJson(Map<String, dynamic> json) {
    return ServiceItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      service: json['service']?.toString() ?? '',
      state: json['state']?.toString() ?? 'STOPPED',
      enable: json['enable'] as bool? ?? false,
    );
  }
}

/// Returns true for loopback, container, bridge, or VPN tunnel interfaces
/// that should be excluded from primary LAN throughput totals when physical
/// interfaces are present.
bool isVirtualNetworkInterface(String name) {
  final lower = name.toLowerCase();
  return lower == 'lo' ||
      lower.startsWith('docker') ||
      lower.startsWith('br') ||
      lower.startsWith('veth') ||
      lower.startsWith('wg') ||
      lower.startsWith('wt') ||
      lower.startsWith('tailscale') ||
      lower.startsWith('kube') ||
      lower.startsWith('cni') ||
      lower.startsWith('flannel');
}

@immutable
class TelemetrySnapshot {
  final SystemInfoData systemInfo;
  final GpuData? gpuData;
  final double? cpuUsage;
  final double? cpuTemp;
  final List<double> perCoreTemps;
  final Map<String, double> perCoreTempsByKey;
  final Map<String, double> perCoreUsageByKey;
  final int? ramUsedBytes;
  final int ramTotalBytes;
  final int? ramFreeBytes;
  final int? ramCachedBuffersBytes;
  final int? arcSizeBytes;
  final int? arcFreeBytes;
  final int? arcAvailableBytes;
  final double? arcHitRatio;
  final int? swapTotalBytes;
  final int? swapUsedBytes;
  final UpsData? upsData;
  final Map<String, double> diskTemps;
  final double? diskReadBytesPerSec;
  final double? diskWriteBytesPerSec;
  final List<Map<String, dynamic>> pools;
  final List<Map<String, dynamic>> apps;
  final List<Map<String, dynamic>> alerts;
  final List<Map<String, dynamic>> shares;
  final List<ServiceItem> services;
  final List<Map<String, dynamic>> jobs;
  final Map<String, dynamic>? bootState;
  final List<NetworkInterfaceTelemetry> networkInterfaces;
  final List<double> cpuHistory;
  final List<double> ramHistory;
  final List<double> netRxHistory;
  final List<double> netTxHistory;
  final DateTime? lastRealtimeAt;
  final DateTime? lastSlowRefreshAt;

  const TelemetrySnapshot({
    required this.systemInfo,
    this.gpuData,
    this.cpuUsage,
    this.cpuTemp,
    this.perCoreTemps = const [],
    this.perCoreTempsByKey = const {},
    this.perCoreUsageByKey = const {},
    this.ramUsedBytes,
    required this.ramTotalBytes,
    this.ramFreeBytes,
    this.ramCachedBuffersBytes,
    this.arcSizeBytes,
    this.arcFreeBytes,
    this.arcAvailableBytes,
    this.arcHitRatio,
    this.swapTotalBytes,
    this.swapUsedBytes,
    this.upsData,
    this.diskTemps = const {},
    this.diskReadBytesPerSec,
    this.diskWriteBytesPerSec,
    this.pools = const [],
    this.apps = const [],
    this.alerts = const [],
    this.shares = const [],
    this.services = const [],
    this.jobs = const [],
    this.bootState,
    this.networkInterfaces = const [],
    this.cpuHistory = const [],
    this.ramHistory = const [],
    this.netRxHistory = const [],
    this.netTxHistory = const [],
    this.lastRealtimeAt,
    this.lastSlowRefreshAt,
  });

  double? get ramUsagePercent {
    if (ramUsedBytes == null || ramTotalBytes <= 0) return null;
    return (ramUsedBytes! / ramTotalBytes * 100).clamp(0.0, 100.0);
  }

  int get runningAppsCount => apps
      .where((a) => (a['state']?.toString().toUpperCase() ?? '') == 'RUNNING')
      .length;

  int get activeAlertsCount =>
      alerts.where((a) => a['dismissed'] != true).length;

  double? get maxDiskTemp {
    if (diskTemps.isEmpty) return null;
    return diskTemps.values.reduce((a, b) => a > b ? a : b);
  }

  double? _sumInterfaceRates(
    double? Function(NetworkInterfaceTelemetry iface) selector,
  ) {
    final physicalValues = networkInterfaces
        .where((i) => !isVirtualNetworkInterface(i.id))
        .map(selector)
        .whereType<double>()
        .toList(growable: false);
    if (physicalValues.isNotEmpty) {
      return physicalValues.fold<double>(0.0, (sum, v) => sum + v);
    }
    final allValues = networkInterfaces
        .map(selector)
        .whereType<double>()
        .toList(growable: false);
    if (allValues.isEmpty) return null;
    return allValues.fold<double>(0.0, (sum, v) => sum + v);
  }

  double? get totalNetRxBytesPerSec =>
      _sumInterfaceRates((i) => i.rxBytesPerSec);

  double? get totalNetTxBytesPerSec =>
      _sumInterfaceRates((i) => i.txBytesPerSec);

  double? get maxPoolUsagePercent {
    double? maxPct;
    for (final p in pools) {
      final size = (p['usableSize'] as num?)?.toDouble() ??
          (p['size'] as num?)?.toDouble() ??
          0.0;
      final alloc = (p['usableAllocated'] as num?)?.toDouble() ??
          (p['allocated'] as num?)?.toDouble() ??
          0.0;
      if (size > 0) {
        final pct = (alloc / size * 100).clamp(0.0, 100.0);
        if (maxPct == null || pct > maxPct) {
          maxPct = pct;
        }
      }
    }
    return maxPct;
  }

  HealthLevel get overallHealth {
    bool warning = false;

    for (final alert in alerts) {
      if (alert['dismissed'] == true) continue;
      final level = (alert['level']?.toString().toUpperCase() ?? '');
      if (level == 'CRITICAL' || level == 'ALERT' || level == 'EMERGENCY') {
        return HealthLevel.critical;
      }
      if (level == 'WARNING' || level == 'ERROR') {
        warning = true;
      }
    }

    for (final pool in pools) {
      final status = (pool['status']?.toString().toUpperCase() ?? '');
      if (pool['healthy'] == false ||
          status == 'FAULTED' ||
          status == 'UNAVAIL' ||
          status == 'REMOVED') {
        return HealthLevel.critical;
      }
      if (status == 'DEGRADED') {
        warning = true;
      }
    }

    final maxPool = maxPoolUsagePercent;
    if (maxPool != null && maxPool >= 85.0) {
      warning = true;
    }

    final maxDisk = maxDiskTemp;
    if (maxDisk != null) {
      if (maxDisk >= 55.0) return HealthLevel.critical;
      if (maxDisk >= 45.0) warning = true;
    }

    final ct = cpuTemp;
    if (ct != null) {
      if (ct >= 85.0) return HealthLevel.critical;
      if (ct >= 75.0) warning = true;
    }

    return warning ? HealthLevel.warning : HealthLevel.healthy;
  }
}
