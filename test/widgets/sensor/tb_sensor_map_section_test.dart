import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_map_section.dart';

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
          find.byKey(const Key('sensor-map-focused-province-chip')),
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

        // Starts zoomed-in (detailed street map with individual sensor pins)
        expect(find.byType(TileLayer), findsOneWidget);
        expect(find.byKey(const Key('sensor-pin-dev-7')), findsOneWidget);
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsNothing,
        );

        // Overview/Detail toggle meets >= 48dp touch target
        final viewModeBtn = find.byKey(const Key('sensor-map-view-mode-btn'));
        expect(viewModeBtn, findsOneWidget);
        expect(tester.getSize(viewModeBtn).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(viewModeBtn).height, greaterThanOrEqualTo(48.0));

        // Zoom out via zoom-out button until below overview threshold (< 10.5)
        final zoomOutBtn = find.byKey(const Key('sensor-map-zoom-out-btn'));
        await tester.ensureVisible(zoomOutBtn);
        await tester.pumpAndSettle();
        await tester.tap(zoomOutBtn);
        await tester.pumpAndSettle();
        await tester.tap(zoomOutBtn);
        await tester.pumpAndSettle();

        // Now in Vietnam provincial choropleth overview mode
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
        expect(tester.takeException(), isNull);

        // Tapping Hanoi province cluster zooms back into detailed street view
        final hanoiCluster = find.byKey(const Key('province-cluster-HN'));
        await tester.ensureVisible(hanoiCluster);
        await tester.pumpAndSettle();
        await tester.tap(hanoiCluster);
        await tester.pumpAndSettle();

        expect(find.byType(TileLayer), findsOneWidget);
        expect(find.byKey(const Key('sensor-pin-dev-7')), findsOneWidget);
        expect(
          find.byKey(const Key('vietnam-province-cluster-layer')),
          findsNothing,
        );

        // One-tap overview toggle jumps straight back to provincial choropleth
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
        final viewModeBtn = find.byKey(const Key('sensor-map-view-mode-btn'));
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
  });
}
