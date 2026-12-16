import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_province_boundaries.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_config_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_vietnam_choropleth_layer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';

/// Material Design 3 OpenStreetMap view card for `DashboardDetailsPage`.
/// Consumes `dashboardMapTileLayerProvider` (defaulting to OpenStreetMap) and
/// transitions between Vietnam provincial choropleth clusters (zoomed out) and
/// live device coordinate pins (zoomed in) with >= 48dp accessible controls.
class TbDashboardMapCard extends ConsumerStatefulWidget {
  const TbDashboardMapCard({super.key, required this.pins});

  final List<DashboardMapPin> pins;

  @override
  ConsumerState<TbDashboardMapCard> createState() => _TbDashboardMapCardState();
}

class _TbDashboardMapCardState extends ConsumerState<TbDashboardMapCard> {
  final MapController _mapController = MapController();
  late double _currentZoom;
  String? _focusedProvinceCode;

  final TbMapTileProviderHolder _tileProviderHolder = TbMapTileProviderHolder();

  bool get _isOverviewMode => _currentZoom < kMapProvinceOverviewThreshold;
  bool get _isWardClusterMode =>
      _currentZoom >= kMapProvinceOverviewThreshold &&
      _currentZoom < kMapWardClusterThreshold;

  @override
  void initState() {
    super.initState();
    _currentZoom = _defaultZoom;
  }

  @override
  void dispose() {
    _tileProviderHolder.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _handlePositionChanged(MapCamera camera) {
    final nextZoom = camera.zoom;
    final prevOverview = _currentZoom < kMapProvinceOverviewThreshold;
    final nextOverview = nextZoom < kMapProvinceOverviewThreshold;
    final prevWard =
        _currentZoom >= kMapProvinceOverviewThreshold &&
        _currentZoom < kMapWardClusterThreshold;
    final nextWard =
        nextZoom >= kMapProvinceOverviewThreshold &&
        nextZoom < kMapWardClusterThreshold;
    final prevDense = _currentZoom >= 6.4;
    final nextDense = nextZoom >= 6.4;
    if (prevOverview != nextOverview ||
        prevWard != nextWard ||
        (nextOverview && prevDense != nextDense)) {
      if (mounted) {
        setState(() => _currentZoom = nextZoom);
      }
    } else {
      _currentZoom = nextZoom;
    }
  }

  void _fitPins() {
    if (widget.pins.isEmpty) return;
    final points = [
      for (final pin in widget.pins)
        LatLng(pin.geoPoint.latitude, pin.geoPoint.longitude),
    ];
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
      _moveCamera(points.first, kMapAlarmFocusZoom);
      return;
    }
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.all(36),
        maxZoom: kMapAlarmFocusZoom,
      ),
    );
    if (mounted) {
      setState(() => _currentZoom = _mapController.camera.zoom);
    }
  }

  void _moveCamera(LatLng center, double zoom, {String? provinceCode}) {
    final clamped = zoom.clamp(4.0, 18.0);
    _mapController.move(center, clamped);
    if (mounted) {
      setState(() {
        _currentZoom = clamped;
        _focusedProvinceCode = provinceCode;
      });
    }
  }

  LatLng _computeCenter() {
    if (widget.pins.isEmpty) {
      return const LatLng(21.0168, 105.7960);
    }
    var sumLat = 0.0;
    var sumLon = 0.0;
    for (final pin in widget.pins) {
      sumLat += pin.geoPoint.latitude;
      sumLon += pin.geoPoint.longitude;
    }
    return LatLng(sumLat / widget.pins.length, sumLon / widget.pins.length);
  }

  double get _defaultZoom => widget.pins.length <= 1 ? 14.2 : kMapDetailZoom;

  String _headerBadgeText(TbStrings l10n) {
    if (widget.pins.length == 1) {
      final pt = widget.pins.first.geoPoint;
      return '${pt.latitude.toStringAsFixed(4)}, ${pt.longitude.toStringAsFixed(4)}';
    }
    return l10n.tr('${widget.pins.length} điểm', '${widget.pins.length} pins');
  }

  void _openEntityIfDevice(BuildContext context, DashboardMapPin pin) {
    if (pin.entityId.entityType != EntityType.device) return;
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(AppRoutes.deviceDetailsPath(pin.entityId.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pins.isEmpty) return const SizedBox.shrink();

    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final tileSpec = ref.watch(dashboardMapTileLayerProvider(isDark));
    final tileProviderFactory = ref.watch(tbMapTileProviderFactory);
    final provinceGeometries =
        ref.watch(vietnamProvinceBoundariesProvider).valueOrNull ??
        const <String, VietnamProvinceGeometry>{};
    final isOverviewMode = _isOverviewMode;
    final isWardClusterMode = _isWardClusterMode;
    if (isOverviewMode) {
      _tileProviderHolder.detach();
    }
    final provinceClusters = isOverviewMode
        ? aggregateProvinceClusters<DashboardMapPin>(
            items: widget.pins,
            provinceOf: (p) => nearestVietnamAdminUnit(
              p.geoPoint.latitude,
              p.geoPoint.longitude,
            ),
            pointOf: (p) => LatLng(p.geoPoint.latitude, p.geoPoint.longitude),
            isAlarm: (p) => p.isActive && p.tone == SensorReadingTone.critical,
            isWatch: (p) => p.isActive && p.tone == SensorReadingTone.watch,
            isOffline: (p) =>
                !p.isActive || p.tone == SensorReadingTone.offline,
            geometries: provinceGeometries,
          )
        : const <String, ProvinceClusterSummary>{};
    final wardClusters = isWardClusterMode
        ? aggregateWardClusters<DashboardMapPin>(
            items: widget.pins,
            pointOf: (p) => LatLng(p.geoPoint.latitude, p.geoPoint.longitude),
            wardLabelOf: (p) => extractWardLabel(
              address: p.geoPoint.address,
              deviceName: p.label,
              provinceUnit: nearestVietnamAdminUnit(
                p.geoPoint.latitude,
                p.geoPoint.longitude,
              ),
              isVi: l10n.isVi,
            ),
            provinceOf: (p) => nearestVietnamAdminUnit(
              p.geoPoint.latitude,
              p.geoPoint.longitude,
            ),
            isAlarm: (p) => p.isActive && p.tone == SensorReadingTone.critical,
            isWatch: (p) => p.isActive && p.tone == SensorReadingTone.watch,
            isOffline: (p) =>
                !p.isActive || p.tone == SensorReadingTone.offline,
          )
        : const <WardClusterSummary>[];
    final badgeText = _headerBadgeText(l10n);

    return TbSectionCard(
      key: const Key('dashboard-map-card'),
      title: l10n.liveMap,
      trailing: AnimatedSwitcher(
        duration: disableAnimations ? Duration.zero : DesignTokens.motionFast,
        child: Container(
          key: ValueKey<String>(badgeText),
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing8,
            vertical: DesignTokens.spacing2,
          ),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: DesignTokens.borderRadiusRound,
          ),
          child: Text(
            badgeText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                TbTextStyles.tabular(
                  textTheme.labelSmall ?? const TextStyle(),
                ).copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: DesignTokens.borderRadiusMedium,
        child: SizedBox(
          key: const Key('dashboard-map-canvas'),
          height: 224,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _computeCenter(),
                  initialZoom: _defaultZoom,
                  minZoom: 4,
                  maxZoom: 18,
                  backgroundColor: isOverviewMode
                      ? vietnamOverviewBackdropColor(isDark: isDark)
                      : scheme.surfaceContainerLow,
                  onPositionChanged: (camera, _) =>
                      _handlePositionChanged(camera),
                ),
                children: [
                  if (!isOverviewMode)
                    TileLayer(
                      urlTemplate: tileSpec.urlTemplate,
                      subdomains: tileSpec.subdomains,
                      userAgentPackageName: tileSpec.userAgentPackageName,
                      tileProvider: _tileProviderHolder.acquire(
                        tileProviderFactory,
                      ),
                    ),
                  if (provinceGeometries.isNotEmpty)
                    buildVietnamChoroplethPolygonLayer(
                      geometries: provinceGeometries,
                      clusters: provinceClusters,
                      isOverviewMode: isOverviewMode,
                      isDark: isDark,
                      focusedProvinceCode: _focusedProvinceCode,
                    ),
                  if (isOverviewMode)
                    buildVietnamProvinceClusterLayer(
                      context: context,
                      geometries: provinceGeometries,
                      clusters: provinceClusters,
                      currentZoom: _currentZoom,
                      focusedProvinceCode: _focusedProvinceCode,
                      onSelectProvince: (unit, targetCenter) {
                        final hasAlarm =
                            provinceClusters[unit.code]?.alarmFocusPoint !=
                            null;
                        _moveCamera(
                          targetCenter,
                          hasAlarm ? kMapAlarmFocusZoom : _defaultZoom,
                          provinceCode: unit.code,
                        );
                      },
                    )
                  else if (isWardClusterMode)
                    buildWardClusterLayer(
                      context: context,
                      clusters: wardClusters,
                      onSelectWard: (cluster) {
                        final target =
                            cluster.alarmFocusPoint ?? cluster.focusCenter;
                        _moveCamera(
                          target,
                          cluster.alarmFocusPoint != null
                              ? kMapAlarmFocusZoom
                              : 14.2,
                          provinceCode: cluster.provinceUnit?.code,
                        );
                      },
                    )
                  else
                    MarkerLayer(
                      markers: [
                        for (final pin in widget.pins)
                          Marker(
                            point: LatLng(
                              pin.geoPoint.latitude,
                              pin.geoPoint.longitude,
                            ),
                            width: 156,
                            height: 68,
                            alignment: Alignment.topCenter,
                            child: _DashboardPinMarker(
                              key: Key('dashboard-pin-${pin.entityId.id}'),
                              pin: pin,
                              onTap: () => _openEntityIfDevice(context, pin),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              Positioned(
                right: DesignTokens.spacing8,
                top: DesignTokens.spacing8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DashboardMapControlButton(
                      key: const Key('dashboard-map-view-mode-btn'),
                      tooltip: isOverviewMode
                          ? l10n.tr('Bản đồ chi tiết', 'Detailed map')
                          : l10n.tr('Toàn cảnh vùng', 'Regional overview'),
                      icon: isOverviewMode
                          ? Icons.map_outlined
                          : Icons.public_outlined,
                      onPressed: () {
                        if (isOverviewMode) {
                          _moveCamera(_computeCenter(), _defaultZoom);
                        } else {
                          _moveCamera(
                            _computeCenter(),
                            kMapProvinceOverviewZoom,
                          );
                        }
                      },
                    ),
                    const SizedBox(width: DesignTokens.spacing4),
                    _DashboardMapControlButton(
                      key: const Key('dashboard-map-recenter-btn'),
                      tooltip: l10n.tr('Về trung tâm', 'Recenter map'),
                      icon: Icons.center_focus_strong_outlined,
                      onPressed: _fitPins,
                    ),
                    const SizedBox(width: DesignTokens.spacing4),
                    _DashboardMapControlButton(
                      key: const Key('dashboard-map-provider-btn'),
                      tooltip: l10n.tr('Nguồn bản đồ', 'Map provider'),
                      icon: Icons.layers_outlined,
                      onPressed: () => showTbMapConfigSheet(context),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: DesignTokens.spacing8,
                bottom: DesignTokens.spacing8,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.86),
                      borderRadius: DesignTokens.borderRadiusSmall,
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacing8,
                        vertical: DesignTokens.spacing2,
                      ),
                      child: Text(
                        isOverviewMode
                            ? l10n.tr(
                                'Tổng quan 34 tỉnh/TP',
                                '34 Provinces Overview',
                              )
                            : tileSpec.attributionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardMapControlButton extends StatelessWidget {
  const _DashboardMapControlButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: scheme.surface.withValues(alpha: 0.92),
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusMedium,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: IconButton(
          tooltip: tooltip,
          constraints: const BoxConstraints(
            minWidth: DesignTokens.minTouchTarget,
            minHeight: DesignTokens.minTouchTarget,
          ),
          icon: Icon(icon, size: DesignTokens.iconSmall, color: scheme.primary),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class _DashboardPinMarker extends StatelessWidget {
  const _DashboardPinMarker({
    super.key,
    required this.pin,
    required this.onTap,
  });

  final DashboardMapPin pin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final (bg, fg, statusIcon, statusLabel) = !pin.isActive
        ? (
            statusColors.offline,
            statusColors.onOffline,
            TbIconKind.offlineNode,
            l10n.tr('Ngoại tuyến', 'Offline'),
          )
        : switch (pin.tone) {
            SensorReadingTone.critical => (
              statusColors.critical,
              statusColors.onCritical,
              TbIconKind.severityCritical,
              l10n.tr('Báo động', 'Alarm'),
            ),
            SensorReadingTone.watch => (
              statusColors.warning,
              statusColors.onWarning,
              TbIconKind.severityWarning,
              l10n.tr('Theo dõi', 'Watch'),
            ),
            SensorReadingTone.normal => (
              statusColors.online,
              statusColors.onOnline,
              TbIconKind.livePulse,
              l10n.tr('Trực tuyến', 'Online'),
            ),
            SensorReadingTone.offline => (
              statusColors.offline,
              statusColors.onOffline,
              TbIconKind.offlineNode,
              l10n.tr('Ngoại tuyến', 'Offline'),
            ),
          };
    final metricText = pin.primaryMetric?.trim();
    final subLine = metricText != null && metricText.isNotEmpty
        ? '$statusLabel · $metricText'
        : statusLabel;

    return Semantics(
      button: pin.entityId.entityType == EntityType.device,
      label: '${pin.label}, $subLine',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 156,
          height: 68,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 156),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing8,
                      vertical: DesignTokens.spacing4,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: DesignTokens.borderRadiusMedium,
                      border: Border.all(
                        color: scheme.surface.withValues(alpha: 0.7),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.shadow.withValues(alpha: 0.22),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TbIcon(statusIcon, size: 11, color: fg),
                            const SizedBox(width: DesignTokens.spacing4),
                            Flexible(
                              child: Text(
                                pin.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    (textTheme.labelSmall ?? const TextStyle())
                                        .copyWith(
                                          color: fg,
                                          fontWeight: FontWeight.w800,
                                        ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TbTextStyles.tabular(
                                textTheme.labelSmall ?? const TextStyle(),
                              ).copyWith(
                                color: fg.withValues(alpha: 0.94),
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 2.5, height: 6, color: bg),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: bg,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
