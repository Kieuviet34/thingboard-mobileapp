import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_map_section.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_vietnam_choropleth_layer.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';

class _DemoServerConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz/',
    mode: SessionMode.demo,
  );
}

class _TrackingTileProvider extends MemoryTransparentTileProvider {
  bool isDisposed = false;

  @override
  void dispose() {
    isDisposed = true;
    super.dispose();
  }
}

void main() {
  group('TbSensorMapSection & Map Provider Config Sheet', () {
    testWidgets(
      'uses OpenStreetMap by default and stores API key in secure storage via map provider sheet',
      (tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();

        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
              ),
            ],
            child: MaterialApp(
              theme: tbLightTheme(),
              darkTheme: tbDarkTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: TbSensorMapSection()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Starts in whole-country Vietnam overview with generous map height.
        expect(
          tester.getSize(find.byKey(const Key('sensor-map-canvas'))).height,
          greaterThanOrEqualTo(380.0),
        );
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsOneWidget,
        );

        // Switch to street detail mode to inspect TileLayer.
        await tester.tap(find.byKey(const Key('sensor-map-view-mode-btn')));
        await tester.pumpAndSettle();

        // Default TileLayer uses OpenStreetMap
        final initialTileLayer = tester.widget<TileLayer>(
          find.byType(TileLayer),
        );
        expect(
          initialTileLayer.urlTemplate,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        );
        expect(find.text('© OpenStreetMap'), findsOneWidget);

        // Open Map Provider configuration sheet
        await tester.tap(find.byKey(const Key('sensor-map-provider-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Map Provider & API'), findsOneWidget);

        // Select Custom without valid {z}/{x}/{y} URL -> shows inline validation error
        await tester.tap(find.byKey(const Key('map-provider-chip-custom')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('map-custom-light-url-input')),
          'https://invalid.example.com/tiles',
        );
        await tester.tap(find.byKey(const Key('map-config-save-btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('{z}, {x}, and {y}'), findsOneWidget);

        // Select Mapbox and save API key
        await tester.tap(find.byKey(const Key('map-provider-chip-mapbox')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('map-api-key-input')),
          'pk.live_mapbox_token_777',
        );
        await tester.tap(find.byKey(const Key('map-config-save-btn')));
        await tester.pumpAndSettle();

        // Verify TileLayer updated to Mapbox streets with token and key is in TbStorage
        final updatedTileLayer = tester.widget<TileLayer>(
          find.byType(TileLayer),
        );
        expect(
          updatedTileLayer.urlTemplate,
          'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=pk.live_mapbox_token_777',
        );
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'pk.live_mapbox_token_777',
        );
        expect(prefs.mapTileProvider, 'mapbox');
      },
    );

    testWidgets(
      'displays sensor name and status on map pins, supports accent-insensitive search and 34 Vietnam provinces picker at 2.0x scale',
      (tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();

        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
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
                home: const Scaffold(
                  body: SingleChildScrollView(child: TbSensorMapSection()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Switch from whole-country overview to detail street map to inspect pins.
        final viewModeBtn = find.byKey(const Key('sensor-map-view-mode-btn'));
        await tester.ensureVisible(viewModeBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        // Sensor pins show both sensor name AND status
        final underpassPin = find.byKey(const Key('sensor-pin-dev-7'));
        expect(underpassPin, findsOneWidget);
        expect(
          find.descendant(
            of: underpassPin,
            matching: find.text('Flood-Sensor-Underpass-01'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: underpassPin,
            matching: find.textContaining('Alarm'),
          ),
          findsOneWidget,
        );

        // Accent-insensitive search matches province & sensor suggestions
        await tester.enterText(
          find.byKey(const Key('sensor-map-search-input')),
          'ha noi',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sensor-map-search-results')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('map-province-suggestion-HN')),
          findsOneWidget,
        );

        // Open 34 Vietnam provinces picker & search merged former province alias
        final pickerBtn = find.byKey(
          const Key('sensor-map-province-picker-btn'),
        );
        expect(tester.getSize(pickerBtn).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(pickerBtn).height, greaterThanOrEqualTo(48.0));

        await tester.tap(pickerBtn);
        await tester.pumpAndSettle();

        expect(find.text('Vietnam Provinces & Cities (34)'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('vn-province-picker-search-input')),
          'Binh Duong',
        );
        await tester.pumpAndSettle();

        final hcmItem = find.byKey(const Key('vn-province-item-HCM'));
        expect(hcmItem, findsOneWidget);
        await tester.tap(hcmItem);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sensor-map-area-locate-bar')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'transitions to Vietnam 34-province choropleth with cluster badges when zoomed out and back to detailed pins when zoomed in',
      (tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();

        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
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
                home: const Scaffold(
                  body: SingleChildScrollView(child: TbSensorMapSection()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Starts in whole-country Vietnam provincial choropleth overview mode
        expect(find.byType(TileLayer), findsNothing);
        expect(
          find.byKey(const Key('vietnam-province-polygon-layer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('province-cluster-HN')), findsOneWidget);
        expect(
          find.byKey(const Key('province-total-badge-HN')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('province-alert-badge-HN')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sensor-pin-dev-7')), findsNothing);

        // Overview/Detail toggle meets >= 48dp touch target
        final viewModeBtn = find.byKey(const Key('sensor-map-view-mode-btn'));
        expect(viewModeBtn, findsOneWidget);
        expect(tester.getSize(viewModeBtn).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(viewModeBtn).height, greaterThanOrEqualTo(48.0));

        // Tapping Hanoi province cluster frames its boundary + shows Area Locate Bar
        final hanoiCluster = find.byKey(const Key('province-cluster-HN'));
        await tester.ensureVisible(hanoiCluster);
        await tester.pumpAndSettle();
        await tester.tap(hanoiCluster);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sensor-map-area-locate-bar')),
          findsOneWidget,
        );
        expect(find.byType(TileLayer), findsOneWidget);

        // Tapping Locate Alarm jumps directly to the alarming sensor in Hanoi
        final locateBtn = find.byKey(const Key('sensor-map-locate-next-btn'));
        expect(locateBtn, findsOneWidget);
        await tester.ensureVisible(locateBtn);
        await tester.pumpAndSettle();
        await tester.tap(locateBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sensor-pin-dev-2')), findsOneWidget);

        // One-tap overview toggle jumps straight back to whole-country choropleth
        await tester.ensureVisible(viewModeBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        expect(find.byType(TileLayer), findsNothing);
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reuses one TileProvider across zoomed-in rebuilds and allocates a fresh one after overview zoom',
      (tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();

        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        var factoryCalls = 0;
        TileProvider countingFactory() {
          factoryCalls += 1;
          return _TrackingTileProvider();
        }

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbMapTileProviderFactory.overrideWithValue(countingFactory),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
              ),
            ],
            child: MaterialApp(
              theme: tbLightTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: TbSensorMapSection()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Starts in overview mode -> switch to street detail mode first.
        final viewModeBtn = find.byKey(const Key('sensor-map-view-mode-btn'));
        await tester.ensureVisible(viewModeBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        final firstProvider =
            tester.widget<TileLayer>(find.byType(TileLayer)).tileProvider
                as _TrackingTileProvider;
        expect(factoryCalls, 1);
        expect(firstProvider.isDisposed, isFalse);

        // Trigger multiple rebuilds while zoomed in -> same provider reused.
        final searchInput = find.byKey(const Key('sensor-map-search-input'));
        await tester.enterText(searchInput, 'ha');
        await tester.pumpAndSettle();
        await tester.enterText(searchInput, 'ha noi');
        await tester.pumpAndSettle();
        await tester.enterText(searchInput, '');
        await tester.pumpAndSettle();

        final secondProvider = tester
            .widget<TileLayer>(find.byType(TileLayer))
            .tileProvider;
        expect(factoryCalls, 1);
        expect(identical(firstProvider, secondProvider), isTrue);

        // Toggle to Vietnam overview mode -> TileLayer unmounts and disposes firstProvider.
        await tester.ensureVisible(viewModeBtn);
        await tester.pumpAndSettle();
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        expect(find.byType(TileLayer), findsNothing);
        expect(firstProvider.isDisposed, isTrue);

        // Toggle back to street detail mode -> fresh, non-disposed TileProvider is active.
        await tester.tap(viewModeBtn);
        await tester.pumpAndSettle();

        final thirdProvider =
            tester.widget<TileLayer>(find.byType(TileLayer)).tileProvider
                as _TrackingTileProvider;
        expect(factoryCalls, 2);
        expect(identical(firstProvider, thirdProvider), isFalse);
        expect(thirdProvider.isDisposed, isFalse);
      },
    );

    test(
      'aggregateWardClusters & aggregateProvinceClusters record exact alarmFocusPoint and leave healthy clusters null',
      () {
        const normalPt = LatLng(21.0100, 105.8000);
        const alarmPt = LatLng(21.0285, 105.8412);
        final items = [
          (
            id: 's1',
            ward: 'Phường Cửa Nam',
            pt: normalPt,
            alarm: false,
            watch: false,
            offline: false,
          ),
          (
            id: 's2',
            ward: 'Phường Cửa Nam',
            pt: alarmPt,
            alarm: true,
            watch: false,
            offline: false,
          ),
          (
            id: 's3',
            ward: 'Phường Bến Nghé',
            pt: const LatLng(10.7769, 106.7009),
            alarm: false,
            watch: false,
            offline: false,
          ),
        ];

        final wards = aggregateWardClusters(
          items: items,
          pointOf: (i) => i.pt,
          wardLabelOf: (i) => i.ward,
          provinceOf: (_) => null,
          isAlarm: (i) => i.alarm,
          isWatch: (i) => i.watch,
          isOffline: (i) => i.offline,
        );

        final cuaNam = wards.firstWhere((w) => w.label == 'Phường Cửa Nam');
        expect(cuaNam.totalCount, 2);
        expect(cuaNam.alarmCount, 1);
        expect(cuaNam.alarmFocusPoint, alarmPt);

        final benNghe = wards.firstWhere((w) => w.label == 'Phường Bến Nghé');
        expect(benNghe.totalCount, 1);
        expect(benNghe.alarmCount, 0);
        expect(benNghe.alarmFocusPoint, isNull);
      },
    );

    testWidgets(
      'zooming out shows ward clusters first and recenter jumps directly to filtered sensor',
      (WidgetTester tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();
        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbMapTileProviderFactory.overrideWithValue(
                () => _TrackingTileProvider(),
              ),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
              ),
            ],
            child: MaterialApp(
              theme: tbLightTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: TbSensorMapSection()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Click Hanoi province from whole-country overview -> enters ward cluster view inside Hanoi boundary.
        final hanoiCluster = find.byKey(const Key('province-cluster-HN'));
        await tester.ensureVisible(hanoiCluster);
        await tester.pumpAndSettle();
        await tester.tap(hanoiCluster);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('vietnam-ward-cluster-layer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsNothing,
        );

        // Filter to a specific sensor and tap Fit sensors -> jumps directly to it at street zoom.
        final searchInput = find.byKey(const Key('sensor-map-search-input'));
        await tester.enterText(searchInput, 'SmartFlood-Station-02');
        await tester.pumpAndSettle();

        final recenterBtn = find.byKey(const Key('sensor-map-recenter-btn'));
        await tester.ensureVisible(recenterBtn);
        await tester.pumpAndSettle();
        await tester.tap(recenterBtn);
        await tester.pumpAndSettle();

        // Now zoomed in to street level showing the individual filtered sensor pin.
        expect(
          find.byKey(const Key('vietnam-ward-cluster-layer')),
          findsNothing,
        );
        expect(find.byKey(const Key('sensor-pin-dev-6')), findsOneWidget);
      },
    );

    test(
      'sensor with saved ward attribute and plain street address clusters under saved ward',
      () {
        final hanoi = findVietnamAdminUnit('Hà Nội')!;
        final geo = SensorTelemetryInterpreter.extractGeoPoint(
          attributes: const <String, Object?>{
            'latitude': 21.0245,
            'longitude': 105.8412,
            'address': '15 Tran Hung Dao',
            'ward': 'Phường Cửa Nam',
          },
        );
        expect(geo, isNotNull);
        expect(geo!.ward, 'Phường Cửa Nam');
        expect(geo.address, '15 Tran Hung Dao');

        final clusters = aggregateWardClusters<SensorGeoPoint>(
          items: [geo],
          pointOf: (g) => LatLng(g.latitude, g.longitude),
          wardLabelOf: (g) => extractWardLabel(
            ward: g.ward,
            address: g.address,
            deviceName: 'FLD-9310A0EF99EEE02E',
            provinceUnit: hanoi,
          ),
          provinceOf: (_) => hanoi,
          isAlarm: (_) => false,
          isWatch: (_) => false,
          isOffline: (_) => false,
        );

        expect(clusters, hasLength(1));
        expect(clusters.single.label, 'Phường Cửa Nam');
        expect(clusters.single.totalCount, 1);
      },
    );

    testWidgets(
      'Fit Sensors clears stale focused province chip when filtered sensor is in another province',
      (WidgetTester tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();
        final seedContainer = ProviderContainer();
        final mockDevices = seedContainer.read(devicesProvider);
        final mockAlarms = seedContainer.read(alarmsProvider);
        seedContainer.dispose();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbMapTileProviderFactory.overrideWithValue(
                () => _TrackingTileProvider(),
              ),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              deviceRepositoryProvider.overrideWithValue(
                DemoDeviceRepository(mockDevices),
              ),
              telemetryRepositoryProvider.overrideWithValue(
                DemoTelemetryRepository(mockDevices),
              ),
              alarmRepositoryProvider.overrideWithValue(
                DemoAlarmRepository(mockAlarms),
              ),
            ],
            child: MaterialApp(
              theme: tbLightTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: TbSensorMapSection()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final caMau = findVietnamAdminUnit('Cà Mau')!;
        final searchInput = find.byKey(const Key('sensor-map-search-input'));
        await tester.enterText(searchInput, 'Ca Mau');
        await tester.pumpAndSettle();

        final provinceSuggestion = find.byKey(
          Key('map-province-suggestion-${caMau.code}'),
        );
        expect(provinceSuggestion, findsOneWidget);
        await tester.ensureVisible(provinceSuggestion);
        await tester.pumpAndSettle();
        await tester.tap(provinceSuggestion);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sensor-map-area-locate-bar')),
          findsOneWidget,
        );

        // Filter to a sensor outside Cà Mau and tap Fit Sensors.
        await tester.enterText(searchInput, 'SmartFlood-Station-02');
        await tester.pumpAndSettle();

        final recenterBtn = find.byKey(const Key('sensor-map-recenter-btn'));
        await tester.ensureVisible(recenterBtn);
        await tester.pumpAndSettle();
        await tester.tap(recenterBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sensor-map-area-locate-bar')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'tapping an alarming ward-cluster badge jumps to the alarming sensor',
      (WidgetTester tester) async {
        final prefs = FakeAppPreferences(sessionMode: SessionMode.demo);
        final storage = FakeSecureStorage();
        final hanoi = findVietnamAdminUnit('Hà Nội')!;
        const alarmPt = LatLng(21.0285, 105.8412);
        final nodes = <SensorMapNode>[
          SensorMapNode(
            device: const TbDeviceInfo(
              id: 'dev-normal',
              name: 'HN-CN-001',
              type: 'SmartFlood',
            ),
            status: SensorNodeStatus.active,
            snapshot: const SimplifiedTelemetrySnapshot(),
            geoPoint: const SensorGeoPoint(
              latitude: 21.0100,
              longitude: 105.8000,
              address: '10 Tran Hung Dao',
              ward: 'Phường Cửa Nam',
            ),
            provinceUnit: hanoi,
          ),
          SensorMapNode(
            device: const TbDeviceInfo(
              id: 'dev-alarm',
              name: 'HN-CN-002',
              type: 'SmartFlood',
            ),
            status: SensorNodeStatus.alarm,
            snapshot: const SimplifiedTelemetrySnapshot(
              overallTone: SensorReadingTone.critical,
            ),
            geoPoint: SensorGeoPoint(
              latitude: alarmPt.latitude,
              longitude: alarmPt.longitude,
              address: '15 Tran Hung Dao',
              ward: 'Phường Cửa Nam',
            ),
            provinceUnit: hanoi,
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tbMapTileProviderFactory.overrideWithValue(
                () => _TrackingTileProvider(),
              ),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbStorageProvider.overrideWithValue(storage),
              serverConfigProvider.overrideWith(
                _DemoServerConfigController.new,
              ),
              sensorMapControllerProvider.overrideWith(
                () => _StaticSensorMapController(nodes),
              ),
            ],
            child: MaterialApp(
              theme: tbLightTheme(),
              home: const Scaffold(
                body: SingleChildScrollView(child: TbSensorMapSection()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Hanoi province from whole-country overview -> enters ward-cluster mode.
        final hanoiCluster = find.byKey(const Key('province-cluster-HN'));
        await tester.ensureVisible(hanoiCluster);
        await tester.pumpAndSettle();
        await tester.tap(hanoiCluster);
        await tester.pumpAndSettle();

        final wardBadge = find.byKey(
          Key('ward-cluster-${hanoi.code}:phuong cua nam'),
        );
        expect(wardBadge, findsOneWidget);

        await tester.tap(wardBadge);
        await tester.pumpAndSettle();

        // Ward summary + Locate Alarm bar appears; tapping Locate sequences to the alarming sensor.
        final locateBtn = find.byKey(const Key('sensor-map-locate-next-btn'));
        expect(locateBtn, findsOneWidget);
        await tester.ensureVisible(locateBtn);
        await tester.pumpAndSettle();
        await tester.tap(locateBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('vietnam-ward-cluster-layer')),
          findsNothing,
        );
        expect(find.byKey(const Key('sensor-pin-dev-alarm')), findsOneWidget);
      },
    );
  });
}

final class _StaticSensorMapController extends SensorMapController {
  _StaticSensorMapController(this.nodes);
  final List<SensorMapNode> nodes;

  @override
  Future<SensorMapSnapshot> build() async => SensorMapSnapshot(nodes: nodes);

  @override
  Future<void> refresh() async {}
}
