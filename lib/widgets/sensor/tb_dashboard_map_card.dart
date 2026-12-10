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
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_config_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';

/// Material Design 3 OpenStreetMap view card for `DashboardDetailsPage`.
/// Consumes `dashboardMapTileLayerProvider` (defaulting to OpenStreetMap) and
/// renders live device coordinate pins with >= 48dp accessible controls.
class TbDashboardMapCard extends ConsumerStatefulWidget {
  const TbDashboardMapCard({super.key, required this.pins});

  final List<DashboardMapPin> pins;

  @override
  ConsumerState<TbDashboardMapCard> createState() => _TbDashboardMapCardState();
}

class _TbDashboardMapCardState extends ConsumerState<TbDashboardMapCard> {
  final MapController _mapController = MapController();

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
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

  double get _defaultZoom => widget.pins.length <= 1 ? 14.2 : 12.6;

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
                  minZoom: 3,
                  maxZoom: 18,
                ),
                children: [
                  TileLayer(
                    urlTemplate: tileSpec.urlTemplate,
                    subdomains: tileSpec.subdomains,
                    userAgentPackageName: tileSpec.userAgentPackageName,
                    tileProvider: tileProviderFactory(),
                  ),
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
                      key: const Key('dashboard-map-recenter-btn'),
                      tooltip: l10n.tr('Về trung tâm', 'Recenter map'),
                      icon: Icons.center_focus_strong_outlined,
                      onPressed: () {
                        _mapController.move(_computeCenter(), _defaultZoom);
                      },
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
                        tileSpec.attributionLabel,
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
