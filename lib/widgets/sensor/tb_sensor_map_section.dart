import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_config_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_location_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Interactive Sensor Map Command Center:
/// - 4 Status Counter Cards (`Active`, `Alarm`, `Watch`, `Offline`)
/// - Category filter chips + quick station search
/// - `FlutterMap` with configurable tile API providers + live WebSocket pins
/// - "Action required" priority station list
class TbSensorMapSection extends ConsumerStatefulWidget {
  const TbSensorMapSection({
    super.key,
    this.onOpenDevice,
    this.showSearchField = true,
  });

  final void Function(String deviceId)? onOpenDevice;
  final bool showSearchField;

  @override
  ConsumerState<TbSensorMapSection> createState() => _TbSensorMapSectionState();
}

class _TbSensorMapSectionState extends ConsumerState<TbSensorMapSection> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  SensorNodeStatus? _statusFilter;
  String? _selectedType;
  String _searchQuery = '';

  static const LatLng _defaultCenter = LatLng(21.0168, 105.7960);

  @override
  void dispose() {
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _navigateToDevice(BuildContext context, String deviceId) {
    if (widget.onOpenDevice != null) {
      widget.onOpenDevice!(deviceId);
      return;
    }
    context.push(AppRoutes.deviceDetailsPath(deviceId));
  }

  LatLng _computeCenter(List<SensorMapNode> mapped) {
    if (mapped.isEmpty) return _defaultCenter;
    var sumLat = 0.0;
    var sumLon = 0.0;
    for (final n in mapped) {
      sumLat += n.geoPoint!.latitude;
      sumLon += n.geoPoint!.longitude;
    }
    return LatLng(sumLat / mapped.length, sumLon / mapped.length);
  }

  @override
  Widget build(BuildContext context) {
    final mapAsync = ref.watch(sensorMapControllerProvider);
    final snapshot = mapAsync.valueOrNull;

    if (snapshot == null || snapshot.nodes.isEmpty) {
      return const SizedBox.shrink();
    }

    final filteredNodes = snapshot.nodes
        .where((node) {
          if (_statusFilter != null && node.status != _statusFilter) {
            return false;
          }
          if (_selectedType != null && node.device.type != _selectedType) {
            return false;
          }
          if (_searchQuery.isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            final matchName = node.device.name.toLowerCase().contains(q);
            final matchSub = node.subtitle.toLowerCase().contains(q);
            if (!matchName && !matchSub) return false;
          }
          return true;
        })
        .toList(growable: false);

    final mappedFiltered = filteredNodes
        .where((n) => n.hasCoordinates)
        .toList(growable: false);
    final priorityNodes = snapshot.actionRequiredNodes
        .where((n) {
          if (_selectedType != null && n.device.type != _selectedType) {
            return false;
          }
          if (_searchQuery.isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            return n.device.name.toLowerCase().contains(q) ||
                n.subtitle.toLowerCase().contains(q);
          }
          return true;
        })
        .toList(growable: false);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mapConfig = ref.watch(mapConfigProvider);
    final tileSpec = mapConfig.resolveTileLayer(isDark: isDark);
    final tileProviderFactory = ref.watch(tbMapTileProviderFactory);
    final sessionMode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final wsState = ref.watch(wsConnectionStateProvider).valueOrNull;
    final isLiveConnected =
        sessionMode == SessionMode.live &&
        (wsState == WsConnectionState.authenticated ||
            snapshot.isLiveStreaming);

    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final types = snapshot.availableTypes;

    return Column(
      key: const Key('sensor-map-command-center'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 4 Status Counter Cards
        _StatusCountersGrid(
          activeCount: snapshot.activeCount,
          alarmCount: snapshot.alarmCount,
          watchCount: snapshot.watchCount,
          offlineCount: snapshot.offlineCount,
          selectedStatus: _statusFilter,
          textScale: textScale,
          onToggleStatus: (status) {
            setState(() {
              _statusFilter = _statusFilter == status ? null : status;
            });
          },
        ),
        const SizedBox(height: DesignTokens.spacing12),

        // 2. Category Chips
        if (types.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  key: const Key('sensor-type-all'),
                  label: const Text('All Sensors'),
                  selected: _selectedType == null,
                  onSelected: (_) => setState(() => _selectedType = null),
                ),
                for (final t in types) ...[
                  const SizedBox(width: DesignTokens.spacing8),
                  FilterChip(
                    key: Key('sensor-type-$t'),
                    label: Text(t),
                    selected: _selectedType == t,
                    onSelected: (_) => setState(
                      () => _selectedType = _selectedType == t ? null : t,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: DesignTokens.spacing8),
        ],

        // 3. Inline Search Bar (optional)
        if (widget.showSearchField) ...[
          TextField(
            key: const Key('sensor-map-search-input'),
            controller: _searchController,
            onChanged: (v) => setState(() => _searchQuery = v.trim()),
            decoration: InputDecoration(
              hintText: 'Search sensors or streets...',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear',
                      constraints: const BoxConstraints(
                        minWidth: DesignTokens.minTouchTarget,
                        minHeight: DesignTokens.minTouchTarget,
                      ),
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
        ],

        // 4. Interactive Street Map with Floating Sensor Value Pins
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: DesignTokens.borderRadiusLarge,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: ClipRRect(
            borderRadius: DesignTokens.borderRadiusLarge,
            child: SizedBox(
              key: const Key('sensor-map-canvas'),
              height: 248,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _computeCenter(mappedFiltered),
                      initialZoom: mappedFiltered.isEmpty ? 11.5 : 12.6,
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
                          for (final node in mappedFiltered)
                            Marker(
                              point: LatLng(
                                node.geoPoint!.latitude,
                                node.geoPoint!.longitude,
                              ),
                              width: 112,
                              height: 52,
                              alignment: Alignment.topCenter,
                              child: _SensorMapPin(
                                key: Key('sensor-pin-${node.device.id}'),
                                node: node,
                                onTap: () =>
                                    _navigateToDevice(context, node.device.id),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (mappedFiltered.isEmpty)
                    Positioned.fill(
                      child: ColoredBox(
                        color: scheme.surface.withValues(alpha: 0.72),
                        child: Center(
                          child: Padding(
                            padding: DesignTokens.paddingMedium,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TbIcon(
                                  TbIconKind.gpsTracker,
                                  size: DesignTokens.iconLarge,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: DesignTokens.spacing8),
                                Text(
                                  'No mapped sensors match current filter',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                if (snapshot.unmappedNodes.isNotEmpty) ...[
                                  const SizedBox(height: DesignTokens.spacing8),
                                  FilledButton.tonalIcon(
                                    onPressed: () {
                                      final first =
                                          snapshot.unmappedNodes.first;
                                      showTbSensorLocationSheet(
                                        context,
                                        deviceId: first.device.id,
                                        deviceName: first.device.name,
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.add_location_alt_outlined,
                                    ),
                                    label: const Text('Assign Sensor Location'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Top overlay: Live/Fallback pill on left + Map Provider / Recenter on right
                  Positioned(
                    left: DesignTokens.spacing8,
                    right: DesignTokens.spacing8,
                    top: DesignTokens.spacing8,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: tileSpec.usingFallback
                                ? TbStatusBadge(
                                    key: const Key('sensor-map-fallback-badge'),
                                    label: 'NO KEY',
                                    icon: TbIconKind.severityWarning,
                                    tone: TbStatusTone.warning,
                                    compact: true,
                                  )
                                : isLiveConnected
                                ? const TbStatusBadge(
                                    key: Key('sensor-map-live-badge'),
                                    label: 'LIVE',
                                    icon: TbIconKind.livePulse,
                                    tone: TbStatusTone.online,
                                    compact: true,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing4),
                        if (mappedFiltered.isNotEmpty) ...[
                          _MapOverlayIconButton(
                            key: const Key('sensor-map-recenter-btn'),
                            tooltip: 'Fit sensors',
                            icon: Icons.center_focus_strong_outlined,
                            onPressed: () {
                              _mapController.move(
                                _computeCenter(mappedFiltered),
                                12.6,
                              );
                            },
                          ),
                          const SizedBox(width: DesignTokens.spacing4),
                        ],
                        _MapOverlayIconButton(
                          key: const Key('sensor-map-provider-btn'),
                          tooltip: 'Map provider',
                          icon: Icons.layers_outlined,
                          onPressed: () => showTbMapConfigSheet(context),
                        ),
                      ],
                    ),
                  ),
                  // Map zoom controls (>= 48dp touch targets)
                  Positioned(
                    right: DesignTokens.spacing8,
                    bottom: DesignTokens.spacing8,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MapOverlayIconButton(
                          tooltip: 'Zoom in',
                          icon: Icons.add,
                          onPressed: () {
                            final cam = _mapController.camera;
                            _mapController.move(cam.center, cam.zoom + 1);
                          },
                        ),
                        const SizedBox(height: DesignTokens.spacing4),
                        _MapOverlayIconButton(
                          tooltip: 'Zoom out',
                          icon: Icons.remove,
                          onPressed: () {
                            final cam = _mapController.camera;
                            _mapController.move(cam.center, cam.zoom - 1);
                          },
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: DesignTokens.spacing8,
                    bottom: DesignTokens.spacing8,
                    right: DesignTokens.spacing64,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (snapshot.unmappedNodes.isNotEmpty &&
                            mappedFiltered.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: DesignTokens.spacing4,
                            ),
                            child: ActionChip(
                              key: const Key('unmapped-sensors-chip'),
                              avatar: Icon(
                                Icons.add_location_alt_outlined,
                                size: DesignTokens.iconXs,
                                color: statusColors.warning,
                              ),
                              label: Text(
                                '${snapshot.unmappedNodes.length} unmapped',
                              ),
                              onPressed: () {
                                final target = snapshot.unmappedNodes.first;
                                showTbSensorLocationSheet(
                                  context,
                                  deviceId: target.device.id,
                                  deviceName: target.device.name,
                                );
                              },
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.80),
                            borderRadius: DesignTokens.borderRadiusSmall,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: DesignTokens.spacing4,
                              vertical: DesignTokens.spacing2,
                            ),
                            child: Text(
                              tileSpec.attributionLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 5. Action Required Priority Sensors
        if (priorityNodes.isNotEmpty) ...[
          const SizedBox(height: DesignTokens.spacing12),
          TbSectionCard(
            key: const Key('sensor-priority-section'),
            title: 'Action required (${priorityNodes.length})',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < priorityNodes.take(4).length; i++) ...[
                  if (i > 0) const SizedBox(height: DesignTokens.spacing8),
                  _PrioritySensorCard(
                    node: priorityNodes[i],
                    onTap: () =>
                        _navigateToDevice(context, priorityNodes[i].device.id),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusCountersGrid extends StatelessWidget {
  const _StatusCountersGrid({
    required this.activeCount,
    required this.alarmCount,
    required this.watchCount,
    required this.offlineCount,
    required this.selectedStatus,
    required this.textScale,
    required this.onToggleStatus,
  });

  final int activeCount;
  final int alarmCount;
  final int watchCount;
  final int offlineCount;
  final SensorNodeStatus? selectedStatus;
  final double textScale;
  final ValueChanged<SensorNodeStatus> onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final statusColors = TbStatusColors.of(context);

    final cards = [
      _StatusCounterTile(
        key: const Key('sensor-counter-active'),
        label: 'Active',
        count: activeCount,
        icon: TbIconKind.livePulse,
        accent: statusColors.online,
        containerColor: statusColors.onlineContainer,
        onContainerColor: statusColors.onOnlineContainer,
        selected: selectedStatus == SensorNodeStatus.active,
        onTap: () => onToggleStatus(SensorNodeStatus.active),
      ),
      _StatusCounterTile(
        key: const Key('sensor-counter-alarm'),
        label: 'Alarm',
        count: alarmCount,
        icon: TbIconKind.severityCritical,
        accent: statusColors.critical,
        containerColor: statusColors.criticalContainer,
        onContainerColor: statusColors.onCriticalContainer,
        selected: selectedStatus == SensorNodeStatus.alarm,
        onTap: () => onToggleStatus(SensorNodeStatus.alarm),
      ),
      _StatusCounterTile(
        key: const Key('sensor-counter-watch'),
        label: 'Watch',
        count: watchCount,
        icon: TbIconKind.severityWarning,
        accent: statusColors.warning,
        containerColor: statusColors.warningContainer,
        onContainerColor: statusColors.onWarningContainer,
        selected: selectedStatus == SensorNodeStatus.watch,
        onTap: () => onToggleStatus(SensorNodeStatus.watch),
      ),
      _StatusCounterTile(
        key: const Key('sensor-counter-offline'),
        label: 'Offline',
        count: offlineCount,
        icon: TbIconKind.offlineNode,
        accent: statusColors.offline,
        containerColor: statusColors.offlineContainer,
        onContainerColor: statusColors.onOfflineContainer,
        selected: selectedStatus == SensorNodeStatus.offline,
        onTap: () => onToggleStatus(SensorNodeStatus.offline),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final fourAcross = constraints.maxWidth >= 380 && textScale <= 1.25;
        if (fourAcross) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: DesignTokens.spacing8),
                Expanded(child: cards[1]),
                const SizedBox(width: DesignTokens.spacing8),
                Expanded(child: cards[2]),
                const SizedBox(width: DesignTokens.spacing8),
                Expanded(child: cards[3]),
              ],
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(child: cards[1]),
                ],
              ),
            ),
            const SizedBox(height: DesignTokens.spacing8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(child: cards[3]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatusCounterTile extends StatelessWidget {
  const _StatusCounterTile({
    super.key,
    required this.label,
    required this.count,
    required this.icon,
    required this.accent,
    required this.containerColor,
    required this.onContainerColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final TbIconKind icon;
  final Color accent;
  final Color containerColor;
  final Color onContainerColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: '$label sensors: $count',
      child: Material(
        color: selected
            ? containerColor
            : containerColor.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusMedium,
          side: BorderSide(
            color: selected ? accent : accent.withValues(alpha: 0.35),
            width: selected ? 1.8 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing8,
                vertical: DesignTokens.spacing8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TbIcon(icon, size: DesignTokens.iconXs, color: accent),
                      const SizedBox(width: DesignTokens.spacing4),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: onContainerColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spacing4),
                  TbAnimatedNumber(
                    value: count,
                    style:
                        TbTextStyles.tabular(
                          textTheme.titleMedium ?? const TextStyle(),
                        ).copyWith(
                          color: selected ? onContainerColor : scheme.onSurface,
                          fontWeight: FontWeight.w800,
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

class _SensorMapPin extends StatelessWidget {
  const _SensorMapPin({super.key, required this.node, required this.onTap});

  final SensorMapNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final (bg, fg, icon) = switch (node.status) {
      SensorNodeStatus.alarm => (
        statusColors.critical,
        statusColors.onCritical,
        TbIconKind.severityCritical,
      ),
      SensorNodeStatus.watch => (
        statusColors.warning,
        statusColors.onWarning,
        TbIconKind.severityWarning,
      ),
      SensorNodeStatus.offline => (
        statusColors.offline,
        statusColors.onOffline,
        TbIconKind.offlineNode,
      ),
      SensorNodeStatus.active => (
        statusColors.online,
        statusColors.onOnline,
        TbIconKind.livePulse,
      ),
    };

    final valueText = Text(
      node.badgeValue,
      key: ValueKey<String>(node.badgeValue),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TbTextStyles.tabular(
        textTheme.labelSmall ?? const TextStyle(),
      ).copyWith(color: fg, fontWeight: FontWeight.w800),
    );

    return Semantics(
      button: true,
      label: '${node.device.name}, ${node.badgeValue}, ${node.status.name}',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 112,
          height: 52,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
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
                      borderRadius: DesignTokens.borderRadiusRound,
                      boxShadow: [
                        BoxShadow(
                          color: bg.withValues(alpha: 0.35),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TbIcon(icon, size: 12, color: fg),
                        const SizedBox(width: DesignTokens.spacing4),
                        Flexible(
                          child: disableAnimations
                              ? valueText
                              : AnimatedSwitcher(
                                  duration: DesignTokens.motionFast,
                                  child: valueText,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Container(width: 2.5, height: 8, color: bg),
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

class _MapOverlayIconButton extends StatelessWidget {
  const _MapOverlayIconButton({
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
    return Material(
      color: scheme.surface.withValues(alpha: 0.90),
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
        icon: Icon(icon, size: DesignTokens.iconSmall),
        onPressed: onPressed,
      ),
    );
  }
}

class _PrioritySensorCard extends StatelessWidget {
  const _PrioritySensorCard({required this.node, required this.onTap});

  final SensorMapNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    final (accent, bg, icon) = switch (node.status) {
      SensorNodeStatus.alarm => (
        statusColors.critical,
        statusColors.criticalContainer.withValues(alpha: 0.45),
        TbIconKind.severityCritical,
      ),
      SensorNodeStatus.watch => (
        statusColors.warning,
        statusColors.warningContainer.withValues(alpha: 0.45),
        TbIconKind.severityWarning,
      ),
      SensorNodeStatus.offline => (
        statusColors.offline,
        statusColors.offlineContainer.withValues(alpha: 0.45),
        TbIconKind.offlineNode,
      ),
      SensorNodeStatus.active => (
        statusColors.online,
        statusColors.onlineContainer.withValues(alpha: 0.45),
        TbIconKind.livePulse,
      ),
    };

    return Material(
      key: Key('priority-sensor-${node.device.id}'),
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: DesignTokens.borderRadiusMedium,
        side: BorderSide(color: accent.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: DesignTokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacing12,
              vertical: DesignTokens.spacing8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        node.device.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spacing2),
                      Text(
                        node.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: DesignTokens.spacing8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      node.badgeValue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TbTextStyles.tabular(
                        textTheme.titleSmall ?? const TextStyle(),
                      ).copyWith(color: accent, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(width: DesignTokens.spacing4),
                    TbIcon(icon, size: DesignTokens.iconSmall, color: accent),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
