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
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';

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
  });

  final TbDeviceInfo device;
  final SensorNodeStatus status;
  final SimplifiedTelemetrySnapshot snapshot;
  final SensorGeoPoint? geoPoint;
  final TbAlarmInfo? activeAlarm;

  bool get hasCoordinates => geoPoint != null;

  String get subtitle {
    final addr = geoPoint?.address;
    if (addr != null && addr.isNotEmpty) return addr;
    if (device.label.trim().isNotEmpty) return device.label.trim();
    return device.type.isNotEmpty ? device.type : 'Sensor';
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
  const SensorMapSnapshot({required this.nodes});

  final List<SensorMapNode> nodes;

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

/// Controller fetching batch sensor coordinates + primary readings via `entitiesQuery/find`
/// (in Live mode) or `DeviceRepository` + `TelemetryRepository` (in Demo / test mode),
/// and supporting `SERVER_SCOPE` coordinate updates.
class SensorMapController extends AutoDisposeAsyncNotifier<SensorMapSnapshot> {
  CancelToken? _cancelToken;

  static const List<String> _liveAttributeKeys = [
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
    'watchThreshold',
    'dangerThreshold',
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
    'level',
    'risingRate',
    'rateOfRise',
    'flowRate',
    'flow_rate',
    'rainfall',
    'temperature',
    'humidity',
    'power',
    'voltage',
    'speed',
    'battery',
    'batteryLevel',
    'vbat',
    'rssi',
    'current_fw_version',
    'fw_state',
  ];

  @override
  Future<SensorMapSnapshot> build() async {
    ref.onDispose(() => _cancelToken?.cancel('Disposed'));
    _cancelToken?.cancel('Rebuilding sensor map');
    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    final deviceRepo = ref.watch(deviceRepositoryProvider);
    final telemetryRepo = ref.watch(telemetryRepositoryProvider);
    List<TbAlarmInfo> activeAlarms = const [];
    try {
      final alarmsState = await ref.watch(
        alarmsListProvider(const TbAlarmFilter()).future,
      );
      activeAlarms = alarmsState.items
          .where((a) => a.isActive)
          .toList(growable: false);
    } catch (_) {}

    if (deviceRepo is RestDeviceRepository) {
      final client = ref.watch(tbApiClientProvider);
      try {
        final nodes = await _fetchViaEntitiesQuery(
          client: client,
          activeAlarms: activeAlarms,
          cancelToken: cancelToken,
        );
        return SensorMapSnapshot(nodes: nodes);
      } on TbFailure catch (e) {
        if (e.isCancelled) rethrow;
        // Fall through to standard repository fetch if entitiesQuery is unavailable.
      }
    }

    final nodes = await _fetchViaRepositories(
      deviceRepo: deviceRepo,
      telemetryRepo: telemetryRepo,
      activeAlarms: activeAlarms,
      cancelToken: cancelToken,
    );
    return SensorMapSnapshot(nodes: nodes);
  }

  Future<void> refresh() async {
    state = const AsyncLoading<SensorMapSnapshot>();
    state = await AsyncValue.guard(build);
  }

  /// Saves `SERVER_SCOPE` `latitude`, `longitude`, and optional `address` for a device.
  Future<void> saveSensorCoordinates({
    required String deviceId,
    required double latitude,
    required double longitude,
    String? address,
  }) async {
    final entityId = EntityId(entityType: EntityType.device, id: deviceId);
    final payload = <String, dynamic>{
      'latitude': latitude,
      'longitude': longitude,
      if (address != null && address.trim().isNotEmpty)
        'address': address.trim(),
    };
    await ref
        .read(telemetryRepositoryProvider)
        .saveAttributes(entityId, TbAttributeScope.serverScope, payload);

    ref.invalidate(
      entityAttributesProvider((
        id: entityId,
        scope: TbAttributeScope.serverScope,
      )),
    );
    await refresh();
  }

  Future<List<SensorMapNode>> _fetchViaEntitiesQuery({
    required TbApiClient client,
    required List<TbAlarmInfo> activeAlarms,
    required CancelToken cancelToken,
  }) async {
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
        'latestValues': <Map<String, dynamic>>[
          for (final k in _liveAttributeKeys)
            {'type': 'SERVER_ATTRIBUTE', 'key': k},
          for (final k in _liveAttributeKeys)
            {'type': 'SHARED_ATTRIBUTE', 'key': k},
          for (final k in _liveAttributeKeys)
            {'type': 'CLIENT_ATTRIBUTE', 'key': k},
          for (final k in _liveTimeseriesKeys)
            {'type': 'TIME_SERIES', 'key': k},
        ],
        'pageLink': const <String, dynamic>{
          'pageSize': 200,
          'page': 0,
          'sortOrder': <String, dynamic>{
            'key': {'type': 'ENTITY_FIELD', 'key': 'name'},
            'direction': 'ASC',
          },
        },
      },
      cancelToken: cancelToken,
    );

    final raw = response.data ?? const <String, dynamic>{};
    final rows = raw['data'] as List<dynamic>? ?? const <dynamic>[];
    final nodes = <SensorMapNode>[];

    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final entityObj = EntityId.maybeFromJson(row['entityId']);
      if (entityObj == null || entityObj.id.isEmpty) continue;

      final latest = row['latest'] as Map<String, dynamic>? ?? const {};
      final fields =
          latest['ENTITY_FIELD'] as Map<String, dynamic>? ?? const {};
      final serverAttrs =
          latest['SERVER_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
      final sharedAttrs =
          latest['SHARED_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
      final clientAttrs =
          latest['CLIENT_ATTRIBUTE'] as Map<String, dynamic>? ?? const {};
      final tsMap = latest['TIME_SERIES'] as Map<String, dynamic>? ?? const {};

      String readField(String k) =>
          (fields[k] as Map<String, dynamic>?)?['value']?.toString() ?? '';

      final rawActive =
          (serverAttrs['active'] as Map<String, dynamic>?)?['value'];
      final isActive = switch (rawActive) {
        bool b => b,
        String s => s.toLowerCase() == 'true',
        _ => false,
      };

      final mergedAttrs = <String, Object?>{};
      for (final source in [clientAttrs, sharedAttrs, serverAttrs]) {
        for (final entry in source.entries) {
          final v = (entry.value as Map<String, dynamic>?)?['value'];
          if (v != null && v.toString().isNotEmpty) {
            mergedAttrs[entry.key] = v;
          }
        }
      }

      final latestTs = <String, TbTsPoint>{};
      for (final entry in tsMap.entries) {
        final cell = entry.value as Map<String, dynamic>?;
        if (cell == null) continue;
        final rawVal = cell['value'];
        if (rawVal == null || rawVal.toString().isEmpty) continue;
        final ts = (cell['ts'] as num?)?.toInt() ?? 0;
        latestTs[entry.key] = TbTsPoint.fromJson({'ts': ts, 'value': rawVal});
      }

      final device = TbDeviceInfo(
        id: entityObj.id,
        name: readField('name'),
        type: readField('type'),
        label: readField('label'),
        active: isActive,
        createdTime: int.tryParse(readField('createdTime')) ?? 0,
      );

      nodes.add(
        _buildNode(
          device: device,
          attributes: mergedAttrs,
          latestTs: latestTs,
          activeAlarms: activeAlarms,
        ),
      );
    }

    return nodes;
  }

  Future<List<SensorMapNode>> _fetchViaRepositories({
    required DeviceRepository deviceRepo,
    required TelemetryRepository telemetryRepo,
    required List<TbAlarmInfo> activeAlarms,
    required CancelToken cancelToken,
  }) async {
    final page = await deviceRepo.getDevices(
      const PageQuery(pageSize: 100),
      const TbDeviceQuery(),
      cancelToken: cancelToken,
    );

    final nodes = <SensorMapNode>[];
    for (final device in page.data) {
      final entityId = EntityId(entityType: EntityType.device, id: device.id);
      List<TbAttributeEntry> serverAttrs = const [];
      Map<String, TbTsPoint> latestTs = const {};
      try {
        serverAttrs = await telemetryRepo.getAttributes(
          entityId,
          TbAttributeScope.serverScope,
        );
      } catch (_) {}
      try {
        latestTs = await telemetryRepo.getLatestTimeseries(entityId);
      } catch (_) {}

      final attrMap = <String, Object?>{
        for (final a in serverAttrs) a.key: a.value,
      };
      if (latestTs.isEmpty && device.telemetry.isNotEmpty) {
        final now = DateTime.now().millisecondsSinceEpoch;
        latestTs = <String, TbTsPoint>{
          for (final e in device.telemetry.entries)
            e.key: TbTsPoint.fromJson({'ts': now, 'value': e.value}),
        };
      }

      nodes.add(
        _buildNode(
          device: device,
          attributes: attrMap,
          latestTs: latestTs,
          activeAlarms: activeAlarms,
        ),
      );
    }
    return nodes;
  }

  SensorMapNode _buildNode({
    required TbDeviceInfo device,
    required Map<String, Object?> attributes,
    required Map<String, TbTsPoint> latestTs,
    required List<TbAlarmInfo> activeAlarms,
  }) {
    final snapshot = SensorTelemetryInterpreter.interpret(
      latest: latestTs,
      attributes: attributes,
      fallbackLabel: device.label,
    );

    TbAlarmInfo? matchedAlarm;
    for (final alarm in activeAlarms) {
      if (alarm.originator?.id == device.id ||
          alarm.originatorName == device.name) {
        if (matchedAlarm == null ||
            alarm.severity.index < matchedAlarm.severity.index) {
          matchedAlarm = alarm;
        }
      }
    }

    final SensorNodeStatus status;
    if (!device.active) {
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

    return SensorMapNode(
      device: device,
      status: status,
      snapshot: snapshot,
      geoPoint: snapshot.geoPoint,
      activeAlarm: matchedAlarm,
    );
  }
}

final sensorMapControllerProvider =
    AsyncNotifierProvider.autoDispose<SensorMapController, SensorMapSnapshot>(
      SensorMapController.new,
    );
