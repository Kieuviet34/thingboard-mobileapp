import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Coalescing window for live WebSocket bursts in [SensorMapController].
/// Uses 160 ms on real sockets and `Duration.zero` under fake test channels
/// unless explicitly overridden.
final sensorMapWsCoalesceDurationProvider = Provider<Duration>((ref) {
  final isLiveSocket = identical(
    ref.watch(wsChannelFactoryProvider),
    WebSocketChannel.connect,
  );
  return isLiveSocket ? const Duration(milliseconds: 160) : Duration.zero;
});

/// Operational status bucket for the 4 Command Center counter cards & map pins.
enum SensorNodeStatus { active, alarm, watch, offline }

/// Enriched sensor node combining device info, geo coordinates, primary reading, and alarm state.
@immutable
class SensorMapNode {
  const SensorMapNode({
    required this.device,
    required this.status,
    required this.snapshot,
    this.geoPoint,
    this.activeAlarm,
    this.provinceUnit,
    this.ward,
    this.regionInfo = const DeviceRegionInfo.unassigned(),
  });

  final TbDeviceInfo device;
  final SensorNodeStatus status;
  final SimplifiedTelemetrySnapshot snapshot;
  final SensorGeoPoint? geoPoint;
  final TbAlarmInfo? activeAlarm;
  final VietnamAdminUnit? provinceUnit;
  final String? ward;
  final DeviceRegionInfo regionInfo;

  bool get hasCoordinates => geoPoint != null;

  String get subtitle {
    final addr = geoPoint?.address;
    if (addr != null && addr.isNotEmpty) return addr;
    if (device.label.trim().isNotEmpty) return device.label.trim();
    return device.type.isNotEmpty ? device.type : 'Sensor';
  }

  String localizedStatus({required bool isVi}) => switch (status) {
    SensorNodeStatus.active => isVi ? 'Hoạt động' : 'Active',
    SensorNodeStatus.alarm => isVi ? 'Báo động' : 'Alarm',
    SensorNodeStatus.watch => isVi ? 'Theo dõi' : 'Watch',
    SensorNodeStatus.offline => isVi ? 'Ngoại tuyến' : 'Offline',
  };

  bool matchesSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return true;
    final statusTerms = switch (status) {
      SensorNodeStatus.active => const [
        'active',
        'online',
        'hoạt động',
        'trực tuyến',
      ],
      SensorNodeStatus.alarm => const [
        'alarm',
        'critical',
        'báo động',
        'nguy hiểm',
      ],
      SensorNodeStatus.watch => const [
        'watch',
        'warning',
        'theo dõi',
        'cảnh báo',
      ],
      SensorNodeStatus.offline => const [
        'offline',
        'ngoại tuyến',
        'mất kết nối',
      ],
    };
    return matchesSearchTokens(trimmed, <String?>[
      device.name,
      device.label,
      device.type,
      device.ownerName,
      subtitle,
      geoPoint?.address,
      badgeValue,
      ...statusTerms,
      ...regionInfo.searchableTerms,
      if (provinceUnit != null) ...provinceUnit!.searchableTerms,
    ]);
  }

  String get badgeValue {
    if (!device.active && snapshot.primaryHeadlineBadge == null) {
      return 'Offline';
    }
    return snapshot.primaryHeadlineBadge ??
        (device.active ? 'Online' : 'Offline');
  }
}

/// Aggregated Sensor Map Command Center snapshot.
@immutable
class SensorMapSnapshot {
  const SensorMapSnapshot({
    required this.nodes,
    this.isLiveStreaming = false,
    this.lastLiveUpdateMs,
  });

  final List<SensorMapNode> nodes;
  final bool isLiveStreaming;
  final int? lastLiveUpdateMs;

  List<SensorMapNode> get mappedNodes =>
      nodes.where((n) => n.hasCoordinates).toList(growable: false);

  List<SensorMapNode> get unmappedNodes =>
      nodes.where((n) => !n.hasCoordinates).toList(growable: false);

  int get activeCount =>
      nodes.where((n) => n.status == SensorNodeStatus.active).length;

  int get alarmCount =>
      nodes.where((n) => n.status == SensorNodeStatus.alarm).length;

  int get watchCount =>
      nodes.where((n) => n.status == SensorNodeStatus.watch).length;

  int get offlineCount =>
      nodes.where((n) => n.status == SensorNodeStatus.offline).length;

  /// Sensors requiring operator attention (Alarm -> Watch -> Offline), sorted by priority.
  List<SensorMapNode> get actionRequiredNodes {
    final priority = nodes
        .where((n) => n.status != SensorNodeStatus.active)
        .toList(growable: false);
    final sorted = [...priority]
      ..sort((a, b) {
        int rank(SensorNodeStatus s) => switch (s) {
          SensorNodeStatus.alarm => 0,
          SensorNodeStatus.watch => 1,
          SensorNodeStatus.offline => 2,
          SensorNodeStatus.active => 3,
        };
        final cmp = rank(a.status).compareTo(rank(b.status));
        if (cmp != 0) return cmp;
        return a.device.name.compareTo(b.device.name);
      });
    return sorted;
  }

  /// Distinct device types present for category filter chips.
  List<String> get availableTypes {
    final set = <String>{
      for (final n in nodes)
        if (n.device.type.trim().isNotEmpty) n.device.type.trim(),
    };
    final list = set.toList()..sort();
    return list;
  }
}

class _TimestampedValue {
  const _TimestampedValue({required this.value, required this.ts});

  final Object? value;
  final int ts;
}

class _LiveSensorRecord {
  _LiveSensorRecord({
    required this.device,
    required this.attributes,
    required this.latestTs,
    this.activeTs = 0,
  });

  TbDeviceInfo device;
  final Map<String, _TimestampedValue> attributes;
  final Map<String, TbTsPoint> latestTs;
  int activeTs;
}

/// Controller fetching batch sensor coordinates + primary readings via `entitiesQuery/find`
/// (in Live mode) or `DeviceRepository` + `TelemetryRepository` (in Demo / test mode),
/// streaming real-time WebSocket `ENTITY_DATA` + `ALARM_DATA` updates in Live mode,
/// and supporting `SERVER_SCOPE` coordinate updates.
class SensorMapController extends AutoDisposeAsyncNotifier<SensorMapSnapshot> {
  CancelToken? _cancelToken;
  StreamSubscription<Map<String, dynamic>>? _entityDataSub;
  StreamSubscription<Map<String, dynamic>>? _alarmDataSub;
  Timer? _wsCoalesceTimer;
  int _buildGen = 0;

  final Map<String, _LiveSensorRecord> _recordsById = {};
  final Map<String, SensorMapNode> _nodesById = {};
  final Map<String, TbAlarmInfo> _activeAlarmsById = {};
  final Set<String> _dirtyDeviceIds = {};
  bool _alarmsDirty = false;

  static const Set<String> _coordinateKeys = {
    'latitude',
    'longitude',
    'lat',
    'lon',
    'lng',
    'xpos',
    'x_pos',
    'ypos',
    'y_pos',
  };

  /// Location & threshold attributes stored in `SERVER_ATTRIBUTE` (plus `active`).
  static const List<String> _serverAttributeKeys = [
    'active',
    'latitude',
    'longitude',
    'lat',
    'lon',
    'lng',
    'xPos',
    'yPos',
    'address',
    'location',
    'province',
    'ward',
    'city',
    'region',
    'area',
    'zone',
    'watchThreshold',
    'dangerThreshold',
    'install_height_cm',
    'threshold_pct',
    'threshold_rate',
    'firmwareVersion',
  ];

  /// Desired configuration & threshold keys stored in `SHARED_ATTRIBUTE`.
  static const List<String> _sharedAttributeKeys = [
    'latitude',
    'longitude',
    'address',
    'province',
    'region',
    'watchThreshold',
    'dangerThreshold',
    'install_height_cm',
    'threshold_pct',
    'threshold_rate',
    'watch_enter_pct_of_threshold',
    'watch_exit_pct_of_threshold',
    'watch_enter_pct_threshold_rate',
    'watch_rise_enter_pct',
  ];

  /// Device-reported GPS, region, firmware, and `active_*` config keys in `CLIENT_ATTRIBUTE`.
  static const List<String> _clientAttributeKeys = [
    'latitude',
    'longitude',
    'lat',
    'lon',
    'lng',
    'xPos',
    'yPos',
    'address',
    'location',
    'province',
    'ward',
    'city',
    'region',
    'area',
    'zone',
    'active_install_height_cm',
    'active_threshold_pct',
    'active_threshold_rate',
    'active_watch_enter_pct_of_threshold',
    'active_watch_exit_pct_of_threshold',
    'active_watch_enter_pct_threshold_rate',
    'active_watch_rise_enter_pct',
    'firmwareVersion',
  ];

  static const List<String> _liveTimeseriesKeys = [
    'latitude',
    'longitude',
    'lat',
    'lon',
    'lng',
    'waterLevel',
    'water_level',
    'water_level_cm',
    'water_level_pct',
    'water_distance_cm',
    'level',
    'risingRate',
    'rateOfRise',
    'rate_of_rise_cm_per_min',
    'rate_of_rise_cm_h',
    'report_type',
    'mode',
    'state',
    'sensor_state',
    'watch_mode',
    'flowRate',
    'flow_rate',
    'rainfall',
    'temperature',
    'temperature_c',
    'humidity',
    'power',
    'voltage',
    'speed',
    'battery',
    'batteryLevel',
    'battery_pct',
    'battery_mv',
    'vbat',
    'rssi',
    'rssi_dbm',
    'current_fw_version',
    'fw_state',
  ];

  void _cleanupSubscriptions() {
    _buildGen++;
    _wsCoalesceTimer?.cancel();
    _wsCoalesceTimer = null;
    _dirtyDeviceIds.clear();
    _alarmsDirty = false;
    _cancelToken?.cancel('Rebuilding or disposing sensor map');
    _cancelToken = null;
    final eSub = _entityDataSub;
    _entityDataSub = null;
    if (eSub != null) {
      unawaited(eSub.cancel());
    }
    final aSub = _alarmDataSub;
    _alarmDataSub = null;
    if (aSub != null) {
      unawaited(aSub.cancel());
    }
  }

  @override
  Future<SensorMapSnapshot> build() async {
    _cleanupSubscriptions();
    final gen = _buildGen;
    ref.onDispose(_cleanupSubscriptions);

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    final sessionScope = ref.watch(
      serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
    );
    final isLiveMode = sessionScope.$1 == SessionMode.live;
    final deviceRepo = ref.watch(deviceRepositoryProvider);
    final telemetryRepo = ref.watch(telemetryRepositoryProvider);
    final alarmRepo = ref.watch(alarmRepositoryProvider);

    ref.listen<Map<String, TbAlarmInfo>>(alarmMutationOverlayProvider, (
      _,
      overlay,
    ) {
      if (state.isLoading || !state.hasValue || overlay.isEmpty) return;
      var changed = false;
      for (final entry in overlay.entries) {
        final mutated = entry.value;
        if (mutated.isActive) {
          if (_activeAlarmsById[entry.key] != mutated) {
            _activeAlarmsById[entry.key] = mutated;
            changed = true;
          }
        } else if (_activeAlarmsById.remove(entry.key) != null) {
          changed = true;
        }
      }
      if (changed) {
        final cur = state.valueOrNull;
        if (cur != null) {
          state = AsyncData(
            _composeSnapshot(
              isLiveStreaming: cur.isLiveStreaming,
              lastLiveUpdateMs: cur.lastLiveUpdateMs,
            ),
          );
        }
      }
    });

    final alarmsFuture = () async {
      try {
        final page = await alarmRepo.getAlarms(
          const PageQuery(page: 0, pageSize: 100),
          const TbAlarmFilter(),
          cancelToken: cancelToken,
        );
        final overlay = ref.read(alarmMutationOverlayProvider);
        return <TbAlarmInfo>[
          for (final a in page.data)
            if (overlay[a.id] case final m?)
              if (m.isActive)
                a.copyWith(
                  acknowledged: a.acknowledged || m.acknowledged,
                  cleared: a.cleared || m.cleared,
                )
              else
                ...const <TbAlarmInfo>[]
            else if (a.isActive)
              a,
        ];
      } catch (_) {
        return const <TbAlarmInfo>[];
      }
    }();

    List<_LiveSensorRecord>? records;
    if (deviceRepo is RestDeviceRepository) {
      final client = ref.watch(tbApiClientProvider);
      final entitiesFuture = () async {
        try {
          return await _fetchViaEntitiesQuery(
            client: client,
            cancelToken: cancelToken,
          );
        } on TbFailure catch (e) {
          if (e.isCancelled) rethrow;
          // Fall through to standard repository fetch if entitiesQuery is unavailable.
          return null;
        }
      }();

      final results = await Future.wait<Object?>([
        alarmsFuture,
        entitiesFuture,
      ]);
      final activeAlarms = results[0]! as List<TbAlarmInfo>;
      records = results[1] as List<_LiveSensorRecord>?;

      _recordsById.clear();
      _activeAlarmsById
        ..clear()
        ..addEntries(activeAlarms.map((a) => MapEntry(a.id, a)));

      if (records != null) {
        for (final r in records) {
          _recordsById[r.device.id] = r;
        }
        if (isLiveMode && gen == _buildGen) {
          _startLiveWebSocketSubscriptions(gen);
        }
        return _composeSnapshot(isLiveStreaming: false);
      }

      final fallbackRecords = await _fetchViaRepositories(
        deviceRepo: deviceRepo,
        telemetryRepo: telemetryRepo,
        cancelToken: cancelToken,
      );
      for (final r in fallbackRecords) {
        _recordsById[r.device.id] = r;
      }
      if (isLiveMode && gen == _buildGen) {
        _startLiveWebSocketSubscriptions(gen);
      }
      return _composeSnapshot(isLiveStreaming: false);
    }

    final repoFuture = _fetchViaRepositories(
      deviceRepo: deviceRepo,
      telemetryRepo: telemetryRepo,
      cancelToken: cancelToken,
    );
    final results = await Future.wait<Object>([alarmsFuture, repoFuture]);
    final activeAlarms = results[0] as List<TbAlarmInfo>;
    records = results[1] as List<_LiveSensorRecord>;

    _recordsById.clear();
    _nodesById.clear();
    _activeAlarmsById
      ..clear()
      ..addEntries(activeAlarms.map((a) => MapEntry(a.id, a)));
    for (final r in records) {
      _recordsById[r.device.id] = r;
    }

    return _composeSnapshot(isLiveStreaming: false);
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {
      // Build errors are already captured in provider state.
    }
  }

  /// Updates or removes an alarm in place when acknowledged/cleared from the UI.
  void applyAlarmMutation(TbAlarmInfo updated) {
    if (updated.id.isEmpty) return;
    if (updated.isActive) {
      _activeAlarmsById[updated.id] = updated;
    } else {
      _activeAlarmsById.remove(updated.id);
    }
    if (state.isLoading || !state.hasValue) return;
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      _composeSnapshot(
        isLiveStreaming: current.isLiveStreaming,
        lastLiveUpdateMs: current.lastLiveUpdateMs,
      ),
    );
  }

  /// Saves `SERVER_SCOPE` `latitude`, `longitude`, and optional `address`/`province`/`ward`
  /// for a device, and optionally renames the device (e.g. `HN-CN-001`).
  Future<void> saveSensorCoordinates({
    required String deviceId,
    required double latitude,
    required double longitude,
    String? address,
    String? province,
    String? ward,
    String? renameTo,
  }) async {
    final entityId = EntityId(entityType: EntityType.device, id: deviceId);
    final payload = <String, dynamic>{
      'latitude': latitude,
      'longitude': longitude,
      if (address != null && address.trim().isNotEmpty)
        'address': address.trim(),
      if (province != null && province.trim().isNotEmpty)
        'province': province.trim(),
      if (ward != null && ward.trim().isNotEmpty) 'ward': ward.trim(),
    };
    await ref
        .read(telemetryRepositoryProvider)
        .saveAttributes(entityId, TbAttributeScope.serverScope, payload);

    try {
      final trimmedName = renameTo?.trim();
      if (trimmedName != null && trimmedName.isNotEmpty) {
        await ref
            .read(deviceRepositoryProvider)
            .updateDeviceDetails(deviceId, name: trimmedName);
        ref.invalidate(deviceDetailsProvider(deviceId));
        ref.invalidate(devicesListProvider);
      }
    } finally {
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.serverScope,
        )),
      );
      await refresh();
    }
  }

  static const int _maxEntityQueryPages = 20;

  /// Compact live WebSocket key set (19 keys vs 96) covering real-time status,
  /// coordinates, flood water level/rate/mode, battery, and signal updates.
  static const List<String> _liveWsServerAttrKeys = [
    'active',
    'latitude',
    'longitude',
  ];

  static const List<String> _liveWsTimeseriesKeys = [
    'latitude',
    'longitude',
    'waterLevel',
    'water_level_cm',
    'water_level_pct',
    'risingRate',
    'rate_of_rise_cm_per_min',
    'report_type',
    'watch_mode',
    'temperature',
    'battery_pct',
    'battery_mv',
    'batteryLevel',
    'vbat',
    'rssi',
    'rssi_dbm',
  ];

  static List<Map<String, dynamic>> _buildLatestValueKeySpecs() {
    return <Map<String, dynamic>>[
      for (final k in _serverAttributeKeys)
        {'type': 'SERVER_ATTRIBUTE', 'key': k},
      for (final k in _sharedAttributeKeys)
        {'type': 'SHARED_ATTRIBUTE', 'key': k},
      for (final k in _clientAttributeKeys)
        {'type': 'CLIENT_ATTRIBUTE', 'key': k},
      for (final k in _liveTimeseriesKeys) {'type': 'TIME_SERIES', 'key': k},
    ];
  }

  static List<Map<String, dynamic>> _buildLiveWsKeySpecs() {
    return <Map<String, dynamic>>[
      for (final k in _liveWsServerAttrKeys)
        {'type': 'SERVER_ATTRIBUTE', 'key': k},
      for (final k in _liveWsTimeseriesKeys) {'type': 'TIME_SERIES', 'key': k},
    ];
  }

  void _startLiveWebSocketSubscriptions(int gen) {
    final ws = ref.read(telemetryWsServiceProvider);
    final latestSpecs = _buildLiveWsKeySpecs();

    final entityStream = ws.subscribe(
      type: WsCommandType.entityData,
      payload: <String, dynamic>{
        'query': <String, dynamic>{
          'entityFilter': const <String, dynamic>{
            'type': 'entityType',
            'entityType': 'DEVICE',
          },
          'entityFields': const <Map<String, dynamic>>[
            {'type': 'ENTITY_FIELD', 'key': 'name'},
            {'type': 'ENTITY_FIELD', 'key': 'type'},
            {'type': 'ENTITY_FIELD', 'key': 'label'},
            {'type': 'ENTITY_FIELD', 'key': 'createdTime'},
          ],
          'latestValues': latestSpecs,
          // ThingsBoard caps EntityDataQuery pageSize at 100.
          'pageLink': const <String, dynamic>{
            'pageSize': 100,
            'page': 0,
            'sortOrder': <String, dynamic>{
              'key': {'type': 'ENTITY_FIELD', 'key': 'name'},
              'direction': 'ASC',
            },
          },
        },
        'latestCmd': <String, dynamic>{'keys': latestSpecs},
      },
    );

    final alarmStream = ws.subscribe(
      type: WsCommandType.alarmData,
      payload: const <String, dynamic>{
        'query': <String, dynamic>{
          'entityFilter': <String, dynamic>{
            'type': 'entityType',
            'entityType': 'DEVICE',
          },
          'pageLink': <String, dynamic>{
            'pageSize': 100,
            'page': 0,
            'statusList': <String>['ACTIVE'],
          },
        },
      },
    );

    _entityDataSub = entityStream.listen((frame) {
      if (gen != _buildGen || state.isLoading || !state.hasValue) return;
      final dirty = _foldEntityDataFrame(frame);
      if (dirty.isNotEmpty) {
        _dirtyDeviceIds.addAll(dirty);
        _scheduleWsFlush(gen);
      }
    }, onError: (_) {});

    _alarmDataSub = alarmStream.listen((frame) {
      if (gen != _buildGen || state.isLoading || !state.hasValue) return;
      if (_foldAlarmDataFrame(frame)) {
        _alarmsDirty = true;
        _scheduleWsFlush(gen);
      }
    }, onError: (_) {});
  }

  void _scheduleWsFlush(int gen) {
    final delay = ref.read(sensorMapWsCoalesceDurationProvider);
    if (delay == Duration.zero) {
      _flushPendingWsUpdates(gen);
      return;
    }
    if (_wsCoalesceTimer != null) return;
    _wsCoalesceTimer = Timer(delay, () {
      _wsCoalesceTimer = null;
      _flushPendingWsUpdates(gen);
    });
  }

  void _flushPendingWsUpdates(int gen) {
    if (gen != _buildGen || state.isLoading || !state.hasValue) return;
    if (_dirtyDeviceIds.isEmpty && !_alarmsDirty) return;
    final dirtyIds = _alarmsDirty ? null : Set<String>.of(_dirtyDeviceIds);
    _dirtyDeviceIds.clear();
    _alarmsDirty = false;
    state = AsyncData(
      _composeSnapshot(
        isLiveStreaming: true,
        lastLiveUpdateMs: DateTime.now().millisecondsSinceEpoch,
        dirtyIds: dirtyIds,
      ),
    );
  }

  Set<String> _foldEntityDataFrame(Map<String, dynamic> frame) {
    final dataRows =
        (frame['data'] as Map<String, dynamic>?)?['data'] as List<dynamic>? ??
        const <dynamic>[];
    final updateRows = frame['update'] as List<dynamic>? ?? const <dynamic>[];
    if (dataRows.isEmpty && updateRows.isEmpty) return const <String>{};

    final dirtyIds = <String>{};
    for (final row in [...dataRows, ...updateRows]) {
      if (row is! Map<String, dynamic>) continue;
      final entityObj = EntityId.maybeFromJson(row['entityId']);
      if (entityObj == null || entityObj.id.isEmpty) continue;

      final existing = _recordsById[entityObj.id];
      final parsed = _parseEntityRow(entityObj.id, row, existing: existing);
      if (parsed != null) {
        _recordsById[entityObj.id] = parsed;
        dirtyIds.add(entityObj.id);
      }
    }
    return dirtyIds;
  }

  bool _foldAlarmDataFrame(Map<String, dynamic> frame) {
    final dataObj = frame['data'] as Map<String, dynamic>?;
    final dataRows = dataObj?['data'] as List<dynamic>?;
    final updateRows = frame['update'] as List<dynamic>? ?? const <dynamic>[];
    if (dataRows == null && updateRows.isEmpty) return false;

    if (dataRows != null) {
      _activeAlarmsById.clear();
      for (final raw in dataRows.whereType<Map<String, dynamic>>()) {
        final alarm = TbAlarmInfo.fromJson(raw);
        if (alarm.id.isNotEmpty && alarm.isActive) {
          _activeAlarmsById[alarm.id] = alarm;
        }
      }
    }

    for (final raw in updateRows.whereType<Map<String, dynamic>>()) {
      final alarm = TbAlarmInfo.fromJson(raw);
      if (alarm.id.isEmpty) continue;
      if (alarm.isActive) {
        _activeAlarmsById[alarm.id] = alarm;
      } else {
        _activeAlarmsById.remove(alarm.id);
      }
    }
    return true;
  }

  SensorMapSnapshot _composeSnapshot({
    required bool isLiveStreaming,
    int? lastLiveUpdateMs,
    Set<String>? dirtyIds,
  }) {
    final activeAlarms = _activeAlarmsById.values.toList(growable: false);
    if (dirtyIds == null) {
      _nodesById.clear();
      for (final record in _recordsById.values) {
        _nodesById[record.device.id] = _buildNodeFromRecord(
          record,
          activeAlarms,
        );
      }
    } else {
      for (final id in dirtyIds) {
        final record = _recordsById[id];
        if (record != null) {
          _nodesById[id] = _buildNodeFromRecord(record, activeAlarms);
        }
      }
    }
    final nodes = <SensorMapNode>[
      for (final record in _recordsById.values)
        _nodesById[record.device.id] ??= _buildNodeFromRecord(
          record,
          activeAlarms,
        ),
    ];
    return SensorMapSnapshot(
      nodes: nodes,
      isLiveStreaming: isLiveStreaming,
      lastLiveUpdateMs: lastLiveUpdateMs,
    );
  }

  Future<List<_LiveSensorRecord>> _fetchViaEntitiesQuery({
    required TbApiClient client,
    required CancelToken cancelToken,
  }) async {
    final records = <_LiveSensorRecord>[];
    final latestSpecs = _buildLatestValueKeySpecs();
    // shortcut: caps map bootstrap at 20 pages (2,000 devices), add viewport/cluster queries if tenants exceed 2,000 devices.
    for (var page = 0; page < _maxEntityQueryPages; page++) {
      if (cancelToken.isCancelled) break;
      final response = await client.post<Map<String, dynamic>>(
        '/api/entitiesQuery/find',
        data: <String, dynamic>{
          'entityFilter': const <String, dynamic>{
            'type': 'entityType',
            'entityType': 'DEVICE',
          },
          'entityFields': const <Map<String, dynamic>>[
            {'type': 'ENTITY_FIELD', 'key': 'name'},
            {'type': 'ENTITY_FIELD', 'key': 'type'},
            {'type': 'ENTITY_FIELD', 'key': 'label'},
            {'type': 'ENTITY_FIELD', 'key': 'createdTime'},
          ],
          'latestValues': latestSpecs,
          // ThingsBoard caps EntityDataQuery pageSize at 100.
          'pageLink': <String, dynamic>{
            'pageSize': 100,
            'page': page,
            'sortOrder': const <String, dynamic>{
              'key': {'type': 'ENTITY_FIELD', 'key': 'name'},
              'direction': 'ASC',
            },
          },
        },
        cancelToken: cancelToken,
      );

      final raw = response.data ?? const <String, dynamic>{};
      final rows = raw['data'] as List<dynamic>? ?? const <dynamic>[];
      if (rows.isEmpty) break;

      for (final row in rows.whereType<Map<String, dynamic>>()) {
        final entityObj = EntityId.maybeFromJson(row['entityId']);
        if (entityObj == null || entityObj.id.isEmpty) continue;
        final parsed = _parseEntityRow(entityObj.id, row);
        if (parsed != null) {
          records.add(parsed);
        }
      }
      if (raw['hasNext'] != true) break;
    }

    return records;
  }

  static bool? _tryParseBool(Object? raw) {
    if (raw is bool) return raw;
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (normalized == 'true') return true;
      if (normalized == 'false') return false;
    }
    return null;
  }

  _LiveSensorRecord? _parseEntityRow(
    String deviceId,
    Map<String, dynamic> row, {
    _LiveSensorRecord? existing,
  }) {
    final latest = row['latest'] as Map<String, dynamic>? ?? const {};
    final fields = latest['ENTITY_FIELD'] as Map<String, dynamic>? ?? const {};
    final serverAttrs =
        latest['SERVER_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
    final sharedAttrs =
        latest['SHARED_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
    final clientAttrs =
        latest['CLIENT_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
    final tsMap = latest['TIME_SERIES'] as Map<String, dynamic>? ?? const {};

    String? readField(String k) {
      final v = (fields[k] as Map<String, dynamic>?)?['value']?.toString();
      return (v != null && v.isNotEmpty) ? v : null;
    }

    var isActive = existing?.device.active ?? false;
    var activeTs = existing?.activeTs ?? 0;
    final activeCell = serverAttrs['active'] as Map<String, dynamic>?;
    final parsedActive = _tryParseBool(activeCell?['value']);
    if (parsedActive != null) {
      final incomingActiveTs = (activeCell?['ts'] as num?)?.toInt() ?? 0;
      if (activeTs == 0 ||
          (incomingActiveTs > 0 && incomingActiveTs >= activeTs)) {
        isActive = parsedActive;
        if (incomingActiveTs > 0) {
          activeTs = incomingActiveTs;
        }
      }
    }

    final mergedAttrs = <String, _TimestampedValue>{
      if (existing != null) ...existing.attributes,
    };
    for (final source in [clientAttrs, sharedAttrs, serverAttrs]) {
      for (final entry in source.entries) {
        if (entry.key == 'active') continue;
        final cell = entry.value as Map<String, dynamic>?;
        final v = cell?['value'];
        if (v == null || v.toString().isEmpty) continue;
        final ts = (cell?['ts'] as num?)?.toInt() ?? 0;
        final prev = mergedAttrs[entry.key];
        if (prev == null || prev.ts == 0 || (ts > 0 && ts >= prev.ts)) {
          mergedAttrs[entry.key] = _TimestampedValue(value: v, ts: ts);
        }
      }
    }

    final latestTs = <String, TbTsPoint>{
      if (existing != null) ...existing.latestTs,
    };
    for (final entry in tsMap.entries) {
      final cell = entry.value as Map<String, dynamic>?;
      if (cell == null) continue;
      final rawVal = cell['value'];
      if (rawVal == null || rawVal.toString().isEmpty) continue;
      final ts = (cell['ts'] as num?)?.toInt() ?? 0;
      final incoming = TbTsPoint.fromJson({'ts': ts, 'value': rawVal});
      final prev = latestTs[entry.key];
      if (prev == null || prev.ts == 0 || (ts > 0 && ts >= prev.ts)) {
        latestTs[entry.key] = incoming;
      }
    }

    final name = readField('name') ?? existing?.device.name ?? '';
    final type = readField('type') ?? existing?.device.type ?? '';
    final label = readField('label') ?? existing?.device.label ?? '';
    final createdTime =
        int.tryParse(readField('createdTime') ?? '') ??
        existing?.device.createdTime ??
        0;

    final device = TbDeviceInfo(
      id: deviceId,
      name: name,
      type: type,
      label: label,
      active: isActive,
      createdTime: createdTime,
    );

    return _LiveSensorRecord(
      device: device,
      attributes: mergedAttrs,
      latestTs: latestTs,
      activeTs: activeTs,
    );
  }

  Future<List<_LiveSensorRecord>> _fetchViaRepositories({
    required DeviceRepository deviceRepo,
    required TelemetryRepository telemetryRepo,
    required CancelToken cancelToken,
  }) async {
    final devices = <TbDeviceInfo>[];
    for (var pageIndex = 0; pageIndex < _maxEntityQueryPages; pageIndex++) {
      if (cancelToken.isCancelled) break;
      final page = await deviceRepo.getDevices(
        PageQuery(page: pageIndex, pageSize: 100),
        const TbDeviceQuery(),
        cancelToken: cancelToken,
      );
      if (page.data.isEmpty) break;
      devices.addAll(page.data);
      if (!page.hasNext) break;
    }

    Future<_LiveSensorRecord> fetchDeviceRecord(TbDeviceInfo device) async {
      final entityId = EntityId(entityType: EntityType.device, id: device.id);
      Future<List<TbAttributeEntry>> safeAttrs(TbAttributeScope scope) async {
        try {
          if (telemetryRepo is RestTelemetryRepository) {
            return await telemetryRepo.getAttributes(
              entityId,
              scope,
              cancelToken: cancelToken,
            );
          }
          return await telemetryRepo.getAttributes(entityId, scope);
        } catch (_) {
          return const <TbAttributeEntry>[];
        }
      }

      Future<Map<String, TbTsPoint>> safeLatest() async {
        try {
          if (telemetryRepo is RestTelemetryRepository) {
            return await telemetryRepo.getLatestTimeseries(
              entityId,
              cancelToken: cancelToken,
            );
          }
          return await telemetryRepo.getLatestTimeseries(entityId);
        } catch (_) {
          return const <String, TbTsPoint>{};
        }
      }

      final results = await Future.wait<Object>([
        safeAttrs(TbAttributeScope.serverScope),
        safeAttrs(TbAttributeScope.sharedScope),
        safeAttrs(TbAttributeScope.clientScope),
        safeLatest(),
      ]);

      final serverAttrs = results[0] as List<TbAttributeEntry>;
      final sharedAttrs = results[1] as List<TbAttributeEntry>;
      final clientAttrs = results[2] as List<TbAttributeEntry>;
      var latestTs = results[3] as Map<String, TbTsPoint>;

      final attrMap = <String, _TimestampedValue>{
        for (final a in [...clientAttrs, ...sharedAttrs, ...serverAttrs])
          a.key: _TimestampedValue(value: a.value, ts: a.lastUpdateTs),
      };
      if (latestTs.isEmpty && device.telemetry.isNotEmpty) {
        final now = DateTime.now().millisecondsSinceEpoch;
        latestTs = <String, TbTsPoint>{
          for (final e in device.telemetry.entries)
            e.key: TbTsPoint.fromJson({'ts': now, 'value': e.value}),
        };
      }

      return _LiveSensorRecord(
        device: device,
        attributes: attrMap,
        latestTs: latestTs,
      );
    }

    const batchSize = 6;
    final records = <_LiveSensorRecord>[];
    for (var i = 0; i < devices.length; i += batchSize) {
      if (cancelToken.isCancelled) break;
      final end = (i + batchSize > devices.length)
          ? devices.length
          : i + batchSize;
      final batch = await Future.wait(
        devices.sublist(i, end).map(fetchDeviceRecord),
      );
      records.addAll(batch);
    }
    return records;
  }

  SensorMapNode _buildNodeFromRecord(
    _LiveSensorRecord record,
    List<TbAlarmInfo> activeAlarms,
  ) {
    // Let newer TIME_SERIES GPS coordinates win over older static attributes,
    // while newer SERVER_SCOPE attribute updates still win over older telemetry.
    final effectiveAttributes = <String, Object?>{};
    for (final entry in record.attributes.entries) {
      final lower = entry.key.toLowerCase();
      if (_coordinateKeys.contains(lower)) {
        TbTsPoint? matchingTs;
        for (final tsEntry in record.latestTs.entries) {
          if (tsEntry.key.toLowerCase() == lower) {
            matchingTs = tsEntry.value;
            break;
          }
        }
        if (matchingTs != null &&
            matchingTs.ts > 0 &&
            entry.value.ts > 0 &&
            matchingTs.ts > entry.value.ts) {
          continue;
        }
      }
      effectiveAttributes[entry.key] = entry.value.value;
    }

    final snapshot = SensorTelemetryInterpreter.interpret(
      latest: record.latestTs,
      attributes: effectiveAttributes,
      fallbackLabel: record.device.label,
    );

    TbAlarmInfo? matchedAlarm;
    for (final alarm in activeAlarms) {
      if (alarm.originator?.id == record.device.id ||
          alarm.originatorName == record.device.name) {
        if (matchedAlarm == null ||
            alarm.severity.index < matchedAlarm.severity.index) {
          matchedAlarm = alarm;
        }
      }
    }

    final SensorNodeStatus status;
    if (!record.device.active) {
      status = SensorNodeStatus.offline;
    } else if ((matchedAlarm != null &&
            (matchedAlarm.severity == AlarmSeverity.critical ||
                matchedAlarm.severity == AlarmSeverity.major)) ||
        snapshot.overallTone == SensorReadingTone.critical) {
      status = SensorNodeStatus.alarm;
    } else if (matchedAlarm != null ||
        snapshot.overallTone == SensorReadingTone.watch) {
      status = SensorNodeStatus.watch;
    } else {
      status = SensorNodeStatus.active;
    }

    final geoPoint = snapshot.geoPoint;
    final regionInfo = resolveRegionForDevice(
      record.device,
      attributes: effectiveAttributes,
      geoPoint: geoPoint,
    );
    final provinceUnit =
        regionInfo.provinceUnit ??
        findVietnamAdminUnit(geoPoint?.address) ??
        (geoPoint != null
            ? nearestVietnamAdminUnit(geoPoint.latitude, geoPoint.longitude)
            : null);

    final rawWard = effectiveAttributes['ward']?.toString().trim();
    final ward = (rawWard != null && rawWard.isNotEmpty) ? rawWard : null;

    return SensorMapNode(
      device: record.device,
      status: status,
      snapshot: snapshot,
      geoPoint: geoPoint,
      activeAlarm: matchedAlarm,
      provinceUnit: provinceUnit,
      ward: ward,
      regionInfo: regionInfo,
    );
  }
}

/// Resolves a [DeviceRegionInfo] for [device], combining enriched [SensorMapNode]
/// metadata, optional [attributes] / [geoPoint], and fallback `device.additionalInfo`,
/// `device.telemetry`, `device.label`, and `device.name`.
DeviceRegionInfo resolveRegionForDevice(
  TbDeviceInfo device, {
  SensorMapNode? node,
  Map<String, Object?> attributes = const {},
  SensorGeoPoint? geoPoint,
}) {
  if (node != null && !node.regionInfo.isUnassigned) {
    return node.regionInfo;
  }

  String? firstNonEmpty(Iterable<Object?> candidates) {
    for (final c in candidates) {
      final s = c?.toString().trim();
      if (s != null && s.isNotEmpty) return s;
    }
    return null;
  }

  double? parseCoord(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  final explicitRegion = firstNonEmpty(<Object?>[
    attributes['region'],
    attributes['area'],
    attributes['zone'],
    attributes['province'],
    attributes['city'],
    device.additionalInfo['region'],
    device.additionalInfo['area'],
    device.additionalInfo['zone'],
    device.additionalInfo['province'],
    device.additionalInfo['city'],
    device.telemetry['region'],
    device.telemetry['province'],
    device.telemetry['city'],
  ]);

  final lat =
      geoPoint?.latitude ??
      node?.geoPoint?.latitude ??
      parseCoord(attributes['latitude'] ?? attributes['lat']) ??
      parseCoord(device.telemetry['latitude'] ?? device.telemetry['lat']);
  final lon =
      geoPoint?.longitude ??
      node?.geoPoint?.longitude ??
      parseCoord(
        attributes['longitude'] ?? attributes['lon'] ?? attributes['lng'],
      ) ??
      parseCoord(
        device.telemetry['longitude'] ??
            device.telemetry['lon'] ??
            device.telemetry['lng'],
      );
  final address = firstNonEmpty(<Object?>[
    geoPoint?.address,
    node?.geoPoint?.address,
    attributes['address'],
    attributes['location'],
    device.additionalInfo['address'],
  ]);

  return resolveDeviceRegion(
    explicitRegion: explicitRegion,
    latitude: lat,
    longitude: lon,
    address: address,
    label: device.label,
    name: device.name,
  );
}

final sensorMapControllerProvider =
    AsyncNotifierProvider.autoDispose<SensorMapController, SensorMapSnapshot>(
      SensorMapController.new,
    );

/// Fast lookup table from `device.id` to [SensorMapNode] (with region + live watch/alarm status).
final deviceNodesByIdProvider =
    Provider.autoDispose<Map<String, SensorMapNode>>((ref) {
      final nodes =
          ref.watch(sensorMapControllerProvider).valueOrNull?.nodes ?? const [];
      return <String, SensorMapNode>{
        for (final node in nodes) node.device.id: node,
      };
    });
