import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/truenas_rpc_client.dart';
import '../../../core/providers/server_connection_provider.dart';
import '../../../core/services/notification_service.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/telemetry_models.dart';

const int _kHistoryMaxSamples = 20;
const Duration _kSlowRefreshInterval = Duration(seconds: 60);

final telemetryProvider =
    StateNotifierProvider<TelemetryNotifier, AsyncValue<TelemetrySnapshot>>(
        (ref) {
  final client = ref.watch(truenasRpcClientProvider);
  return TelemetryNotifier(client, ref);
});

int _compareJobsNewestFirst(Map<String, dynamic> a, Map<String, dynamic> b) {
  int stateRank(Map<String, dynamic> job) {
    final s = job['state']?.toString().toUpperCase() ?? '';
    if (s == 'RUNNING') return 0;
    if (s == 'WAITING') return 1;
    return 2;
  }

  final rankDiff = stateRank(a).compareTo(stateRank(b));
  if (rankDiff != 0) return rankDiff;

  int timeMs(Map<String, dynamic> job) {
    final ts = job['time_started'];
    if (ts is Map && ts[r'$date'] is num) return (ts[r'$date'] as num).toInt();
    if (ts is num) return ts.toInt();
    return 0;
  }

  final timeDiff = timeMs(b).compareTo(timeMs(a));
  if (timeDiff != 0) return timeDiff;

  final idA = (a['id'] as num?)?.toInt() ?? 0;
  final idB = (b['id'] as num?)?.toInt() ?? 0;
  return idB.compareTo(idA);
}

int _compareCoreKeysNaturally(String a, String b) {
  final re = RegExp(r'\d+');
  final ma = re.firstMatch(a);
  final mb = re.firstMatch(b);
  if (ma != null && mb != null) {
    final na = int.tryParse(ma.group(0)!);
    final nb = int.tryParse(mb.group(0)!);
    if (na != null && nb != null && na != nb) return na.compareTo(nb);
  }
  return a.compareTo(b);
}

double? _validTemp(dynamic raw) {
  if (raw is! num) return null;
  final v = raw.toDouble();
  if (v.isNaN || v.isInfinite || v <= 0 || v >= 150) return null;
  return v;
}

double? _validPercent(dynamic raw) {
  if (raw is! num) return null;
  final v = raw.toDouble();
  if (v.isNaN || v.isInfinite) return null;
  return v.clamp(0.0, 100.0);
}

double? _validRate(dynamic raw) {
  if (raw is! num) return null;
  final v = raw.toDouble();
  if (v.isNaN || v.isInfinite || v < 0) return null;
  return v;
}

int? _validNonNegInt(dynamic raw) {
  if (raw is! num) return null;
  final v = raw.toDouble();
  if (v.isNaN || v.isInfinite || v < 0) return null;
  return v.toInt();
}

bool _isVirtualInterface(String name) => isVirtualNetworkInterface(name);

class TelemetryNotifier extends StateNotifier<AsyncValue<TelemetrySnapshot>> {
  final TruenasRpcClient? _client;
  final Ref _ref;

  Timer? _slowTimer;
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  StreamSubscription<Map<String, dynamic>>? _alertsSub;
  StreamSubscription<Map<String, dynamic>>? _jobsSub;

  bool _paused = false;
  bool _isSlowFetching = false;
  bool _isInitialFetching = false;
  Future<void> _alertNotificationChain = Future<void>.value();

  // Rolling 20-sample sparkline buffers
  final List<double> _cpuHistory = [];
  final List<double> _ramHistory = [];
  final List<double> _netRxHistory = [];
  final List<double> _netTxHistory = [];

  // Cached live state merged across realtime & slow refresh
  SystemInfoData? _systemInfo;
  GpuData? _gpuData;
  double? _cpuUsage;
  double? _cpuTemp;
  Map<String, double> _perCoreTempsByKey = {};
  Map<String, double> _perCoreUsageByKey = {};
  int? _ramUsedBytes;
  int? _ramFreeBytes;
  int? _ramCachedBuffersBytes;
  int? _arcSizeBytes;
  int? _arcFreeBytes;
  int? _arcAvailableBytes;
  double? _arcHitRatio;
  int? _swapTotalBytes;
  int? _swapUsedBytes;
  Map<String, dynamic>? _upsConfigRaw;
  Map<String, dynamic>? _upsLiveRaw;
  Map<String, double> _diskTemps = {};
  double? _diskReadBytesPerSec;
  double? _diskWriteBytesPerSec;
  List<Map<String, dynamic>> _pools = [];
  List<Map<String, dynamic>> _apps = [];
  Map<String, Map<String, dynamic>> _alertsById = {};
  List<Map<String, dynamic>> _shares = [];
  List<ServiceItem> _services = [];
  Map<String, Map<String, dynamic>> _jobsById = {};
  Map<String, dynamic>? _bootState;
  List<NetworkInterfaceTelemetry> _networkInterfaces = [];
  DateTime? _lastRealtimeAt;
  DateTime? _lastSlowRefreshAt;

  TelemetryNotifier(this._client, this._ref)
      : super(const AsyncValue.loading()) {
    if (_client != null) {
      _attachSubscriptions();
      _startSlowTimer();
      unawaited(fetchTelemetry());
    }
  }

  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (paused) {
      _slowTimer?.cancel();
      _slowTimer = null;
      _detachSubscriptions();
    } else if (_client != null && mounted) {
      _attachSubscriptions();
      _startSlowTimer();
      unawaited(_fetchSlowData());
    }
  }

  void _startSlowTimer() {
    _slowTimer?.cancel();
    _slowTimer = Timer.periodic(_kSlowRefreshInterval, (_) {
      if (_paused || !mounted || _client == null) return;
      if (_ref.read(serverConnectionProvider).status ==
          ServerConnectionStatus.online) {
        unawaited(_fetchSlowData());
      }
    });
  }

  void _attachSubscriptions() {
    final client = _client;
    if (client == null || _paused) return;
    _detachSubscriptions();

    _realtimeSub = client
        .subscribe(TruenasRpcMethods.reportingRealtime)
        .listen(_handleRealtimeEvent, onError: (Object e) {
      debugPrint('Telemetry realtime stream error: $e');
    });

    _alertsSub = client
        .subscribe(TruenasRpcMethods.alertList)
        .listen(_handleAlertEvent, onError: (Object e) {
      debugPrint('Telemetry alert stream error: $e');
    });

    _jobsSub = client
        .subscribe(TruenasRpcMethods.coreGetJobs)
        .listen(_handleJobEvent, onError: (Object e) {
      debugPrint('Telemetry job stream error: $e');
    });
  }

  void _detachSubscriptions() {
    unawaited(_realtimeSub?.cancel());
    _realtimeSub = null;
    unawaited(_alertsSub?.cancel());
    _alertsSub = null;
    unawaited(_jobsSub?.cancel());
    _jobsSub = null;
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _slowTimer = null;
    _detachSubscriptions();
    super.dispose();
  }

  Future<void> fetchTelemetry({bool silent = false}) async {
    final client = _client;
    if (client == null || _isInitialFetching) return;

    _isInitialFetching = true;
    if (!silent && state.value == null && mounted) {
      state = const AsyncValue.loading();
    }

    try {
      // 1. One-shot system.info (required baseline)
      final sysRaw = await client.call(TruenasRpcMethods.systemInfo);
      if (!mounted) return;
      if (sysRaw is Map) {
        _systemInfo = SystemInfoData.fromJson(Map<String, dynamic>.from(sysRaw));
      } else {
        throw const FormatException('Unexpected system.info response');
      }

      // 2. Parallel one-shot metadata queries & 60s sparkline seed on connect
      await Future.wait([
        _fetchInterfacesAndWolMac(client),
        _fetchGpuInfo(client),
        _fetchUpsConfig(client),
        _fetchInitialAlerts(client),
        _fetchInitialJobs(client),
        _seedHistoryFromNetdata(client),
      ]);
      if (!mounted) return;

      // 3. Initial slow-tier data (disk temps, pools, shares, boot, services, apps)
      await _fetchSlowData();
      if (!mounted) return;

      _emitSnapshot();
    } catch (e, st) {
      if (mounted && state.value == null) {
        state = AsyncValue.error(e, st);
      }
    } finally {
      _isInitialFetching = false;
    }
  }

  Future<void> _fetchInterfacesAndWolMac(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.interfaceQuery);
      if (!mounted || raw is! List) return;

      final existingById = {for (final i in _networkInterfaces) i.id: i};
      final parsed = <NetworkInterfaceTelemetry>[];
      String? discoveredMac;

      for (final entry in raw.whereType<Map>()) {
        final iface = Map<String, dynamic>.from(entry);
        final id = (iface['id'] ?? iface['name'])?.toString().trim() ?? '';
        if (id.isEmpty) continue;

        final st = iface['state'] is Map
            ? Map<String, dynamic>.from(iface['state'] as Map)
            : const <String, dynamic>{};
        final linkState = st['link_state']?.toString().toUpperCase() ?? '';
        final isUp = linkState.contains('UP');
        final activeSubtype = st['active_media_subtype']?.toString().trim() ?? '';
        final linkStatus = activeSubtype.isNotEmpty
            ? '${isUp ? 'UP' : 'DOWN'} • $activeSubtype'
            : (isUp ? 'UP' : (linkState.isNotEmpty ? linkState : 'UNKNOWN'));

        String ip = '';
        final aliases = st['aliases'];
        if (aliases is List) {
          for (final a in aliases.whereType<Map>()) {
            if (a['type'] == 'INET' && a['address'] != null) {
              final addr = a['address'].toString();
              final netmask = a['netmask']?.toString() ?? '24';
              ip = '$addr/$netmask';
              break;
            }
          }
        }

        final linkAddr = st['link_address']?.toString().trim();
        final prev = existingById[id];
        parsed.add(
          NetworkInterfaceTelemetry(
            id: id,
            name: id,
            ipAddress: ip,
            linkStatus: linkStatus,
            isLinkUp: isUp,
            macAddress: (linkAddr != null && linkAddr.isNotEmpty) ? linkAddr : null,
            rxKilobitsPerSec: prev?.rxKilobitsPerSec,
            txKilobitsPerSec: prev?.txKilobitsPerSec,
          ),
        );

        if (!_isVirtualInterface(id) &&
            linkAddr != null &&
            linkAddr.isNotEmpty) {
          if (isUp && discoveredMac == null) {
            discoveredMac = linkAddr;
          } else {
            discoveredMac ??= linkAddr;
          }
        }
      }

      _networkInterfaces = parsed;

      if (discoveredMac != null) {
        final activeServer = _ref.read(activeServerProvider);
        if (activeServer != null) {
          unawaited(
            _ref
                .read(authStateProvider.notifier)
                .updateWolMacIfEmpty(activeServer.id, discoveredMac),
          );
        }
      }
    } catch (e) {
      debugPrint('interface.query failed: $e');
    }
  }

  Future<void> _fetchGpuInfo(TruenasRpcClient client) async {
    try {
      // TrueNAS 25.10.8 device.get_info returns a List of GPU maps.
      final raw = await client.call(
        TruenasRpcMethods.deviceGetInfo,
        const [
          {'type': 'GPU'},
        ],
      );
      if (!mounted) return;

      if (raw is List) {
        final maps = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);
        if (maps.isEmpty) {
          _gpuData = null;
          return;
        }
        final preferred = maps.firstWhere(
          (m) => m['description']?.toString().trim().isNotEmpty == true,
          orElse: () => maps.first,
        );
        _gpuData = GpuData.fromJson(preferred);
      } else if (raw is Map) {
        _gpuData = GpuData.fromJson(Map<String, dynamic>.from(raw));
      } else {
        _gpuData = null;
      }
    } catch (e) {
      debugPrint('device.get_info(GPU) failed: $e');
    }
  }

  Future<void> _fetchUpsConfig(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.upsConfig);
      if (!mounted) return;
      _upsConfigRaw =
          raw is Map ? Map<String, dynamic>.from(raw) : null;
    } catch (e) {
      debugPrint('ups.config failed: $e');
    }
  }

  Future<void> _fetchInitialAlerts(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.alertList);
      if (!mounted || raw is! List) return;

      final nextMap = <String, Map<String, dynamic>>{};
      for (final entry in raw.whereType<Map>()) {
        final alert = Map<String, dynamic>.from(entry);
        final key = (alert['uuid'] ?? alert['id'])?.toString() ?? '';
        if (key.isEmpty) continue;
        nextMap[key] = alert;
        _enqueueAlertNotificationIfActive(alert);
      }
      _alertsById = nextMap;
    } catch (e) {
      debugPrint('alert.list failed: $e');
    }
  }

  Future<void> _fetchInitialJobs(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.coreGetJobs);
      if (!mounted || raw is! List) return;

      final nextMap = <String, Map<String, dynamic>>{};
      for (final entry in raw.whereType<Map>()) {
        final job = Map<String, dynamic>.from(entry);
        final id = job['id']?.toString() ?? '';
        if (id.isNotEmpty) {
          nextMap[id] = job;
        }
      }
      _jobsById = nextMap;
    } catch (e) {
      debugPrint('core.get_jobs failed: $e');
    }
  }

  Future<void> _fetchSlowData() async {
    final client = _client;
    if (client == null || _isSlowFetching || !mounted) return;
    _isSlowFetching = true;

    try {
      await Future.wait([
        _fetchDiskTemperatures(client),
        _fetchPoolsWithUsableUsage(client),
        _fetchShares(client),
        _fetchBootState(client),
        _fetchServices(client),
        _fetchAppsSummary(client),
      ]);
      if (!mounted) return;
      _lastSlowRefreshAt = DateTime.now();
      _emitSnapshot();
    } finally {
      _isSlowFetching = false;
    }
  }

  Future<void> _fetchDiskTemperatures(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.diskTemperatures);
      if (!mounted || raw is! Map) return;
      final temps = <String, double>{};
      raw.forEach((k, v) {
        final t = _validTemp(v);
        if (t != null) temps[k.toString()] = t;
      });
      _diskTemps = temps;
    } catch (e) {
      debugPrint('disk.temperatures failed: $e');
    }
  }

  Future<void> _fetchPoolsWithUsableUsage(TruenasRpcClient client) async {
    try {
      final rawPools = await client.call(TruenasRpcMethods.poolQuery);
      if (!mounted || rawPools is! List) return;

      // Best-effort root datasets for accurate usable capacity.
      final rootDatasets = <String, Map<String, dynamic>>{};
      try {
        final rawDatasets = await client.call(TruenasRpcMethods.poolDatasetQuery);
        if (rawDatasets is List) {
          for (final entry in rawDatasets.whereType<Map>()) {
            final ds = Map<String, dynamic>.from(entry);
            final id = ds['id']?.toString() ?? '';
            if (id.isNotEmpty && !id.contains('/')) {
              rootDatasets[id] = ds;
            }
          }
        }
      } catch (_) {
        // Fallback to raw pool allocated/size below.
      }

      final pools = <Map<String, dynamic>>[];
      for (final entry in rawPools.whereType<Map>()) {
        final pool = Map<String, dynamic>.from(entry);
        final poolName = pool['name']?.toString() ?? '';
        final root = rootDatasets[poolName];
        if (root != null) {
          final usedObj = root['used'];
          final availObj = root['available'];
          final u = usedObj is Map
              ? (usedObj['parsed'] as num?)?.toInt()
              : (usedObj as num?)?.toInt();
          final a = availObj is Map
              ? (availObj['parsed'] as num?)?.toInt()
              : (availObj as num?)?.toInt();
          if (u != null && a != null) {
            pool['usableAllocated'] = u;
            pool['usableFree'] = a;
            pool['usableSize'] = u + a;
          }
        }
        pools.add(pool);
      }

      _pools = pools;
      await _checkPoolCapacityWarnings(pools);
    } catch (e) {
      debugPrint('pool.query failed: $e');
    }
  }

  Future<void> _checkPoolCapacityWarnings(
    List<Map<String, dynamic>> pools,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final threshold = prefs.getInt(kPoolWarningThresholdKey) ?? 85;
      if (threshold <= 0) return;

      for (final pool in pools) {
        final name = pool['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final size = (pool['usableSize'] as num?)?.toDouble() ??
            (pool['size'] as num?)?.toDouble() ??
            0.0;
        final alloc = (pool['usableAllocated'] as num?)?.toDouble() ??
            (pool['allocated'] as num?)?.toDouble() ??
            0.0;
        if (size <= 0) continue;
        final usedPct = (alloc / size * 100).clamp(0.0, 100.0);
        if (usedPct >= threshold) {
          await NotificationService.instance.showPoolCapacityWarning(
            poolName: name,
            usedPercent: usedPct,
            threshold: threshold,
          );
        }
      }
    } catch (e) {
      debugPrint('Pool capacity warning check failed: $e');
    }
  }

  Future<void> _fetchShares(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.sharingSmbQuery);
      if (!mounted || raw is! List) return;
      _shares = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (e) {
      debugPrint('sharing.smb.query failed: $e');
    }
  }

  Future<void> _fetchBootState(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.bootGetState);
      if (!mounted) return;
      _bootState = raw is Map ? Map<String, dynamic>.from(raw) : null;
    } catch (e) {
      debugPrint('boot.get_state failed: $e');
    }
  }

  Future<void> _fetchServices(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.serviceQuery);
      if (!mounted || raw is! List) return;
      _services = raw
          .whereType<Map>()
          .map((e) => ServiceItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    } catch (e) {
      debugPrint('service.query failed: $e');
    }
  }

  Future<void> _fetchAppsSummary(TruenasRpcClient client) async {
    try {
      final raw = await client.call(TruenasRpcMethods.appQuery);
      if (!mounted || raw is! List) return;
      _apps = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(growable: false);
    } catch (e) {
      debugPrint('app.query (dashboard summary) failed: $e');
    }
  }

  /// One-shot batched 60s `reporting.netdata_get_data` seed executed once on
  /// connect when sparkline buffers are not yet populated. Never polled.
  Future<void> _seedHistoryFromNetdata(TruenasRpcClient client) async {
    if (_cpuHistory.length >= 2 && _ramHistory.length >= 2) return;
    try {
      final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final raw = await client.call(
        TruenasRpcMethods.reportingNetdataGetData,
        [
          const [
            {'name': 'cpu'},
            {'name': 'cputemp'},
            {'name': 'memory'},
            {'name': 'arcsize'},
          ],
          {'start': nowSec - 60, 'end': nowSec},
        ],
      );
      if (!mounted || raw is! List) return;
      _applyNetdataSeed(raw);
    } catch (e) {
      debugPrint('reporting.netdata_get_data sparkline seed failed: $e');
    }
  }

  void _applyNetdataSeed(List<dynamic> graphs) {
    final physmem = _systemInfo?.physmem ?? 0;

    for (final entry in graphs) {
      if (entry is! Map) continue;
      final graph = Map<String, dynamic>.from(entry);
      final name = graph['name']?.toString().toLowerCase() ?? '';
      final rawLegend = graph['legend'];
      final rawData = graph['data'];
      if (rawLegend is! List || rawData is! List) continue;
      final legend = rawLegend.map((e) => e.toString().toLowerCase()).toList();

      if (name == 'cpu') {
        var cpuIdx = legend.indexOf('cpu');
        if (cpuIdx < 0) cpuIdx = legend.indexOf('average');
        if (cpuIdx < 0) continue;

        final points = <double>[];
        for (final row in rawData) {
          if (row is! List || cpuIdx >= row.length) continue;
          final v = _validPercent(row[cpuIdx]);
          if (v != null) points.add(v);
        }
        if (points.isNotEmpty) {
          _seedHistoryBuffer(_cpuHistory, points);
          _cpuUsage ??= points.last;
        }
      } else if (name == 'cputemp') {
        var cpuIdx = legend.indexOf('cpu');
        if (cpuIdx < 0) cpuIdx = legend.indexOf('average');
        if (cpuIdx < 0) continue;

        double? latestTemp;
        for (final row in rawData) {
          if (row is! List || cpuIdx >= row.length) continue;
          final v = _validTemp(row[cpuIdx]);
          if (v != null) latestTemp = v;
        }
        if (latestTemp != null) {
          _cpuTemp ??= latestTemp;
        }
      } else if (name == 'memory') {
        final availIdx = legend.indexOf('available');
        if (availIdx < 0 || physmem <= 0) continue;

        final usedPctPoints = <double>[];
        int? latestAvail;
        int? latestUsed;
        for (final row in rawData) {
          if (row is! List || availIdx >= row.length) continue;
          final avail = _validNonNegInt(row[availIdx]);
          if (avail == null) continue;
          final used = (physmem - avail).clamp(0, physmem);
          latestAvail = avail;
          latestUsed = used;
          usedPctPoints.add((used / physmem * 100).clamp(0.0, 100.0));
        }
        if (usedPctPoints.isNotEmpty) {
          _seedHistoryBuffer(_ramHistory, usedPctPoints);
          _ramFreeBytes ??= latestAvail;
          _ramUsedBytes ??= latestUsed;
        }
      } else if (name == 'arcsize') {
        final sizeIdx = legend.indexOf('size');
        if (sizeIdx < 0) continue;

        int? latestSize;
        for (final row in rawData) {
          if (row is! List || sizeIdx >= row.length) continue;
          final v = _validNonNegInt(row[sizeIdx]);
          if (v != null) latestSize = v;
        }
        if (latestSize != null) {
          _arcSizeBytes ??= latestSize;
        }
      }
    }
  }

  void _seedHistoryBuffer(List<double> buffer, List<double> samples) {
    if (buffer.length >= 2 || samples.isEmpty) return;
    final tail = buffer.isEmpty ? const <double>[] : List<double>.from(buffer);
    final budget = (_kHistoryMaxSamples - tail.length).clamp(0, _kHistoryMaxSamples);
    final start = samples.length > budget ? samples.length - budget : 0;
    buffer
      ..clear()
      ..addAll(samples.sublist(start))
      ..addAll(tail);
  }

  @visibleForTesting
  void setSystemInfoForTest(SystemInfoData systemInfo) {
    _systemInfo = systemInfo;
  }

  @visibleForTesting
  void setNetworkInterfacesForTest(List<NetworkInterfaceTelemetry> interfaces) {
    _networkInterfaces = List<NetworkInterfaceTelemetry>.from(interfaces);
  }

  @visibleForTesting
  void applyNetdataSeedForTest(List<dynamic> graphs) {
    _applyNetdataSeed(graphs);
    if (_systemInfo != null) {
      _emitSnapshot();
    }
  }

  @visibleForTesting
  void applyRealtimeFieldsForTest(Map<String, dynamic> fields) {
    _applyRealtimeFields(fields);
  }

  void _handleRealtimeEvent(Map<String, dynamic> event) {
    if (!mounted || _paused) return;

    final rawFields = event['fields'] ?? event['data'] ?? event;
    if (rawFields is! Map) return;
    _applyRealtimeFields(Map<String, dynamic>.from(rawFields));
  }

  void _applyRealtimeFields(Map<String, dynamic> fields) {
    // 1. CPU Usage & Per-Core Temperatures/Usages (mapped by key name, NOT index)
    final cpu = fields['cpu'];
    var hasExplicitCpuAggTemp = false;
    if (cpu is Map) {
      final cpuMap = Map<String, dynamic>.from(cpu);
      final rawAgg = cpuMap['cpu'] ?? cpuMap['average'];
      if (rawAgg is Map) {
        final agg = Map<String, dynamic>.from(rawAgg);
        final usage = _validPercent(agg['usage']);
        if (usage != null) _cpuUsage = usage;
        final aggTemp = _validTemp(agg['temp']);
        if (aggTemp != null) {
          _cpuTemp = aggTemp;
          hasExplicitCpuAggTemp = true;
        }
      } else {
        final usage = _validPercent(cpuMap['usage']);
        if (usage != null) _cpuUsage = usage;
        final topTemp = _validTemp(cpuMap['temp']);
        if (topTemp != null) {
          _cpuTemp = topTemp;
          hasExplicitCpuAggTemp = true;
        }
      }

      final extractedTemps = <String, double>{};
      final extractedUsages = <String, double>{};
      cpuMap.forEach((key, value) {
        final keyLower = key.toLowerCase();
        if (keyLower == 'cpu' || keyLower == 'average') return;
        if (value is Map) {
          final label = int.tryParse(key) != null ? 'core_$key' : key;
          final t = _validTemp(value['temp']);
          if (t != null) {
            extractedTemps[label] = t;
          }
          final u = _validPercent(value['usage']);
          if (u != null) {
            extractedUsages[label] = u;
          }
        }
      });
      if (extractedTemps.isNotEmpty) {
        _mergeCoreTemps(extractedTemps);
        if (!hasExplicitCpuAggTemp && _cpuTemp == null) {
          _cpuTemp = extractedTemps.values.reduce((a, b) => a + b) /
              extractedTemps.length;
        }
      }
      if (extractedUsages.isNotEmpty) {
        _mergeCoreUsages(extractedUsages);
      }
    }

    for (final tempKey in const ['cputemp', 'coretemp', 'temperatures']) {
      final rawTempMap = fields[tempKey];
      if (rawTempMap is Map) {
        final extracted = <String, double>{};
        rawTempMap.forEach((k, v) {
          final kl = k.toString().toLowerCase();
          if (kl == 'cpu' || kl == 'average') {
            final agg = _validTemp(v);
            if (agg != null && !hasExplicitCpuAggTemp) {
              _cpuTemp = agg;
              hasExplicitCpuAggTemp = true;
            }
            return;
          }
          final t = _validTemp(v);
          if (t != null) extracted[k.toString()] = t;
        });
        if (extracted.isNotEmpty) {
          _mergeCoreTemps(extracted);
          // Prefer package/tdie/tctl key for overall CPU temp when available.
          final pkgEntry = extracted.entries.firstWhere(
            (e) {
              final kl = e.key.toLowerCase();
              return kl.contains('package') ||
                  kl.contains('tdie') ||
                  kl.contains('tctl');
            },
            orElse: () => MapEntry(
              '',
              extracted.values.reduce((a, b) => a > b ? a : b),
            ),
          );
          if (!hasExplicitCpuAggTemp) {
            _cpuTemp = pkgEntry.value;
          }
        }
      }
    }

    // 2. Memory, ARC Memory & Swap (flat TrueNAS 25.10.8 keys + legacy fallbacks)
    final memory = fields['memory'];
    if (memory is Map) {
      final memMap = Map<String, dynamic>.from(memory);
      final classes = memMap['classes'] is Map
          ? Map<String, dynamic>.from(memMap['classes'] as Map)
          : null;
      final physical = memMap['physical'] is Map
          ? Map<String, dynamic>.from(memMap['physical'] as Map)
          : null;
      final physMem = physical?['memory'] is Map
          ? Map<String, dynamic>.from(physical!['memory'] as Map)
          : null;

      final totalMem = _validNonNegInt(memMap['physical_memory_total']) ??
          _validNonNegInt(physMem?['total']) ??
          _validNonNegInt(memMap['total']) ??
          (_systemInfo?.physmem ?? 0);

      final unused = _validNonNegInt(memMap['physical_memory_available']) ??
          _validNonNegInt(classes?['unused']) ??
          _validNonNegInt(physMem?['available']) ??
          _validNonNegInt(physMem?['free']) ??
          _validNonNegInt(memMap['available']) ??
          _validNonNegInt(memMap['free']);

      final cache = _validNonNegInt(classes?['cache']) ??
          _validNonNegInt(physMem?['cached']) ??
          _validNonNegInt(memMap['cached']);
      final buffers = _validNonNegInt(classes?['buffers']) ??
          _validNonNegInt(physMem?['buffers']) ??
          _validNonNegInt(memMap['buffers']);
      if (cache != null || buffers != null) {
        _ramCachedBuffersBytes = (cache ?? 0) + (buffers ?? 0);
      }

      if (unused != null) {
        _ramFreeBytes = unused;
        if (totalMem > 0) {
          _ramUsedBytes = (totalMem - unused).clamp(0, totalMem);
        }
      } else {
        final directUsed = _validNonNegInt(physMem?['used']) ??
            _validNonNegInt(memMap['used']);
        if (directUsed != null) {
          _ramUsedBytes = directUsed;
          if (totalMem > 0) {
            _ramFreeBytes = (totalMem - directUsed).clamp(0, totalMem);
          }
        }
      }

      final arcSizeFromMem = _validNonNegInt(memMap['arc_size']) ??
          _validNonNegInt(classes?['arc']) ??
          _validNonNegInt(memMap['arc']);
      if (arcSizeFromMem != null) {
        _arcSizeBytes = arcSizeFromMem;
      }

      final arcFree = _validNonNegInt(memMap['arc_free_memory']);
      if (arcFree != null) {
        _arcFreeBytes = arcFree;
      }

      final arcAvailable = _validNonNegInt(memMap['arc_available_memory']);
      if (arcAvailable != null) {
        _arcAvailableBytes = arcAvailable;
      }

      final swapMap = physical?['swap'] is Map
          ? Map<String, dynamic>.from(physical!['swap'] as Map)
          : (memMap['swap'] is Map
              ? Map<String, dynamic>.from(memMap['swap'] as Map)
              : null);
      if (swapMap != null) {
        final int? swapFree = _validNonNegInt(swapMap['free']);
        final int? swapUsed = _validNonNegInt(swapMap['used']);
        final int? swapTotal = _validNonNegInt(swapMap['total']) ??
            ((swapUsed != null && swapFree != null) ? swapUsed + swapFree : null);
        if (swapUsed != null) _swapUsedBytes = swapUsed;
        if (swapTotal != null) _swapTotalBytes = swapTotal;
      }
    } else if (fields['swap'] is Map) {
      final swapMap = Map<String, dynamic>.from(fields['swap'] as Map);
      final int? swapFree = _validNonNegInt(swapMap['free']);
      final int? swapUsed = _validNonNegInt(swapMap['used']);
      final int? swapTotal = _validNonNegInt(swapMap['total']) ??
          ((swapUsed != null && swapFree != null) ? swapUsed + swapFree : null);
      if (swapUsed != null) _swapUsedBytes = swapUsed;
      if (swapTotal != null) _swapTotalBytes = swapTotal;
    }

    // 3. ZFS ARC Size & computed Hit Ratio
    // TrueNAS 25.10.8 returns 0 for `demand_data_hit_percentage` even when real
    // hits occur, so compute from hit/miss counters whenever available.
    final zfs = fields['zfs'];
    if (zfs is Map) {
      final zfsMap = Map<String, dynamic>.from(zfs);
      final arcSize = _validNonNegInt(zfsMap['arc_size']);
      if (arcSize != null && arcSize > 0) {
        _arcSizeBytes = arcSize;
      }

      final dataHits = _validRate(zfsMap['demand_data_hits_per_second']);
      final dataIoHits =
          _validRate(zfsMap['demand_data_io_hits_per_second']) ?? 0.0;
      final dataMisses = _validRate(zfsMap['demand_data_misses_per_second']);
      final hasDataCounters = dataHits != null && dataMisses != null;
      final dataTotal =
          hasDataCounters ? (dataHits + dataIoHits + dataMisses) : 0.0;

      final metaHits = _validRate(zfsMap['demand_metadata_hits_per_second']);
      final metaIoHits =
          _validRate(zfsMap['demand_metadata_io_hits_per_second']) ?? 0.0;
      final metaMisses =
          _validRate(zfsMap['demand_metadata_misses_per_second']);
      final hasMetaCounters = metaHits != null && metaMisses != null;
      final metaTotal =
          hasMetaCounters ? (metaHits + metaIoHits + metaMisses) : 0.0;

      final totalAccesses = _validRate(zfsMap['demand_accesses_per_second']);

      double? computedHitRatio;
      if (hasDataCounters && dataTotal > 0) {
        computedHitRatio =
            ((dataHits + dataIoHits) / dataTotal * 100).clamp(0.0, 100.0);
      } else if (hasMetaCounters && metaTotal > 0) {
        computedHitRatio =
            ((metaHits + metaIoHits) / metaTotal * 100).clamp(0.0, 100.0);
      } else if (totalAccesses != null && totalAccesses > 0) {
        final combinedHits = (dataHits ?? 0.0) +
            (hasDataCounters ? dataIoHits : 0.0) +
            (metaHits ?? 0.0) +
            (hasMetaCounters ? metaIoHits : 0.0);
        if (combinedHits > 0) {
          computedHitRatio =
              (combinedHits / totalAccesses * 100).clamp(0.0, 100.0);
        }
      } else {
        final legacyHits = _validRate(zfsMap['hits']);
        final legacyMisses = _validRate(zfsMap['misses']);
        if (legacyHits != null &&
            legacyMisses != null &&
            (legacyHits + legacyMisses) > 0) {
          computedHitRatio =
              (legacyHits / (legacyHits + legacyMisses) * 100).clamp(0.0, 100.0);
        } else if (!hasDataCounters && !hasMetaCounters) {
          final rawPct = _validPercent(zfsMap['demand_data_hit_percentage']) ??
              _validPercent(zfsMap['arc_hit_ratio']);
          if (rawPct != null && rawPct > 0) {
            computedHitRatio = rawPct;
          }
        }
      }

      if (computedHitRatio != null) {
        _arcHitRatio = computedHitRatio;
      }
    }

    // 4. Network Interfaces RX/TX rates & rolling buffers
    final ifaces = fields['interfaces'];
    if (ifaces is Map) {
      double totalRxBytes = 0;
      double totalTxBytes = 0;
      double allRxBytes = 0;
      double allTxBytes = 0;
      bool sawPhysicalRate = false;
      bool sawAnyRate = false;

      final updated = _networkInterfaces.map((iface) {
        final rawStat = ifaces[iface.id] ?? ifaces[iface.name];
        if (rawStat is! Map) return iface;
        final stat = Map<String, dynamic>.from(rawStat);
        final rxBps = _validRate(stat['received_bytes_rate']) ??
            _validRate(stat['rx_bytes_rate']);
        final txBps = _validRate(stat['sent_bytes_rate']) ??
            _validRate(stat['tx_bytes_rate']);

        if (rxBps != null || txBps != null) {
          allRxBytes += rxBps ?? 0;
          allTxBytes += txBps ?? 0;
          sawAnyRate = true;
          if (!_isVirtualInterface(iface.id)) {
            totalRxBytes += rxBps ?? 0;
            totalTxBytes += txBps ?? 0;
            sawPhysicalRate = true;
          }
        }

        final rawLinkState = stat['link_state']?.toString().trim().toUpperCase();
        final isUp = rawLinkState != null && rawLinkState.isNotEmpty
            ? rawLinkState.contains('UP')
            : iface.isLinkUp;
        String nextLinkStatus = iface.linkStatus;
        if (rawLinkState != null && rawLinkState.isNotEmpty) {
          if (isUp) {
            final dotIdx = iface.linkStatus.indexOf('•');
            final subtypeSuffix =
                dotIdx != -1 ? iface.linkStatus.substring(dotIdx).trim() : '';
            final speed = _validNonNegInt(stat['speed']);
            if (subtypeSuffix.isNotEmpty) {
              nextLinkStatus = 'UP $subtypeSuffix';
            } else if (speed != null && speed > 0) {
              nextLinkStatus = 'UP • ${speed}Mb/s';
            } else {
              nextLinkStatus = 'UP';
            }
          } else if (rawLinkState.contains('DOWN')) {
            nextLinkStatus = 'DOWN';
          } else {
            nextLinkStatus = rawLinkState.replaceFirst('LINK_STATE_', '');
          }
        }

        return iface.copyWith(
          linkStatus: nextLinkStatus,
          isLinkUp: isUp,
          rxKilobitsPerSec: rxBps != null ? (rxBps * 8) / 1000 : iface.rxKilobitsPerSec,
          txKilobitsPerSec: txBps != null ? (txBps * 8) / 1000 : iface.txKilobitsPerSec,
        );
      }).toList(growable: false);
      _networkInterfaces = updated;

      if (sawPhysicalRate) {
        _pushHistory(_netRxHistory, totalRxBytes);
        _pushHistory(_netTxHistory, totalTxBytes);
      } else if (sawAnyRate) {
        _pushHistory(_netRxHistory, allRxBytes);
        _pushHistory(_netTxHistory, allTxBytes);
      }
    }

    // 5. Disk I/O rates (flat aggregate in TrueNAS 25.10.8 + per-disk fallback)
    final disks = fields['disks'];
    if (disks is Map) {
      final disksMap = Map<String, dynamic>.from(disks);
      final directRead = _validRate(disksMap['read_bytes_rate']) ??
          _validRate(disksMap['read_bytes']);
      final directWrite = _validRate(disksMap['write_bytes_rate']) ??
          _validRate(disksMap['write_bytes']);
      if (directRead != null || directWrite != null) {
        if (directRead != null) _diskReadBytesPerSec = directRead;
        if (directWrite != null) _diskWriteBytesPerSec = directWrite;
      } else {
        double readSum = 0;
        double writeSum = 0;
        bool sawIo = false;
        disksMap.forEach((k, v) {
          if (v is Map) {
            final rb = _validRate(v['read_bytes_rate']) ??
                _validRate(v['read_bytes']);
            final wb = _validRate(v['write_bytes_rate']) ??
                _validRate(v['write_bytes']);
            if (rb != null || wb != null) {
              readSum += rb ?? 0;
              writeSum += wb ?? 0;
              sawIo = true;
            }
          }
        });
        if (sawIo) {
          _diskReadBytesPerSec = readSum;
          _diskWriteBytesPerSec = writeSum;
        }
      }
    }

    // 6. Live Pool Capacities (if reported)
    final livePools = fields['pools'];
    if (livePools is Map && _pools.isNotEmpty) {
      _pools = _pools.map((pool) {
        final name = pool['name']?.toString() ?? '';
        final live = livePools[name];
        if (live is! Map) return pool;
        final merged = Map<String, dynamic>.from(pool);
        final alloc = _validNonNegInt(live['allocated']);
        final free = _validNonNegInt(live['free']);
        final size = _validNonNegInt(live['size']);
        if (alloc != null) merged['allocated'] = alloc;
        if (free != null) merged['free'] = free;
        if (size != null) merged['size'] = size;
        return merged;
      }).toList(growable: false);
    }

    // 7. UPS live telemetry (if present)
    final ups = fields['ups'];
    if (ups is Map && ups.isNotEmpty) {
      _upsLiveRaw = Map<String, dynamic>.from(ups);
    }

    // 8. Push rolling history samples
    if (_cpuUsage != null) {
      _pushHistory(_cpuHistory, _cpuUsage!);
    }
    final physmem = _systemInfo?.physmem ?? 0;
    if (_ramUsedBytes != null && physmem > 0) {
      _pushHistory(
        _ramHistory,
        (_ramUsedBytes! / physmem * 100).clamp(0.0, 100.0),
      );
    }

    _lastRealtimeAt = DateTime.now();
    if (_systemInfo != null) {
      _emitSnapshot();
    }
  }

  void _mergeCoreTemps(Map<String, double> incoming) {
    final merged = Map<String, double>.from(_perCoreTempsByKey)..addAll(incoming);
    final sortedKeys = merged.keys.toList()..sort(_compareCoreKeysNaturally);
    _perCoreTempsByKey = {
      for (final k in sortedKeys) k: merged[k]!,
    };
  }

  void _mergeCoreUsages(Map<String, double> incoming) {
    final merged = Map<String, double>.from(_perCoreUsageByKey)..addAll(incoming);
    final sortedKeys = merged.keys.toList()..sort(_compareCoreKeysNaturally);
    _perCoreUsageByKey = {
      for (final k in sortedKeys) k: merged[k]!,
    };
  }

  void _pushHistory(List<double> buffer, double value) {
    if (value.isNaN || value.isInfinite) return;
    buffer.add(value);
    if (buffer.length > _kHistoryMaxSamples) {
      buffer.removeAt(0);
    }
  }

  void _handleAlertEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final msgType = event['msg']?.toString().toLowerCase() ?? '';
    final id = event['id']?.toString() ?? '';
    final rawFields = event['fields'];

    if (msgType == 'removed' && id.isNotEmpty) {
      _alertsById.remove(id);
      if (_systemInfo != null) _emitSnapshot();
      return;
    }

    if (rawFields is Map) {
      final alert = Map<String, dynamic>.from(rawFields);
      final key = (alert['uuid'] ?? alert['id'] ?? id).toString();
      if (key.isNotEmpty) {
        alert.putIfAbsent('id', () => key);
        _alertsById[key] = alert;
        _enqueueAlertNotificationIfActive(alert);
        if (_systemInfo != null) _emitSnapshot();
      }
    }
  }

  void _enqueueAlertNotificationIfActive(Map<String, dynamic> alert) {
    if (alert['dismissed'] == true) return;
    final uuid = (alert['uuid'] ?? alert['id'])?.toString().trim() ?? '';
    if (uuid.isEmpty) return;
    final level = (alert['level']?.toString().toUpperCase()) ?? 'INFO';
    final formatted =
        alert['formatted']?.toString().trim() ?? 'TrueNAS Alert';

    // Serialize notification dedupe calls to prevent SharedPreferences races.
    _alertNotificationChain = _alertNotificationChain.then((_) async {
      try {
        await NotificationService.instance.showAlertNotification(
          uuid: uuid,
          title: 'TrueNAS Alert ($level)',
          body: formatted,
          level: level,
        );
      } catch (e) {
        debugPrint('Alert notification failed for $uuid: $e');
      }
    });
  }

  void _handleJobEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final msgType = event['msg']?.toString().toLowerCase() ?? '';
    final id = event['id']?.toString() ?? '';
    final rawFields = event['fields'];

    if (msgType == 'removed' && id.isNotEmpty) {
      _jobsById.remove(id);
      if (_systemInfo != null) _emitSnapshot();
      return;
    }

    if (rawFields is Map) {
      final job = Map<String, dynamic>.from(rawFields);
      final key = (job['id'] ?? id).toString();
      if (key.isNotEmpty) {
        job.putIfAbsent('id', () => int.tryParse(key) ?? key);
        _jobsById[key] = job;
        if (_systemInfo != null) _emitSnapshot();
      }
    }
  }

  void _emitSnapshot() {
    if (!mounted || _systemInfo == null) return;

    final sortedJobs = _jobsById.values.toList()..sort(_compareJobsNewestFirst);
    final recentJobs = sortedJobs.take(30).toList(growable: false);

    final upsData = _upsConfigRaw != null || _upsLiveRaw != null
        ? UpsData.fromConfig(_upsConfigRaw ?? const {}, live: _upsLiveRaw)
        : null;

    final snapshot = TelemetrySnapshot(
      systemInfo: _systemInfo!,
      gpuData: _gpuData,
      cpuUsage: _cpuUsage,
      cpuTemp: _cpuTemp,
      perCoreTemps: List.unmodifiable(_perCoreTempsByKey.values),
      perCoreTempsByKey: Map.unmodifiable(_perCoreTempsByKey),
      perCoreUsageByKey: Map.unmodifiable(_perCoreUsageByKey),
      ramUsedBytes: _ramUsedBytes,
      ramTotalBytes: _systemInfo!.physmem,
      ramFreeBytes: _ramFreeBytes,
      ramCachedBuffersBytes: _ramCachedBuffersBytes,
      arcSizeBytes: _arcSizeBytes,
      arcFreeBytes: _arcFreeBytes,
      arcAvailableBytes: _arcAvailableBytes,
      arcHitRatio: _arcHitRatio,
      swapTotalBytes: _swapTotalBytes,
      swapUsedBytes: _swapUsedBytes,
      upsData: upsData,
      diskTemps: Map.unmodifiable(_diskTemps),
      diskReadBytesPerSec: _diskReadBytesPerSec,
      diskWriteBytesPerSec: _diskWriteBytesPerSec,
      pools: List.unmodifiable(_pools),
      apps: List.unmodifiable(_apps),
      alerts: List.unmodifiable(_alertsById.values),
      shares: List.unmodifiable(_shares),
      services: List.unmodifiable(_services),
      jobs: recentJobs,
      bootState: _bootState,
      networkInterfaces: List.unmodifiable(_networkInterfaces),
      cpuHistory: List.unmodifiable(_cpuHistory),
      ramHistory: List.unmodifiable(_ramHistory),
      netRxHistory: List.unmodifiable(_netRxHistory),
      netTxHistory: List.unmodifiable(_netTxHistory),
      lastRealtimeAt: _lastRealtimeAt,
      lastSlowRefreshAt: _lastSlowRefreshAt,
    );

    state = AsyncValue.data(snapshot);
  }

  Future<bool> dismissAlert(String uuid) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.call(TruenasRpcMethods.alertDismiss, [uuid]);
      await NotificationService.instance.cancelNotificationByUuid(uuid);
      if (!mounted) return true;
      final existing = _alertsById[uuid];
      if (existing != null) {
        _alertsById[uuid] = Map<String, dynamic>.from(existing)
          ..['dismissed'] = true;
        _emitSnapshot();
      } else {
        await _fetchInitialAlerts(client);
        _emitSnapshot();
      }
      return true;
    } catch (e) {
      debugPrint('alert.dismiss failed: $e');
      return false;
    }
  }

  Future<bool> restoreAlert(String uuid) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.call(TruenasRpcMethods.alertRestore, [uuid]);
      if (!mounted) return true;
      final existing = _alertsById[uuid];
      if (existing != null) {
        _alertsById[uuid] = Map<String, dynamic>.from(existing)
          ..['dismissed'] = false;
        _emitSnapshot();
      } else {
        await _fetchInitialAlerts(client);
        _emitSnapshot();
      }
      return true;
    } catch (e) {
      debugPrint('alert.restore failed: $e');
      return false;
    }
  }

  Future<void> dismissAllAlerts(List<String> uuids) async {
    final client = _client;
    if (client == null) return;
    for (final u in uuids) {
      try {
        await client.call(TruenasRpcMethods.alertDismiss, [u]);
        await NotificationService.instance.cancelNotificationByUuid(u);
        final existing = _alertsById[u];
        if (existing != null) {
          _alertsById[u] = Map<String, dynamic>.from(existing)
            ..['dismissed'] = true;
        }
      } catch (e) {
        debugPrint('alert.dismiss failed for $u: $e');
      }
    }
    if (mounted) _emitSnapshot();
  }
}
