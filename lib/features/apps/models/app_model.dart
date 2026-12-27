import 'package:flutter/foundation.dart';

/// Shared parser for available upgrade version fields returned by
/// `app.query` and `app.upgrade_summary` on TrueNAS SCALE 25.10.8.
({String? version, String? humanVersion}) parseAvailableUpgradeVersions(
  Map<String, dynamic> json,
) {
  final metadata = json['metadata'] is Map
      ? Map<String, dynamic>.from(json['metadata'] as Map)
      : null;
  final chartMetadata = json['chart_metadata'] is Map
      ? Map<String, dynamic>.from(json['chart_metadata'] as Map)
      : null;

  final availableVersions = json['available_versions_for_upgrade'];
  Map<String, dynamic>? firstAvailable;
  if (availableVersions is List &&
      availableVersions.isNotEmpty &&
      availableVersions.first is Map) {
    firstAvailable = Map<String, dynamic>.from(availableVersions.first as Map);
  }

  String? nonEmpty(dynamic value) {
    final s = value?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  final upHuman = nonEmpty(json['upgrade_human_version']) ??
      nonEmpty(json['latest_human_version']) ??
      nonEmpty(firstAvailable?['human_version']) ??
      nonEmpty(metadata?['latest_version']) ??
      nonEmpty(chartMetadata?['latest_chart_version']);

  final upVer = nonEmpty(json['upgrade_version']) ??
      nonEmpty(json['latest_version']) ??
      nonEmpty(firstAvailable?['version']) ??
      nonEmpty(metadata?['upgrade_version']) ??
      nonEmpty(chartMetadata?['version']);

  return (version: upVer, humanVersion: upHuman);
}

@immutable
class AppExposedPort {
  final int? containerPort;
  final int? hostPort;
  final String protocol;
  final String? hostIp;

  const AppExposedPort({
    this.containerPort,
    this.hostPort,
    this.protocol = 'TCP',
    this.hostIp,
  });

  String get displayLabel {
    final c = containerPort != null ? '$containerPort/$protocol' : protocol;
    if (hostPort != null && hostPort != containerPort) {
      return '$hostPort -> $c';
    }
    return c;
  }
}

@immutable
class AppUpgradeSummary {
  final String appName;
  final String? currentVersion;
  final String? currentHumanVersion;
  final String? latestVersion;
  final String? latestHumanVersion;
  final String? changelog;
  final List<String> availableVersions;
  final Map<String, dynamic> raw;

  const AppUpgradeSummary({
    required this.appName,
    this.currentVersion,
    this.currentHumanVersion,
    this.latestVersion,
    this.latestHumanVersion,
    this.changelog,
    this.availableVersions = const [],
    this.raw = const {},
  });

  factory AppUpgradeSummary.fromJson(
    String appName,
    Map<String, dynamic> json,
  ) {
    final parsed = parseAvailableUpgradeVersions(json);

    final versionsList = <String>[];
    final rawAvail = json['available_versions_for_upgrade'];
    if (rawAvail is List) {
      for (final item in rawAvail.whereType<Map>()) {
        final v = (item['human_version'] ?? item['version'])?.toString().trim();
        if (v != null && v.isNotEmpty) {
          versionsList.add(v);
        }
      }
    }

    String? nonEmpty(dynamic value) {
      final s = value?.toString().trim();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    return AppUpgradeSummary(
      appName: appName,
      currentVersion: nonEmpty(json['current_version']),
      currentHumanVersion: nonEmpty(json['current_human_version']),
      latestVersion: parsed.version,
      latestHumanVersion: parsed.humanVersion,
      changelog: nonEmpty(json['changelog']),
      availableVersions: List.unmodifiable(versionsList),
      raw: Map.unmodifiable(json),
    );
  }
}

@immutable
class TrueNasApp {
  final String id;
  final String name;
  final String state;
  final String version;
  final String humanVersion;
  final bool upgradeAvailable;
  final String? upgradeVersion;
  final String? upgradeHumanVersion;
  final String? icon;
  final String? portalUrl;
  final String? description;
  final Map<String, String> portals;
  final List<AppExposedPort> exposedPorts;
  final String? notes;
  final String? changelog;

  const TrueNasApp({
    required this.id,
    required this.name,
    required this.state,
    required this.version,
    required this.humanVersion,
    required this.upgradeAvailable,
    this.upgradeVersion,
    this.upgradeHumanVersion,
    this.icon,
    this.portalUrl,
    this.description,
    this.portals = const {},
    this.exposedPorts = const [],
    this.notes,
    this.changelog,
  });

  factory TrueNasApp.fromJson(Map<String, dynamic> json) {
    final metadata = json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'] as Map)
        : null;
    final chartMetadata = json['chart_metadata'] is Map
        ? Map<String, dynamic>.from(json['chart_metadata'] as Map)
        : null;

    final portalsMap = <String, String>{};
    final rawPortals = json['portals'];
    if (rawPortals is Map) {
      rawPortals.forEach((key, value) {
        final k = key.toString().trim();
        final v = value?.toString().trim();
        if (k.isNotEmpty && v != null && v.isNotEmpty) {
          portalsMap[k] = v;
        }
      });
    }
    final webPortal = portalsMap.isNotEmpty ? portalsMap.values.first : null;

    final exposedPorts = <AppExposedPort>[];
    final activeWorkloads = json['active_workloads'];
    if (activeWorkloads is Map && activeWorkloads['used_ports'] is List) {
      for (final rawPort in (activeWorkloads['used_ports'] as List).whereType<Map>()) {
        final pMap = Map<String, dynamic>.from(rawPort);
        final cPort = (pMap['container_port'] as num?)?.toInt();
        final proto = (pMap['protocol']?.toString().trim().toUpperCase());
        final effectiveProto = (proto != null && proto.isNotEmpty) ? proto : 'TCP';
        final hostPorts = pMap['host_ports'];
        if (hostPorts is List && hostPorts.isNotEmpty) {
          bool added = false;
          for (final rawHp in hostPorts.whereType<Map>()) {
            final hp = Map<String, dynamic>.from(rawHp);
            final hPort = (hp['host_port'] as num?)?.toInt();
            final hIp = hp['host_ip']?.toString().trim();
            exposedPorts.add(
              AppExposedPort(
                containerPort: cPort,
                hostPort: hPort,
                protocol: effectiveProto,
                hostIp: (hIp != null && hIp.isNotEmpty) ? hIp : null,
              ),
            );
            added = true;
          }
          if (!added) {
            exposedPorts.add(
              AppExposedPort(containerPort: cPort, protocol: effectiveProto),
            );
          }
        } else {
          exposedPorts.add(
            AppExposedPort(containerPort: cPort, protocol: effectiveProto),
          );
        }
      }
    }

    final upgradeInfo = parseAvailableUpgradeVersions(json);

    String? nonEmpty(dynamic value) {
      final s = value?.toString().trim();
      return (s != null && s.isNotEmpty) ? s : null;
    }

    final rawIcon = nonEmpty(metadata?['icon']) ??
        nonEmpty(chartMetadata?['icon']) ??
        nonEmpty(json['icon_url']) ??
        nonEmpty(json['icon']);

    final rawDescription = nonEmpty(metadata?['description']) ??
        nonEmpty(chartMetadata?['description']) ??
        nonEmpty(json['description']);

    return TrueNasApp(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      state: json['state']?.toString() ?? 'STOPPED',
      version: json['version']?.toString() ?? '',
      humanVersion: json['human_version']?.toString() ?? '',
      upgradeAvailable: json['upgrade_available'] as bool? ?? false,
      upgradeVersion: upgradeInfo.version,
      upgradeHumanVersion: upgradeInfo.humanVersion,
      icon: rawIcon,
      portalUrl: webPortal,
      description: rawDescription,
      portals: Map.unmodifiable(portalsMap),
      exposedPorts: List.unmodifiable(exposedPorts),
      notes: nonEmpty(json['notes']),
      changelog: nonEmpty(json['changelog']),
    );
  }

  bool get isRunning => state.toUpperCase() == 'RUNNING';

  TrueNasApp copyWith({
    String? id,
    String? name,
    String? state,
    String? version,
    String? humanVersion,
    bool? upgradeAvailable,
    String? upgradeVersion,
    String? upgradeHumanVersion,
    String? icon,
    String? portalUrl,
    String? description,
    Map<String, String>? portals,
    List<AppExposedPort>? exposedPorts,
    String? notes,
    String? changelog,
  }) {
    return TrueNasApp(
      id: id ?? this.id,
      name: name ?? this.name,
      state: state ?? this.state,
      version: version ?? this.version,
      humanVersion: humanVersion ?? this.humanVersion,
      upgradeAvailable: upgradeAvailable ?? this.upgradeAvailable,
      upgradeVersion: upgradeVersion ?? this.upgradeVersion,
      upgradeHumanVersion: upgradeHumanVersion ?? this.upgradeHumanVersion,
      icon: icon ?? this.icon,
      portalUrl: portalUrl ?? this.portalUrl,
      description: description ?? this.description,
      portals: portals ?? this.portals,
      exposedPorts: exposedPorts ?? this.exposedPorts,
      notes: notes ?? this.notes,
      changelog: changelog ?? this.changelog,
    );
  }
}
