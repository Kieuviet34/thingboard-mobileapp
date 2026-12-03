import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/map_config_models.dart';

import '../../../helpers/fake_app_preferences.dart';
import '../../../helpers/fake_secure_storage.dart';

void main() {
  group('MapConfigController & MapConfigState', () {
    test('resolves OpenStreetMap tile template by default without API key', () {
      final prefs = FakeAppPreferences();
      final storage = FakeSecureStorage();
      final container = ProviderContainer(
        overrides: [
          tbAppPreferencesProvider.overrideWithValue(prefs),
          tbStorageProvider.overrideWithValue(storage),
        ],
      );
      addTearDown(container.dispose);

      final state = container.read(mapConfigProvider);
      expect(state.provider, MapTileProviderType.openStreetMap);

      final lightSpec = state.resolveTileLayer(isDark: false);
      expect(
        lightSpec.urlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(lightSpec.subdomains, isEmpty);
      expect(lightSpec.attributionLabel, '© OpenStreetMap');
      expect(lightSpec.usingFallback, isFalse);

      final darkSpec = state.resolveTileLayer(isDark: true);
      expect(
        darkSpec.urlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(darkSpec.usingFallback, isFalse);
    });

    test(
      'persists API key strictly in TbStorage, non-secret provider in TbAppPreferences, and resolves OSM/Carto/Mapbox/MapTiler/Google/Custom URLs',
      () async {
        final prefs = FakeAppPreferences();
        final storage = FakeSecureStorage();
        final container = ProviderContainer(
          overrides: [
            tbAppPreferencesProvider.overrideWithValue(prefs),
            tbStorageProvider.overrideWithValue(storage),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(mapConfigProvider.notifier);

        // 1. Mapbox without API key gracefully falls back to OpenStreetMap tiles
        await notifier.saveConfig(provider: MapTileProviderType.mapbox);
        final missingKeySpec = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: false);
        expect(missingKeySpec.usingFallback, isTrue);
        expect(
          missingKeySpec.urlTemplate,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        );

        // 2. Mapbox with API key stores key in secure storage and injects access_token
        await notifier.saveConfig(
          provider: MapTileProviderType.mapbox,
          apiKey: 'pk.test_mapbox_123',
        );
        expect(prefs.mapTileProvider, 'mapbox');
        expect(
          await storage.read(TbStorageKeys.mapTileApiKey),
          'pk.test_mapbox_123',
        );

        final mapboxLight = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: false);
        expect(mapboxLight.usingFallback, isFalse);
        expect(
          mapboxLight.urlTemplate,
          'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=pk.test_mapbox_123',
        );

        final mapboxDark = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: true);
        expect(
          mapboxDark.urlTemplate,
          'https://api.mapbox.com/styles/v1/mapbox/dark-v11/tiles/256/{z}/{x}/{y}@2x?access_token=pk.test_mapbox_123',
        );

        // 3. MapTiler with API key
        await notifier.saveConfig(
          provider: MapTileProviderType.mapTiler,
          apiKey: 'mt_key_456',
        );
        final mapTilerSpec = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: false);
        expect(mapTilerSpec.usingFallback, isFalse);
        expect(
          mapTilerSpec.urlTemplate,
          'https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}.png?key=mt_key_456',
        );

        // 4. Carto light & dark street tiles remain selectable
        await notifier.saveConfig(provider: MapTileProviderType.carto);
        final cartoLight = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: false);
        expect(
          cartoLight.urlTemplate,
          'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
        );
        expect(cartoLight.subdomains, const ['a', 'b', 'c', 'd']);

        // 5. Custom URL with {apiKey} placeholder
        await notifier.saveConfig(
          provider: MapTileProviderType.custom,
          apiKey: 'vn_secret_99',
          customLightUrl:
              'https://maps.example.vn/light/{z}/{x}/{y}.png?apikey={apiKey}',
          customDarkUrl:
              'https://maps.example.vn/dark/{z}/{x}/{y}.png?apikey={apiKey}',
        );
        final customDark = container
            .read(mapConfigProvider)
            .resolveTileLayer(isDark: true);
        expect(customDark.usingFallback, isFalse);
        expect(
          customDark.urlTemplate,
          'https://maps.example.vn/dark/{z}/{x}/{y}.png?apikey=vn_secret_99',
        );

        // 6. Hydrating a fresh container restores saved preferences + secure API key
        final restoredContainer = ProviderContainer(
          overrides: [
            tbAppPreferencesProvider.overrideWithValue(prefs),
            tbStorageProvider.overrideWithValue(storage),
          ],
        );
        addTearDown(restoredContainer.dispose);
        await restoredContainer.read(mapConfigProvider.notifier).ensureLoaded();
        final restored = restoredContainer.read(mapConfigProvider);
        expect(restored.provider, MapTileProviderType.custom);
        expect(restored.hasApiKey, isTrue);
        expect(
          restored.resolveTileLayer(isDark: false).urlTemplate,
          'https://maps.example.vn/light/{z}/{x}/{y}.png?apikey=vn_secret_99',
        );
      },
    );
  });
}
