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
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_province_boundaries.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_config_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_tile_provider.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_location_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_vietnam_choropleth_layer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Interactive Sensor Map Command Center:
/// - 4 Status Counter Cards (`Active`, `Alarm`, `Watch`, `Offline`)
/// - Category filter chips + accent-insensitive station & VN 34-province search
/// - `FlutterMap` with configurable tile API providers + live WebSocket pins (name + status)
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
  VietnamAdminUnit? _focusedProvince;
  double _currentZoom = kMapDetailZoom;
  final TbMapTileProviderHolder _tileProviderHolder = TbMapTileProviderHolder();

  static const LatLng _defaultCenter = LatLng(21.0168, 105.7960);

  bool get _isOverviewMode => _currentZoom < kMapProvinceOverviewThreshold;
  bool get _isWardClusterMode =>
      _currentZoom >= kMapProvinceOverviewThreshold &&
      _currentZoom < kMapWardClusterThreshold;

  @override
  void dispose() {
    _tileProviderHolder.dispose();
    _searchController.dispose();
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

  void _moveCamera(LatLng center, double zoom) {
    final clamped = zoom.clamp(4.0, 18.0);
    _mapController.move(center, clamped);
    if (mounted) {
      setState(() => _currentZoom = clamped);
    }
  }

  void _navigateToDevice(BuildContext context, String deviceId) {
    if (widget.onOpenDevice != null) {
      widget.onOpenDevice!(deviceId);
      return;
    }
    context.push(AppRoutes.deviceDetailsPath(deviceId));
  }

  LatLng _computeCenter(List<SensorMapNode> mapped) {
    if (_focusedProvince != null) {
      return LatLng(_focusedProvince!.latitude, _focusedProvince!.longitude);
    }
    if (mapped.isEmpty) return _defaultCenter;
    var sumLat = 0.0;
    var sumLon = 0.0;
    for (final n in mapped) {
      sumLat += n.geoPoint!.latitude;
      sumLon += n.geoPoint!.longitude;
    }
    return LatLng(sumLat / mapped.length, sumLon / mapped.length);
  }

  void _focusProvince(VietnamAdminUnit unit, {LatLng? center, double? zoom}) {
    final targetZoom = zoom ?? unit.defaultZoom;
    setState(() {
      _focusedProvince = unit;
      _searchQuery = '';
      _searchController.clear();
      _currentZoom = targetZoom;
    });
    _mapController.move(
      center ?? LatLng(unit.latitude, unit.longitude),
      targetZoom,
    );
  }

  void _fitSensorNodes(List<SensorMapNode> mappedFiltered) {
    if (mappedFiltered.isEmpty) return;
    final inFocused = _focusedProvince == null
        ? const <SensorMapNode>[]
        : mappedFiltered
              .where((n) => n.provinceUnit?.code == _focusedProvince!.code)
              .toList(growable: false);
    final targets = inFocused.isNotEmpty ? inFocused : mappedFiltered;
    if (_focusedProvince != null && inFocused.isEmpty) {
      _focusedProvince = null;
    }
    final points = [
      for (final n in targets)
        LatLng(n.geoPoint!.latitude, n.geoPoint!.longitude),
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
        padding: const EdgeInsets.all(40),
        maxZoom: kMapAlarmFocusZoom,
      ),
    );
    if (mounted) {
      setState(() => _currentZoom = _mapController.camera.zoom);
    }
  }

  void _focusSensorNode(SensorMapNode node) {
    final geo = node.geoPoint;
    if (geo == null) return;
    setState(() {
      _focusedProvince = node.provinceUnit;
      _currentZoom = kMapAlarmFocusZoom;
    });
    _mapController.move(
      LatLng(geo.latitude, geo.longitude),
      kMapAlarmFocusZoom,
    );
  }

  Future<void> _openProvincePicker(BuildContext context) async {
    final selected = await showModalBottomSheet<VietnamAdminUnit>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _VietnamProvincePickerSheet(),
    );
    if (!mounted || selected == null) return;
    _focusProvince(selected);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
          if (_searchQuery.isNotEmpty && !node.matchesSearch(_searchQuery)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final mappedFiltered = filteredNodes
        .where((n) => n.hasCoordinates)
        .toList(growable: false);
    final matchingProvinces = _searchQuery.isEmpty
        ? const <VietnamAdminUnit>[]
        : searchVietnamAdminUnits(_searchQuery).take(5).toList(growable: false);
    final priorityNodes = snapshot.actionRequiredNodes
        .where((n) {
          if (_selectedType != null && n.device.type != _selectedType) {
            return false;
          }
          if (_searchQuery.isNotEmpty && !n.matchesSearch(_searchQuery)) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mapConfig = ref.watch(mapConfigProvider);
    final tileSpec = mapConfig.resolveTileLayer(isDark: isDark);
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
        ? aggregateProvinceClusters<SensorMapNode>(
            items: mappedFiltered,
            provinceOf: (n) => n.provinceUnit,
            pointOf: (n) => LatLng(n.geoPoint!.latitude, n.geoPoint!.longitude),
            isAlarm: (n) => n.status == SensorNodeStatus.alarm,
            isWatch: (n) => n.status == SensorNodeStatus.watch,
            isOffline: (n) => n.status == SensorNodeStatus.offline,
            geometries: provinceGeometries,
          )
        : const <String, ProvinceClusterSummary>{};
    final wardClusters = isWardClusterMode
        ? aggregateWardClusters<SensorMapNode>(
            items: mappedFiltered,
            pointOf: (n) => LatLng(n.geoPoint!.latitude, n.geoPoint!.longitude),
            wardLabelOf: (n) => extractWardLabel(
              ward: n.geoPoint?.ward,
              address: n.geoPoint?.address,
              deviceName: n.device.name,
              provinceUnit: n.provinceUnit,
              isVi: l10n.isVi,
            ),
            provinceOf: (n) => n.provinceUnit,
            isAlarm: (n) => n.status == SensorNodeStatus.alarm,
            isWatch: (n) => n.status == SensorNodeStatus.watch,
            isOffline: (n) => n.status == SensorNodeStatus.offline,
          )
        : const <WardClusterSummary>[];
    final sessionMode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final isWsStableLive = ref.watch(wsStableLiveProvider);
    final isLiveConnected =
        sessionMode == SessionMode.live &&
        (isWsStableLive || snapshot.isLiveStreaming);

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
            final nextFilter = _statusFilter == status ? null : status;
            setState(() {
              _statusFilter = nextFilter;
            });
            if (nextFilter != null) {
              final nextMapped = snapshot.nodes
                  .where((node) {
                    if (node.status != nextFilter) return false;
                    if (_selectedType != null &&
                        node.device.type != _selectedType) {
                      return false;
                    }
                    if (_searchQuery.isNotEmpty &&
                        !node.matchesSearch(_searchQuery)) {
                      return false;
                    }
                    return node.hasCoordinates;
                  })
                  .toList(growable: false);
              if (nextMapped.isNotEmpty) {
                _fitSensorNodes(nextMapped);
              }
            }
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
                  label: Text(l10n.tr('Tất cả cảm biến', 'All Sensors')),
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

        // 3. Inline Search Bar + VN 34-Province Quick-Jump (optional)
        if (widget.showSearchField) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('sensor-map-search-input'),
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: l10n.tr(
                      'Tìm cảm biến, tuyến đường, tỉnh/TP...',
                      'Search sensors, streets, or VN province...',
                    ),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: l10n.tr('Xóa', 'Clear'),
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
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Semantics(
                button: true,
                label: l10n.tr(
                  'Chọn 34 tỉnh/thành phố Việt Nam',
                  'Browse 34 Vietnam provinces and cities',
                ),
                child: IconButton.filledTonal(
                  key: const Key('sensor-map-province-picker-btn'),
                  tooltip: l10n.tr(
                    '34 tỉnh / thành phố VN',
                    'VN Provinces (34)',
                  ),
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.location_city_outlined),
                  onPressed: () => _openProvincePicker(context),
                ),
              ),
            ],
          ),
          if (_searchQuery.isNotEmpty &&
              (matchingProvinces.isNotEmpty || mappedFiltered.isNotEmpty)) ...[
            const SizedBox(height: DesignTokens.spacing8),
            SingleChildScrollView(
              key: const Key('sensor-map-search-results'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final unit in matchingProvinces) ...[
                    ActionChip(
                      key: Key('map-province-suggestion-${unit.code}'),
                      avatar: Icon(
                        unit.isMunicipality
                            ? Icons.location_city
                            : Icons.place_outlined,
                        size: DesignTokens.iconXs,
                        color: scheme.primary,
                      ),
                      label: Text(unit.localizedName(isVi: l10n.isVi)),
                      onPressed: () => _focusProvince(unit),
                    ),
                    const SizedBox(width: DesignTokens.spacing8),
                  ],
                  for (final node in mappedFiltered.take(4)) ...[
                    ActionChip(
                      key: Key('map-sensor-suggestion-${node.device.id}'),
                      avatar: TbIcon(
                        TbIcons.kindForDeviceType(node.device.type),
                        size: DesignTokens.iconXs,
                        color: scheme.secondary,
                      ),
                      label: Text(
                        '${node.device.name} · ${node.localizedStatus(isVi: l10n.isVi)}',
                      ),
                      onPressed: () => _focusSensorNode(node),
                    ),
                    const SizedBox(width: DesignTokens.spacing8),
                  ],
                ],
              ),
            ),
          ],
          if (_focusedProvince != null) ...[
            const SizedBox(height: DesignTokens.spacing8),
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                key: const Key('sensor-map-focused-province-chip'),
                avatar: Icon(
                  Icons.place,
                  size: DesignTokens.iconXs,
                  color: scheme.primary,
                ),
                label: Text(_focusedProvince!.localizedName(isVi: l10n.isVi)),
                onDeleted: () {
                  setState(() => _focusedProvince = null);
                  if (mappedFiltered.isNotEmpty) {
                    _moveCamera(_computeCenter(mappedFiltered), kMapDetailZoom);
                  }
                },
              ),
            ),
          ],
          const SizedBox(height: DesignTokens.spacing12),
        ],

        // 4. Zoom-responsive Map: Provincial Choropleth Overview (zoomed out)
        //    <-> Detailed Street Map with Floating Sensor Name + Status Pins (zoomed in)
        DecoratedBox(
          decoration: BoxDecoration(
            color: isOverviewMode
                ? vietnamOverviewBackdropColor(isDark: isDark)
                : scheme.surfaceContainerLow,
            borderRadius: DesignTokens.borderRadiusLarge,
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: ClipRRect(
            borderRadius: DesignTokens.borderRadiusLarge,
            child: SizedBox(
              key: const Key('sensor-map-canvas'),
              height: 280,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _computeCenter(mappedFiltered),
                      initialZoom: _focusedProvince != null
                          ? _focusedProvince!.defaultZoom
                          : (mappedFiltered.isEmpty ? 11.5 : kMapDetailZoom),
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
                          focusedProvinceCode: _focusedProvince?.code,
                        ),
                      if (isOverviewMode)
                        buildVietnamProvinceClusterLayer(
                          context: context,
                          geometries: provinceGeometries,
                          clusters: provinceClusters,
                          currentZoom: _currentZoom,
                          focusedProvinceCode: _focusedProvince?.code,
                          onSelectProvince: (unit, targetCenter) {
                            final cluster = provinceClusters[unit.code];
                            final hasAlarm = cluster?.alarmFocusPoint != null;
                            final hasSensors = cluster?.hasSensors ?? false;
                            _focusProvince(
                              unit,
                              center: targetCenter,
                              zoom: hasAlarm
                                  ? kMapAlarmFocusZoom
                                  : (hasSensors
                                        ? kMapDetailZoom
                                        : unit.defaultZoom.clamp(11.0, 13.0)),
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
                            final targetZoom = cluster.alarmFocusPoint != null
                                ? kMapAlarmFocusZoom
                                : 14.2;
                            setState(() {
                              _focusedProvince = cluster.provinceUnit;
                            });
                            _moveCamera(target, targetZoom);
                          },
                        )
                      else
                        MarkerLayer(
                          markers: [
                            for (final node in mappedFiltered)
                              Marker(
                                point: LatLng(
                                  node.geoPoint!.latitude,
                                  node.geoPoint!.longitude,
                                ),
                                width: 156,
                                height: 68,
                                alignment: Alignment.topCenter,
                                child: _SensorMapPin(
                                  key: Key('sensor-pin-${node.device.id}'),
                                  node: node,
                                  onTap: () => _navigateToDevice(
                                    context,
                                    node.device.id,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                  if (mappedFiltered.isEmpty && !isOverviewMode)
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
                                  l10n.tr(
                                    'Không có cảm biến có tọa độ khớp bộ lọc',
                                    'No mapped sensors match current filter',
                                  ),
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
                                    label: Text(
                                      l10n.tr(
                                        'Gán vị trí cảm biến',
                                        'Assign Sensor Location',
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Top overlay: Live/Fallback pill on left + Overview/Recenter/Provider on right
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
                            child: tileSpec.usingFallback && !isOverviewMode
                                ? TbStatusBadge(
                                    key: const Key('sensor-map-fallback-badge'),
                                    label: l10n.tr('THIẾU KHÓA', 'NO KEY'),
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
                        _MapOverlayIconButton(
                          key: const Key('sensor-map-view-mode-btn'),
                          tooltip: isOverviewMode
                              ? l10n.tr('Bản đồ chi tiết', 'Detailed map')
                              : l10n.tr('Toàn cảnh vùng', 'Regional overview'),
                          icon: isOverviewMode
                              ? Icons.map_outlined
                              : Icons.public_outlined,
                          onPressed: () {
                            if (isOverviewMode) {
                              _moveCamera(
                                _computeCenter(mappedFiltered),
                                kMapDetailZoom,
                              );
                            } else {
                              _moveCamera(
                                _computeCenter(mappedFiltered),
                                kMapProvinceOverviewZoom,
                              );
                            }
                          },
                        ),
                        const SizedBox(width: DesignTokens.spacing4),
                        if (mappedFiltered.isNotEmpty) ...[
                          _MapOverlayIconButton(
                            key: const Key('sensor-map-recenter-btn'),
                            tooltip: l10n.tr('Căn vừa cảm biến', 'Fit sensors'),
                            icon: Icons.center_focus_strong_outlined,
                            onPressed: () => _fitSensorNodes(mappedFiltered),
                          ),
                          const SizedBox(width: DesignTokens.spacing4),
                        ],
                        _MapOverlayIconButton(
                          key: const Key('sensor-map-provider-btn'),
                          tooltip: l10n.tr('Nguồn bản đồ', 'Map provider'),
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
                          key: const Key('sensor-map-zoom-in-btn'),
                          tooltip: l10n.tr('Phóng to', 'Zoom in'),
                          icon: Icons.add,
                          onPressed: () {
                            final cam = _mapController.camera;
                            _moveCamera(cam.center, cam.zoom + 1.5);
                          },
                        ),
                        const SizedBox(height: DesignTokens.spacing4),
                        _MapOverlayIconButton(
                          key: const Key('sensor-map-zoom-out-btn'),
                          tooltip: l10n.tr('Thu nhỏ', 'Zoom out'),
                          icon: Icons.remove,
                          onPressed: () {
                            final cam = _mapController.camera;
                            _moveCamera(cam.center, cam.zoom - 1.5);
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
                                l10n.tr(
                                  '${snapshot.unmappedNodes.length} chưa có tọa độ',
                                  '${snapshot.unmappedNodes.length} unmapped',
                                ),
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
                          key: const Key('sensor-map-mode-attribution'),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.84),
                            borderRadius: DesignTokens.borderRadiusSmall,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: DesignTokens.spacing4,
                              vertical: DesignTokens.spacing2,
                            ),
                            child: Text(
                              isOverviewMode
                                  ? l10n.tr(
                                      'Tổng quan 34 tỉnh/TP · Chạm tỉnh để phóng to',
                                      '34 Provinces · Tap province to zoom in',
                                    )
                                  : tileSpec.attributionLabel,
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
            title: l10n.tr(
              'Cần xử lý (${priorityNodes.length})',
              'Action required (${priorityNodes.length})',
            ),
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
    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);

    final cards = [
      _StatusCounterTile(
        key: const Key('sensor-counter-active'),
        label: l10n.tr('Hoạt động', 'Active'),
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
        label: l10n.tr('Báo động', 'Alarm'),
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
        label: l10n.tr('Theo dõi', 'Watch'),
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
        label: l10n.offlineLabel,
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
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      selected: selected,
      label: l10n.tr('Cảm biến $label: $count', '$label sensors: $count'),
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
    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final statusText = node.localizedStatus(isVi: l10n.isVi);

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

    final readingBadge = node.badgeValue.trim();
    final statusSummary = readingBadge.isEmpty
        ? statusText
        : '$statusText · $readingBadge';

    final statusLine = Text(
      statusSummary,
      key: ValueKey<String>('${node.status.name}-$readingBadge'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TbTextStyles.tabular(textTheme.labelSmall ?? const TextStyle())
          .copyWith(
            color: fg.withValues(alpha: 0.94),
            fontWeight: FontWeight.w700,
          ),
    );

    return Semantics(
      button: true,
      label: '${node.device.name}, $statusText, ${node.badgeValue}',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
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
                      boxShadow: [
                        BoxShadow(
                          color: bg.withValues(alpha: 0.35),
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
                            TbIcon(icon, size: 11, color: fg),
                            const SizedBox(width: DesignTokens.spacing4),
                            Flexible(
                              child: Text(
                                node.device.name,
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
                        disableAnimations
                            ? statusLine
                            : AnimatedSwitcher(
                                duration: DesignTokens.motionFast,
                                child: statusLine,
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
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final statusLabel = node.localizedStatus(isVi: l10n.isVi);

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
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          node.badgeValue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TbTextStyles.tabular(
                                textTheme.titleSmall ?? const TextStyle(),
                              ).copyWith(
                                color: accent,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(width: DesignTokens.spacing4),
                        TbIcon(
                          icon,
                          size: DesignTokens.iconSmall,
                          color: accent,
                        ),
                      ],
                    ),
                    Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

class _VietnamProvincePickerSheet extends StatefulWidget {
  const _VietnamProvincePickerSheet();

  @override
  State<_VietnamProvincePickerSheet> createState() =>
      _VietnamProvincePickerSheetState();
}

class _VietnamProvincePickerSheetState
    extends State<_VietnamProvincePickerSheet> {
  final TextEditingController _filterController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final matches = searchVietnamAdminUnits(_query);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing4,
            DesignTokens.spacing16,
            MediaQuery.viewInsetsOf(context).bottom + DesignTokens.spacing16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_city_outlined,
                    size: DesignTokens.iconMedium,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.tr(
                            'Tỉnh / Thành phố Việt Nam (${vietnamAdminUnits.length})',
                            'Vietnam Provinces & Cities (${vietnamAdminUnits.length})',
                          ),
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          l10n.tr(
                            'Nghị quyết 202/2025/QH15 (6 TP & 28 tỉnh)',
                            'Resolution 202/2025/QH15 (6 cities & 28 provinces)',
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacing12),
              TextField(
                key: const Key('vn-province-picker-search-input'),
                controller: _filterController,
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.tr(
                    'Tìm tỉnh, TP hoặc tên cũ...',
                    'Search province, city, or former name...',
                  ),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: l10n.tr('Xóa', 'Clear'),
                          constraints: const BoxConstraints(
                            minWidth: DesignTokens.minTouchTarget,
                            minHeight: DesignTokens.minTouchTarget,
                          ),
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _filterController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: DesignTokens.spacing12),
              Flexible(
                child: matches.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: DesignTokens.spacing24,
                        ),
                        child: Text(
                          l10n.tr(
                            'Không tìm thấy tỉnh/thành phố phù hợp',
                            'No matching province or city',
                          ),
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: matches.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final unit = matches[index];
                          final mergedNote = unit.localizedMergedNote(
                            isVi: l10n.isVi,
                          );
                          return ListTile(
                            key: Key('vn-province-item-${unit.code}'),
                            minVerticalPadding: DesignTokens.spacing8,
                            leading: CircleAvatar(
                              backgroundColor: unit.isMunicipality
                                  ? scheme.primaryContainer
                                  : scheme.surfaceContainerHighest,
                              foregroundColor: unit.isMunicipality
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurfaceVariant,
                              child: Icon(
                                unit.isMunicipality
                                    ? Icons.location_city
                                    : Icons.place_outlined,
                                size: DesignTokens.iconSmall,
                              ),
                            ),
                            title: Text(
                              unit.localizedName(isVi: l10n.isVi),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: mergedNote != null
                                ? Text(
                                    mergedNote,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).pop(unit),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
