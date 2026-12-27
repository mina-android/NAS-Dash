/// TrueNAS SCALE 25.10.8 JSON-RPC 2.0 WebSocket constants.
///
/// All API traffic MUST run over encrypted WebSockets (`wss://<host>/api/current`).
/// Deprecated REST `/api/v2.0/*` paths are intentionally removed.
///
/// Note on unsupported methods in TrueNAS 25.10.8:
/// - `disk.smart*`, `smart.*`, `app.stat*`, and `app.log*` do not exist.
/// - Storage operations in NAS Dash are strictly read-only.
class TruenasRpcMethods {
  TruenasRpcMethods._();

  /// Encrypted JSON-RPC 2.0 WebSocket endpoint path (`wss://<host>/api/current`).
  static const String wsApiPath = '/api/current';

  /// Valid Netdata reporting graph names on TrueNAS 25.10.8.
  /// (`zfs_arc_size` and `swap` are intentionally excluded.)
  static const List<String> validNetdataGraphs = [
    'cpu',
    'cputemp',
    'memory',
    'arcsize',
  ];

  // System & Auth
  static const String systemInfo = 'system.info';
  static const String systemReady = 'system.ready';
  static const String systemReboot = 'system.reboot';
  static const String systemShutdown = 'system.shutdown';
  static const String authLoginWithApiKey = 'auth.login_with_api_key';
  static const String authLogin = 'auth.login';
  static const String authMe = 'auth.me';
  static const String authSessions = 'auth.sessions';
  static const String corePing = 'core.ping';
  static const String coreGetJobs = 'core.get_jobs';
  static const String coreSubscribe = 'core.subscribe';
  static const String coreUnsubscribe = 'core.unsubscribe';
  static const String updateStatus = 'update.status';
  static const String updateAvailableVersions = 'update.available_versions';
  static const String auditQuery = 'audit.query';

  // Telemetry, Device & Network
  static const String reportingRealtime = 'reporting.realtime';
  static const String reportingNetdataGetData = 'reporting.netdata_get_data';
  static const String deviceGetInfo = 'device.get_info';
  static const String interfaceQuery = 'interface.query';

  // Alerts
  static const String alertList = 'alert.list';
  static const String alertDismiss = 'alert.dismiss';
  static const String alertRestore = 'alert.restore';

  // Storage (STRICTLY READ-ONLY)
  static const String poolQuery = 'pool.query';
  static const String poolDatasetQuery = 'pool.dataset.query';
  static const String poolSnapshotQuery = 'pool.snapshot.query';
  static const String diskQuery = 'disk.query';
  static const String diskTemperatures = 'disk.temperatures';
  static const String bootGetState = 'boot.get_state';
  static const String upsConfig = 'ups.config';

  // Apps
  static const String appQuery = 'app.query';
  static const String appUpgradeSummary = 'app.upgrade_summary';
  static const String appStart = 'app.start';
  static const String appStop = 'app.stop';
  static const String appRestart = 'app.restart';
  static const String appUpgrade = 'app.upgrade';

  // Shares, Services & Users
  static const String sharingSmbQuery = 'sharing.smb.query';
  static const String filesystemGetAcl = 'filesystem.getacl';
  static const String serviceQuery = 'service.query';
  static const String userQuery = 'user.query';
}

/// Alias kept for searchability across legacy `ApiEndpoints.*` references.
typedef ApiEndpoints = TruenasRpcMethods;
