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
  });
}
