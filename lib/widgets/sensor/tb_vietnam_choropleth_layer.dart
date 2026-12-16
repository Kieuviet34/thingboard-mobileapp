import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_province_boundaries.dart';

/// Default whole-country Vietnam center and zoom for the initial map view.
const LatLng kMapVietnamCenter = LatLng(16.2, 106.3);
const double kMapVietnamOverviewZoom = 5.6;

/// Zoom threshold below which individual pins collapse into ward/commune clusters
/// (while `>= kMapProvinceOverviewThreshold` stays above province-level overview).
const double kMapWardClusterThreshold = 12.2;

/// Mid-level zoom showing ward/commune sensor counts before individual pins.
const double kMapWardClusterZoom = 11.3;

/// Street-level zoom used when jumping directly to an alarming sensor.
const double kMapAlarmFocusZoom = 15.5;

/// Frames a province polygon boundary (falling back to [unit] center at
/// [kMapWardClusterZoom] when geometry rings are unavailable).
double fitProvinceBoundary(
  MapController controller,
  VietnamAdminUnit unit,
  VietnamProvinceGeometry? geometry, {
  double minZoom = kMapProvinceOverviewThreshold,
  double maxZoom = 11.8,
}) {
  if (geometry != null && geometry.rings.isNotEmpty) {
    final pts = <LatLng>[for (final ring in geometry.rings) ...ring];
    if (pts.isNotEmpty) {
      controller.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(pts),
          padding: const EdgeInsets.all(20),
          minZoom: minZoom,
          maxZoom: maxZoom,
        ),
      );
      return controller.camera.zoom;
    }
  }
  controller.move(LatLng(unit.latitude, unit.longitude), kMapWardClusterZoom);
  return kMapWardClusterZoom;
}

/// Aggregated sensor statistics for a single consolidated Vietnam province
/// shown in zoomed-out provincial choropleth overview mode.
@immutable
class ProvinceClusterSummary {
  const ProvinceClusterSummary({
    required this.unit,
    required this.totalCount,
    required this.alarmCount,
    required this.watchCount,
    required this.offlineCount,
    required this.activeCount,
    required this.anchor,
    required this.focusCenter,
    this.alarmFocusPoint,
  });

  final VietnamAdminUnit unit;
  final int totalCount;
  final int alarmCount;
  final int watchCount;
  final int offlineCount;
  final int activeCount;

  /// Visual centroid on the province polygon where the cluster badge sits.
  final LatLng anchor;

  /// Mean coordinate of sensors in this province for zooming smoothly into detail.
  final LatLng focusCenter;

  /// Exact coordinate of the highest-priority alarming (or watch) sensor in this
  /// province so tapping an alarming badge jumps straight to that sensor.
  final LatLng? alarmFocusPoint;

  /// Combined attention count (`alarm + watch`) surfaced in the companion alert badge.
  int get alertCount => alarmCount + watchCount;

  bool get hasSensors => totalCount > 0;
}

/// Aggregated sensor statistics for a single ward/commune shown when zoomed out
/// one step from street-level pins (`10.5 <= zoom < 12.2`).
@immutable
class WardClusterSummary {
  const WardClusterSummary({
    required this.key,
    required this.label,
    required this.totalCount,
    required this.alarmCount,
    required this.watchCount,
    required this.offlineCount,
    required this.activeCount,
    required this.focusCenter,
    this.provinceUnit,
    this.alarmFocusPoint,
  });

  final String key;
  final String label;
  final int totalCount;
  final int alarmCount;
  final int watchCount;
  final int offlineCount;
  final int activeCount;
  final LatLng focusCenter;
  final VietnamAdminUnit? provinceUnit;
  final LatLng? alarmFocusPoint;

  int get alertCount => alarmCount + watchCount;
  bool get hasSensors => totalCount > 0;
}

final RegExp _wardPrefixRegex = RegExp(
  r'(phường|phuong|xã|xa|thị trấn|thi tran|đặc khu|dac khu|ward|commune|town)\b',
  caseSensitive: false,
);
final RegExp _codedDeviceNameRegex = RegExp(
  r'^([A-Z]{2,4}-[A-Z0-9]{1,5})-\d+$',
  caseSensitive: false,
);

/// Extracts a human-readable ward/commune label for mid-zoom clustering from
/// a saved `ward` attribute, address text, `<PROVINCE>-<WARD>-<COUNTER>` device names,
/// or province fallback.
String extractWardLabel({
  String? ward,
  String? address,
  String? deviceName,
  VietnamAdminUnit? provinceUnit,
  bool isVi = true,
}) {
  final trimmedWard = ward?.trim() ?? '';
  if (trimmedWard.isNotEmpty) return trimmedWard;

  final trimmedAddr = address?.trim() ?? '';
  if (trimmedAddr.isNotEmpty) {
    final segments = trimmedAddr
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    for (final seg in segments) {
      if (_wardPrefixRegex.hasMatch(seg)) return seg;
    }
    if (segments.length >= 2) return segments.first;
  }

  final trimmedName = deviceName?.trim() ?? '';
  final coded = _codedDeviceNameRegex.firstMatch(trimmedName);
  if (coded != null) {
    return coded.group(1)!.toUpperCase();
  }

  if (provinceUnit != null) {
    return compactProvinceMapLabel(provinceUnit, isVi: isVi);
  }
  return trimmedAddr.isNotEmpty
      ? trimmedAddr
      : (isVi ? 'Khu vực khác' : 'Other area');
}

/// Aggregates mapped items into per-ward [WardClusterSummary] buckets.
List<WardClusterSummary> aggregateWardClusters<T>({
  required Iterable<T> items,
  required LatLng Function(T item) pointOf,
  required String Function(T item) wardLabelOf,
  required VietnamAdminUnit? Function(T item) provinceOf,
  required bool Function(T item) isAlarm,
  required bool Function(T item) isWatch,
  required bool Function(T item) isOffline,
}) {
  final buckets = <String, List<T>>{};
  final labelByKey = <String, String>{};
  final provinceByKey = <String, VietnamAdminUnit?>{};

  for (final item in items) {
    final label = wardLabelOf(item).trim();
    final prov = provinceOf(item);
    final key = '${prov?.code ?? 'VN'}:${normalizeVietnameseForSearch(label)}';
    labelByKey[key] = label;
    provinceByKey[key] = prov;
    (buckets[key] ??= <T>[]).add(item);
  }

  final out = <WardClusterSummary>[];
  for (final entry in buckets.entries) {
    final key = entry.key;
    final list = entry.value;
    var alarm = 0;
    var watch = 0;
    var offline = 0;
    var active = 0;
    var sumLat = 0.0;
    var sumLon = 0.0;
    LatLng? firstAlarmPt;
    LatLng? firstWatchPt;

    for (final item in list) {
      final pt = pointOf(item);
      sumLat += pt.latitude;
      sumLon += pt.longitude;
      if (isAlarm(item)) {
        alarm++;
        firstAlarmPt ??= pt;
      } else if (isWatch(item)) {
        watch++;
        firstWatchPt ??= pt;
      } else if (isOffline(item)) {
        offline++;
      } else {
        active++;
      }
    }

    out.add(
      WardClusterSummary(
        key: key,
        label: labelByKey[key]!,
        totalCount: list.length,
        alarmCount: alarm,
        watchCount: watch,
        offlineCount: offline,
        activeCount: active,
        focusCenter: LatLng(sumLat / list.length, sumLon / list.length),
        provinceUnit: provinceByKey[key],
        alarmFocusPoint: firstAlarmPt ?? firstWatchPt,
      ),
    );
  }
  return List<WardClusterSummary>.unmodifiable(out);
}

/// Aggregates arbitrary mapped items into per-province [ProvinceClusterSummary]
/// records keyed by [VietnamAdminUnit.code].
Map<String, ProvinceClusterSummary> aggregateProvinceClusters<T>({
  required Iterable<T> items,
  required VietnamAdminUnit? Function(T item) provinceOf,
  required LatLng Function(T item) pointOf,
  required bool Function(T item) isAlarm,
  required bool Function(T item) isWatch,
  required bool Function(T item) isOffline,
  required Map<String, VietnamProvinceGeometry> geometries,
}) {
  final buckets = <String, List<T>>{};
  final unitByCode = <String, VietnamAdminUnit>{};

  for (final item in items) {
    final pt = pointOf(item);
    final unit =
        provinceOf(item) ?? nearestVietnamAdminUnit(pt.latitude, pt.longitude);
    if (unit == null) continue;
    unitByCode[unit.code] = unit;
    (buckets[unit.code] ??= <T>[]).add(item);
  }

  final out = <String, ProvinceClusterSummary>{};
  for (final entry in buckets.entries) {
    final code = entry.key;
    final list = entry.value;
    final unit = unitByCode[code]!;
    var alarm = 0;
    var watch = 0;
    var offline = 0;
    var active = 0;
    var sumLat = 0.0;
    var sumLon = 0.0;
    LatLng? firstAlarmPt;
    LatLng? firstWatchPt;

    for (final item in list) {
      final pt = pointOf(item);
      sumLat += pt.latitude;
      sumLon += pt.longitude;
      if (isAlarm(item)) {
        alarm++;
        firstAlarmPt ??= pt;
      } else if (isWatch(item)) {
        watch++;
        firstWatchPt ??= pt;
      } else if (isOffline(item)) {
        offline++;
      } else {
        active++;
      }
    }

    final geom = geometries[code];
    final anchor = geom?.labelPoint ?? LatLng(unit.latitude, unit.longitude);
    final focusCenter = LatLng(sumLat / list.length, sumLon / list.length);

    out[code] = ProvinceClusterSummary(
      unit: unit,
      totalCount: list.length,
      alarmCount: alarm,
      watchCount: watch,
      offlineCount: offline,
      activeCount: active,
      anchor: anchor,
      focusCenter: focusCenter,
      alarmFocusPoint: firstAlarmPt ?? firstWatchPt,
    );
  }
  return Map<String, ProvinceClusterSummary>.unmodifiable(out);
}

final RegExp _viCityPrefixPattern = RegExp(r'^TP\.\s*');
final RegExp _enCitySuffixPattern = RegExp(r'\s+City$');
final Paint _provinceTextStrokePaint = Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = 3.2
  ..strokeJoin = StrokeJoin.round
  ..color = const Color(0xE6081423);
final Paint _provinceTextStrokePaintLight = Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = 3.2
  ..strokeJoin = StrokeJoin.round
  ..color = const Color(0xE6FFFFFF);

({
  Map<String, VietnamProvinceGeometry> geometries,
  bool isOverviewMode,
  bool isDark,
  String? focusedProvinceCode,
  String clusterSignature,
  List<Polygon<Object>> polygons,
})?
_cachedChoroplethPolygons;

String _clusterStyleSignature(
  Map<String, ProvinceClusterSummary> clusters,
  bool isOverviewMode,
) {
  if (!isOverviewMode || clusters.isEmpty) return '';
  final codes = clusters.keys.toList()..sort();
  final buf = StringBuffer();
  for (final code in codes) {
    final c = clusters[code]!;
    if (!c.hasSensors) continue;
    buf
      ..write(code)
      ..write(c.alertCount > 0 ? ':!' : ':s')
      ..write(',');
  }
  return buf.toString();
}

/// Ocean/canvas backdrop color for the zoomed-out regional choropleth map
/// (matches XSmartBin `--map-sea`).
Color vietnamOverviewBackdropColor({required bool isDark}) =>
    isDark ? const Color(0xFF081423) : const Color(0xFFCFE2F2);

/// Builds the Vietnam 34-province [PolygonLayer].
///
/// - When [isOverviewMode] is `true` (zoomed out): renders styled choropleth
///   fills (deep slate-blue base, indigo-violet for sensor provinces, bright
///   cyan outline for focused province) with crisp province boundaries.
/// - When [isOverviewMode] is `false` (zoomed in): renders transparent polygons
///   with subtle administrative boundary strokes over the detailed street tiles.
PolygonLayer buildVietnamChoroplethPolygonLayer({
  required Map<String, VietnamProvinceGeometry> geometries,
  required Map<String, ProvinceClusterSummary> clusters,
  required bool isOverviewMode,
  required bool isDark,
  String? focusedProvinceCode,
}) {
  final signature = _clusterStyleSignature(clusters, isOverviewMode);
  final cached = _cachedChoroplethPolygons;
  if (cached != null &&
      identical(cached.geometries, geometries) &&
      cached.isOverviewMode == isOverviewMode &&
      cached.isDark == isDark &&
      cached.focusedProvinceCode == focusedProvinceCode &&
      cached.clusterSignature == signature) {
    return PolygonLayer(
      key: const Key('vietnam-province-polygon-layer'),
      polygons: cached.polygons,
    );
  }

  final polygons = <Polygon<Object>>[];

  final baseFill = isDark ? const Color(0xFF1A2940) : const Color(0xFFF8FAFC);
  // Green-tinted fill for provinces with healthy sensors; red-tinted when alarming.
  final activeProvinceFill = isDark
      ? const Color(0xFF15382B)
      : const Color(0xFFD9F3E7);
  final alertProvinceFill = isDark
      ? const Color(0xFF471B22)
      : const Color(0xFFFCE2E2);
  final baseBorder = isDark
      ? const Color(0xFF3B4F73).withValues(alpha: 0.9)
      : const Color(0xFF9AACC4).withValues(alpha: 0.9);
  final activeBorder = isDark
      ? const Color(0xFF3FBF8A).withValues(alpha: 0.92)
      : const Color(0xFF1C9A68).withValues(alpha: 0.92);
  final alertBorder = isDark
      ? const Color(0xFFF05D5D).withValues(alpha: 0.95)
      : const Color(0xFFD63A3A).withValues(alpha: 0.95);
  final focusedBorder = isDark
      ? const Color(0xFF4CC3FF)
      : const Color(0xFF0A74C4);

  final detailBaseBorder = isDark
      ? const Color(0xFF8FC4F0).withValues(alpha: 0.34)
      : const Color(0xFF0A74C4).withValues(alpha: 0.24);

  // Draw non-focused provinces first, then focused province on top so its
  // bright highlight border is never occluded by adjacent neighbors.
  final ordered = geometries.values.toList(growable: false)
    ..sort((a, b) {
      final aRank = a.code == focusedProvinceCode
          ? 2
          : (isOverviewMode && clusters.containsKey(a.code) ? 1 : 0);
      final bRank = b.code == focusedProvinceCode
          ? 2
          : (isOverviewMode && clusters.containsKey(b.code) ? 1 : 0);
      return aRank.compareTo(bRank);
    });

  for (final geom in ordered) {
    final cluster = isOverviewMode ? clusters[geom.code] : null;
    final hasSensors = cluster != null && cluster.hasSensors;
    final hasAlert = cluster != null && cluster.alertCount > 0;
    final isFocused = geom.code == focusedProvinceCode;

    final Color fillColor;
    final Color borderColor;
    final double strokeWidth;

    if (isOverviewMode) {
      fillColor = hasAlert
          ? alertProvinceFill
          : (hasSensors ? activeProvinceFill : baseFill);
      borderColor = isFocused
          ? focusedBorder
          : (hasAlert ? alertBorder : (hasSensors ? activeBorder : baseBorder));
      strokeWidth = isFocused ? 2.4 : (hasSensors ? 1.5 : 1.0);
    } else {
      fillColor = Colors.transparent;
      borderColor = isFocused ? focusedBorder : detailBaseBorder;
      strokeWidth = isFocused ? 2.0 : 1.0;
    }

    for (final ring in geom.rings) {
      polygons.add(
        Polygon<Object>(
          points: ring,
          color: fillColor,
          borderColor: borderColor,
          borderStrokeWidth: strokeWidth,
        ),
      );
    }
  }

  final unmodifiable = List<Polygon<Object>>.unmodifiable(polygons);
  _cachedChoroplethPolygons = (
    geometries: geometries,
    isOverviewMode: isOverviewMode,
    isDark: isDark,
    focusedProvinceCode: focusedProvinceCode,
    clusterSignature: signature,
    polygons: unmodifiable,
  );

  return PolygonLayer(
    key: const Key('vietnam-province-polygon-layer'),
    polygons: unmodifiable,
  );
}

/// Compact map label for a Vietnam province (strips `TP. ` / ` City` so labels
/// read cleanly like `Hà Nội`, `Hải Phòng`, `Đà Nẵng`, `Hồ Chí Minh`).
String compactProvinceMapLabel(VietnamAdminUnit unit, {required bool isVi}) {
  if (isVi) {
    if (unit.code == 'HCM') return 'TP. HCM';
    return unit.nameVi.replaceFirst(_viCityPrefixPattern, '');
  }
  return unit.nameEn.replaceFirst(_enCitySuffixPattern, '');
}

/// Builds the zoomed-out province labels and circular cluster count badges
/// matching the choropleth overview style.
MarkerLayer buildVietnamProvinceClusterLayer({
  required BuildContext context,
  required Map<String, VietnamProvinceGeometry> geometries,
  required Map<String, ProvinceClusterSummary> clusters,
  required double currentZoom,
  required void Function(VietnamAdminUnit unit, LatLng targetCenter)
  onSelectProvince,
  String? focusedProvinceCode,
}) {
  final l10n = context.l10n;
  final isVi = l10n.isVi;
  final markers = <Marker>[];

  // At very wide zoom (< 6.4), render sensor-bearing provinces, the 6 central
  // municipalities, and any focused province so labels never collide.
  // At regional zoom (6.4 <= zoom < 10.5), display all 34 Vietnam provinces.
  final showAllLabels = currentZoom >= 6.4;

  // Render label-only provinces first, then sensor cluster provinces on top so
  // interactive count circles always receive hit-testing cleanly.
  final orderedUnits = vietnamAdminUnits.toList(growable: false)
    ..sort((a, b) {
      final aHas = clusters.containsKey(a.code) ? 1 : 0;
      final bHas = clusters.containsKey(b.code) ? 1 : 0;
      return aHas.compareTo(bHas);
    });

  for (final unit in orderedUnits) {
    final cluster = clusters[unit.code];
    final isFocused = unit.code == focusedProvinceCode;
    final hasSensors = cluster != null && cluster.hasSensors;

    if (!showAllLabels && !hasSensors && !unit.isMunicipality && !isFocused) {
      continue;
    }

    final anchor =
        cluster?.anchor ??
        geometries[unit.code]?.labelPoint ??
        LatLng(unit.latitude, unit.longitude);
    final label = compactProvinceMapLabel(unit, isVi: isVi);
    final targetCenter =
        cluster?.alarmFocusPoint ?? cluster?.focusCenter ?? anchor;

    if (hasSensors) {
      final alertCount = cluster.alertCount;
      final totalCount = cluster.totalCount;
      final semantic = alertCount > 0
          ? l10n.tr(
              '$label: $totalCount cảm biến, $alertCount cảnh báo. Chạm để phóng to',
              '$label: $totalCount sensors, $alertCount alerts. Tap to zoom in',
            )
          : l10n.tr(
              '$label: $totalCount cảm biến. Chạm để phóng to',
              '$label: $totalCount sensors. Tap to zoom in',
            );
      markers.add(
        Marker(
          point: anchor,
          width: 144,
          height: 76,
          alignment: Alignment.center,
          child: _AreaClusterMarker(
            key: Key('province-cluster-${unit.code}'),
            label: label,
            totalCount: totalCount,
            alertCount: alertCount,
            hasCritical: cluster.alarmCount > 0,
            badgeKeyPrefix: 'province',
            badgeKeySuffix: unit.code,
            semanticLabel: semantic,
            width: 144,
            onTap: () => onSelectProvince(unit, targetCenter),
          ),
        ),
      );
    } else {
      markers.add(
        Marker(
          point: anchor,
          width: 112,
          height: 48,
          alignment: Alignment.center,
          child: _ProvinceLabelMarker(
            key: Key('province-label-${unit.code}'),
            label: label,
            isFocused: isFocused,
            onTap: () => onSelectProvince(unit, targetCenter),
          ),
        ),
      );
    }
  }

  return MarkerLayer(
    key: const Key('vietnam-province-cluster-layer'),
    markers: markers,
  );
}

/// Fits [mapController] to [points], zooming directly to [singlePointZoom] when
/// all points coincide, and returns the resulting zoom level (or `null` when
/// [points] is empty).
double? fitMapToPoints(
  MapController mapController,
  List<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.all(40),
  double singlePointZoom = kMapAlarmFocusZoom,
  double maxZoom = kMapAlarmFocusZoom,
}) {
  if (points.isEmpty) return null;
  var minLat = points.first.latitude;
  var maxLat = points.first.latitude;
  var minLon = points.first.longitude;
  var maxLon = points.first.longitude;
  for (final p in points) {
    if (p.latitude < minLat) minLat = p.latitude;
    if (p.latitude > maxLat) maxLat = p.latitude;
    if (p.longitude < minLon) minLon = p.longitude;
    if (p.longitude > maxLon) maxLon = p.longitude;
  }

  if (points.length == 1 ||
      ((maxLat - minLat).abs() < 1e-5 && (maxLon - minLon).abs() < 1e-5)) {
    final clamped = singlePointZoom.clamp(4.0, 18.0);
    mapController.move(points.first, clamped);
    return clamped;
  }

  mapController.fitCamera(
    CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: padding,
      maxZoom: maxZoom,
    ),
  );
  return mapController.camera.zoom;
}

/// Builds the mid-zoom ward/commune cluster layer (`10.5 <= zoom < 12.2`).
///
/// Shows total installed sensors per ward in green when healthy, or red/amber
/// when any sensor is in alarm/watch mode; tapping an alarming ward jumps
/// directly to that sensor.
MarkerLayer buildWardClusterLayer({
  required BuildContext context,
  required List<WardClusterSummary> clusters,
  required void Function(WardClusterSummary cluster) onSelectWard,
}) {
  final l10n = context.l10n;
  final markers = <Marker>[
    for (final cluster in clusters)
      Marker(
        point: cluster.focusCenter,
        width: 156,
        height: 76,
        alignment: Alignment.center,
        child: _AreaClusterMarker(
          key: Key('ward-cluster-${cluster.key}'),
          label: cluster.label,
          totalCount: cluster.totalCount,
          alertCount: cluster.alertCount,
          hasCritical: cluster.alarmCount > 0,
          badgeKeyPrefix: 'ward',
          badgeKeySuffix: cluster.key,
          semanticLabel: cluster.alertCount > 0
              ? l10n.tr(
                  '${cluster.label}: ${cluster.totalCount} cảm biến, ${cluster.alertCount} cảnh báo. Chạm để tới cảm biến cảnh báo',
                  '${cluster.label}: ${cluster.totalCount} sensors, ${cluster.alertCount} alerts. Tap to jump to alarming sensor',
                )
              : l10n.tr(
                  '${cluster.label}: ${cluster.totalCount} cảm biến hoạt động bình thường. Chạm để phóng to',
                  '${cluster.label}: ${cluster.totalCount} sensors normal. Tap to zoom in',
                ),
          width: 156,
          onTap: () => onSelectWard(cluster),
        ),
      ),
  ];

  return MarkerLayer(
    key: const Key('vietnam-ward-cluster-layer'),
    markers: markers,
  );
}

class _AreaClusterMarker extends StatelessWidget {
  const _AreaClusterMarker({
    super.key,
    required this.label,
    required this.totalCount,
    required this.alertCount,
    required this.hasCritical,
    required this.badgeKeyPrefix,
    required this.badgeKeySuffix,
    required this.semanticLabel,
    required this.width,
    required this.onTap,
  });

  final String label;
  final int totalCount;
  final int alertCount;
  final bool hasCritical;
  final String badgeKeyPrefix;
  final String badgeKeySuffix;
  final String semanticLabel;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: 76,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (alertCount > 0) ...[
                      _ClusterCountCircle(
                        key: Key('$badgeKeyPrefix-alert-badge-$badgeKeySuffix'),
                        count: alertCount,
                        fillColor: hasCritical
                            ? const Color(0xFFD63A3A)
                            : const Color(0xFFDF7618),
                        outerRingColor: hasCritical
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFFFDE68A),
                        innerBorderColor: Colors.white,
                        size: 34,
                      ),
                      const SizedBox(width: DesignTokens.spacing4),
                    ],
                    _ClusterCountCircle(
                      key: Key('$badgeKeyPrefix-total-badge-$badgeKeySuffix'),
                      count: totalCount,
                      fillColor: alertCount > 0
                          ? const Color(0xFF18243A)
                          : const Color(0xFF1C9A68),
                      outerRingColor: alertCount > 0
                          ? const Color(0xFF8FC4F0)
                          : const Color(0xFF86EFAC),
                      innerBorderColor: Colors.white,
                      size: 32,
                    ),
                  ],
                ),
                const SizedBox(height: DesignTokens.spacing2),
                _OutlinedProvinceText(label: label, highlighted: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProvinceLabelMarker extends StatelessWidget {
  const _ProvinceLabelMarker({
    super.key,
    required this.label,
    required this.isFocused,
    required this.onTap,
  });

  final String label;
  final bool isFocused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      button: true,
      label: l10n.tr('$label. Chạm để xem chi tiết', '$label. Tap to zoom in'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 112,
          height: 48,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _OutlinedProvinceText(
                label: label,
                highlighted: isFocused,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClusterCountCircle extends StatelessWidget {
  const _ClusterCountCircle({
    super.key,
    required this.count,
    required this.fillColor,
    required this.outerRingColor,
    required this.innerBorderColor,
    required this.size,
  });

  final int count;
  final Color fillColor;
  final Color outerRingColor;
  final Color innerBorderColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fillColor,
        border: Border.all(color: innerBorderColor, width: 2.0),
        boxShadow: [
          BoxShadow(color: outerRingColor, spreadRadius: 2.0, blurRadius: 0),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '$count',
          maxLines: 1,
          style:
              TbTextStyles.tabular(
                textTheme.labelMedium ?? const TextStyle(),
              ).copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
        ),
      ),
    );
  }
}

/// High-contrast white map label with a crisp dark cartographic stroke halo
/// matching regional map typography.
class _OutlinedProvinceText extends StatelessWidget {
  const _OutlinedProvinceText({required this.label, required this.highlighted});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseStyle =
        (Theme.of(context).textTheme.labelSmall ?? const TextStyle()).copyWith(
          fontSize: highlighted ? 12.0 : 11.0,
          fontWeight: highlighted ? FontWeight.w800 : FontWeight.w700,
          letterSpacing: 0.1,
        );
    final fillColor = isDark
        ? (highlighted ? const Color(0xFFE9EFF9) : const Color(0xEBE9EFF9))
        : (highlighted ? const Color(0xFF122034) : const Color(0xEB122034));

    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: baseStyle.copyWith(
            foreground: isDark
                ? _provinceTextStrokePaint
                : _provinceTextStrokePaintLight,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: baseStyle.copyWith(color: fillColor),
        ),
      ],
    );
  }
}
