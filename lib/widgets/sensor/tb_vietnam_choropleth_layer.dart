import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_province_boundaries.dart';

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

  /// Combined attention count (`alarm + watch`) surfaced in the companion dark badge.
  int get alertCount => alarmCount + watchCount;

  bool get hasSensors => totalCount > 0;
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

    for (final item in list) {
      final pt = pointOf(item);
      sumLat += pt.latitude;
      sumLon += pt.longitude;
      if (isAlarm(item)) {
        alarm++;
      } else if (isWatch(item)) {
        watch++;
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
  ..color = const Color(0xE6081629);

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

/// Ocean/canvas backdrop color for the zoomed-out regional choropleth map.
Color vietnamOverviewBackdropColor({required bool isDark}) =>
    isDark ? const Color(0xFF102A49) : const Color(0xFF1A4370);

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

  final baseFill = isDark ? const Color(0xFF1E4B7A) : const Color(0xFF235689);
  final activeProvinceFill = isDark
      ? const Color(0xFF53599F)
      : const Color(0xFF5A61AD);
  final alertProvinceFill = isDark
      ? const Color(0xFF5B55A6)
      : const Color(0xFF635CB5);
  final baseBorder = const Color(0xFFA5D8FF).withValues(alpha: 0.78);
  final activeBorder = const Color(0xFFC4B5FD).withValues(alpha: 0.92);
  const focusedBorder = Color(0xFF38BDF8);

  final detailBaseBorder = isDark
      ? const Color(0xFF93C5FD).withValues(alpha: 0.34)
      : const Color(0xFF1D4ED8).withValues(alpha: 0.24);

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
          : (hasSensors ? activeBorder : baseBorder);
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
  final isVi = context.l10n.isVi;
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
    final targetCenter = cluster?.focusCenter ?? anchor;

    if (hasSensors) {
      markers.add(
        Marker(
          point: anchor,
          width: 144,
          height: 76,
          alignment: Alignment.center,
          child: _ProvinceClusterMarker(
            key: Key('province-cluster-${unit.code}'),
            label: label,
            cluster: cluster,
            isFocused: isFocused,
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

class _ProvinceClusterMarker extends StatelessWidget {
  const _ProvinceClusterMarker({
    super.key,
    required this.label,
    required this.cluster,
    required this.isFocused,
    required this.onTap,
  });

  final String label;
  final ProvinceClusterSummary cluster;
  final bool isFocused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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

    return Semantics(
      button: true,
      label: semantic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 144,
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
                        key: Key('province-alert-badge-${cluster.unit.code}'),
                        count: alertCount,
                        fillColor: const Color(0xFF151226),
                        outerRingColor: cluster.alarmCount > 0
                            ? const Color(0xFFC084FC)
                            : const Color(0xFFFBBF24),
                        innerBorderColor: Colors.white,
                        size: 34,
                      ),
                      const SizedBox(width: DesignTokens.spacing4),
                    ],
                    _ClusterCountCircle(
                      key: Key('province-total-badge-${cluster.unit.code}'),
                      count: totalCount,
                      fillColor: const Color(0xFFA855F7),
                      outerRingColor: const Color(0xFFE9D5FF),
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
    final baseStyle =
        (Theme.of(context).textTheme.labelSmall ?? const TextStyle()).copyWith(
          fontSize: highlighted ? 12.0 : 11.0,
          fontWeight: highlighted ? FontWeight.w800 : FontWeight.w700,
          letterSpacing: 0.1,
        );

    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: baseStyle.copyWith(foreground: _provinceTextStrokePaint),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: baseStyle.copyWith(
            color: highlighted
                ? Colors.white
                : Colors.white.withValues(alpha: 0.92),
          ),
        ),
      ],
    );
  }
}
