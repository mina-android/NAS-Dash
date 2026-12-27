import 'package:flutter/foundation.dart';

enum DashboardWidgetType {
  systemSummary,
  cpuUsage,
  cpuTemp,
  gpuStatus,
  memoryArc,
  appsUsage,
  storagePools,
  diskHealthIo,
  networkTraffic,
  alertsJobs,
  sharesServices,
  upsStatus,
}

enum WidgetCardSize {
  compact,
  expanded,
}

@immutable
class DashboardWidgetConfig {
  final DashboardWidgetType type;
  final bool isVisible;
  final int order;
  final WidgetCardSize size;
  final bool isCollapsed;

  const DashboardWidgetConfig({
    required this.type,
    required this.isVisible,
    required this.order,
    this.size = WidgetCardSize.expanded,
    this.isCollapsed = false,
  });

  String get displayName {
    switch (type) {
      case DashboardWidgetType.systemSummary:
        return 'System & Host Summary';
      case DashboardWidgetType.cpuUsage:
        return 'CPU Load';
      case DashboardWidgetType.cpuTemp:
        return 'CPU Thermals';
      case DashboardWidgetType.gpuStatus:
        return 'GPU Hardware & State';
      case DashboardWidgetType.memoryArc:
        return 'RAM & ZFS ARC Memory';
      case DashboardWidgetType.appsUsage:
        return 'Installed Apps Usage';
      case DashboardWidgetType.storagePools:
        return 'Storage Pools Capacity';
      case DashboardWidgetType.diskHealthIo:
        return 'Disk Health & Temps';
      case DashboardWidgetType.networkTraffic:
        return 'Network Interfaces';
      case DashboardWidgetType.alertsJobs:
        return 'Alerts & Active Jobs';
      case DashboardWidgetType.sharesServices:
        return 'SMB Shares & Services';
      case DashboardWidgetType.upsStatus:
        return 'UPS Power Monitor';
    }
  }

  DashboardWidgetConfig copyWith({
    bool? isVisible,
    int? order,
    WidgetCardSize? size,
    bool? isCollapsed,
  }) {
    return DashboardWidgetConfig(
      type: type,
      isVisible: isVisible ?? this.isVisible,
      order: order ?? this.order,
      size: size ?? this.size,
      isCollapsed: isCollapsed ?? this.isCollapsed,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'type': type.index,
      'isVisible': isVisible,
      'order': order,
      'size': size.index,
      'isCollapsed': isCollapsed,
    };
  }

  factory DashboardWidgetConfig.fromMap(Map<String, dynamic> map) {
    final rawType = (map['type'] as num?)?.toInt() ?? 0;
    final clampedType =
        rawType.clamp(0, DashboardWidgetType.values.length - 1);

    final rawSize = (map['size'] as num?)?.toInt() ?? WidgetCardSize.expanded.index;
    final clampedSize = rawSize.clamp(0, WidgetCardSize.values.length - 1);

    return DashboardWidgetConfig(
      type: DashboardWidgetType.values[clampedType],
      isVisible: map['isVisible'] is bool ? map['isVisible'] as bool : true,
      order: (map['order'] as num?)?.toInt() ?? 0,
      size: WidgetCardSize.values[clampedSize],
      isCollapsed:
          map['isCollapsed'] is bool ? map['isCollapsed'] as bool : false,
    );
  }
}
