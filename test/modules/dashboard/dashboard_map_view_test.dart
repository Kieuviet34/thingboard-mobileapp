import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/dashboard_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/modules/dashboard/dashboard_details_page.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';

class _MapDashboardRepo implements DashboardRepository {
  _MapDashboardRepo(this.dashboard);

  final TbDashboard dashboard;

  @override
  Future<TbDashboard> getDashboardById(String dashboardId) async => dashboard;

  @override
  Future<PageData<TbDashboardInfo>> getDashboards(
    PageQuery query, {
    Authority? authority,
    String? customerId,
    CancelToken? cancelToken,
  }) async => const PageData<TbDashboardInfo>(
    data: [],
    totalPages: 0,
    totalElements: 0,
    hasNext: false,
  );

  @override
  Future<TbHomeDashboardInfo?> getHomeDashboardInfo() async => null;

  @override
  Future<UserDashboardsInfo> getLastVisitedDashboards() async =>
      const UserDashboardsInfo();

  @override
  Future<UserDashboardsInfo> reportDashboardAction(
    String dashboardId,
    String action,
  ) async => const UserDashboardsInfo();
}

class _MapTelemetryRepo implements TelemetryRepository {
  _MapTelemetryRepo({
    required this.latestByEntity,
    this.attributesByEntity = const {},
  });

  final Map<String, Map<String, TbTsPoint>> latestByEntity;
  final Map<String, List<TbAttributeEntry>> attributesByEntity;

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  ) async {
    final entries = attributesByEntity[entityId.id] ?? const [];
    return entries.where((a) => a.scope == scope).toList(growable: false);
  }

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {}

  @override
  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  ) async {}

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) async => latestByEntity[entityId.id] ?? const <String, TbTsPoint>{};

  @override
  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  }) async => const <String, List<TbTsPoint>>{};
}

class _FleetDeviceRepo implements DeviceRepository {
  _FleetDeviceRepo(this.devices);

  final List<TbDeviceInfo> devices;

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) async => {};

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async => PageData<TbDeviceInfo>(
    data: devices,
    totalPages: 1,
    totalElements: devices.length,
    hasNext: false,
  );

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async => const PageData<TbDeviceProfileSummary>(
    data: [],
    totalPages: 0,
    totalElements: 0,
    hasNext: false,
  );

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async =>
      devices.firstWhere((d) => d.id == deviceId);

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async =>
      TbDeviceCredentials(
        id: 'cred-$deviceId',
        deviceId: deviceId,
        credentialsType: 'ACCESS_TOKEN',
        credentialsId: 'tok-$deviceId',
      );

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async => const TbClaimResult(response: 'SUCCESS');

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
  }) async => getDeviceInfo(deviceId);

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async => getDeviceInfo(deviceId);
}

class _LiveConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz/',
    mode: SessionMode.live,
  );
}

void main() {
  group('Dashboard OpenStreetMap View & dashboard_controller', () {
    testWidgets(
      'renders OpenStreetMap FlutterMap view for pure GPS map-widget dashboard and updates live coordinates over WebSocket',
      (tester) async {
        final liveUpdates =
            StreamController<Map<String, TbTsPoint>>.broadcast();
        addTearDown(liveUpdates.close);

        const dashboardId = 'dash-osm-tracker';
        const deviceId = 'dev-gps-01';
        const dashboard = TbDashboard(
          info: TbDashboardInfo(
            id: dashboardId,
            title: 'Fleet OpenStreetMap Tracker',
          ),
          configuration: {
            'entityAliases': {
              'a1': {
                'id': 'a1',
                'alias': 'Tracker 01',
                'filter': {
                  'type': 'singleEntity',
                  'singleEntity': {'entityType': 'DEVICE', 'id': deviceId},
                },
              },
            },
            'widgets': {
              'map-w1': {
                'typeFullFqn': 'system.maps.openstreet_map',
                'config': {
                  'datasources': [
                    {
                      'type': 'entity',
                      'entityAliasId': 'a1',
                      'dataKeys': [
                        {'name': 'latitude', 'type': 'timeseries'},
                        {'name': 'longitude', 'type': 'timeseries'},
                      ],
                    },
                  ],
                },
              },
            },
          },
        );

        final telRepo = _MapTelemetryRepo(
          latestByEntity: {
            deviceId: const {
              'latitude': TbTsPoint(
                ts: 1700000001000,
                rawValue: 21.0285,
                numericValue: 21.0285,
              ),
              'longitude': TbTsPoint(
                ts: 1700000001000,
                rawValue: 105.8542,
                numericValue: 105.8542,
              ),
            },
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbStorageProvider.overrideWithValue(FakeSecureStorage()),
              tbAppPreferencesProvider.overrideWithValue(
                FakeAppPreferences(sessionMode: SessionMode.live),
              ),
              wsChannelFactoryProvider.overrideWithValue(
                (_) => FakeWebSocketChannel(),
              ),
              serverConfigProvider.overrideWith(_LiveConfigController.new),
              dashboardRepositoryProvider.overrideWithValue(
                _MapDashboardRepo(dashboard),
              ),
              telemetryRepositoryProvider.overrideWithValue(telRepo),
              wsConnectionStateProvider.overrideWith(
                (ref) => Stream.value(WsConnectionState.authenticated),
              ),
              liveEntityTelemetryProvider.overrideWith(
                (ref, params) => liveUpdates.stream,
              ),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: MaterialApp(
                theme: tbLightTheme(),
                darkTheme: tbDarkTheme(),
                home: const DashboardDetailsPage(dashboardId: dashboardId),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Must NOT fall back to "Web dashboard" empty state when GPS map exists
        expect(find.byType(TbEmptyState), findsNothing);
        expect(find.byKey(const Key('dashboard-map-card')), findsOneWidget);
        expect(find.byType(FlutterMap), findsOneWidget);

        final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
        expect(
          tileLayer.urlTemplate,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        );
        expect(find.text('© OpenStreetMap'), findsOneWidget);
        expect(find.text('21.0285, 105.8542'), findsOneWidget);

        // Verify >= 48dp touch targets on map overlay buttons
        final recenterSize = tester.getSize(
          find.byKey(const Key('dashboard-map-recenter-btn')),
        );
        expect(
          recenterSize.width,
          greaterThanOrEqualTo(DesignTokens.minTouchTarget),
        );
        expect(
          recenterSize.height,
          greaterThanOrEqualTo(DesignTokens.minTouchTarget),
        );

        // Push live WebSocket GPS update -> coordinate pill updates immediately
        liveUpdates.add(const {
          'latitude': TbTsPoint(
            ts: 1700000009000,
            rawValue: 21.0312,
            numericValue: 21.0312,
          ),
          'longitude': TbTsPoint(
            ts: 1700000009000,
            rawValue: 105.8589,
            numericValue: 105.8589,
          ),
        });
        await tester.pumpAndSettle();

        expect(find.text('21.0312, 105.8589'), findsOneWidget);
      },
    );

    testWidgets(
      'dashboardMapPinsProvider resolves multi-device dynamic alias pins onto OpenStreetMap cleanly at 2.0x text scale',
      (tester) async {
        const dashboardId = 'dash-multi-osm';
        const dashboard = TbDashboard(
          info: TbDashboardInfo(
            id: dashboardId,
            title: 'Hanoi Flood Stations Map',
          ),
          configuration: {
            'entityAliases': {
              'a-fleet': {
                'id': 'a-fleet',
                'alias': 'All Flood Stations',
                'filter': {
                  'type': 'deviceType',
                  'deviceType': 'Bringter Flood',
                },
              },
            },
            'widgets': {
              'w-osm': {
                'bundleAlias': 'maps',
                'typeAlias': 'openstreet_map',
                'config': {
                  'datasources': [
                    {
                      'type': 'entity',
                      'entityAliasId': 'a-fleet',
                      'dataKeys': [
                        {'name': 'latitude', 'type': 'attribute'},
                        {'name': 'longitude', 'type': 'attribute'},
                        {'name': 'waterLevel', 'type': 'timeseries'},
                      ],
                    },
                  ],
                },
              },
            },
          },
        );

        final devices = const [
          TbDeviceInfo(
            id: 'station-1',
            name: 'Station Cau Giay',
            type: 'Bringter Flood',
            active: true,
          ),
          TbDeviceInfo(
            id: 'station-2',
            name: 'Station My Dinh',
            type: 'Bringter Flood',
            active: true,
          ),
        ];

        final telRepo = _MapTelemetryRepo(
          latestByEntity: const {
            'station-1': {
              'waterLevel': TbTsPoint(
                ts: 1700000005000,
                rawValue: 32,
                numericValue: 32,
              ),
            },
            'station-2': {
              'waterLevel': TbTsPoint(
                ts: 1700000005000,
                rawValue: 14,
                numericValue: 14,
              ),
            },
          },
          attributesByEntity: const {
            'station-1': [
              TbAttributeEntry(
                key: 'latitude',
                value: 21.0362,
                lastUpdateTs: 1,
                scope: TbAttributeScope.serverScope,
              ),
              TbAttributeEntry(
                key: 'longitude',
                value: 105.7906,
                lastUpdateTs: 1,
                scope: TbAttributeScope.serverScope,
              ),
            ],
            'station-2': [
              TbAttributeEntry(
                key: 'latitude',
                value: 21.0285,
                lastUpdateTs: 1,
                scope: TbAttributeScope.serverScope,
              ),
              TbAttributeEntry(
                key: 'longitude',
                value: 105.7763,
                lastUpdateTs: 1,
                scope: TbAttributeScope.serverScope,
              ),
            ],
          },
        );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbStorageProvider.overrideWithValue(FakeSecureStorage()),
              tbAppPreferencesProvider.overrideWithValue(
                FakeAppPreferences(sessionMode: SessionMode.live),
              ),
              wsChannelFactoryProvider.overrideWithValue(
                (_) => FakeWebSocketChannel(),
              ),
              serverConfigProvider.overrideWith(_LiveConfigController.new),
              dashboardRepositoryProvider.overrideWithValue(
                _MapDashboardRepo(dashboard),
              ),
              deviceRepositoryProvider.overrideWithValue(
                _FleetDeviceRepo(devices),
              ),
              telemetryRepositoryProvider.overrideWithValue(telRepo),
              wsConnectionStateProvider.overrideWith(
                (ref) => Stream.value(WsConnectionState.authenticated),
              ),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(2.0),
                disableAnimations: true,
              ),
              child: MaterialApp(
                theme: tbDarkTheme(),
                home: const DashboardDetailsPage(dashboardId: dashboardId),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('dashboard-map-card')), findsOneWidget);
        expect(find.text('2 pins'), findsOneWidget);

        final markerLayer = tester.widget<MarkerLayer>(
          find.byType(MarkerLayer),
        );
        expect(markerLayer.markers.length, 2);

        expect(
          find.descendant(
            of: find.byKey(const Key('dashboard-pin-station-1')),
            matching: find.text('Station Cau Giay'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('dashboard-pin-station-1')),
            matching: find.textContaining('Watch'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('dashboard-pin-station-2')),
            matching: find.text('Station My Dinh'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('dashboard-pin-station-2')),
            matching: find.textContaining('Online'),
          ),
          findsOneWidget,
        );

        final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
        expect(
          tileLayer.urlTemplate,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        );

        // Toggle to Vietnam provincial choropleth overview and back to detailed pins
        final viewModeBtn = find.byKey(
          const Key('dashboard-map-view-mode-btn'),
        );
        expect(viewModeBtn, findsOneWidget);
        expect(
          tester.getSize(viewModeBtn).width,
          greaterThanOrEqualTo(DesignTokens.minTouchTarget),
        );
        expect(
          tester.getSize(viewModeBtn).height,
          greaterThanOrEqualTo(DesignTokens.minTouchTarget),
        );

        await tester.ensureVisible(viewModeBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        expect(find.byType(TileLayer), findsNothing);
        expect(
          find.byKey(const Key('vietnam-province-polygon-layer')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('province-cluster-HN')), findsOneWidget);
        expect(
          find.byKey(const Key('province-alert-badge-HN')),
          findsOneWidget,
        );

        // Tap Hanoi cluster to zoom back into detailed street view
        final hanoiCluster = find.byKey(const Key('province-cluster-HN'));
        await tester.ensureVisible(hanoiCluster);
        await tester.pumpAndSettle();
        await tester.tap(hanoiCluster);
        await tester.pumpAndSettle();

        expect(find.byType(TileLayer), findsOneWidget);
        expect(
          find.byKey(const Key('dashboard-pin-station-1')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
