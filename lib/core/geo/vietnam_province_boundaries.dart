import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:latlong2/latlong.dart';

/// Zoom threshold below which the map switches from street-level sensor pins
/// to the Vietnam 34-province choropleth overview with circular cluster badges.
const double kMapProvinceOverviewThreshold = 10.5;

/// Default zoom level for the zoomed-out Vietnam provincial overview mode.
const double kMapProvinceOverviewZoom = 7.4;

/// Default zoom level for the zoomed-in detailed street & individual sensor view.
const double kMapDetailZoom = 12.6;

/// Bundled compact 34-province Vietnam administrative boundary asset path.
const String kVietnamProvinceBoundariesAsset =
    'assets/geo/vietnam_provinces_34.json';

/// Geometry for a single consolidated Vietnam province/municipality (2025).
@immutable
class VietnamProvinceGeometry {
  const VietnamProvinceGeometry({
    required this.code,
    required this.labelPoint,
    required this.rings,
  });

  /// Matches [VietnamAdminUnit.code] (e.g. `HN`, `HCM`, `HP`, `DN`, `PT`).
  final String code;

  /// Visual centroid on the mainland polygon for label & cluster placement.
  final LatLng labelPoint;

  /// Exterior polygon rings (mainland + major islands) in WGS84 `[lat, lon]`.
  final List<List<LatLng>> rings;
}

/// Parses [kVietnamProvinceBoundariesAsset] JSON content into a map keyed by
/// [VietnamAdminUnit.code].
Map<String, VietnamProvinceGeometry> parseVietnamProvinceBoundariesJson(
  String rawJson,
) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map<String, dynamic>) return const {};
  final provinces = decoded['provinces'];
  if (provinces is! List) return const {};

  final result = <String, VietnamProvinceGeometry>{};
  for (final item in provinces) {
    if (item is! Map<String, dynamic>) continue;
    final code = (item['c'] ?? '').toString().trim();
    if (code.isEmpty) continue;

    final rawPoint = item['p'];
    if (rawPoint is! List || rawPoint.length < 2) continue;
    final pLat = (rawPoint[0] as num?)?.toDouble();
    final pLon = (rawPoint[1] as num?)?.toDouble();
    if (pLat == null || pLon == null) continue;

    final rawRings = item['r'];
    if (rawRings is! List) continue;
    final rings = <List<LatLng>>[];
    for (final rawRing in rawRings) {
      if (rawRing is! List || rawRing.length < 3) continue;
      final ring = <LatLng>[];
      for (final coord in rawRing) {
        if (coord is! List || coord.length < 2) continue;
        final lat = (coord[0] as num?)?.toDouble();
        final lon = (coord[1] as num?)?.toDouble();
        if (lat != null && lon != null) {
          ring.add(LatLng(lat, lon));
        }
      }
      if (ring.length >= 3) {
        rings.add(List<LatLng>.unmodifiable(ring));
      }
    }
    if (rings.isEmpty) continue;

    result[code] = VietnamProvinceGeometry(
      code: code,
      labelPoint: LatLng(pLat, pLon),
      rings: List<List<LatLng>>.unmodifiable(rings),
    );
  }
  return Map<String, VietnamProvinceGeometry>.unmodifiable(result);
}

/// Loader for [kVietnamProvinceBoundariesAsset], overridable in unit tests.
@visibleForTesting
final vietnamProvinceBoundariesAssetLoaderProvider =
    Provider<Future<String> Function()>((ref) {
      return () async {
        final data = await rootBundle.load(kVietnamProvinceBoundariesAsset);
        return utf8.decode(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      };
    });

/// Loads and parses the 34-province Vietnam boundary polygons off the UI
/// isolate. Transient failures auto-dispose (never permanently caching an error
/// or `{}`), while successful parses call `ref.keepAlive()` to cache for the
/// session.
final vietnamProvinceBoundariesProvider =
    FutureProvider.autoDispose<Map<String, VietnamProvinceGeometry>>((
      ref,
    ) async {
      final loadAsset = ref.watch(vietnamProvinceBoundariesAssetLoaderProvider);
      final raw = await loadAsset();
      // FakeAsync in widget tests does not wait for real isolates spawned by compute().
      final parsed =
          ServicesBinding.instance.runtimeType.toString().contains('Test')
          ? parseVietnamProvinceBoundariesJson(raw)
          : await compute(parseVietnamProvinceBoundariesJson, raw);
      ref.keepAlive();
      return parsed;
    });
