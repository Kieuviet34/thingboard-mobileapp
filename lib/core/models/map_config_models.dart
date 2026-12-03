import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';

/// Supported raster tile providers for [FlutterMap].
enum MapTileProviderType {
  openStreetMap(
    storageId: 'osm',
    displayLabel: 'OSM',
    attribution: '© OpenStreetMap',
    requiresApiKey: false,
    supportsApiKey: false,
  ),
  carto(
    storageId: 'carto',
    displayLabel: 'Carto',
    attribution: '© Carto · OSM',
    requiresApiKey: false,
    supportsApiKey: false,
  ),
  mapbox(
    storageId: 'mapbox',
    displayLabel: 'Mapbox',
    attribution: '© Mapbox · OSM',
    requiresApiKey: true,
    supportsApiKey: true,
  ),
  mapTiler(
    storageId: 'maptiler',
    displayLabel: 'MapTiler',
    attribution: '© MapTiler · OSM',
    requiresApiKey: true,
    supportsApiKey: true,
  ),
  googleTiles(
    storageId: 'google',
    displayLabel: 'Google',
    attribution: '© Google',
    requiresApiKey: false,
    supportsApiKey: true,
  ),
  custom(
    storageId: 'custom',
    displayLabel: 'Custom',
    attribution: 'Custom Tiles',
    requiresApiKey: false,
    supportsApiKey: true,
  );

  const MapTileProviderType({
    required this.storageId,
    required this.displayLabel,
    required this.attribution,
    required this.requiresApiKey,
    required this.supportsApiKey,
  });

  final String storageId;
  final String displayLabel;
  final String attribution;
  final bool requiresApiKey;
  final bool supportsApiKey;

  static MapTileProviderType fromStorage(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'carto' => MapTileProviderType.carto,
      'mapbox' => MapTileProviderType.mapbox,
      'maptiler' => MapTileProviderType.mapTiler,
      'google' || 'googletiles' => MapTileProviderType.googleTiles,
      'custom' => MapTileProviderType.custom,
      _ => MapTileProviderType.openStreetMap,
    };
  }
}

/// Resolved tile layer specification consumed by `FlutterMap`'s `TileLayer`.
@immutable
class MapTileLayerSpec {
  const MapTileLayerSpec({
    required this.urlTemplate,
    required this.userAgentPackageName,
    required this.attributionLabel,
    this.subdomains = const <String>[],
    this.usingFallback = false,
  });

  final String urlTemplate;
  final List<String> subdomains;
  final String userAgentPackageName;
  final String attributionLabel;
  final bool usingFallback;
}

/// Immutable Map Tile API configuration state.
@immutable
class MapConfigState {
  const MapConfigState({
    this.provider = MapTileProviderType.openStreetMap,
    this.apiKey = '',
    this.customLightUrl = '',
    this.customDarkUrl = '',
    this.userAgentPackageName = ThingsboardAppConstants.mapUserAgentPackageName,
    this.isLoaded = false,
  });

  final MapTileProviderType provider;
  final String apiKey;
  final String customLightUrl;
  final String customDarkUrl;
  final String userAgentPackageName;
  final bool isLoaded;

  bool get hasApiKey => apiKey.trim().isNotEmpty;

  String get summarySubtitle {
    if (provider == MapTileProviderType.openStreetMap) {
      return 'OpenStreetMap Tiles (Default)';
    }
    if (provider.requiresApiKey && !hasApiKey) {
      return '${provider.displayLabel} · API key needed';
    }
    if (hasApiKey && provider.supportsApiKey) {
      return '${provider.displayLabel} · API key active';
    }
    return provider.displayLabel;
  }

  /// Validates whether a custom tile URL contains `{z}`, `{x}`, and `{y}` placeholders.
  static bool isValidTileTemplate(String template) {
    final trimmed = template.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return false;
    }
    return trimmed.contains('{z}') &&
        trimmed.contains('{x}') &&
        trimmed.contains('{y}');
  }

  /// Resolves the active [MapTileLayerSpec] for light or dark mode, gracefully
  /// falling back to OpenStreetMap tiles if a required API key or custom URL is missing.
  MapTileLayerSpec resolveTileLayer({required bool isDark}) {
    final cleanKey = Uri.encodeQueryComponent(apiKey.trim());

    MapTileLayerSpec osmFallback({required bool fallback}) {
      return MapTileLayerSpec(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: userAgentPackageName,
        attributionLabel: MapTileProviderType.openStreetMap.attribution,
        usingFallback: fallback,
      );
    }

    switch (provider) {
      case MapTileProviderType.openStreetMap:
        return osmFallback(fallback: false);

      case MapTileProviderType.carto:
        final url = isDark
            ? 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png'
            : 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png';
        return MapTileLayerSpec(
          urlTemplate: url,
          subdomains: const ['a', 'b', 'c', 'd'],
          userAgentPackageName: userAgentPackageName,
          attributionLabel: provider.attribution,
        );

      case MapTileProviderType.mapbox:
        if (cleanKey.isEmpty) return osmFallback(fallback: true);
        final style = isDark ? 'dark-v11' : 'streets-v12';
        return MapTileLayerSpec(
          urlTemplate:
              'https://api.mapbox.com/styles/v1/mapbox/$style/tiles/256/{z}/{x}/{y}@2x?access_token=$cleanKey',
          userAgentPackageName: userAgentPackageName,
          attributionLabel: provider.attribution,
        );

      case MapTileProviderType.mapTiler:
        if (cleanKey.isEmpty) return osmFallback(fallback: true);
        final mapId = isDark ? 'dataviz-dark' : 'streets-v2';
        return MapTileLayerSpec(
          urlTemplate:
              'https://api.maptiler.com/maps/$mapId/256/{z}/{x}/{y}.png?key=$cleanKey',
          userAgentPackageName: userAgentPackageName,
          attributionLabel: provider.attribution,
        );

      case MapTileProviderType.googleTiles:
        final keySuffix = cleanKey.isEmpty ? '' : '&key=$cleanKey';
        return MapTileLayerSpec(
          urlTemplate:
              'https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}$keySuffix',
          subdomains: const ['0', '1', '2', '3'],
          userAgentPackageName: userAgentPackageName,
          attributionLabel: provider.attribution,
        );

      case MapTileProviderType.custom:
        final candidate = isDark && isValidTileTemplate(customDarkUrl)
            ? customDarkUrl.trim()
            : customLightUrl.trim();
        if (!isValidTileTemplate(candidate)) {
          return osmFallback(fallback: true);
        }
        if (candidate.contains('{apiKey}') && cleanKey.isEmpty) {
          return osmFallback(fallback: true);
        }
        final resolved = candidate.replaceAll('{apiKey}', cleanKey);
        final subdomains = resolved.contains('{s}')
            ? const ['a', 'b', 'c']
            : const <String>[];
        return MapTileLayerSpec(
          urlTemplate: resolved,
          subdomains: subdomains,
          userAgentPackageName: userAgentPackageName,
          attributionLabel: provider.attribution,
        );
    }
  }

  MapConfigState copyWith({
    MapTileProviderType? provider,
    String? apiKey,
    String? customLightUrl,
    String? customDarkUrl,
    String? userAgentPackageName,
    bool? isLoaded,
  }) {
    return MapConfigState(
      provider: provider ?? this.provider,
      apiKey: apiKey ?? this.apiKey,
      customLightUrl: customLightUrl ?? this.customLightUrl,
      customDarkUrl: customDarkUrl ?? this.customDarkUrl,
      userAgentPackageName: userAgentPackageName ?? this.userAgentPackageName,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}
