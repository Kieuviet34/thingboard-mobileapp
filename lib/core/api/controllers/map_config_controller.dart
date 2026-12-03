import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/map_config_models.dart';

/// Controller managing active [MapConfigState] from compile-time `--dart-define`s,
/// `TbAppPreferences` (provider / custom URLs), and `TbStorage` (secure API key).
class MapConfigController extends Notifier<MapConfigState> {
  Future<void>? _loadFuture;

  @override
  MapConfigState build() {
    _loadFuture = null;
    final initial = _buildCompileTimeDefaults();
    unawaited(ensureLoaded());
    return initial;
  }

  static MapConfigState _buildCompileTimeDefaults() {
    return MapConfigState(
      provider: MapTileProviderType.fromStorage(
        ThingsboardAppConstants.mapTileProvider,
      ),
      apiKey: ThingsboardAppConstants.mapTileApiKey,
      customLightUrl: ThingsboardAppConstants.mapCustomTileUrl,
      customDarkUrl: ThingsboardAppConstants.mapCustomDarkTileUrl,
      userAgentPackageName: ThingsboardAppConstants.mapUserAgentPackageName,
    );
  }

  /// Hydrates stored map provider, custom tile URLs, and secure API key once.
  Future<void> ensureLoaded() {
    return _loadFuture ??= _hydrate();
  }

  Future<void> _hydrate() async {
    final prefs = ref.read(tbAppPreferencesProvider);
    final storage = ref.read(tbStorageProvider);

    try {
      final storedProvider = await prefs.getMapTileProvider();
      final storedLight = await prefs.getMapCustomTileUrl();
      final storedDark = await prefs.getMapCustomDarkTileUrl();
      final storedKey = await storage.read(TbStorageKeys.mapTileApiKey);

      final provider =
          storedProvider != null && storedProvider.trim().isNotEmpty
          ? MapTileProviderType.fromStorage(storedProvider)
          : state.provider;
      final apiKey = storedKey != null && storedKey.trim().isNotEmpty
          ? storedKey.trim()
          : ThingsboardAppConstants.mapTileApiKey;
      final customLight = storedLight != null && storedLight.trim().isNotEmpty
          ? storedLight.trim()
          : ThingsboardAppConstants.mapCustomTileUrl;
      final customDark = storedDark != null && storedDark.trim().isNotEmpty
          ? storedDark.trim()
          : ThingsboardAppConstants.mapCustomDarkTileUrl;

      state = state.copyWith(
        provider: provider,
        apiKey: apiKey,
        customLightUrl: customLight,
        customDarkUrl: customDark,
        isLoaded: true,
      );
    } catch (_) {
      state = state.copyWith(isLoaded: true);
    }
  }

  /// Persists map tile provider, optional API key (in secure storage), and custom URLs.
  Future<void> saveConfig({
    required MapTileProviderType provider,
    String? apiKey,
    String? customLightUrl,
    String? customDarkUrl,
  }) async {
    await ensureLoaded();
    final prefs = ref.read(tbAppPreferencesProvider);
    final storage = ref.read(tbStorageProvider);

    final nextKey = apiKey != null ? apiKey.trim() : state.apiKey;
    final nextLight = customLightUrl != null
        ? customLightUrl.trim()
        : state.customLightUrl;
    final nextDark = customDarkUrl != null
        ? customDarkUrl.trim()
        : state.customDarkUrl;

    await prefs.setMapTileProvider(provider.storageId);
    await prefs.setMapCustomTileUrl(nextLight);
    await prefs.setMapCustomDarkTileUrl(nextDark);

    if (nextKey.isEmpty) {
      await storage.delete(TbStorageKeys.mapTileApiKey);
    } else {
      await storage.write(TbStorageKeys.mapTileApiKey, nextKey);
    }

    state = state.copyWith(
      provider: provider,
      apiKey: nextKey.isEmpty ? ThingsboardAppConstants.mapTileApiKey : nextKey,
      customLightUrl: nextLight,
      customDarkUrl: nextDark,
      isLoaded: true,
    );
  }

  /// Clears saved overrides and restores `--dart-define` / default Carto config.
  Future<void> resetToDefaults() async {
    final prefs = ref.read(tbAppPreferencesProvider);
    final storage = ref.read(tbStorageProvider);
    await prefs.setMapTileProvider('');
    await prefs.setMapCustomTileUrl('');
    await prefs.setMapCustomDarkTileUrl('');
    await storage.delete(TbStorageKeys.mapTileApiKey);
    state = _buildCompileTimeDefaults().copyWith(isLoaded: true);
  }
}

final mapConfigProvider = NotifierProvider<MapConfigController, MapConfigState>(
  MapConfigController.new,
);
