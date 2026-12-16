import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/asset_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/rpc_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/asset_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/ota_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/rpc_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/asset_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/ota_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/modules/device/device_details_page.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_water_level_gauge_card.dart';
import 'package:thingsboard_democloud_app/modules/main/navigation_page.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';
import 'package:thingsboard_democloud_app/widgets/tb_trend_chart.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';

class _ControlledDeviceDetailsRepo implements DeviceRepository {
  _ControlledDeviceDetailsRepo()
    : device = const TbDeviceInfo(
        id: 'dev-detail-1',
        name: 'Production Chiller A',
        type: 'HVAC Chiller',
        label: 'Facility Plant #2',
        active: true,
        deviceProfileId: 'prof-hvac',
        deviceProfileName: 'Chiller Profile',
        ownerName: 'Acme Corp',
        createdTime: 1700000000000,
        telemetry: {'temperature': '7.4', 'flowRate': '120.5'},
      );

  Completer<TbDeviceInfo>? completer;
  bool shouldThrow = false;
  bool shouldThrowFirmwareUpdate = false;
  bool shouldThrowDetailsUpdate = false;
  bool forbiddenCredentials = false;
  TbDeviceInfo device;
  List<TbDeviceProfileSummary> profiles = const [];
  final List<String?> firmwareUpdates = [];
  final List<Map<String, Object?>> deviceDetailUpdates = [];

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async {
    return PageData(
      data: profiles,
      totalPages: profiles.isEmpty ? 0 : 1,
      totalElements: profiles.length,
      hasNext: false,
    );
  }

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) async => {};

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async {
    return PageData(
      data: [device],
      totalPages: 1,
      totalElements: 1,
      hasNext: false,
    );
  }

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async {
    if (completer != null) return completer!.future;
    if (shouldThrow) {
      throw const TbFailure(
        type: TbFailureType.networkUnavailable,
        message: 'Could not load device details',
      );
    }
    return device;
  }

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async {
    if (forbiddenCredentials) {
      throw const TbFailure(
        type: TbFailureType.permissionDenied,
        message: 'Forbidden',
      );
    }
    return TbDeviceCredentials(
      id: 'cred-1',
      deviceId: deviceId,
      credentialsType: 'ACCESS_TOKEN',
      credentialsId: 'token-chiller-xyz-987',
    );
  }

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async {
    return const TbClaimResult(response: 'SUCCESS');
  }

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) async =>
      null;

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) async => TbDeviceInfo(id: 'imported-1', name: name, type: 'SmartFlood');

  @override
  Future<void> deleteDevice(String deviceId) async {}

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) async {
    if (shouldThrowFirmwareUpdate) {
      throw const TbFailure(
        type: TbFailureType.permissionDenied,
        message: 'You do not have permission to assign firmware',
      );
    }
    firmwareUpdates.add(firmwareId);
    device = device.copyWith(
      firmwareId: firmwareId,
      clearFirmwareId: firmwareId == null,
    );
    return device;
  }

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async {
    if (shouldThrowDetailsUpdate) {
      throw const TbFailure(
        type: TbFailureType.permissionDenied,
        message: 'Permission denied',
      );
    }
    deviceDetailUpdates.add({
      'deviceId': deviceId,
      'name': name,
      'label': label,
      'deviceProfileId': deviceProfileId,
      'deviceProfileName': deviceProfileName,
      'firmwareId': firmwareId,
      'updateFirmware': updateFirmware,
    });
    device = device.copyWith(
      name: name,
      label: label ?? device.label,
      deviceProfileId: deviceProfileId ?? device.deviceProfileId,
      deviceProfileName: deviceProfileName ?? device.deviceProfileName,
      type: deviceProfileName ?? device.type,
      firmwareId: updateFirmware ? firmwareId : device.firmwareId,
      clearFirmwareId: updateFirmware && firmwareId == null,
    );
    return device;
  }
}

class _ControlledOtaDetailsRepo implements OtaRepository {
  _ControlledOtaDetailsRepo()
    : packages = [
        const TbOtaPackageInfo(
          id: 'fw-hvac-19',
          createdTime: 1796021589272,
          deviceProfileId: 'prof-hvac',
          type: OtaPackageType.firmware,
          title: 'Test',
          version: '1.9',
          tag: 'Test 1.9',
          hasData: true,
          fileName: 'zephyr.signed.bin',
          contentType: 'application/octet-stream',
          checksumAlgorithm: 'SHA256',
          checksum:
              'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
          dataSize: 106736,
        ),
        const TbOtaPackageInfo(
          id: 'fw-hvac-18',
          createdTime: 1794993821002,
          deviceProfileId: 'prof-hvac',
          type: OtaPackageType.firmware,
          title: 'Test',
          version: '1.8',
          tag: 'Test 1.8',
          hasData: true,
          fileName: 'zephyr.signed.bin',
          contentType: 'application/octet-stream',
          checksumAlgorithm: 'SHA256',
          checksum:
              'a1b2c3d4e5f60718293a4b5c6d7e8f90123456789abcdef0123456789abcdef0',
          dataSize: 104192,
        ),
        const TbOtaPackageInfo(
          id: 'fw-draft-unuploaded',
          createdTime: 1793000000000,
          deviceProfileId: 'prof-hvac',
          type: OtaPackageType.firmware,
          title: 'Draft Firmware',
          version: '2.0-rc1',
          hasData: false,
        ),
      ];

  final List<TbOtaPackageInfo> packages;

  @override
  Future<PageData<TbOtaPackageInfo>> getOtaPackages(
    PageQuery query, {
    CancelToken? cancelToken,
  }) async {
    return PageData(
      data: packages,
      totalPages: 1,
      totalElements: packages.length,
      hasNext: false,
    );
  }

  @override
  Future<List<TbOtaPackageInfo>> getCompatibleOtaPackages({
    required String deviceProfileId,
    required OtaPackageType type,
    String? textSearch,
    CancelToken? cancelToken,
  }) async {
    return packages
        .where(
          (p) =>
              p.deviceProfileId == deviceProfileId &&
              p.type == type &&
              p.isUploaded,
        )
        .toList();
  }

  @override
  Future<TbOtaPackageInfo> getOtaPackageInfo(
    String otaPackageId, {
    CancelToken? cancelToken,
  }) async {
    return packages.firstWhere(
      (p) => p.id == otaPackageId,
      orElse: () => throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'OTA package not found',
      ),
    );
  }

  @override
  Future<void> deleteOtaPackage(String otaPackageId) async {
    packages.removeWhere((p) => p.id == otaPackageId);
  }
}

class _ControlledTelemetryRepo implements TelemetryRepository {
  final Map<String, List<TbAttributeEntry>> attributesByScope = {
    'SERVER_SCOPE': [
      const TbAttributeEntry(
        key: 'firmwareVersion',
        value: 'v2.4.1',
        lastUpdateTs: 1700000000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    'SHARED_SCOPE': [
      const TbAttributeEntry(
        key: 'targetTemp',
        value: 6.5,
        lastUpdateTs: 1700000000000,
        scope: TbAttributeScope.sharedScope,
      ),
    ],
  };

  final List<String> deletedKeys = [];
  final Map<String, dynamic> savedAttributes = {};
  Map<String, TbTsPoint>? customLatest;
  Map<String, List<TbTsPoint>>? customHistory;

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  ) async {
    return attributesByScope[scope.wireValue] ?? const [];
  }

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {
    savedAttributes.addAll(attributes);
    final list = attributesByScope.putIfAbsent(scope.wireValue, () => []);
    attributes.forEach((k, v) {
      list.removeWhere((e) => e.key == k);
      list.add(
        TbAttributeEntry(
          key: k,
          value: v,
          lastUpdateTs: 1700000005000,
          scope: scope,
        ),
      );
    });
  }

  @override
  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  ) async {
    deletedKeys.addAll(keys);
    final list = attributesByScope[scope.wireValue];
    if (list != null) {
      list.removeWhere((e) => keys.contains(e.key));
    }
  }

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) async {
    if (customLatest != null) return customLatest!;
    return {
      'temperature': const TbTsPoint(
        ts: 1700000000000,
        rawValue: 7.4,
        numericValue: 7.4,
      ),
      'flowRate': const TbTsPoint(
        ts: 1700000000000,
        rawValue: 120.5,
        numericValue: 120.5,
      ),
    };
  }

  @override
  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (customHistory != null) return customHistory!;
    return {
      'temperature': [
        const TbTsPoint(ts: 1699990000000, rawValue: 8.0, numericValue: 8.0),
        const TbTsPoint(ts: 1699995000000, rawValue: 7.6, numericValue: 7.6),
        const TbTsPoint(ts: 1700000000000, rawValue: 7.4, numericValue: 7.4),
      ],
      'flowRate': [
        const TbTsPoint(
          ts: 1699990000000,
          rawValue: 115.0,
          numericValue: 115.0,
        ),
        const TbTsPoint(
          ts: 1699995000000,
          rawValue: 118.2,
          numericValue: 118.2,
        ),
        const TbTsPoint(
          ts: 1700000000000,
          rawValue: 120.5,
          numericValue: 120.5,
        ),
      ],
    };
  }
}

class _ControlledRpcRepo implements RpcRepository {
  final List<TbRpcRequest> oneWayCalls = [];
  final List<TbRpcRequest> twoWayCalls = [];

  @override
  Future<Map<String, dynamic>?> sendOneWayRpc(
    String deviceId,
    TbRpcRequest request, {
    CancelToken? cancelToken,
  }) async {
    oneWayCalls.add(request);
    return null;
  }

  @override
  Future<Map<String, dynamic>?> sendTwoWayRpc(
    String deviceId,
    TbRpcRequest request, {
    CancelToken? cancelToken,
  }) async {
    twoWayCalls.add(request);
    return {'result': 'OK', 'status': 'APPLIED'};
  }

  @override
  Future<PageData<TbPersistentRpc>> getPersistentRpcs(
    String deviceId,
    PageQuery query, {
    CancelToken? cancelToken,
  }) async {
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }

  @override
  Future<void> deletePersistentRpc(String rpcId) async {}
}

class _ControlledAlarmRepo implements AlarmRepository {
  final List<String> ackCalls = [];
  final List<String> clearCalls = [];

  @override
  Future<PageData<TbAlarmInfo>> getAlarms(
    PageQuery query,
    TbAlarmFilter filter, {
    CancelToken? cancelToken,
  }) async {
    return const PageData(
      data: [
        TbAlarmInfo(
          id: 'alarm-dev-1',
          type: 'High Temp Alert',
          severity: AlarmSeverity.major,
          acknowledged: false,
          cleared: false,
          createdTime: 1700000000000,
          originatorName: 'Production Chiller A',
        ),
      ],
      totalPages: 1,
      totalElements: 1,
      hasNext: false,
    );
  }

  @override
  Future<TbAlarmInfo> getAlarmInfo(String id) async =>
      throw UnimplementedError();

  @override
  Future<TbAlarmInfo> ackAlarm(String id) async {
    ackCalls.add(id);
    return const TbAlarmInfo(
      id: 'alarm-dev-1',
      type: 'High Temp Alert',
      severity: AlarmSeverity.major,
      acknowledged: true,
      cleared: false,
      createdTime: 1700000000000,
    );
  }

  @override
  Future<TbAlarmInfo> clearAlarm(String id) async {
    clearCalls.add(id);
    return const TbAlarmInfo(
      id: 'alarm-dev-1',
      type: 'High Temp Alert',
      severity: AlarmSeverity.major,
      acknowledged: true,
      cleared: true,
      createdTime: 1700000000000,
    );
  }

  @override
  Future<TbAlarmInfo> assignAlarm(String id, String assigneeId) async =>
      throw UnimplementedError();

  @override
  Future<TbAlarmInfo> unassignAlarm(String id) async =>
      throw UnimplementedError();

  @override
  Future<PageData<TbAlarmComment>> getComments(
    String alarmId,
    PageQuery query,
  ) async {
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }

  @override
  Future<TbAlarmComment> addComment(String alarmId, String text) async =>
      throw UnimplementedError();

  @override
  Future<PageData<TbUserEmailInfo>> getAssignees(
    String alarmId,
    PageQuery query,
  ) async {
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }
}

class _ControlledAssetRepo implements AssetRepository {
  bool emptyRelations = false;

  @override
  Future<PageData<TbAssetProfileInfo>> getAssetProfiles(PageQuery query) async {
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }

  @override
  Future<PageData<TbAssetInfo>> getAssets(
    PageQuery query,
    TbAssetQuery filter, {
    CancelToken? cancelToken,
  }) async {
    return const PageData(
      data: [],
      totalPages: 0,
      totalElements: 0,
      hasNext: false,
    );
  }

  @override
  Future<TbAssetInfo> getAssetInfo(String assetId) async =>
      throw UnimplementedError();

  @override
  Future<List<TbEntityRelationInfo>> getRelations(
    EntityId entity, {
    bool outgoing = true,
  }) async {
    if (emptyRelations) return const [];
    return [
      TbEntityRelationInfo(
        from: entity,
        to: const EntityId(entityType: EntityType.asset, id: 'asset-plant-2'),
        type: 'Contains',
        toName: 'Facility Plant #2',
      ),
    ];
  }
}

void main() {
  late FakeAppPreferences prefs;
  late FakeSecureStorage storage;
  late _ControlledDeviceDetailsRepo deviceRepo;
  late _ControlledOtaDetailsRepo otaRepo;
  late _ControlledTelemetryRepo telemetryRepo;
  late _ControlledRpcRepo rpcRepo;
  late _ControlledAlarmRepo alarmRepo;
  late _ControlledAssetRepo assetRepo;

  setUp(() {
    prefs = FakeAppPreferences();
    storage = FakeSecureStorage();
    deviceRepo = _ControlledDeviceDetailsRepo();
    otaRepo = _ControlledOtaDetailsRepo();
    telemetryRepo = _ControlledTelemetryRepo();
    rpcRepo = _ControlledRpcRepo();
    alarmRepo = _ControlledAlarmRepo();
    assetRepo = _ControlledAssetRepo();
  });

  List<Override> buildOverrides() => [
    tbAppPreferencesProvider.overrideWithValue(prefs),
    tbStorageProvider.overrideWithValue(storage),
    wsChannelFactoryProvider.overrideWithValue((_) => FakeWebSocketChannel()),
    canAccessAdminDebugDashboardsProvider.overrideWithValue(false),
    deviceRepositoryProvider.overrideWithValue(deviceRepo),
    otaRepositoryProvider.overrideWithValue(otaRepo),
    telemetryRepositoryProvider.overrideWithValue(telemetryRepo),
    liveEntityTelemetryProvider.overrideWith(
      (ref, arg) => Stream.value(const <String, TbTsPoint>{}),
    ),
    rpcRepositoryProvider.overrideWithValue(rpcRepo),
    alarmRepositoryProvider.overrideWithValue(alarmRepo),
    assetRepositoryProvider.overrideWithValue(assetRepo),
    unreadNotificationsCountProvider.overrideWith((ref) => Stream.value(0)),
  ];

  Widget buildTestWidget(
    WidgetTester tester, {
    String deviceId = 'dev-detail-1',
    bool embedded = false,
    ThemeData? theme,
    double textScale = 1.0,
    bool disableAnimations = true,
    List<Override> extraOverrides = const [],
  }) {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    return ProviderScope(
      overrides: [...buildOverrides(), ...extraOverrides],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(800, 1200),
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: MaterialApp(
          theme: theme ?? tbLightTheme(),
          home: DeviceDetailsPage(deviceId: deviceId, embedded: embedded),
        ),
      ),
    );
  }

  Widget buildMobileShellWidget(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.reset);

    return ProviderScope(
      overrides: buildOverrides(),
      child: MaterialApp(
        theme: tbLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: const NavigationPage(
          child: DeviceDetailsPage(deviceId: 'dev-detail-1'),
        ),
      ),
    );
  }

  group('DeviceDetailsPage Widget Tests', () {
    group('History tab', () {
      testWidgets('lists each key with stats and a View table action', (
        tester,
      ) async {
        telemetryRepo.customHistory = {
          'temperature': [
            TbTsPoint.fromJson({'ts': 1, 'value': 10}),
            TbTsPoint.fromJson({'ts': 2, 'value': 30}),
          ],
        };
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('History'));
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();

        expect(find.text('temperature'), findsWidgets);
        expect(
          find.byKey(const Key('history-table-temperature')),
          findsOneWidget,
        );
        expect(find.byType(TbTrendChart), findsOneWidget);
        expect(find.text('Min'), findsWidgets);
        expect(find.text('Avg'), findsWidgets);
        expect(find.text('Max'), findsWidgets);
        expect(find.text('2 points'), findsOneWidget);
      });

      testWidgets(
        'View table opens a sheet that closes with its close button',
        (tester) async {
          telemetryRepo.customHistory = {
            'temperature': [
              TbTsPoint.fromJson({'ts': 1, 'value': 10}),
              TbTsPoint.fromJson({'ts': 2, 'value': 30}),
            ],
          };
          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('History'));
          await tester.tap(find.text('History'));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('history-table-temperature')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('history-table-close')), findsOneWidget);

          await tester.tap(find.byKey(const Key('history-table-close')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('history-table-close')), findsNothing);
        },
      );
    });

    group('Device details formatting and detail views', () {
      testWidgets(
        'History shows a boolean key as its ON share, not a 0 to 1 chart',
        (tester) async {
          telemetryRepo.customHistory = {
            'pumpOn': [
              TbTsPoint.fromJson({'ts': 1, 'value': true}),
              TbTsPoint.fromJson({'ts': 2, 'value': false}),
              TbTsPoint.fromJson({'ts': 3, 'value': true}),
              TbTsPoint.fromJson({'ts': 4, 'value': true}),
            ],
          };
          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('History'));
          await tester.tap(find.text('History'));
          await tester.pumpAndSettle();

          expect(find.text('75% ON'), findsOneWidget);
          expect(find.textContaining('Min'), findsNothing);
        },
      );

      testWidgets('History table lists the newest point first', (tester) async {
        telemetryRepo.customHistory = {
          'temperature': [
            TbTsPoint.fromJson({'ts': 1, 'value': 10}),
            TbTsPoint.fromJson({'ts': 2, 'value': 30}),
          ],
        };
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('History'));
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('history-table-temperature')));
        await tester.pumpAndSettle();

        // The sheet covers the page, so only its rows are hit-testable.
        final newest = tester.getTopLeft(find.text('30').hitTestable()).dy;
        final oldest = tester.getTopLeft(find.text('10').hitTestable()).dy;
        expect(newest, lessThan(oldest));
      });

      testWidgets('Info Technical card is collapsed until shown', (
        tester,
      ) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Info'));
        await tester.tap(find.text('Info'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('info-id-value')), findsNothing);
        await tester.tap(find.byKey(const Key('info-technical-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('info-id-value')), findsOneWidget);
        expect(find.byKey(const Key('info-firmware-value')), findsOneWidget);
      });

      testWidgets('telemetry tile shows a boolean as ON or OFF', (
        tester,
      ) async {
        telemetryRepo.customLatest = {
          'pumpOn': TbTsPoint.fromJson({'ts': 1, 'value': true}),
        };
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        expect(find.text('ON'), findsOneWidget);
      });
    });

    group('Attribute display names', () {
      testWidgets('attribute rows show the display name for their key', (
        tester,
      ) async {
        prefs.keyLabels = {'firmwareVersion': 'Firmware version'};
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        final attrTab = find.text('Attributes');
        await tester.ensureVisible(attrTab);
        await tester.tap(attrTab);
        await tester.pumpAndSettle();

        expect(find.text('Firmware version'), findsOneWidget);
        expect(find.text('firmwareVersion'), findsNothing);
      });
    });

    group('Info tab', () {
      final createdText = DateFormat(
        'yyyy-MM-dd HH:mm',
      ).format(DateTime.fromMillisecondsSinceEpoch(1700000000000));

      Future<void> openInfo(WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Info'));
        await tester.tap(find.text('Info'));
        await tester.pumpAndSettle();
      }

      String textOf(WidgetTester tester, String key) =>
          tester.widget<Text>(find.byKey(Key(key))).data!;

      testWidgets('Overview shows profile name (not type), owner, created', (
        tester,
      ) async {
        await openInfo(tester);

        expect(textOf(tester, 'info-profile-value'), 'Chiller Profile');
        expect(textOf(tester, 'info-label-value'), 'Facility Plant #2');
        expect(textOf(tester, 'info-owner-value'), 'Acme Corp');
        expect(textOf(tester, 'info-created-value'), createdText);
      });

      testWidgets('Overview shows em dash for missing owner and created', (
        tester,
      ) async {
        deviceRepo.device = const TbDeviceInfo(
          id: 'dev-detail-1',
          name: 'Production Chiller A',
          type: 'HVAC Chiller',
          active: true,
        );
        await openInfo(tester);

        expect(textOf(tester, 'info-owner-value'), '—');
        expect(textOf(tester, 'info-created-value'), '—');
        expect(textOf(tester, 'info-label-value'), '—');
        expect(textOf(tester, 'info-profile-value'), 'HVAC Chiller');
      });

      testWidgets('Gateway row shows Yes for bool or string true', (
        tester,
      ) async {
        for (final flag in <Object>[true, 'true']) {
          deviceRepo.device = TbDeviceInfo(
            id: 'dev-detail-1',
            name: 'Production Chiller A',
            type: 'HVAC Chiller',
            active: true,
            additionalInfo: {'gateway': flag},
          );
          await openInfo(tester);

          expect(textOf(tester, 'info-gateway-value'), 'Yes');
          expect(find.text('Gateway'), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('Gateway row is hidden when absent or false', (tester) async {
        for (final info in <Map<String, dynamic>>[
          const {},
          const {'gateway': false},
          const {'gateway': 'false'},
        ]) {
          deviceRepo.device = TbDeviceInfo(
            id: 'dev-detail-1',
            name: 'Production Chiller A',
            type: 'HVAC Chiller',
            active: true,
            additionalInfo: info,
          );
          await openInfo(tester);

          expect(find.text('Gateway'), findsNothing);
          expect(find.byKey(const Key('info-gateway-value')), findsNothing);
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('status badge shows ONLINE when active', (tester) async {
        await openInfo(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('info-status-badge')),
            matching: find.text('ONLINE'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('status badge shows OFFLINE when inactive', (tester) async {
        deviceRepo.device = deviceRepo.device.copyWith(active: false);
        await openInfo(tester);

        expect(
          find.descendant(
            of: find.byKey(const Key('info-status-badge')),
            matching: find.text('OFFLINE'),
          ),
          findsOneWidget,
        );
      });

      testWidgets(
        'uses TbSectionCards: Overview, Technical, Credentials, Relations',
        (tester) async {
          await openInfo(tester);

          expect(find.byType(TbSectionCard), findsNWidgets(4));
          for (final title in [
            'Overview',
            'Technical',
            'Credentials',
            'Relations',
          ]) {
            expect(find.text(title), findsOneWidget);
          }
        },
      );

      testWidgets('credentials Show, Copy and Hide work', (tester) async {
        String? clipboard;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboard =
                  (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await openInfo(tester);

        expect(find.byKey(const Key('credentials-id-text')), findsNothing);
        await tester.tap(find.byKey(const Key('toggle-credentials-button')));
        await tester.pumpAndSettle();
        expect(find.text('token-chiller-xyz-987'), findsOneWidget);

        await tester.tap(find.byTooltip('Copy credentials'));
        await tester.pumpAndSettle();
        expect(clipboard, 'token-chiller-xyz-987');
        expect(find.text('Credentials copied'), findsOneWidget);

        await tester.tap(find.byKey(const Key('toggle-credentials-button')));
        await tester.pumpAndSettle();
        // Technical keeps its own Show toggle, so two Show buttons remain.
        expect(find.text('Show'), findsNWidgets(2));
        expect(find.byKey(const Key('credentials-id-text')), findsNothing);
      });

      testWidgets('empty relations show No linked entities', (tester) async {
        assetRepo.emptyRelations = true;
        await openInfo(tester);

        expect(find.text('No linked entities'), findsOneWidget);
      });

      testWidgets('relation tap navigates to the linked entity', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const DeviceDetailsPage(deviceId: 'dev-detail-1'),
            ),
            GoRoute(
              path: AppRoutes.assetDetails,
              builder: (_, state) =>
                  Text('asset-route-${state.pathParameters['id']}'),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: buildOverrides(),
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 1200),
                disableAnimations: true,
              ),
              child: MaterialApp.router(
                theme: tbLightTheme(),
                routerConfig: router,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Info'));
        await tester.tap(find.text('Info'));
        await tester.pumpAndSettle();

        final tile = find.byKey(const Key('relation-asset-plant-2'));
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.text('asset-route-asset-plant-2'), findsOneWidget);
      });
    });

    group('Firmware tab', () {
      Future<void> openFirmware(WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();
        final fwTab = find.text('Firmware');
        await tester.ensureVisible(fwTab);
        await tester.tap(fwTab);
        await tester.pumpAndSettle();
      }

      testWidgets(
        'shows unassigned state and lists compatible uploaded firmware packages for device profile',
        (tester) async {
          await openFirmware(tester);

          expect(find.text('Assigned Firmware'), findsOneWidget);
          expect(find.text('No target firmware assigned'), findsOneWidget);
          expect(find.text('Available Firmware'), findsOneWidget);

          // Uploaded compatible packages for prof-hvac are listed
          expect(
            find.byKey(const Key('ota-pkg-row-fw-hvac-19')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('ota-pkg-row-fw-hvac-18')),
            findsOneWidget,
          );
          expect(find.text('v1.9'), findsOneWidget);
          expect(find.text('v1.8'), findsOneWidget);
          expect(find.text('zephyr.signed.bin · 104.2 KB'), findsOneWidget);

          // Draft package without uploaded binary (hasData: false) is not offered
          expect(
            find.byKey(const Key('ota-pkg-row-fw-draft-unuploaded')),
            findsNothing,
          );
          expect(find.text('Draft Firmware'), findsNothing);
        },
      );

      testWidgets(
        'assigns selected uploaded firmware via confirmation dialog and clears it cleanly',
        (tester) async {
          await openFirmware(tester);

          final selectBtn = find.byKey(const Key('assign-fw-fw-hvac-19'));
          expect(selectBtn, findsOneWidget);
          await tester.tap(selectBtn);
          await tester.pumpAndSettle();

          expect(find.text('Assign firmware?'), findsOneWidget);
          await tester.tap(find.widgetWithText(FilledButton, 'Assign'));
          await tester.pumpAndSettle();

          expect(deviceRepo.firmwareUpdates, ['fw-hvac-19']);
          expect(find.text('Assigned Test 1.9'), findsOneWidget);
          expect(find.text('No target firmware assigned'), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(const Key('ota-pkg-row-fw-hvac-19')),
              matching: find.text('ASSIGNED'),
            ),
            findsOneWidget,
          );

          // Clear target firmware
          final clearBtn = find.byKey(
            const Key('clear-device-firmware-button'),
          );
          expect(clearBtn, findsOneWidget);
          await tester.tap(clearBtn);
          await tester.pumpAndSettle();

          expect(find.text('Clear target firmware?'), findsOneWidget);
          await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
          await tester.pumpAndSettle();

          expect(deviceRepo.firmwareUpdates.last, isNull);
          expect(find.text('No target firmware assigned'), findsOneWidget);
          expect(find.text('Firmware cleared'), findsOneWidget);
        },
      );

      testWidgets(
        'displays live OTA telemetry state, progress bar, and error notice when reported',
        (tester) async {
          deviceRepo.device = deviceRepo.device.copyWith(
            firmwareId: 'fw-hvac-19',
          );
          telemetryRepo.customLatest = {
            'fw_state': const TbTsPoint(
              ts: 1700000001000,
              rawValue: 'DOWNLOADING',
            ),
            'fw_progress': const TbTsPoint(
              ts: 1700000001000,
              rawValue: 65,
              numericValue: 65,
            ),
            'current_fw_title': const TbTsPoint(
              ts: 1700000001000,
              rawValue: 'Test',
            ),
            'current_fw_version': const TbTsPoint(
              ts: 1700000001000,
              rawValue: '1.8',
            ),
            'fw_error': const TbTsPoint(
              ts: 1700000001000,
              rawValue: 'Checksum mismatch',
            ),
          };

          await openFirmware(tester);

          expect(find.text('DOWNLOADING'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsOneWidget);
          expect(find.text('65%'), findsOneWidget);
          expect(find.text('Test v1.8'), findsOneWidget);
          expect(find.text('Checksum mismatch'), findsOneWidget);
        },
      );

      testWidgets(
        'shows snackbar error when firmware assignment fails with permission error',
        (tester) async {
          deviceRepo.shouldThrowFirmwareUpdate = true;
          await openFirmware(tester);

          await tester.tap(find.byKey(const Key('assign-fw-fw-hvac-19')));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Assign'));
          await tester.pumpAndSettle();

          expect(
            find.text('You do not have permission to assign firmware'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'Firmware tab in mobile shell clears floating NavigationBar by spacing16 and meets >= 48dp touch targets',
        (tester) async {
          deviceRepo.device = deviceRepo.device.copyWith(
            firmwareId: 'fw-hvac-19',
          );
          for (var i = 0; i < 6; i++) {
            otaRepo.packages.add(
              TbOtaPackageInfo(
                id: 'fw-extra-$i',
                createdTime: 1790000000000 - i * 1000,
                deviceProfileId: 'prof-hvac',
                type: OtaPackageType.firmware,
                title: 'Test',
                version: '1.$i',
                tag: 'Test 1.$i',
                hasData: true,
                fileName: 'zephyr.signed.bin',
                dataSize: 102400,
              ),
            );
          }

          await tester.pumpWidget(buildMobileShellWidget(tester));
          await tester.pumpAndSettle();

          final fwSegment = find.descendant(
            of: find.byKey(const Key('device-section-segmented')),
            matching: find.text('Firmware'),
          );
          await tester.ensureVisible(fwSegment);
          await tester.tap(fwSegment);
          await tester.pumpAndSettle();

          final clearSize = tester.getSize(
            find.byKey(const Key('clear-device-firmware-button')),
          );
          expect(
            clearSize.height,
            greaterThanOrEqualTo(DesignTokens.minTouchTarget),
          );

          final selectSize = tester.getSize(
            find.byKey(const Key('assign-fw-fw-hvac-18')),
          );
          expect(
            selectSize.height,
            greaterThanOrEqualTo(DesignTokens.minTouchTarget),
          );

          final listFinder = find.byType(ListView);
          expect(tester.getRect(listFinder).bottom, 844.0);

          final scrollableState = tester.state<ScrollableState>(
            find.descendant(
              of: listFinder,
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ),
            ),
          );
          scrollableState.position.jumpTo(
            scrollableState.position.maxScrollExtent,
          );
          await tester.pumpAndSettle();

          final navPillTop = tester
              .getRect(find.byKey(const Key('floating-nav-pill')))
              .top;
          final availableCardRect = tester.getRect(
            find.ancestor(
              of: find.text('Available Firmware'),
              matching: find.byType(TbSectionCard),
            ),
          );
          expect(
            availableCardRect.bottom,
            closeTo(navPillTop - DesignTokens.spacing16, 0.5),
          );
          expect(tester.takeException(), isNull);
        },
      );
    });

    testWidgets('renders shimmer loader when fetching device info', (
      WidgetTester tester,
    ) async {
      deviceRepo.completer = Completer<TbDeviceInfo>();

      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pump();

      expect(find.byType(TbShimmerList), findsWidgets);
    });

    testWidgets('renders error state and retries successfully', (
      WidgetTester tester,
    ) async {
      deviceRepo.shouldThrow = true;

      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      expect(find.byType(TbEmptyState), findsOneWidget);
      expect(find.text('Failed to load device'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      deviceRepo.shouldThrow = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Production Chiller A'), findsWidgets);
    });

    testWidgets('header card shows live label, metric count and tonal tiles', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('device-header-card')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('device-header-live-label')))
            .data,
        'Live',
      );
      final count = tester.widget<TbAnimatedNumber>(
        find.byKey(const Key('device-header-metric-count')),
      );
      expect(count.value, 2);

      expect(
        find.byKey(const Key('device-simplified-telemetry')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('kpi-tile-temperature')), findsOneWidget);
      expect(find.byKey(const Key('kpi-tile-flowRate')), findsOneWidget);
      expect(find.text('7.4 °C'), findsOneWidget);
      expect(find.text('120.5 m/s'), findsOneWidget);
    });

    testWidgets(
      'renders device header with custom icon, status badge, and 5-section segmented button',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        expect(find.text('Production Chiller A'), findsWidgets);
        expect(find.text('HVAC Chiller · Facility Plant #2'), findsOneWidget);
        expect(find.byType(TbStatusBadge), findsWidgets);
        expect(find.text('ONLINE'), findsOneWidget);

        expect(
          find.byKey(const Key('device-section-segmented')),
          findsOneWidget,
        );
        expect(find.text('Telemetry'), findsOneWidget);
        expect(find.text('Attributes'), findsOneWidget);
        expect(find.text('Firmware'), findsOneWidget);
        expect(find.text('RPC'), findsOneWidget);
        expect(find.text('Alarms'), findsOneWidget);
        expect(find.text('Info'), findsOneWidget);
      },
    );

    testWidgets(
      'telemetry tab shows the sensor view and current values, with no window chips',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('primary-trend-card')), findsOneWidget);
        expect(
          find.byKey(const Key('trend-selector-temperature')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('trend-selector-flowRate')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('trend-selector-flowRate')));
        await tester.pumpAndSettle();
        expect(find.text('Flow Rate (24h)'), findsOneWidget);
        expect(
          find.byKey(const Key('sparkline-card-temperature')),
          findsNothing,
        );
        expect(find.byKey(const Key('telemetry-window-24h')), findsNothing);
        expect(find.textContaining('values now'), findsOneWidget);
      },
    );

    testWidgets('history tab shows trend cards and switches time windows', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('History'));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('sparkline-card-temperature')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sparkline-card-flowRate')), findsOneWidget);

      expect(find.byKey(const Key('telemetry-window-1h')), findsOneWidget);
      expect(find.byKey(const Key('telemetry-window-4h')), findsOneWidget);
      expect(find.byKey(const Key('telemetry-window-24h')), findsOneWidget);
      expect(find.byKey(const Key('telemetry-window-7d')), findsOneWidget);
      expect(find.byKey(const Key('telemetry-window-30d')), findsOneWidget);
      expect(find.byKey(const Key('telemetry-window-custom')), findsOneWidget);

      await tester.tap(find.byKey(const Key('telemetry-window-7d')));
      await tester.pumpAndSettle();

      expect(find.text('Production Chiller A'), findsWidgets);
    });

    testWidgets('the Dates chip opens a date range picker', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('History'));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('telemetry-window-custom')));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);

      Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsNothing);
    });

    testWidgets('long values take a full row while short readings share one', (
      WidgetTester tester,
    ) async {
      telemetryRepo.customLatest = {
        'temperature': TbTsPoint(
          ts: 1700000000000,
          rawValue: 21.5,
          numericValue: 21.5,
        ),
        'humidity': TbTsPoint(
          ts: 1700000000000,
          rawValue: 60,
          numericValue: 60,
        ),
        'target_fw_ts': TbTsPoint(
          ts: 1700000000000,
          rawValue: '2026-11-30 13:53:42',
        ),
      };
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      final short = tester.getSize(
        find.byKey(const ValueKey<String>('metric-temperature')),
      );
      final wide = tester.getSize(
        find.byKey(const ValueKey<String>('metric-target_fw_ts')),
      );
      expect(wide.width, greaterThan(short.width * 1.5));
    });

    testWidgets('a seven-character value is not squeezed into a half row', (
      WidgetTester tester,
    ) async {
      telemetryRepo.customLatest = {
        'temperature': TbTsPoint(
          ts: 1700000000000,
          rawValue: 21.5,
          numericValue: 21.5,
        ),
        'fw_state': TbTsPoint(ts: 1700000000000, rawValue: 'UPDATED'),
      };
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      final state = tester.getSize(
        find.byKey(const ValueKey<String>('metric-fw_state')),
      );
      final short = tester.getSize(
        find.byKey(const ValueKey<String>('metric-temperature')),
      );
      expect(state.width, greaterThan(short.width));
    });

    testWidgets(
      'saves sensor map coordinates via location sheet and simplifies water level, battery % usage chart, signal, and firmware state without firmware graph',
      (WidgetTester tester) async {
        telemetryRepo.customLatest = {
          'waterLevel': const TbTsPoint(
            ts: 1700000000000,
            rawValue: 74,
            numericValue: 74,
          ),
          'risingRate': const TbTsPoint(
            ts: 1700000000000,
            rawValue: 18,
            numericValue: 18,
          ),
          'battery': const TbTsPoint(
            ts: 1700000000000,
            rawValue: 84,
            numericValue: 84,
          ),
          'rssi': const TbTsPoint(
            ts: 1700000000000,
            rawValue: -65,
            numericValue: -65,
          ),
          'current_fw_version': const TbTsPoint(
            ts: 1700000000000,
            rawValue: '1.9',
          ),
          'fw_state': const TbTsPoint(ts: 1700000000000, rawValue: 'UPDATED'),
          'fw_progress': const TbTsPoint(
            ts: 1700000000000,
            rawValue: 100,
            numericValue: 100,
          ),
        };
        telemetryRepo.customHistory = {
          'waterLevel': const [
            TbTsPoint(ts: 1699990000000, rawValue: 56, numericValue: 56),
            TbTsPoint(ts: 1700000000000, rawValue: 74, numericValue: 74),
          ],
          'battery': const [
            TbTsPoint(ts: 1699990000000, rawValue: 88, numericValue: 88),
            TbTsPoint(ts: 1700000000000, rawValue: 84, numericValue: 84),
          ],
          'fw_progress': const [
            TbTsPoint(ts: 1699990000000, rawValue: 50, numericValue: 50),
            TbTsPoint(ts: 1700000000000, rawValue: 100, numericValue: 100),
          ],
        };

        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        // Cylinder water gauge + rate-of-rise
        expect(find.byType(TbWaterLevelGaugeCard), findsOneWidget);
        expect(find.text('74 cm'), findsWidgets);
        expect(find.text('+18 cm/1h'), findsOneWidget);

        // Battery % KPI + dedicated Battery Usage (%) chart
        expect(find.text('84%'), findsWidgets);
        expect(
          find.byKey(const Key('battery-usage-chart-card')),
          findsOneWidget,
        );
        expect(find.text('Good'), findsOneWidget);

        // Firmware shown ONLY as compact version + state — never as a chart!
        expect(
          find.byKey(const Key('simplified-firmware-card')),
          findsOneWidget,
        );
        expect(find.text('Current Firmware'), findsOneWidget);
        expect(find.text('v1.9'), findsOneWidget);
        expect(find.text('UPDATED'), findsOneWidget);
        expect(
          find.byKey(const Key('trend-selector-fw_progress')),
          findsNothing,
        );

        // Open sensor map location sheet and save coordinates to SERVER_SCOPE
        await tester.tap(find.byKey(const Key('device-sensor-location-bar')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('sensor-lat-input')),
          '21.0074',
        );
        await tester.enterText(
          find.byKey(const Key('sensor-lon-input')),
          '105.7942',
        );
        await tester.enterText(
          find.byKey(const Key('sensor-address-input')),
          'Tran Duy Hung - Pham Hung',
        );
        await tester.tap(find.byKey(const Key('sensor-location-save-btn')));
        await tester.pumpAndSettle();

        expect(telemetryRepo.savedAttributes['latitude'], 21.0074);
        expect(telemetryRepo.savedAttributes['longitude'], 105.7942);
        expect(
          telemetryRepo.savedAttributes['address'],
          'Tran Duy Hung - Pham Hung',
        );
        expect(
          find.textContaining('Tran Duy Hung - Pham Hung'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders attributes section, filters scope, and adds a new attribute via bottom sheet',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        final attrTab = find.text('Attributes');
        await tester.ensureVisible(attrTab);
        await tester.tap(attrTab);
        await tester.pumpAndSettle();

        expect(find.text('Server'), findsOneWidget);
        expect(find.text('Shared'), findsOneWidget);
        expect(find.text('firmwareVersion'), findsOneWidget);
        expect(find.text('v2.4.1'), findsOneWidget);

        // Add attribute button
        expect(find.byKey(const Key('attr-add-button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('attr-add-button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('attr-key-input')),
          'maxPower',
        );
        await tester.enterText(
          find.byKey(const Key('attr-value-input')),
          '45.0',
        );
        await tester.tap(find.byKey(const Key('attr-save-button')));
        await tester.pumpAndSettle();

        expect(telemetryRepo.savedAttributes, containsPair('maxPower', 45.0));
        expect(find.text('Saved maxPower'), findsOneWidget);
      },
    );

    testWidgets('deletes an attribute in attributes section', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      final attrTab = find.text('Attributes');
      await tester.ensureVisible(attrTab);
      await tester.tap(attrTab);
      await tester.pumpAndSettle();

      expect(find.text('firmwareVersion'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('confirm-delete-attribute-btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('confirm-delete-attribute-btn')));
      await tester.pumpAndSettle();

      expect(telemetryRepo.deletedKeys, contains('firmwareVersion'));
      expect(find.text('Deleted firmwareVersion'), findsOneWidget);
    });

    testWidgets(
      'renders RPC section, switches to one-way, fills form, and submits RPC command',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        final rpcTab = find.text('RPC');
        await tester.ensureVisible(rpcTab);
        await tester.tap(rpcTab);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('rpc-mode-segmented')), findsOneWidget);
        expect(find.byKey(const Key('rpc-method-input')), findsOneWidget);
        expect(find.byKey(const Key('rpc-params-input')), findsOneWidget);
        expect(find.byKey(const Key('rpc-send-button')), findsOneWidget);

        // Switch to one-way
        final oneWaySegment = find.text('One-way');
        await tester.ensureVisible(oneWaySegment);
        await tester.tap(oneWaySegment);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('rpc-method-input')),
          'setSpeed',
        );
        await tester.enterText(
          find.byKey(const Key('rpc-params-input')),
          '{"rpm": 1800}',
        );
        await tester.tap(find.byKey(const Key('rpc-send-button')));
        await tester.pumpAndSettle();

        expect(rpcRepo.oneWayCalls.any((c) => c.method == 'setSpeed'), isTrue);
      },
    );

    testWidgets(
      'renders device alarms section with quick Ack and Clear actions',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        final alarmsTab = find.text('Alarms');
        await tester.ensureVisible(alarmsTab);
        await tester.tap(alarmsTab);
        await tester.pumpAndSettle();

        expect(find.text('High Temp Alert'), findsOneWidget);
        expect(find.text('MAJOR'), findsOneWidget);

        expect(
          find.byKey(const Key('device-alarm-ack-alarm-dev-1')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('device-alarm-ack-alarm-dev-1')));
        await tester.pumpAndSettle();

        expect(alarmRepo.ackCalls, contains('alarm-dev-1'));

        expect(
          find.byKey(const Key('device-alarm-clear-alarm-dev-1')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('device-alarm-clear-alarm-dev-1')),
        );
        await tester.pumpAndSettle();

        expect(alarmRepo.clearCalls, contains('alarm-dev-1'));
      },
    );

    testWidgets(
      'renders info section metadata and toggles credentials display',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        final infoTab = find.text('Info');
        await tester.ensureVisible(infoTab);
        await tester.tap(infoTab);
        await tester.pumpAndSettle();

        expect(find.text('Facility Plant #2'), findsWidgets);
        expect(find.text('Credentials'), findsOneWidget);

        expect(
          find.byKey(const Key('toggle-credentials-button')),
          findsOneWidget,
        );
        // Technical also has a Show toggle, collapsed by default.
        expect(find.text('Show'), findsNWidgets(2));

        await tester.tap(find.byKey(const Key('toggle-credentials-button')));
        await tester.pumpAndSettle();

        expect(find.text('Hide'), findsOneWidget);
        expect(find.text('ACCESS_TOKEN'), findsOneWidget);
        expect(find.text('token-chiller-xyz-987'), findsOneWidget);
      },
    );

    testWidgets(
      'renders 403 permission denied notice safely when credentials access restricted',
      (WidgetTester tester) async {
        deviceRepo.forbiddenCredentials = true;

        await tester.pumpWidget(buildTestWidget(tester));
        await tester.pumpAndSettle();

        final infoTab = find.text('Info');
        await tester.ensureVisible(infoTab);
        await tester.tap(infoTab);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('toggle-credentials-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('credentials-error-notice')),
          findsOneWidget,
        );
        expect(
          find.text('Restricted — insufficient permissions'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders embedded mode with refresh action and no top navigation bar',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildTestWidget(tester, embedded: true));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Refresh device'), findsOneWidget);
        expect(find.byTooltip('Back'), findsNothing);
      },
    );

    testWidgets('key action touch targets meet >= 48dp minimum', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(tester));
      await tester.pumpAndSettle();

      final alarmsTab = find.text('Alarms');
      await tester.ensureVisible(alarmsTab);
      await tester.tap(alarmsTab);
      await tester.pumpAndSettle();

      final ackTarget = tester.getSize(
        find.byKey(const Key('device-alarm-ack-alarm-dev-1')),
      );
      expect(ackTarget.width, greaterThanOrEqualTo(48.0));
      expect(ackTarget.height, greaterThanOrEqualTo(48.0));

      final clearTarget = tester.getSize(
        find.byKey(const Key('device-alarm-clear-alarm-dev-1')),
      );
      expect(clearTarget.width, greaterThanOrEqualTo(48.0));
      expect(clearTarget.height, greaterThanOrEqualTo(48.0));
    });

    testWidgets(
      'renders cleanly in dark theme and 2.0x text scale with reduced motion',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          buildTestWidget(
            tester,
            theme: tbDarkTheme(),
            textScale: 2.0,
            disableAnimations: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Production Chiller A'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    group('Mobile NavigationPage shell bottom margins & paddings', () {
      Finder verticalScrollableIn(Finder parent) => find.descendant(
        of: parent,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );

      testWidgets(
        'History tab scrolls under floating NavigationBar and clears pill by spacing16 at maxScrollExtent',
        (WidgetTester tester) async {
          final keys = ['temperature', 'humidity', 'pressure', 'flowRate'];
          telemetryRepo.customLatest = {
            for (var i = 0; i < keys.length; i++)
              keys[i]: TbTsPoint(
                ts: 1700000000000,
                rawValue: 10.0 + i,
                numericValue: 10.0 + i,
              ),
          };
          telemetryRepo.customHistory = {
            for (var i = 0; i < keys.length; i++)
              keys[i]: [
                TbTsPoint(
                  ts: 1699990000000,
                  rawValue: 9.0 + i,
                  numericValue: 9.0 + i,
                ),
                TbTsPoint(
                  ts: 1700000000000,
                  rawValue: 10.0 + i,
                  numericValue: 10.0 + i,
                ),
              ],
          };

          await tester.pumpWidget(buildMobileShellWidget(tester));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('History'));
          await tester.tap(find.text('History'));
          await tester.pumpAndSettle();

          final listFinder = find.byType(ListView);
          expect(tester.getRect(listFinder).bottom, 844.0);

          // Window chips stay on a single horizontal row on 390dp phone width
          final chip1hY = tester
              .getCenter(find.byKey(const Key('telemetry-window-1h')))
              .dy;
          final chip7dY = tester
              .getCenter(find.byKey(const Key('telemetry-window-7d')))
              .dy;
          expect(chip1hY, closeTo(chip7dY, 0.5));

          final scrollableState = tester.state<ScrollableState>(
            verticalScrollableIn(listFinder),
          );
          scrollableState.position.jumpTo(
            scrollableState.position.maxScrollExtent,
          );
          await tester.pumpAndSettle();

          // TbFloatingNavBar pill (the border is part of its own rect)
          final navPillTop = tester
              .getRect(find.byKey(const Key('floating-nav-pill')))
              .top;
          final lastCardRect = tester.getRect(
            find.byKey(const Key('sparkline-card-temperature')),
          );
          expect(
            lastCardRect.bottom,
            closeTo(navPillTop - DesignTokens.spacing16, 0.5),
          );
        },
      );

      testWidgets(
        'Telemetry tab with empty data renders a single empty state cleanly above floating NavigationBar',
        (WidgetTester tester) async {
          deviceRepo.device = const TbDeviceInfo(
            id: 'dev-detail-1',
            name: 'Production Chiller A',
            type: 'HVAC Chiller',
            active: true,
          );
          telemetryRepo.customLatest = const {};
          telemetryRepo.customHistory = const {};

          await tester.pumpWidget(
            buildMobileShellWidget(tester, size: const Size(360, 680)),
          );
          await tester.pumpAndSettle();

          expect(find.byType(TbEmptyState), findsOneWidget);
          final navPillTop = tester
              .getRect(find.byKey(const Key('floating-nav-pill')))
              .top;
          final emptyRect = tester.getRect(find.byType(TbEmptyState));
          expect(emptyRect.bottom, lessThanOrEqualTo(navPillTop));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Attributes tab empty state and CTA button sit cleanly above floating NavigationBar on compact mobile screen',
        (WidgetTester tester) async {
          telemetryRepo.attributesByScope['SERVER_SCOPE'] = [];

          await tester.pumpWidget(
            buildMobileShellWidget(tester, size: const Size(360, 680)),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Attributes'));
          await tester.pumpAndSettle();

          expect(find.byType(TbEmptyState), findsOneWidget);
          final navPillTop = tester
              .getRect(find.byKey(const Key('floating-nav-pill')))
              .top;
          final ctaRect = tester.getRect(
            find.widgetWithText(FilledButton, 'Add attribute'),
          );
          expect(
            ctaRect.bottom,
            lessThanOrEqualTo(navPillTop - DesignTokens.spacing16),
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'Attributes tab list items clear floating NavigationBar by exact spacing16 without extra trailing margin, and SnackBar clears NavigationBar',
        (WidgetTester tester) async {
          telemetryRepo.attributesByScope['SERVER_SCOPE'] = [
            for (var i = 0; i < 10; i++)
              TbAttributeEntry(
                key: 'attr_$i',
                value: 'val_$i',
                lastUpdateTs: 1700000000000,
                scope: TbAttributeScope.serverScope,
              ),
          ];

          await tester.pumpWidget(buildMobileShellWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Attributes'));
          await tester.pumpAndSettle();

          final addBtnSize = tester.getSize(
            find.byKey(const Key('attr-add-button')),
          );
          expect(
            addBtnSize.height,
            greaterThanOrEqualTo(DesignTokens.minTouchTarget),
          );

          final listFinder = find.byType(ListView);
          expect(tester.getRect(listFinder).bottom, 844.0);

          final scrollableState = tester.state<ScrollableState>(
            verticalScrollableIn(listFinder),
          );
          scrollableState.position.jumpTo(
            scrollableState.position.maxScrollExtent,
          );
          await tester.pumpAndSettle();

          final navPillTop = tester
              .getRect(find.byKey(const Key('floating-nav-pill')))
              .top;
          final lastCardFinder = find.ancestor(
            of: find.text('attr_9'),
            matching: find.byType(Container),
          );
          final lastCardRect = tester.getRect(lastCardFinder.first);
          expect(
            lastCardRect.bottom,
            closeTo(navPillTop - DesignTokens.spacing16, 0.5),
          );

          // Deleting an attribute shows a floating SnackBar surface above the NavigationBar
          await tester.tap(find.byKey(const Key('attr-delete-attr_9')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('confirm-delete-attribute-btn')),
          );
          await tester.pumpAndSettle();

          final snackSurfaceFinder = find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          );
          final snackSurfaceRect = tester.getRect(snackSurfaceFinder.first);
          expect(
            snackSurfaceRect.bottom,
            lessThanOrEqualTo(navPillTop - DesignTokens.spacing8),
          );
        },
      );

      testWidgets(
        'Attribute editor modal bottom sheet respects bottom safe area when keyboard is closed',
        (WidgetTester tester) async {
          await tester.pumpWidget(buildMobileShellWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Attributes'));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('attr-add-button')));
          await tester.pumpAndSettle();

          final saveRect = tester.getRect(
            find.byKey(const Key('attr-save-button')),
          );
          expect(
            saveRect.bottom,
            lessThanOrEqualTo(844.0 - 34.0 - DesignTokens.spacing16),
          );
        },
      );
    });

    group('SmartFlood Config & Edit Device Details', () {
      Finder configScrollable() => find.descendant(
        of: find.byKey(const Key('smartflood-config-list')),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );

      void seedSmartFloodAttributes({int cfgVer = 71, int activeCfgVer = 71}) {
        telemetryRepo.attributesByScope['SHARED_SCOPE'] = [
          TbAttributeEntry(
            key: 'cfg_ver',
            value: cfgVer,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'reboot_req_id',
            value: 8,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'type_name',
            value: 'lu_quet',
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'install_height_cm',
            value: 200,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'interval_emergency_s',
            value: 60,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'watch_measure_interval_s',
            value: 120,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          const TbAttributeEntry(
            key: 'interval_normal_s',
            value: 180,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
        ];
        telemetryRepo.attributesByScope['CLIENT_SCOPE'] = [
          TbAttributeEntry(
            key: 'active_cfg_ver',
            value: activeCfgVer,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
          const TbAttributeEntry(
            key: 'active_type',
            value: 'lu_quet',
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
          const TbAttributeEntry(
            key: 'active_install_height_cm',
            value: 200,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
        ];
      }

      testWidgets(
        'renders SmartFlood Config section with sync badge, blocks invalid ordering, and saves incremented cfg_ver',
        (WidgetTester tester) async {
          seedSmartFloodAttributes(cfgVer: 71, activeCfgVer: 71);
          deviceRepo.device = deviceRepo.device.copyWith(
            deviceProfileName: 'SmartFlood',
            type: 'SmartFlood',
          );

          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Config'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('smartflood-sync-badge')),
            findsOneWidget,
          );
          expect(find.text('Synced'), findsOneWidget);
          expect(find.text('71'), findsWidgets);

          // Violate ordering rule 1: interval_emergency_s (150) >= watch_measure_interval_s (120)
          final emergencyField = find.byKey(
            const Key('smartflood-field-interval_emergency_s'),
          );
          await tester.scrollUntilVisible(
            emergencyField,
            200,
            scrollable: configScrollable(),
          );
          await tester.enterText(emergencyField, '150');
          await tester.pumpAndSettle();

          // Scroll to Save button and verify invalid save is blocked
          final saveBtn = find.byKey(const Key('smartflood-save-config-btn'));
          await tester.scrollUntilVisible(
            saveBtn,
            300,
            scrollable: configScrollable(),
          );
          await tester.ensureVisible(saveBtn);
          await tester.pumpAndSettle();
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
          expect(telemetryRepo.savedAttributes, isEmpty);

          // Wait for validation error SnackBar to auto-dismiss so it won't obscure Save later
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();

          // Scroll back to top and verify ordering error banner is visible
          final listScrollable = tester.state<ScrollableState>(
            configScrollable(),
          );
          listScrollable.position.jumpTo(0);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('smartflood-ordering-error-banner')),
            findsOneWidget,
          );

          // Fix emergency interval back to 60 and update install_height_cm to 250
          await tester.scrollUntilVisible(
            emergencyField,
            200,
            scrollable: configScrollable(),
          );
          await tester.enterText(emergencyField, '60');
          await tester.pumpAndSettle();

          final heightField = find.byKey(
            const Key('smartflood-field-install_height_cm'),
          );
          listScrollable.position.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            heightField,
            200,
            scrollable: configScrollable(),
          );
          await tester.enterText(heightField, '250');
          await tester.pumpAndSettle();

          // Save valid configuration
          await tester.scrollUntilVisible(
            saveBtn,
            300,
            scrollable: configScrollable(),
          );
          await tester.ensureVisible(saveBtn);
          await tester.pumpAndSettle();
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(telemetryRepo.savedAttributes['cfg_ver'], 72);
          expect(telemetryRepo.savedAttributes['install_height_cm'], 250);
          expect(telemetryRepo.savedAttributes['interval_emergency_s'], 60);
          expect(
            telemetryRepo.savedAttributes.containsKey('reboot_req_id'),
            isFalse,
          );
        },
      );

      testWidgets(
        'Reboot device button asks confirmation and increments reboot_req_id in SHARED_SCOPE',
        (WidgetTester tester) async {
          seedSmartFloodAttributes(cfgVer: 71, activeCfgVer: 70);

          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Config'));
          await tester.pumpAndSettle();

          expect(find.text('Pending sync'), findsOneWidget);

          await tester.tap(find.byKey(const Key('smartflood-reboot-btn')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('smartflood-confirm-reboot-btn')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('smartflood-confirm-reboot-btn')),
          );
          await tester.pumpAndSettle();

          expect(telemetryRepo.savedAttributes['reboot_req_id'], 9);
        },
      );

      testWidgets(
        'Edit Device Info sheet updates Name, Label, SmartFlood profile, and Assigned firmware',
        (WidgetTester tester) async {
          seedSmartFloodAttributes();
          deviceRepo.profiles = const [
            TbDeviceProfileSummary(id: 'dp-sf', name: 'SmartFlood'),
            TbDeviceProfileSummary(id: 'prof-hvac', name: 'Chiller Profile'),
          ];

          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Config'));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('smartflood-edit-device-btn')));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('edit-device-name-field')),
            'Flood Node A01',
          );
          await tester.enterText(
            find.byKey(const Key('edit-device-label-field')),
            'Cau Giay Culvert',
          );

          // Select SmartFlood profile
          await tester.tap(
            find.byKey(const Key('edit-device-profile-dropdown')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('SmartFlood').last);
          await tester.pumpAndSettle();

          // Save device details
          await tester.tap(find.byKey(const Key('save-device-details-btn')));
          await tester.pumpAndSettle();

          expect(deviceRepo.deviceDetailUpdates, hasLength(1));
          final saved = deviceRepo.deviceDetailUpdates.single;
          expect(saved['name'], 'Flood Node A01');
          expect(saved['label'], 'Cau Giay Culvert');
          expect(saved['deviceProfileName'], 'SmartFlood');
          expect(saved['deviceProfileId'], 'dp-sf');
          expect(saved['updateFirmware'], isTrue);
        },
      );

      testWidgets(
        'saving SmartFlood config deletes cleared optional SHARED_SCOPE keys on server',
        (WidgetTester tester) async {
          seedSmartFloodAttributes();
          telemetryRepo.attributesByScope['SHARED_SCOPE'] = [
            ...telemetryRepo.attributesByScope['SHARED_SCOPE']!,
            const TbAttributeEntry(
              key: 'watch_enter_pct_threshold_rate',
              value: 55,
              lastUpdateTs: 1700000000000,
              scope: TbAttributeScope.sharedScope,
            ),
          ];

          await tester.pumpWidget(buildTestWidget(tester));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Config'));
          await tester.pumpAndSettle();

          final optionalField = find.byKey(
            const Key('smartflood-field-watch_enter_pct_threshold_rate'),
          );
          await tester.scrollUntilVisible(
            optionalField,
            250,
            scrollable: configScrollable(),
          );
          await tester.enterText(optionalField, '');
          await tester.pumpAndSettle();

          final saveBtn = find.byKey(const Key('smartflood-save-config-btn'));
          await tester.scrollUntilVisible(
            saveBtn,
            250,
            scrollable: configScrollable(),
          );
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(
            telemetryRepo.deletedKeys,
            contains('watch_enter_pct_threshold_rate'),
          );
        },
      );

      testWidgets(
        'starts live WS telemetry subscription when initial device telemetry map is empty',
        (WidgetTester tester) async {
          deviceRepo.device = TbDeviceInfo(
            id: deviceRepo.device.id,
            name: deviceRepo.device.name,
            type: deviceRepo.device.type,
            deviceProfileName: deviceRepo.device.deviceProfileName,
            active: true,
          );
          telemetryRepo.customLatest = const {
            'temperature': TbTsPoint(
              ts: 1700000000000,
              rawValue: '21.0',
              numericValue: 21.0,
            ),
          };
          final subscribedKeys = <List<String>>[];

          await tester.pumpWidget(
            buildTestWidget(
              tester,
              extraOverrides: [
                liveEntityTelemetryProvider.overrideWith((ref, arg) {
                  subscribedKeys.add(arg.keys);
                  return Stream.value(const {
                    'temperature': TbTsPoint(
                      ts: 1700000005000,
                      rawValue: '29.5',
                      numericValue: 29.5,
                    ),
                  });
                }),
              ],
            ),
          );
          await tester.pumpAndSettle();

          expect(subscribedKeys, isNotEmpty);
          expect(subscribedKeys.last, contains('temperature'));
          expect(find.textContaining('29.5'), findsWidgets);
        },
      );
    });
  });
}
