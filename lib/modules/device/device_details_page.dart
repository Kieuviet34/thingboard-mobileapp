import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/asset_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/key_labels_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/rpc_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/models/history_plan.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/modules/device/telemetry_format.dart';
import 'package:thingsboard_democloud_app/modules/device/widgets/device_config_section.dart';
import 'package:thingsboard_democloud_app/modules/profile/key_label_dialog.dart';
import 'package:thingsboard_democloud_app/widgets/alarm_quick_actions.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_location_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_simplified_telemetry_view.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';
import 'package:thingsboard_democloud_app/widgets/tb_trend_chart.dart';

enum _DeviceSection {
  telemetry('Telemetry', TbIconKind.temperature),
  attributes('Attributes', TbIconKind.attributesTag),
  config('Config', TbIconKind.rpcCommand),
  firmware('Firmware', TbIconKind.navOta),
  rpc('RPC', TbIconKind.rpcCommand),
  alarms('Alarms', TbIconKind.navAlarms),
  history('History', TbIconKind.historyClock),
  info('Info', TbIconKind.relationsGraph);

  const _DeviceSection(this.label, this.icon);
  final String label;
  final TbIconKind icon;

  String localizedLabel(TbStrings l10n) => switch (this) {
    _DeviceSection.telemetry => l10n.telemetrySectionTitle,
    _DeviceSection.attributes => l10n.attributesSectionTitle,
    _DeviceSection.config => l10n.configSectionTitle,
    _DeviceSection.firmware => l10n.firmwareSectionTitle,
    _DeviceSection.rpc => l10n.rpcSectionTitle,
    _DeviceSection.alarms => l10n.alarmsTitle,
    _DeviceSection.history => l10n.historySectionTitle,
    _DeviceSection.info => l10n.infoSectionTitle,
  };
}

String _localizedScopeLabel(TbAttributeScope scope, TbStrings l10n) =>
    switch (scope) {
      TbAttributeScope.serverScope => l10n.tr('Máy chủ', 'Server'),
      TbAttributeScope.sharedScope => l10n.tr('Chia sẻ', 'Shared'),
      TbAttributeScope.clientScope => l10n.tr('Thiết bị', 'Client'),
    };

enum _TelemetryWindow {
  hour1('1h', Duration(hours: 1)),
  hour4('4h', Duration(hours: 4)),
  hour24('24h', Duration(hours: 24)),
  day7('7d', Duration(days: 7)),
  day30('30d', Duration(days: 30));

  const _TelemetryWindow(this.label, this.duration);
  final String label;
  final Duration duration;
}

void _showDeviceSnackBar(BuildContext context, String message) {
  final extraBottomChrome = math.max(
    0.0,
    MediaQuery.paddingOf(context).bottom -
        MediaQuery.viewPaddingOf(context).bottom,
  );
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          extraBottomChrome + DesignTokens.spacing12,
        ),
        content: Text(message),
      ),
    );
}

/// Centers an empty/error [TbEmptyState] in the unobstructed viewport above
/// any floating [NavigationBar] (`MediaQuery.padding.bottom`), while remaining
/// scrollable on compact viewports or `2.0x` text scales.
class _BottomSafeStatePane extends StatelessWidget {
  const _BottomSafeStatePane({required this.child, this.onRefresh});

  final Widget child;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final scrollable = LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.hasBoundedHeight
            ? math.max(0.0, constraints.maxHeight - bottomInset)
            : 0.0;
        return SingleChildScrollView(
          physics: onRefresh != null
              ? const AlwaysScrollableScrollPhysics()
              : null,
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(child: child),
          ),
        );
      },
    );
    if (onRefresh != null) {
      return RefreshIndicator(onRefresh: onRefresh!, child: scrollable);
    }
    return scrollable;
  }
}

/// Material 3 Device Detail screen with Hero transition and tabbed sections:
/// Telemetry, Attributes, Config (`SmartFlood`), Firmware, RPC, Alarms, History, and Info.
class DeviceDetailsPage extends ConsumerStatefulWidget {
  const DeviceDetailsPage({
    super.key,
    required this.deviceId,
    this.embedded = false,
  });

  final String deviceId;
  final bool embedded;

  @override
  ConsumerState<DeviceDetailsPage> createState() => _DeviceDetailsPageState();
}

class _DeviceDetailsPageState extends ConsumerState<DeviceDetailsPage> {
  _DeviceSection _section = _DeviceSection.telemetry;
  _TelemetryWindow _window = _TelemetryWindow.hour24;
  DateTimeRange? _customRange;
  TbAttributeScope _attrScope = TbAttributeScope.serverScope;
  bool _showCredentials = false;
  bool _showTechnical = false;
  List<String> _liveKeys = const <String>[];

  EntityId get _entityId =>
      EntityId(entityType: EntityType.device, id: widget.deviceId);

  void _syncStableKeys(Iterable<String> nextKeys) {
    final sorted = nextKeys.toList()..sort();
    if (!listEquals(_liveKeys, sorted)) {
      _liveKeys = List<String>.unmodifiable(sorted);
    }
  }

  Future<void> _openEditDeviceSheet(TbDeviceInfo device) async {
    final l10n = context.l10n;
    final saved = await showEditDeviceDetailsSheet(
      context: context,
      device: device,
    );
    if (saved == true && mounted) {
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã cập nhật thông tin thiết bị', 'Device details updated'),
      );
    }
  }

  Future<void> _refreshSection() async {
    final currentDevice = ref
        .read(deviceDetailsProvider(widget.deviceId))
        .valueOrNull;
    ref.invalidate(deviceDetailsProvider(widget.deviceId));
    switch (_section) {
      case _DeviceSection.telemetry:
        ref.invalidate(entityLatestTelemetryProvider(_entityId));
      case _DeviceSection.attributes:
        ref.invalidate(
          entityAttributesProvider((id: _entityId, scope: _attrScope)),
        );
      case _DeviceSection.config:
        ref.invalidate(
          entityAttributesProvider((
            id: _entityId,
            scope: TbAttributeScope.sharedScope,
          )),
        );
        ref.invalidate(
          entityAttributesProvider((
            id: _entityId,
            scope: TbAttributeScope.clientScope,
          )),
        );
      case _DeviceSection.firmware:
        final fwId = currentDevice?.firmwareId;
        if (fwId != null && fwId.isNotEmpty) {
          ref.invalidate(otaPackageInfoProvider(fwId));
        }
        ref.invalidate(
          compatibleOtaPackagesProvider((
            deviceProfileId: currentDevice?.deviceProfileId ?? '',
            type: OtaPackageType.firmware,
          )),
        );
        ref.invalidate(entityLatestTelemetryProvider(_entityId));
        ref.invalidate(
          entityAttributesProvider((
            id: _entityId,
            scope: TbAttributeScope.clientScope,
          )),
        );
      case _DeviceSection.rpc:
        ref.invalidate(persistentRpcsProvider(widget.deviceId));
      case _DeviceSection.alarms:
        await ref
            .read(
              alarmsListProvider(
                TbAlarmFilter(
                  originatorId: _entityId,
                  statusList: const {AlarmSearchStatus.active},
                ),
              ).notifier,
            )
            .refresh();
      case _DeviceSection.history:
        await _loadHistory();
      case _DeviceSection.info:
        if (_showCredentials) {
          ref.invalidate(deviceCredentialsProvider(widget.deviceId));
        }
        ref.invalidate(
          entityRelationsProvider((entity: _entityId, outgoing: true)),
        );
        ref.invalidate(
          entityRelationsProvider((entity: _entityId, outgoing: false)),
        );
    }
  }

  ({int startTs, int endTs}) _bounds() {
    final now = DateTime.now();
    final custom = _customRange;
    if (custom != null) return customRangeBounds(custom.start, custom.end, now);
    final endTs = now.millisecondsSinceEpoch;
    return (startTs: endTs - _window.duration.inMilliseconds, endTs: endTs);
  }

  Future<void> _loadHistory() async {
    final bounds = _bounds();
    final plan = HistoryPlan.forSpan(bounds.startTs, bounds.endTs);
    await ref
        .read(entityTelemetryHistoryProvider(_entityId).notifier)
        .loadRange(
          TbTsHistoryQuery(
            entityId: _entityId,
            keys: _liveKeys,
            startTs: bounds.startTs,
            endTs: bounds.endTs,
            intervalMs: plan.intervalMs,
            limit: plan.limit,
            agg: plan.agg,
          ),
        );
  }

  Future<void> _selectWindow(_TelemetryWindow next) async {
    setState(() {
      _window = next;
      _customRange = null;
    });
    await _loadHistory();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange:
          _customRange ??
          DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
    );
    if (picked == null || !mounted) return;
    setState(() => _customRange = picked);
    await _loadHistory();
  }

  /// Explains averaged buckets under the chips; null when the read is raw.
  String? _bucketNote(TbStrings l10n) {
    final bounds = _bounds();
    final plan = HistoryPlan.forSpan(bounds.startTs, bounds.endTs);
    if (!plan.isAveraged) return null;
    final bucket = describeBucket(plan.intervalMs);
    return l10n.tr('Trung bình mỗi $bucket', 'Averages per $bucket');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final deviceAsync = ref.watch(deviceDetailsProvider(widget.deviceId));
    // Kick off latest telemetry and attributes immediately in parallel with
    // `getDeviceInfo` so the Telemetry tab does not sit idle for an extra RTT.
    final entityId = _entityId;
    ref.watch(entityLatestTelemetryProvider(entityId));
    ref.watch(
      entityAttributesProvider((
        id: entityId,
        scope: TbAttributeScope.serverScope,
      )),
    );
    if (_section == _DeviceSection.telemetry) {
      ref.watch(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.sharedScope,
        )),
      );
      ref.watch(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.clientScope,
        )),
      );
    }
    final live = ref.watch(deviceLiveStatusProvider).valueOrNull;
    final scheme = Theme.of(context).colorScheme;
    final currentDevice = deviceAsync.valueOrNull;
    final titleText = currentDevice?.name ?? l10n.tr('Thiết bị', 'Device');

    final bodyContent = SafeArea(
      top: !widget.embedded,
      bottom: false,
      child: deviceAsync.when(
        loading: () => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing16,
            DesignTokens.spacing16,
            DesignTokens.bottomScrollPadding(context),
          ),
          child: const TbShimmerList(itemCount: 4),
        ),
        error: (err, _) {
          final is403 =
              err is TbFailure && err.type == TbFailureType.permissionDenied;
          return _BottomSafeStatePane(
            child: TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: is403
                  ? l10n.accessRestricted
                  : l10n.tr('Không tải được thiết bị', 'Failed to load device'),
              subtitle: is403
                  ? l10n.tr(
                      'Bạn không có quyền xem thiết bị này.',
                      'You do not have permission to view this device.',
                    )
                  : (err is TbFailure ? err.message : err.toString()),
              isError: true,
              actionLabel: is403 ? null : l10n.retry,
              onAction: is403
                  ? null
                  : () =>
                        ref.invalidate(deviceDetailsProvider(widget.deviceId)),
            ),
          );
        },
        data: (rawDevice) {
          final device = live?.withStatus(rawDevice) ?? rawDevice;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TbStaggeredEntry(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    DesignTokens.spacing12,
                    DesignTokens.spacing16,
                    DesignTokens.spacing8,
                  ),
                  child: _DeviceHeaderCard(
                    device: device,
                    entityId: _entityId,
                    embedded: widget.embedded,
                    onRefresh: _refreshSection,
                  ),
                ),
              ),
              // Horizontally scrollable M3 SegmentedButton for sections
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing16,
                  vertical: DesignTokens.spacing4,
                ),
                child: SegmentedButton<_DeviceSection>(
                  key: const Key('device-section-segmented'),
                  showSelectedIcon: false,
                  segments: [
                    for (final sec in _DeviceSection.values)
                      ButtonSegment<_DeviceSection>(
                        value: sec,
                        icon: TbIcon(sec.icon, size: DesignTokens.iconSmall),
                        label: Text(sec.localizedLabel(l10n)),
                      ),
                  ],
                  selected: {_section},
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) {
                      setState(() => _section = selection.first);
                    }
                  },
                ),
              ),
              const SizedBox(height: DesignTokens.spacing8),
              Expanded(
                child: switch (_section) {
                  _DeviceSection.telemetry => _TelemetrySection(
                    device: device,
                    entityId: _entityId,
                    syncKeys: _syncStableKeys,
                    stableKeys: _liveKeys,
                    windowLabel: _customRange == null
                        ? _window.label
                        : l10n.tr('tùy chọn', 'custom range'),
                    onReloadHistory: _loadHistory,
                  ),
                  _DeviceSection.attributes => _AttributesSection(
                    entityId: _entityId,
                    scope: _attrScope,
                    onScopeChanged: (s) => setState(() => _attrScope = s),
                  ),
                  _DeviceSection.config => DeviceConfigSection(
                    deviceId: device.id,
                    device: device,
                    onShowFeedback: (msg) => _showDeviceSnackBar(context, msg),
                    onEditDeviceInfo: () => _openEditDeviceSheet(device),
                  ),
                  _DeviceSection.firmware => _DeviceFirmwareSection(
                    device: device,
                    entityId: _entityId,
                  ),
                  _DeviceSection.rpc => _RpcSection(deviceId: device.id),
                  _DeviceSection.alarms => _DeviceAlarmsSection(
                    entityId: _entityId,
                  ),
                  _DeviceSection.history => _HistorySection(
                    entityId: _entityId,
                    window: _window,
                    customRange: _customRange,
                    bucketNote: _bucketNote(l10n),
                    onWindowSelected: _selectWindow,
                    onPickCustom: _pickCustomRange,
                    onReload: _loadHistory,
                  ),
                  _DeviceSection.info => _DeviceInfoSection(
                    device: device,
                    entityId: _entityId,
                    showCredentials: _showCredentials,
                    onToggleCredentials: () =>
                        setState(() => _showCredentials = !_showCredentials),
                    showTechnical: _showTechnical,
                    onToggleTechnical: () =>
                        setState(() => _showTechnical = !_showTechnical),
                    onEditDeviceInfo: () => _openEditDeviceSheet(device),
                  ),
                },
              ),
            ],
          );
        },
      ),
    );

    if (widget.embedded) {
      return Material(color: scheme.surface, child: bodyContent);
    }

    final canAccessDebugDashboards = ref.watch(
      canAccessAdminDebugDashboardsProvider,
    );

    return Scaffold(
      appBar: TbAppBar(
        title: Text(titleText),
        actions: [
          if (canAccessDebugDashboards)
            IconButton(
              key: const Key('device-details-admin-debug-dashboards-button'),
              tooltip: l10n.tr(
                'Bảng điều khiển (Debug Admin)',
                'Dashboards (Admin Debug)',
              ),
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const TbIcon(TbIconKind.dashboardTile),
              onPressed: () =>
                  GoRouter.maybeOf(context)?.push(AppRoutes.dashboards),
            ),
          if (currentDevice != null)
            IconButton(
              key: const Key('device-details-edit-button'),
              tooltip: l10n.editDeviceInfo,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _openEditDeviceSheet(currentDevice),
            ),
          IconButton(
            key: const Key('device-details-refresh-button'),
            tooltip: l10n.tr('Làm mới thiết bị', 'Refresh device'),
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.refresh),
            onPressed: _refreshSection,
          ),
        ],
      ),
      body: bodyContent,
    );
  }
}

DeviceRegionInfo _resolveDeviceDetailsRegion(
  WidgetRef ref,
  TbDeviceInfo device,
  EntityId entityId,
) {
  final node = ref.watch(
    deviceNodesByIdProvider.select((map) => map[device.id]),
  );
  if (node != null && node.regionInfo.isAssigned) {
    return node.regionInfo;
  }
  final serverAttrs =
      ref
          .watch(
            entityAttributesProvider((
              id: entityId,
              scope: TbAttributeScope.serverScope,
            )),
          )
          .valueOrNull ??
      const <TbAttributeEntry>[];
  if (serverAttrs.isEmpty) {
    return resolveRegionForDevice(device, node: node);
  }
  final attrMap = <String, Object?>{
    for (final e in serverAttrs) e.key: e.value,
  };
  return resolveRegionForDevice(device, node: node, attributes: attrMap);
}

/// Highlighted header: tonal gradient, status tile, name, region, status badge,
/// live dot and an animated metric count.
class _DeviceHeaderCard extends ConsumerWidget {
  const _DeviceHeaderCard({
    required this.device,
    required this.entityId,
    required this.embedded,
    required this.onRefresh,
  });

  final TbDeviceInfo device;
  final EntityId entityId;
  final bool embedded;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final status = TbStatusColors.of(context);
    final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final latest = ref.watch(entityLatestTelemetryProvider(entityId));
    final region = _resolveDeviceDetailsRegion(ref, device, entityId);
    final sensorStatus = ref.watch(
      deviceNodesByIdProvider.select((map) => map[device.id]?.status),
    );
    final metricCount = <String>{
      ...device.telemetry.keys,
      ...?latest.valueOrNull?.keys,
    }.length;

    final tileBg = device.active
        ? status.onlineContainer
        : status.offlineContainer;
    final tileFg = device.active
        ? status.onOnlineContainer
        : status.onOfflineContainer;
    final iconBox = Container(
      key: const Key('device-header-tile'),
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: DesignTokens.borderRadiusLarge,
      ),
      alignment: Alignment.center,
      child: TbIcon(
        TbIcons.kindForDeviceType(device.type),
        size: DesignTokens.iconMedium,
        color: tileFg,
        semanticLabel: device.type,
      ),
    );
    final heroIcon = embedded
        ? iconBox
        : Hero(tag: 'device-${device.id}', child: iconBox);

    final onColor = scheme.onPrimaryContainer;
    final liveLabel = mode == SessionMode.demo
        ? l10n.tr('Luồng demo', 'Demo stream')
        : (device.active
              ? l10n.tr('Trực tiếp', 'Live')
              : l10n.tr('Ngoại tuyến', 'Offline'));
    final regionLabel = region.shortLabel(isVi: l10n.isVi);

    return Container(
      key: const Key('device-header-card'),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing16,
        vertical: DesignTokens.spacing12,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.primaryContainer,
            Color.lerp(scheme.primaryContainer, scheme.surface, 0.45)!,
          ],
        ),
        borderRadius: DesignTokens.borderRadiusXl,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxBadgeWidth = math.max(72.0, constraints.maxWidth * 0.42);
          return Row(
            children: [
              heroIcon,
              const SizedBox(width: DesignTokens.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing2,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        color: onColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      device.label.isNotEmpty
                          ? '${device.type} · ${device.label}'
                          : device.type,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(color: onColor),
                    ),
                    // Scales down (never overflows) at 2x text on narrow cards.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LivePulseDot(
                            active: device.active,
                            semanticLabel: device.active
                                ? l10n.tr('Luồng trực tiếp', 'Live stream')
                                : l10n.tr('Ngoại tuyến', 'Offline'),
                          ),
                          const SizedBox(width: DesignTokens.spacing8),
                          Text(
                            liveLabel,
                            key: const Key('device-header-live-label'),
                            maxLines: 1,
                            style: textTheme.labelMedium?.copyWith(
                              color: onColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: DesignTokens.spacing12),
                          Icon(
                            Icons.place_outlined,
                            size: DesignTokens.iconXs,
                            color: onColor,
                          ),
                          const SizedBox(width: DesignTokens.spacing2),
                          Text(
                            regionLabel,
                            key: const Key('device-header-region-label'),
                            maxLines: 1,
                            style: textTheme.labelMedium?.copyWith(
                              color: onColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: DesignTokens.spacing12),
                          TbAnimatedNumber(
                            key: const Key('device-header-metric-count'),
                            value: metricCount,
                            style: textTheme.labelLarge?.copyWith(
                              color: onColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: DesignTokens.spacing4),
                          Text(
                            l10n.tr('chỉ số', 'metrics'),
                            maxLines: 1,
                            style: textTheme.labelMedium?.copyWith(
                              color: onColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxBadgeWidth),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child:
                      (device.active && sensorStatus == SensorNodeStatus.watch)
                      ? TbStatusBadge(
                          label: l10n.tr('THEO DÕI', 'WATCH'),
                          icon: TbIconKind.severityWarning,
                          tone: TbStatusTone.warning,
                          compact: true,
                        )
                      : TbStatusBadge.online(device.active, compact: true),
                ),
              ),
              if (embedded) ...[
                const SizedBox(width: DesignTokens.spacing4),
                IconButton(
                  tooltip: l10n.tr('Làm mới thiết bị', 'Refresh device'),
                  color: onColor,
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  padding: DesignTokens.paddingZero,
                  icon: const Icon(Icons.refresh),
                  onPressed: onRefresh,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1) TELEMETRY SECTION
// ---------------------------------------------------------------------------
class _TelemetrySection extends ConsumerWidget {
  const _TelemetrySection({
    required this.device,
    required this.entityId,
    required this.syncKeys,
    required this.stableKeys,
    required this.windowLabel,
    required this.onReloadHistory,
  });

  static final RegExp _numPattern = RegExp(r'-?\d+(?:\.\d+)?');

  final TbDeviceInfo device;
  final EntityId entityId;
  final void Function(Iterable<String> keys) syncKeys;
  final List<String> stableKeys;

  /// Range picked on the History tab; the sensor trend charts share it.
  final String windowLabel;
  final Future<void> Function() onReloadHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final latestAsync = ref.watch(entityLatestTelemetryProvider(entityId));
    final historyAsync = ref.watch(entityTelemetryHistoryProvider(entityId));
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final serverAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.serverScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];
    final sharedAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.sharedScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];
    final clientAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.clientScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];

    final mergedKeys = <String>{
      ...device.telemetry.keys,
      if (latestAsync.valueOrNull != null) ...latestAsync.valueOrNull!.keys,
    };
    syncKeys(mergedKeys);

    final liveAsync = stableKeys.isEmpty
        ? const AsyncData<Map<String, TbTsPoint>>(<String, TbTsPoint>{})
        : ref.watch(
            liveEntityTelemetryProvider((id: entityId, keys: stableKeys)),
          );

    final combinedPoints = <String, TbTsPoint>{
      for (final entry in device.telemetry.entries)
        entry.key: TbTsPoint(
          ts: 0,
          rawValue: entry.value,
          numericValue: double.tryParse(
            _numPattern.firstMatch(entry.value)?.group(0) ?? '',
          ),
        ),
      if (latestAsync.valueOrNull != null) ...latestAsync.valueOrNull!,
      if (liveAsync.valueOrNull != null) ...liveAsync.valueOrNull!,
    };
    final combinedLatest = <String, String>{
      for (final entry in combinedPoints.entries)
        entry.key: entry.value.displayValue,
    };
    // Newest reading time, when the server sent timestamps.
    final stamps = [
      for (final p in [
        ...?latestAsync.valueOrNull?.values,
        ...?liveAsync.valueOrNull?.values,
      ])
        p.ts,
    ];
    final updated = stamps.isEmpty ? null : stamps.reduce(math.max);

    // The Firmware tab owns OTA controls; drop the static SERVER_SCOPE
    // firmwareVersion so non-OTA sensors do not show a firmware card here.
    final attributesMap = <String, Object?>{
      for (final a in clientAttrs) a.key: a.value,
      for (final a in sharedAttrs) a.key: a.value,
      for (final a in serverAttrs)
        if (a.key.toLowerCase() != 'firmwareversion') a.key: a.value,
    };
    final snapshot = SensorTelemetryInterpreter.interpret(
      latest: combinedPoints,
      history: historyAsync.valueOrNull ?? const <String, List<TbTsPoint>>{},
      attributes: attributesMap,
      fallbackLabel: device.label,
      isVi: l10n.isVi,
    );
    final hasSensorView =
        snapshot.waterLevel != null ||
        snapshot.primaryTrends.isNotEmpty ||
        snapshot.kpiItems.isNotEmpty ||
        snapshot.batteryUsageTrend != null ||
        snapshot.firmware != null;

    Future<void> refreshTelemetry() async {
      ref.invalidate(entityLatestTelemetryProvider(entityId));
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.serverScope,
        )),
      );
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.sharedScope,
        )),
      );
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.clientScope,
        )),
      );
      // Reload with the chosen range; a plain invalidate resets it to 24h.
      await onReloadHistory();
    }

    return RefreshIndicator(
      onRefresh: refreshTelemetry,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
            child: _SensorLocationBar(
              device: device,
              geoPoint: snapshot.geoPoint,
              onSaved: refreshTelemetry,
            ),
          ),
          if (latestAsync.isLoading && combinedLatest.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: DesignTokens.spacing12),
              child: TbShimmerList(itemCount: 1),
            ),
          if (combinedLatest.isEmpty && !latestAsync.isLoading)
            TbEmptyState(
              icon: TbIconKind.temperature,
              title: l10n.tr('Chưa có dữ liệu đo', 'No telemetry yet'),
              subtitle: l10n.tr(
                'Giá trị sẽ hiển thị khi thiết bị gửi dữ liệu.',
                'Values appear here once the device reports them.',
              ),
            ),
          if (hasSensorView)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing16),
              child: TbSimplifiedTelemetryView(
                key: const Key('device-simplified-telemetry'),
                snapshot: snapshot,
                windowLabel: windowLabel,
              ),
            ),
          if (combinedLatest.isNotEmpty)
            _CurrentValuesHeader(
              count: combinedLatest.length,
              updated: updated,
            ),
          if (combinedLatest.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth =
                      (constraints.maxWidth - DesignTokens.spacing8) / 2;
                  var i = 0;
                  return Wrap(
                    spacing: DesignTokens.spacing8,
                    runSpacing: DesignTokens.spacing8,
                    children: [
                      for (final entry in combinedLatest.entries)
                        SizedBox(
                          key: ValueKey<String>('metric-${entry.key}'),
                          width:
                              _isWideTile(
                                keyLabelFor(labels, entry.key),
                                entry.value,
                              )
                              ? constraints.maxWidth
                              : tileWidth,
                          child: TbStaggeredEntry(
                            index: i++,
                            child: TbTelemetryTile(
                              metricKey: entry.key,
                              label: keyLabelFor(labels, entry.key),
                              value: entry.value,
                              onLongPress: () =>
                                  showKeyLabelDialog(context, ref, entry.key),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SensorLocationBar extends StatelessWidget {
  const _SensorLocationBar({
    required this.device,
    required this.geoPoint,
    required this.onSaved,
  });

  final TbDeviceInfo device;
  final SensorGeoPoint? geoPoint;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasCoords = geoPoint != null;
    final emptyText = l10n.tr(
      'Đặt tọa độ bản đồ cảm biến',
      'Set sensor map location',
    );
    final subtitle = hasCoords
        ? (geoPoint!.address != null && geoPoint!.address!.isNotEmpty
              ? '${geoPoint!.address!} (${geoPoint!.formattedCoordinates})'
              : geoPoint!.formattedCoordinates)
        : emptyText;

    return Semantics(
      button: true,
      label: hasCoords
          ? l10n.tr(
              'Vị trí cảm biến: $subtitle. Chạm để sửa',
              'Sensor map location: $subtitle. Tap to edit',
            )
          : emptyText,
      child: Material(
        key: const Key('device-sensor-location-bar'),
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final saved = await showTbSensorLocationSheet(
              context,
              deviceId: device.id,
              deviceName: device.name,
              currentGeoPoint: geoPoint,
            );
            if (saved == true) onSaved();
          },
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
                  TbIcon(
                    TbIconKind.gpsTracker,
                    size: DesignTokens.iconSmall,
                    color: hasCoords ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(
                    child: Text(
                      hasCoords ? subtitle : emptyText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: hasCoords
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontWeight: hasCoords
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Icon(
                    hasCoords
                        ? Icons.edit_location_alt_outlined
                        : Icons.add_location_alt_outlined,
                    size: DesignTokens.iconSmall,
                    color: scheme.primary,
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

/// Long values (timestamps, codes) and long names take a full row so they are
/// not cut off; short readings share a row.
bool _isWideTile(String label, String value) =>
    formatTelemetryValue(value).text.length > 6 || label.length > 12;

/// "N values now" with the time of the newest reading.
class _CurrentValuesHeader extends StatelessWidget {
  const _CurrentValuesHeader({required this.count, required this.updated});

  final int count;
  final int? updated;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final time = updated == null
        ? null
        : DateFormat(
            'HH:mm:ss',
          ).format(DateTime.fromMillisecondsSinceEpoch(updated!));
    return Padding(
      padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.tr('$count chỉ số hiện tại', '$count values now'),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (time != null)
            Text(l10n.tr('Cập nhật $time', 'Updated $time'), style: muted),
        ],
      ),
    );
  }
}

/// Window chips for History: presets, then a calendar range.
class _TelemetryWindowChips extends StatelessWidget {
  const _TelemetryWindowChips({
    required this.window,
    required this.customRange,
    required this.onSelected,
    required this.onPickCustom,
  });

  final _TelemetryWindow window;
  final DateTimeRange? customRange;
  final Future<void> Function(_TelemetryWindow next) onSelected;
  final VoidCallback onPickCustom;

  static final DateFormat _dayFormat = DateFormat('d MMM');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final custom = customRange;
    final customLabel = custom == null
        ? l10n.tr('Chọn ngày', 'Dates')
        : '${_dayFormat.format(custom.start)} – ${_dayFormat.format(custom.end)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: DesignTokens.spacing4,
            children: [
              for (final w in _TelemetryWindow.values)
                ChoiceChip(
                  key: Key('telemetry-window-${w.label}'),
                  label: Text(w.label),
                  selected: custom == null && window == w,
                  onSelected: (_) => onSelected(w),
                ),
              ChoiceChip(
                key: const Key('telemetry-window-custom'),
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text(customLabel),
                selected: custom != null,
                onSelected: (_) => onPickCustom(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// History tab: one trend card per telemetry key for the selected range.
/// Each card shows the time-axis chart, min/avg/max and a table of raw points.
class _HistorySection extends ConsumerWidget {
  const _HistorySection({
    required this.entityId,
    required this.window,
    required this.customRange,
    required this.bucketNote,
    required this.onWindowSelected,
    required this.onPickCustom,
    required this.onReload,
  });

  final EntityId entityId;
  final _TelemetryWindow window;
  final DateTimeRange? customRange;
  final String? bucketNote;
  final Future<void> Function(_TelemetryWindow next) onWindowSelected;
  final VoidCallback onPickCustom;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final historyAsync = ref.watch(entityTelemetryHistoryProvider(entityId));
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return RefreshIndicator(
      // Keep the chosen range: a plain invalidate would reload the 24h default.
      onRefresh: onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          _TelemetryWindowChips(
            window: window,
            customRange: customRange,
            onSelected: onWindowSelected,
            onPickCustom: onPickCustom,
          ),
          if (bucketNote != null)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
              child: Text(bucketNote!, style: muted),
            ),
          historyAsync.when(
            loading: () => const TbShimmerList(itemCount: 2),
            error: (err, _) => TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: l10n.tr('Không tải được lịch sử', 'History unavailable'),
              subtitle: err is TbFailure ? err.message : err.toString(),
              isError: true,
              actionLabel: l10n.retry,
              onAction: onReload,
            ),
            data: (series) {
              final keys = [
                for (final e in series.entries)
                  if (e.value.isNotEmpty) e,
              ]..sort((a, b) => a.key.compareTo(b.key));
              if (keys.isEmpty) {
                return TbEmptyState(
                  icon: TbIconKind.historyClock,
                  title: l10n.tr(
                    'Không có lịch sử trong khoảng này',
                    'No history in this range',
                  ),
                );
              }
              return Column(
                spacing: DesignTokens.spacing12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in keys)
                    _HistoryKeyCard(
                      seriesKey: e.key,
                      label: keyLabelFor(labels, e.key),
                      points: e.value,
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HistoryKeyCard extends StatelessWidget {
  const _HistoryKeyCard({
    required this.seriesKey,
    required this.label,
    required this.points,
  });

  final String seriesKey;
  final String label;
  final List<TbTsPoint> points;

  void _openTable(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _HistoryTableSheet(
        seriesKey: seriesKey,
        label: label,
        points: points,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tone = TbTelemetryTile.toneFor(context, seriesKey);
    final footer = Row(
      children: [
        Expanded(
          child: Text(
            l10n.tr('${points.length} mẫu', '${points.length} points'),
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        TextButton(
          key: Key('history-table-$seriesKey'),
          onPressed: () => _openTable(context),
          child: Text(l10n.tr('Xem bảng', 'View table')),
        ),
      ],
    );

    final share = booleanShare(points);
    if (share != null) {
      return TbSectionCard(
        title: label,
        trailing: Text(
          '${(share * 100).round()}% ON',
          style: textTheme.titleSmall,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: DesignTokens.borderRadiusSmall,
              child: LinearProgressIndicator(value: share, minHeight: 8),
            ),
            const SizedBox(height: DesignTokens.spacing8),
            footer,
          ],
        ),
      );
    }

    final ordered = [...points]..sort((a, b) => a.ts.compareTo(b.ts));
    final samples = <TbTrendSample>[
      for (final p in ordered)
        if (p.numericValue != null) (ts: p.ts, value: p.numericValue!),
    ];
    if (samples.isEmpty) {
      final stats = TelemetryStats.of(points);
      final latest = stats.latest == null
          ? '—'
          : formatTelemetryValue(stats.latest!).text;
      return TbSectionCard(
        title: label,
        trailing: Text(latest, style: textTheme.titleSmall),
        child: footer,
      );
    }

    final stats = TelemetryStats.of(points);
    final latestText = formatTelemetryValue(stats.latest!).text;
    return Container(
      key: Key('sparkline-card-$seriesKey'),
      padding: DesignTokens.cardPadding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIcons.kindForTelemetryKey(seriesKey),
                  size: DesignTokens.iconSmall,
                  color: tone.fg,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing8,
                  vertical: DesignTokens.spacing4,
                ),
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                child: Text(
                  latestText,
                  maxLines: 1,
                  style: TbTextStyles.tabular(
                    textTheme.titleSmall ?? TbTextStyles.titleSmall,
                  ).copyWith(color: tone.fg, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          TbTrendChart(
            samples: samples,
            color: tone.accent,
            formatValue: formatTelemetryNumber,
            semanticLabel: l10n.tr(
              'Xu hướng $label, ${samples.length} mẫu',
              '$label trend, ${samples.length} points',
            ),
          ),
          Row(
            children: [
              _StatBlock(
                label: l10n.tr('Thấp', 'Min'),
                value: formatTelemetryNumber(stats.min!),
              ),
              _StatBlock(
                label: l10n.tr('TB', 'Avg'),
                value: formatTelemetryNumber(stats.avg!),
              ),
              _StatBlock(
                label: l10n.tr('Cao', 'Max'),
                value: formatTelemetryNumber(stats.max!),
              ),
            ],
          ),
          footer,
        ],
      ),
    );
  }
}

/// A small caption over a value, used for the min, average and max row.
class _StatBlock extends StatelessWidget {
  const _StatBlock({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TbTextStyles.tabular(
              textTheme.titleSmall ?? TbTextStyles.titleSmall,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Raw points for one key, newest first, with a header and a close button.
class _HistoryTableSheet extends StatelessWidget {
  const _HistoryTableSheet({
    required this.seriesKey,
    required this.label,
    required this.points,
  });

  final String seriesKey;
  final String label;
  final List<TbTsPoint> points;

  static final DateFormat _timeFormat = DateFormat('MM-dd HH:mm:ss');
  static const int _maxRows = 200;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final newest = [...points]..sort((a, b) => b.ts.compareTo(a.ts));
    final rows = newest.take(_maxRows).toList(growable: false);
    final note = points.length > _maxRows
        ? l10n.tr(
            '$_maxRows mẫu mới nhất / ${points.length}',
            'Newest $_maxRows of ${points.length} points',
          )
        : l10n.tr(
            '${points.length} mẫu, mới nhất trước',
            '${points.length} points, newest first',
          );

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: DesignTokens.spacing8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: DesignTokens.borderRadiusSmall,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing12,
                DesignTokens.spacing4,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(note, style: muted),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('history-table-close'),
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            const Divider(height: DesignTokens.spacing16),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing16,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(l10n.tr('Thời gian', 'Time'), style: muted),
                  ),
                  Text(l10n.tr('Giá trị', 'Value'), style: muted),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.spacing16,
                  DesignTokens.spacing4,
                  DesignTokens.spacing16,
                  DesignTokens.spacing16 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final p = rows[i];
                  final shown = formatTelemetryValue(p.displayValue).text;
                  return SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _timeFormat.format(
                              DateTime.fromMillisecondsSinceEpoch(p.ts),
                            ),
                            style: textTheme.bodyMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          shown,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Telemetry colour group for a metric: container background, matching
/// on-colour and an accent for charts. All roles come from the theme.
typedef TbMetricTone = ({Color bg, Color fg, Color accent});

/// Tonal telemetry tile (icon tile, key, big tabular value) coloured per metric
/// group. The value cross-fades when it changes.
class TbTelemetryTile extends StatelessWidget {
  const TbTelemetryTile({
    super.key,
    required this.metricKey,
    required this.value,
    this.label,
    this.onLongPress,
  });

  final String metricKey;
  final String value;

  /// The user's display name for [metricKey]; the key is shown when null.
  final String? label;

  /// Opens the rename dialog. Long-press is the only gesture here.
  final VoidCallback? onLongPress;

  static TbMetricTone toneFor(BuildContext context, String metricKey) {
    final scheme = Theme.of(context).colorScheme;
    final status = TbStatusColors.of(context);
    return switch (TbIcons.kindForTelemetryKey(metricKey)) {
      TbIconKind.temperature => (
        bg: status.warningContainer,
        fg: status.onWarningContainer,
        accent: status.warning,
      ),
      TbIconKind.humidity || TbIconKind.flowRate => (
        bg: scheme.tertiaryContainer,
        fg: scheme.onTertiaryContainer,
        accent: scheme.tertiary,
      ),
      TbIconKind.voltagePower => (
        bg: scheme.primaryContainer,
        fg: scheme.onPrimaryContainer,
        accent: scheme.primary,
      ),
      TbIconKind.signalRssi => (
        bg: scheme.secondaryContainer,
        fg: scheme.onSecondaryContainer,
        accent: scheme.secondary,
      ),
      TbIconKind.battery => (
        bg: status.onlineContainer,
        fg: status.onOnlineContainer,
        accent: status.online,
      ),
      _ => (
        bg: scheme.surfaceContainerHigh,
        fg: scheme.onSurface,
        accent: scheme.primary,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tone = toneFor(context, metricKey);
    final display = formatTelemetryValue(value);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final valueStyle = TbTextStyles.tabular(
      textTheme.titleLarge ?? TbTextStyles.titleMedium,
    ).copyWith(color: tone.fg, fontWeight: FontWeight.w700);

    return GestureDetector(
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        label: '${label ?? metricKey} $value',
        child: Container(
          padding: const EdgeInsets.all(DesignTokens.spacing12),
          decoration: BoxDecoration(
            color: tone.bg,
            borderRadius: DesignTokens.borderRadiusLarge,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tone.fg.withValues(alpha: 0.12),
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIcons.kindForTelemetryKey(metricKey),
                  size: DesignTokens.iconSmall,
                  color: tone.fg,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label ?? metricKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(color: tone.fg),
                    ),
                    AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : DesignTokens.motionMedium,
                      transitionBuilder: (child, anim) =>
                          FadeTransition(opacity: anim, child: child),
                      child: Text(
                        display.text,
                        key: ValueKey<String>(display.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2) ATTRIBUTES SECTION
// ---------------------------------------------------------------------------
class _AttributesSection extends ConsumerWidget {
  const _AttributesSection({
    required this.entityId,
    required this.scope,
    required this.onScopeChanged,
  });

  final EntityId entityId;
  final TbAttributeScope scope;
  final ValueChanged<TbAttributeScope> onScopeChanged;

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    TbAttributeEntry? existing,
  }) async {
    final l10n = context.l10n;
    final saved = await showModalBottomSheet<({String key, Object value})>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetCtx) =>
          _AttributeEditorSheet(scope: scope, existing: existing),
    );

    if (saved == null || !context.mounted) return;
    try {
      await ref
          .read(entityAttributesProvider((id: entityId, scope: scope)).notifier)
          .saveAttributes(<String, dynamic>{saved.key: saved.value});
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã lưu ${saved.key}', 'Saved ${saved.key}'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    }
  }

  Future<void> _deleteAttribute(
    BuildContext context,
    WidgetRef ref,
    String key,
  ) async {
    final l10n = context.l10n;
    try {
      await ref
          .read(entityAttributesProvider((id: entityId, scope: scope)).notifier)
          .deleteAttributes([key]);
      if (!context.mounted) return;
      _showDeviceSnackBar(context, l10n.tr('Đã xóa $key', 'Deleted $key'));
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final provider = entityAttributesProvider((id: entityId, scope: scope));
    final attrsAsync = ref.watch(provider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Future<void> refreshAttributes() async {
      ref.invalidate(provider);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing16,
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: DesignTokens.spacing8,
                    children: [
                      for (final s in TbAttributeScope.values)
                        ChoiceChip(
                          key: Key('attr-scope-${s.wireValue}'),
                          label: Text(_localizedScopeLabel(s, l10n)),
                          selected: scope == s,
                          onSelected: (_) => onScopeChanged(s),
                        ),
                    ],
                  ),
                ),
              ),
              if (scope.isWritableViaRest) ...[
                const SizedBox(width: DesignTokens.spacing8),
                FilledButton.tonalIcon(
                  key: const Key('attr-add-button'),
                  style: FilledButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size(DesignTokens.minTouchTarget, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing12,
                    ),
                  ),
                  onPressed: () => _openEditor(context, ref),
                  icon: const Icon(Icons.add, size: DesignTokens.iconSmall),
                  label: Text(l10n.tr('Thêm', 'Add')),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing4),
        Expanded(
          child: attrsAsync.when(
            loading: () => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                0,
                DesignTokens.spacing16,
                DesignTokens.bottomScrollPadding(context),
              ),
              child: const TbShimmerList(itemCount: 3),
            ),
            error: (err, _) => _BottomSafeStatePane(
              onRefresh: refreshAttributes,
              child: TbEmptyState(
                icon: TbIconKind.severityCritical,
                title: l10n.tr(
                  'Không tải được thuộc tính',
                  'Attributes unavailable',
                ),
                subtitle: err is TbFailure ? err.message : err.toString(),
                isError: true,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(provider),
              ),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                final scopeText = _localizedScopeLabel(
                  scope,
                  l10n,
                ).toLowerCase();
                return _BottomSafeStatePane(
                  onRefresh: refreshAttributes,
                  child: TbEmptyState(
                    icon: TbIconKind.attributesTag,
                    title: l10n.tr(
                      'Chưa có thuộc tính $scopeText',
                      'No ${scope.label.toLowerCase()} attributes',
                    ),
                    actionLabel: scope.isWritableViaRest
                        ? l10n.tr('Thêm thuộc tính', 'Add attribute')
                        : null,
                    onAction: scope.isWritableViaRest
                        ? () => _openEditor(context, ref)
                        : null,
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: refreshAttributes,
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    0,
                    DesignTokens.spacing16,
                    DesignTokens.bottomScrollPadding(context),
                  ),
                  itemCount: entries.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: DesignTokens.spacing8),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return Container(
                      padding: EdgeInsets.fromLTRB(
                        DesignTokens.spacing16,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing12,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing16,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing12,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: DesignTokens.borderRadiusMedium,
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: DesignTokens.spacing2,
                              children: [
                                Text(
                                  keyLabelFor(labels, entry.key),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  entry.displayValue,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TbTextStyles.tabular(
                                    textTheme.bodyMedium ??
                                        TbTextStyles.bodyMedium,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          if (scope.isWritableViaRest) ...[
                            IconButton(
                              key: Key('attr-edit-${entry.key}'),
                              tooltip: l10n.tr(
                                'Sửa ${entry.key}',
                                'Edit ${entry.key}',
                              ),
                              constraints: const BoxConstraints(
                                minWidth: DesignTokens.minTouchTarget,
                                minHeight: DesignTokens.minTouchTarget,
                              ),
                              padding: DesignTokens.paddingZero,
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () =>
                                  _openEditor(context, ref, existing: entry),
                            ),
                            IconButton(
                              key: Key('attr-delete-${entry.key}'),
                              tooltip: l10n.tr(
                                'Xóa ${entry.key}',
                                'Delete ${entry.key}',
                              ),
                              constraints: const BoxConstraints(
                                minWidth: DesignTokens.minTouchTarget,
                                minHeight: DesignTokens.minTouchTarget,
                              ),
                              padding: DesignTokens.paddingZero,
                              icon: Icon(
                                Icons.delete_outline,
                                color: scheme.error,
                              ),
                              onPressed: () =>
                                  _deleteAttribute(context, ref, entry.key),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3) FIRMWARE UPDATE SECTION
// ---------------------------------------------------------------------------
class _DeviceFirmwareSection extends ConsumerStatefulWidget {
  const _DeviceFirmwareSection({required this.device, required this.entityId});

  final TbDeviceInfo device;
  final EntityId entityId;

  @override
  ConsumerState<_DeviceFirmwareSection> createState() =>
      _DeviceFirmwareSectionState();
}

class _DeviceFirmwareSectionState
    extends ConsumerState<_DeviceFirmwareSection> {
  static const List<String> _otaTelemetryKeys = <String>[
    'fw_state',
    'fw_progress',
    'current_fw_title',
    'current_fw_version',
    'fw_error',
  ];

  final TextEditingController _filterController = TextEditingController();
  String _filter = '';
  bool _busy = false;

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  TbStatusTone _toneForFwState(String raw) {
    return switch (raw.trim().toUpperCase()) {
      'UPDATED' || 'VERIFIED' => TbStatusTone.online,
      'FAILED' => TbStatusTone.critical,
      'DOWNLOADING' ||
      'DOWNLOADED' ||
      'UPDATING' ||
      'INITIATED' => TbStatusTone.warning,
      _ => TbStatusTone.indeterminate,
    };
  }

  TbIconKind _iconForFwState(String raw) {
    return switch (raw.trim().toUpperCase()) {
      'UPDATED' || 'VERIFIED' => TbIconKind.statusCleared,
      'FAILED' => TbIconKind.severityCritical,
      _ => TbIconKind.navOta,
    };
  }

  Future<void> _confirmAssignFirmware(
    BuildContext context,
    TbOtaPackageInfo pkg,
  ) async {
    final l10n = context.l10n;
    final fallbackFile = l10n.tr('gói OTA', 'OTA package');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Gán firmware?', 'Assign firmware?')),
        content: Text(
          l10n.tr(
            'Gán ${pkg.displayTag} (${pkg.fileName ?? fallbackFile}) cho ${widget.device.name}?',
            'Assign ${pkg.displayTag} (${pkg.fileName ?? fallbackFile}) to ${widget.device.name}?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.tr('Gán', 'Assign')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(deviceRepositoryProvider)
          .updateDeviceFirmware(widget.device.id, firmwareId: pkg.id);
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      await ref.read(deviceDetailsProvider(widget.device.id).future);
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã gán ${pkg.displayTag}', 'Assigned ${pkg.displayTag}'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClearFirmware(BuildContext context) async {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Bỏ gán firmware?', 'Clear target firmware?')),
        content: Text(
          l10n.tr(
            'Bỏ gán firmware mục tiêu khỏi ${widget.device.name}?',
            'Remove target firmware assignment from ${widget.device.name}?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.tr('Bỏ gán', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(deviceRepositoryProvider)
          .updateDeviceFirmware(widget.device.id, firmwareId: null);
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      await ref.read(deviceDetailsProvider(widget.device.id).future);
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã bỏ gán firmware', 'Firmware cleared'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final assignedId = widget.device.firmwareId?.trim() ?? '';
    final hasAssigned = assignedId.isNotEmpty;
    final profileId = widget.device.deviceProfileId?.trim() ?? '';

    final assignedPkgAsync = hasAssigned
        ? ref.watch(otaPackageInfoProvider(assignedId))
        : null;
    final compatibleKey = (
      deviceProfileId: profileId,
      type: OtaPackageType.firmware,
    );
    final compatibleAsync = ref.watch(
      compatibleOtaPackagesProvider(compatibleKey),
    );

    final latestAsync = ref.watch(
      entityLatestTelemetryProvider(widget.entityId),
    );
    final liveAsync = ref.watch(
      liveEntityTelemetryProvider((
        id: widget.entityId,
        keys: _otaTelemetryKeys,
      )),
    );
    final clientAttrsAsync = ref.watch(
      entityAttributesProvider((
        id: widget.entityId,
        scope: TbAttributeScope.clientScope,
      )),
    );

    final otaSignals = <String, String>{
      ...widget.device.telemetry,
      if (clientAttrsAsync.valueOrNull != null)
        for (final entry in clientAttrsAsync.valueOrNull!)
          entry.key: entry.displayValue,
      if (latestAsync.valueOrNull != null)
        for (final entry in latestAsync.valueOrNull!.entries)
          entry.key: entry.value.displayValue,
      if (liveAsync.valueOrNull != null)
        for (final entry in liveAsync.valueOrNull!.entries)
          entry.key: entry.value.displayValue,
    };

    String? nonEmptySignal(String key) {
      final v = otaSignals[key]?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    final fwState = nonEmptySignal('fw_state');
    final fwProgressRaw = nonEmptySignal('fw_progress');
    final fwProgress = fwProgressRaw != null
        ? double.tryParse(fwProgressRaw)
        : null;
    final currentTitle = nonEmptySignal('current_fw_title');
    final currentVersion = nonEmptySignal('current_fw_version');
    final runningFw = (currentTitle != null && currentVersion != null)
        ? '$currentTitle v$currentVersion'
        : (currentVersion != null ? 'v$currentVersion' : currentTitle);
    final fwError = nonEmptySignal('fw_error');
    final hasLiveOtaStatus =
        fwState != null ||
        fwProgress != null ||
        runningFw != null ||
        fwError != null;

    Future<void> refreshFirmware() async {
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      if (hasAssigned) {
        ref.invalidate(otaPackageInfoProvider(assignedId));
      }
      ref.invalidate(compatibleOtaPackagesProvider(compatibleKey));
      ref.invalidate(entityLatestTelemetryProvider(widget.entityId));
      ref.invalidate(
        entityAttributesProvider((
          id: widget.entityId,
          scope: TbAttributeScope.clientScope,
        )),
      );
    }

    final profileLabel = widget.device.deviceProfileName.isNotEmpty
        ? widget.device.deviceProfileName
        : widget.device.type;

    return RefreshIndicator(
      onRefresh: refreshFirmware,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          TbSectionCard(
            title: l10n.tr('Firmware đã gán', 'Assigned Firmware'),
            trailing: hasAssigned
                ? TextButton(
                    key: const Key('clear-device-firmware-button'),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                      minimumSize: const Size(
                        DesignTokens.minTouchTarget,
                        DesignTokens.minTouchTarget,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _confirmClearFirmware(context),
                    child: Text(l10n.tr('Bỏ gán', 'Clear')),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: DesignTokens.spacing8,
              children: [
                if (!hasAssigned)
                  Row(
                    children: [
                      TbIcon(
                        TbIconKind.navOta,
                        size: DesignTokens.iconSmall,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      Expanded(
                        child: Text(
                          l10n.tr(
                            'Chưa gán firmware mục tiêu',
                            'No target firmware assigned',
                          ),
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  assignedPkgAsync!.when(
                    loading: () => const TbShimmer(height: 36),
                    error: (_, _) => TbKvRow(
                      label: l10n.tr('Mã gói', 'Package ID'),
                      value: assignedId,
                    ),
                    data: (pkg) => Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: DesignTokens.borderRadiusMedium,
                          ),
                          alignment: Alignment.center,
                          child: TbIcon(
                            TbIconKind.navOta,
                            size: DesignTokens.iconSmall,
                            color: scheme.onPrimaryContainer,
                            filled: true,
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: DesignTokens.spacing2,
                            children: [
                              Text(
                                pkg.displayTag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [
                                  pkg.fileName ??
                                      pkg.url ??
                                      l10n.tr('Tệp OTA', 'OTA binary'),
                                  if (pkg.formattedSize.isNotEmpty)
                                    pkg.formattedSize,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TbTextStyles.tabular(
                                  textTheme.bodySmall ?? TbTextStyles.bodySmall,
                                ).copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hasLiveOtaStatus) ...[
                  const Divider(height: DesignTokens.spacing12),
                  if (fwState != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.tr('Trạng thái', 'State'),
                          style: textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        TbStatusBadge(
                          label: fwState.toUpperCase(),
                          icon: _iconForFwState(fwState),
                          tone: _toneForFwState(fwState),
                          compact: true,
                        ),
                      ],
                    ),
                  if (fwProgress != null)
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: DesignTokens.borderRadiusRound,
                            child: LinearProgressIndicator(
                              value: (fwProgress.clamp(0.0, 100.0)) / 100.0,
                              minHeight: 6,
                            ),
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing8),
                        Text(
                          '${fwProgress.round()}%',
                          style: TbTextStyles.tabular(
                            textTheme.labelMedium ?? TbTextStyles.labelMedium,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  if (runningFw != null)
                    TbKvRow(
                      label: l10n.tr('Đang chạy', 'Current'),
                      value: runningFw,
                    ),
                  if (fwError != null)
                    Container(
                      padding: DesignTokens.paddingSmall,
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: DesignTokens.borderRadiusMedium,
                      ),
                      child: Row(
                        children: [
                          TbIcon(
                            TbIconKind.severityCritical,
                            size: DesignTokens.iconSmall,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: DesignTokens.spacing8),
                          Expanded(
                            child: Text(
                              fwError,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
          TbSectionCard(
            title: l10n.tr('Firmware khả dụng', 'Available Firmware'),
            trailing: Flexible(
              child: Text(
                profileLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            child: profileId.isEmpty
                ? Text(
                    l10n.tr(
                      'Chưa liên kết hồ sơ thiết bị',
                      'No device profile linked',
                    ),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : compatibleAsync.when(
                    loading: () => const TbShimmerList(itemCount: 2),
                    error: (err, _) => TbEmptyState(
                      icon: TbIconKind.severityCritical,
                      title: l10n.tr(
                        'Không tải được danh sách firmware',
                        'Firmware list unavailable',
                      ),
                      subtitle: err is TbFailure ? err.message : err.toString(),
                      isError: true,
                      actionLabel: l10n.retry,
                      onAction: () => ref.invalidate(
                        compatibleOtaPackagesProvider(compatibleKey),
                      ),
                    ),
                    data: (rawPackages) {
                      final uploaded = rawPackages
                          .where((p) => p.isUploaded)
                          .toList(growable: false);
                      if (uploaded.isEmpty) {
                        return Text(
                          l10n.tr(
                            'Chưa có firmware tải lên cho $profileLabel',
                            'No uploaded firmware for $profileLabel',
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        );
                      }

                      final q = _filter.trim().toLowerCase();
                      final filtered = q.isEmpty
                          ? uploaded
                          : uploaded
                                .where(
                                  (p) =>
                                      p.title.toLowerCase().contains(q) ||
                                      p.version.toLowerCase().contains(q) ||
                                      p.displayTag.toLowerCase().contains(q) ||
                                      (p.fileName?.toLowerCase().contains(q) ??
                                          false),
                                )
                                .toList(growable: false);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: DesignTokens.spacing8,
                        children: [
                          if (uploaded.length > 4)
                            TextField(
                              key: const Key('device-fw-search-input'),
                              controller: _filterController,
                              onChanged: (v) => setState(() => _filter = v),
                              decoration: InputDecoration(
                                hintText: l10n.tr(
                                  'Lọc phiên bản hoặc tệp…',
                                  'Filter version or file…',
                                ),
                                isDense: true,
                                prefixIcon: const Icon(
                                  Icons.search,
                                  size: DesignTokens.iconSmall,
                                ),
                                suffixIcon: _filter.isNotEmpty
                                    ? IconButton(
                                        tooltip: l10n.tr(
                                          'Xóa lọc',
                                          'Clear filter',
                                        ),
                                        icon: const Icon(
                                          Icons.clear,
                                          size: DesignTokens.iconSmall,
                                        ),
                                        onPressed: () {
                                          _filterController.clear();
                                          setState(() => _filter = '');
                                        },
                                      )
                                    : null,
                              ),
                            ),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: DesignTokens.spacing8,
                              ),
                              child: Text(
                                l10n.tr(
                                  'Không có gói firmware phù hợp',
                                  'No matching firmware packages',
                                ),
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          else
                            for (final pkg in filtered)
                              _AvailableFirmwareRow(
                                pkg: pkg,
                                isAssigned: pkg.id == assignedId,
                                busy: _busy,
                                onSelect: () =>
                                    _confirmAssignFirmware(context, pkg),
                              ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AvailableFirmwareRow extends StatelessWidget {
  const _AvailableFirmwareRow({
    required this.pkg,
    required this.isAssigned,
    required this.busy,
    required this.onSelect,
  });

  final TbOtaPackageInfo pkg;
  final bool isAssigned;
  final bool busy;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fileSummary = [
      pkg.fileName ?? pkg.url ?? l10n.tr('Tệp OTA', 'OTA binary'),
      if (pkg.formattedSize.isNotEmpty) pkg.formattedSize,
    ].join(' · ');

    return Container(
      key: Key('ota-pkg-row-${pkg.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing12,
        vertical: DesignTokens.spacing8,
      ),
      decoration: BoxDecoration(
        color: isAssigned
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerLowest,
        borderRadius: DesignTokens.borderRadiusMedium,
        border: Border.all(
          color: isAssigned ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: DesignTokens.borderRadiusMedium,
            ),
            alignment: Alignment.center,
            child: TbIcon(
              TbIconKind.navOta,
              size: DesignTokens.iconSmall,
              color: scheme.onPrimaryContainer,
              filled: isAssigned,
            ),
          ),
          const SizedBox(width: DesignTokens.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: DesignTokens.spacing2,
              children: [
                Wrap(
                  spacing: DesignTokens.spacing8,
                  runSpacing: DesignTokens.spacing4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      pkg.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacing8,
                        vertical: DesignTokens.spacing2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: DesignTokens.borderRadiusSmall,
                      ),
                      child: Text(
                        'v${pkg.version}',
                        style:
                            TbTextStyles.tabular(
                              textTheme.labelSmall ?? TbTextStyles.labelSmall,
                            ).copyWith(
                              color: scheme.onSecondaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ],
                ),
                Text(
                  fileSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TbTextStyles.tabular(
                    textTheme.bodySmall ?? TbTextStyles.bodySmall,
                  ).copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: DesignTokens.spacing8),
          if (isAssigned)
            TbStatusBadge(
              label: l10n.tr('ĐÃ GÁN', 'ASSIGNED'),
              icon: TbIconKind.statusCleared,
              tone: TbStatusTone.online,
              compact: true,
            )
          else
            FilledButton.tonal(
              key: Key('assign-fw-${pkg.id}'),
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: const Size(
                  DesignTokens.minTouchTarget,
                  DesignTokens.minTouchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing12,
                ),
              ),
              onPressed: busy ? null : onSelect,
              child: Text(l10n.tr('Chọn', 'Select')),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4) RPC SECTION
// ---------------------------------------------------------------------------
class _RpcSection extends ConsumerStatefulWidget {
  const _RpcSection({required this.deviceId});

  final String deviceId;

  @override
  ConsumerState<_RpcSection> createState() => _RpcSectionState();
}

class _RpcSectionState extends ConsumerState<_RpcSection> {
  final TextEditingController _methodController = TextEditingController(
    text: 'setState',
  );
  final TextEditingController _paramsController = TextEditingController(
    text: '{"enabled": true}',
  );
  bool _twoWay = true;
  bool _persistent = false;
  String? _validationError;

  @override
  void dispose() {
    _methodController.dispose();
    _paramsController.dispose();
    super.dispose();
  }

  Future<void> _sendRpc() async {
    final l10n = context.l10n;
    final method = _methodController.text.trim();
    if (method.isEmpty) {
      setState(
        () => _validationError = l10n.tr(
          'Cần nhập tên phương thức',
          'Method name required',
        ),
      );
      return;
    }

    Map<String, dynamic> params = const {};
    final rawParams = _paramsController.text.trim();
    if (rawParams.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawParams);
        if (decoded is! Map<String, dynamic>) {
          setState(
            () => _validationError = l10n.tr(
              'Tham số phải là đối tượng JSON',
              'Params must be a JSON object',
            ),
          );
          return;
        }
        params = decoded;
      } catch (_) {
        setState(
          () => _validationError = l10n.tr(
            'JSON tham số không hợp lệ',
            'Invalid JSON params',
          ),
        );
        return;
      }
    }

    setState(() => _validationError = null);
    await ref
        .read(rpcControllerProvider(widget.deviceId).notifier)
        .execute(
          request: TbRpcRequest(
            method: method,
            params: params,
            persistent: _persistent,
          ),
          twoWay: _twoWay,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rpcAsync = ref.watch(rpcControllerProvider(widget.deviceId));
    final persistentAsync = ref.watch(persistentRpcsProvider(widget.deviceId));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        0,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      itemCount: 3,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
            child: Material(
              color: scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: DesignTokens.borderRadiusLarge,
                side: BorderSide(color: scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: DesignTokens.cardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: DesignTokens.spacing12,
                  children: [
                    SegmentedButton<bool>(
                      key: const Key('rpc-mode-segmented'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(l10n.tr('Hai chiều', 'Two-way')),
                        ),
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(l10n.tr('Một chiều', 'One-way')),
                        ),
                      ],
                      selected: {_twoWay},
                      onSelectionChanged: (sel) =>
                          setState(() => _twoWay = sel.first),
                    ),
                    TextField(
                      key: const Key('rpc-method-input'),
                      controller: _methodController,
                      decoration: InputDecoration(
                        labelText: l10n.tr('Phương thức', 'Method'),
                        isDense: true,
                      ),
                    ),
                    TextField(
                      key: const Key('rpc-params-input'),
                      controller: _paramsController,
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        labelText: l10n.tr('Tham số (JSON)', 'Params (JSON)'),
                        errorText: _validationError,
                        isDense: true,
                      ),
                    ),
                    SwitchListTile(
                      key: const Key('rpc-persistent-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l10n.tr('Lưu hàng đợi (Persistent)', 'Persistent'),
                      ),
                      value: _persistent,
                      onChanged: (v) => setState(() => _persistent = v),
                    ),
                    FilledButton.icon(
                      key: const Key('rpc-send-button'),
                      onPressed: rpcAsync.isLoading ? null : _sendRpc,
                      icon: TbIcon(
                        TbIconKind.rpcCommand,
                        size: DesignTokens.iconSmall,
                        color: scheme.onPrimary,
                      ),
                      label: Text(l10n.tr('Gửi RPC', 'Send RPC')),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (index == 1) {
          return rpcAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.only(bottom: DesignTokens.spacing12),
              child: TbShimmerList(itemCount: 1),
            ),
            error: (err, _) => Container(
              key: const Key('rpc-error-banner'),
              margin: const EdgeInsets.only(bottom: DesignTokens.spacing12),
              padding: DesignTokens.paddingSmall,
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: DesignTokens.borderRadiusMedium,
              ),
              child: Text(
                err is TbFailure ? err.message : err.toString(),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            data: (response) {
              if (response == null) return const SizedBox.shrink();
              final pretty = const JsonEncoder.withIndent(
                '  ',
              ).convert(response);
              return Container(
                key: const Key('rpc-response-card'),
                margin: const EdgeInsets.only(bottom: DesignTokens.spacing12),
                padding: DesignTokens.cardPadding,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: DesignTokens.borderRadiusMedium,
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing4,
                  children: [
                    Text(
                      l10n.tr('Phản hồi', 'Response'),
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SelectableText(
                      pretty,
                      style: TbTextStyles.tabular(
                        textTheme.bodySmall ?? TbTextStyles.bodySmall,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: DesignTokens.spacing8,
          children: [
            Text(
              l10n.tr('RPC lưu hàng đợi', 'Persistent RPCs'),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            persistentAsync.when(
              loading: () => const TbShimmerList(itemCount: 2),
              error: (err, _) => TbEmptyState(
                icon: TbIconKind.severityCritical,
                title: l10n.tr('Không tải được hàng đợi', 'Queue unavailable'),
                subtitle: err is TbFailure ? err.message : err.toString(),
                isError: true,
                actionLabel: l10n.retry,
                onAction: () =>
                    ref.invalidate(persistentRpcsProvider(widget.deviceId)),
              ),
              data: (paged) {
                if (paged.items.isEmpty) {
                  return TbEmptyState(
                    icon: TbIconKind.rpcCommand,
                    title: l10n.tr(
                      'Không có RPC chờ xử lý',
                      'No persistent RPCs',
                    ),
                  );
                }
                return Column(
                  spacing: DesignTokens.spacing8,
                  children: [
                    for (final rpc in paged.items)
                      Container(
                        key: Key('persistent-rpc-${rpc.id}'),
                        padding: const EdgeInsets.fromLTRB(
                          DesignTokens.spacing16,
                          DesignTokens.spacing8,
                          DesignTokens.spacing4,
                          DesignTokens.spacing8,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: DesignTokens.borderRadiusMedium,
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: DesignTokens.spacing4,
                                children: [
                                  Text(
                                    '${rpc.request['method'] ?? 'RPC'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  TbStatusBadge(
                                    label: rpc.status.wireValue,
                                    icon: TbIconKind.rpcCommand,
                                    tone: rpc.status == RpcStatus.successful
                                        ? TbStatusTone.online
                                        : rpc.status == RpcStatus.failed ||
                                              rpc.status == RpcStatus.timeout
                                        ? TbStatusTone.critical
                                        : TbStatusTone.warning,
                                    compact: true,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: Key('cancel-rpc-${rpc.id}'),
                              tooltip: l10n.tr(
                                'Xóa RPC hàng đợi',
                                'Delete persistent RPC',
                              ),
                              constraints: const BoxConstraints(
                                minWidth: DesignTokens.minTouchTarget,
                                minHeight: DesignTokens.minTouchTarget,
                              ),
                              padding: DesignTokens.paddingZero,
                              icon: Icon(
                                Icons.delete_outline,
                                color: scheme.error,
                              ),
                              onPressed: () => ref
                                  .read(
                                    persistentRpcsProvider(
                                      widget.deviceId,
                                    ).notifier,
                                  )
                                  .deleteRpc(rpc.id),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 5) DEVICE ALARMS SECTION
// ---------------------------------------------------------------------------
class _DeviceAlarmsSection extends ConsumerWidget {
  const _DeviceAlarmsSection({required this.entityId});

  final EntityId entityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final alarmsAsync = ref.watch(
      alarmsListProvider(
        TbAlarmFilter(
          originatorId: entityId,
          statusList: const {AlarmSearchStatus.active},
        ),
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Future<void> refreshAlarms() => ref
        .read(
          alarmsListProvider(
            TbAlarmFilter(
              originatorId: entityId,
              statusList: const {AlarmSearchStatus.active},
            ),
          ).notifier,
        )
        .refresh();

    return alarmsAsync.when(
      loading: () => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        child: const TbShimmerList(itemCount: 3),
      ),
      error: (err, _) => _BottomSafeStatePane(
        onRefresh: refreshAlarms,
        child: TbEmptyState(
          icon: TbIconKind.severityCritical,
          title: l10n.tr('Không tải được cảnh báo', 'Alarms unavailable'),
          subtitle: err is TbFailure ? err.message : err.toString(),
          isError: true,
          actionLabel: l10n.retry,
          onAction: refreshAlarms,
        ),
      ),
      data: (paged) {
        if (paged.items.isEmpty) {
          return _BottomSafeStatePane(
            onRefresh: refreshAlarms,
            child: TbEmptyState(
              icon: TbIconKind.statusCleared,
              title: l10n.tr('Không có cảnh báo thiết bị', 'No device alarms'),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: refreshAlarms,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              0,
              DesignTokens.spacing16,
              DesignTokens.bottomScrollPadding(context),
            ),
            itemCount: paged.items.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: DesignTokens.spacing8),
            itemBuilder: (context, index) {
              final alarm = paged.items[index];
              return Material(
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: DesignTokens.borderRadiusLarge,
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => GoRouter.maybeOf(
                    context,
                  )?.push(AppRoutes.alarmDetailsPath(alarm.id)),
                  child: Padding(
                    padding: DesignTokens.cardPadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: DesignTokens.spacing8,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                alarm.type,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: DesignTokens.spacing8),
                            alarm.cleared
                                ? TbStatusBadge.cleared(compact: true)
                                : TbStatusBadge.severity(
                                    alarm.severity,
                                    compact: true,
                                  ),
                          ],
                        ),
                        AlarmQuickActions(
                          ackKey: Key('device-alarm-ack-${alarm.id}'),
                          clearKey: Key('device-alarm-clear-${alarm.id}'),
                          onAck: alarm.acknowledged
                              ? null
                              : () => ref
                                    .read(
                                      alarmsListProvider(
                                        TbAlarmFilter(
                                          originatorId: entityId,
                                          statusList: const {
                                            AlarmSearchStatus.active,
                                          },
                                        ),
                                      ).notifier,
                                    )
                                    .acknowledge(alarm.id),
                          onClear: alarm.cleared
                              ? null
                              : () => ref
                                    .read(
                                      alarmsListProvider(
                                        TbAlarmFilter(
                                          originatorId: entityId,
                                          statusList: const {
                                            AlarmSearchStatus.active,
                                          },
                                        ),
                                      ).notifier,
                                    )
                                    .clear(alarm.id),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 6) INFO SECTION (Profile, Owner, Credentials w/ 403 safe notice, Relations)
// ---------------------------------------------------------------------------
class _DeviceInfoSection extends ConsumerWidget {
  const _DeviceInfoSection({
    required this.device,
    required this.entityId,
    required this.showCredentials,
    required this.onToggleCredentials,
    required this.showTechnical,
    required this.onToggleTechnical,
    required this.onEditDeviceInfo,
  });

  final TbDeviceInfo device;
  final EntityId entityId;
  final bool showCredentials;
  final VoidCallback onToggleCredentials;
  final bool showTechnical;
  final VoidCallback onToggleTechnical;
  final VoidCallback onEditDeviceInfo;

  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm');

  TbIconKind _iconForEntity(EntityType type) => switch (type) {
    EntityType.asset => TbIconKind.assetBuilding,
    EntityType.customer => TbIconKind.customerOrg,
    EntityType.dashboard => TbIconKind.dashboardTile,
    _ => TbIconKind.sensorNode,
  };

  void _navigateToEntity(
    BuildContext context,
    EntityId target, {
    required bool canAccessDebugDashboards,
  }) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    switch (target.entityType) {
      case EntityType.device:
        router.push(AppRoutes.deviceDetailsPath(target.id));
      case EntityType.asset:
        router.push(AppRoutes.assetDetailsPath(target.id));
      case EntityType.customer:
        router.push(AppRoutes.customerDetailsPath(target.id));
      case EntityType.dashboard:
        if (canAccessDebugDashboards) {
          router.push(AppRoutes.dashboardDetailsPath(target.id));
        }
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final canAccessDebugDashboards = ref.watch(
      canAccessAdminDebugDashboardsProvider,
    );
    final region = _resolveDeviceDetailsRegion(ref, device, entityId);
    final outgoingAsync = ref.watch(
      entityRelationsProvider((entity: entityId, outgoing: true)),
    );
    final incomingAsync = ref.watch(
      entityRelationsProvider((entity: entityId, outgoing: false)),
    );
    final credsAsync = showCredentials
        ? ref.watch(deviceCredentialsProvider(device.id))
        : null;

    final createdStr = device.createdTime > 0
        ? _dateFormat.format(
            DateTime.fromMillisecondsSinceEpoch(device.createdTime),
          )
        : '—';

    final combinedRelations = <({TbEntityRelationInfo rel, bool outgoing})>[
      if (outgoingAsync.valueOrNull != null)
        for (final r in outgoingAsync.valueOrNull!) (rel: r, outgoing: true),
      if (incomingAsync.valueOrNull != null)
        for (final r in incomingAsync.valueOrNull!) (rel: r, outgoing: false),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        0,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      children: [
        TbSectionCard(
          title: l10n.tr('Tổng quan', 'Overview'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('info-edit-device-button'),
                tooltip: l10n.editDeviceInfo,
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                padding: DesignTokens.paddingZero,
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: onEditDeviceInfo,
              ),
              TbStatusBadge.online(
                device.active,
                key: const Key('info-status-badge'),
                compact: true,
              ),
            ],
          ),
          child: Column(
            children: [
              TbKvRow(
                label: l10n.tr('Tên thiết bị', 'Name'),
                value: device.name,
                valueKey: const Key('info-name-value'),
              ),
              TbKvRow(
                label: l10n.tr('Hồ sơ', 'Profile'),
                value: device.deviceProfileName,
                valueKey: const Key('info-profile-value'),
              ),
              TbKvRow(
                label: l10n.tr('Nhãn', 'Label'),
                value: device.label,
                valueKey: const Key('info-label-value'),
              ),
              TbKvRow(
                label: l10n.tr('Vùng / Khu vực', 'Region'),
                value: region.groupLabel(isVi: l10n.isVi),
                valueKey: const Key('info-region-value'),
              ),
              if (device.additionalInfo['gateway'] case true || 'true')
                TbKvRow(
                  label: 'Gateway',
                  value: l10n.tr('Có', 'Yes'),
                  valueKey: const Key('info-gateway-value'),
                ),
              TbKvRow(
                label: l10n.tr('Chủ sở hữu', 'Owner'),
                value: device.ownerName,
                valueKey: const Key('info-owner-value'),
              ),
              TbKvRow(
                label: l10n.tr('Ngày tạo', 'Created'),
                value: createdStr,
                valueKey: const Key('info-created-value'),
              ),
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        TbSectionCard(
          title: l10n.tr('Kỹ thuật', 'Technical'),
          trailing: TextButton(
            key: const Key('info-technical-toggle'),
            onPressed: onToggleTechnical,
            child: Text(
              showTechnical ? l10n.tr('Ẩn', 'Hide') : l10n.tr('Hiện', 'Show'),
            ),
          ),
          child: showTechnical
              ? Column(
                  children: [
                    TbKvRow(
                      label: l10n.tr('Mã thiết bị', 'Device ID'),
                      value: device.id,
                      valueKey: const Key('info-id-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Mã khách hàng', 'Customer ID'),
                      value: device.customerId ?? '—',
                      valueKey: const Key('info-customer-id-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Mã thuê bao', 'Tenant ID'),
                      value: device.tenantId ?? '—',
                      valueKey: const Key('info-tenant-id-value'),
                    ),
                    TbKvRow(
                      label: 'Firmware',
                      value: device.firmwareId ?? '—',
                      valueKey: const Key('info-firmware-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Phần mềm', 'Software'),
                      value: device.softwareId ?? '—',
                      valueKey: const Key('info-software-value'),
                    ),
                  ],
                )
              : Text(
                  l10n.tr(
                    'Mã thiết bị, khách hàng, firmware và phần mềm',
                    'Device ID, customer, firmware and software',
                  ),
                  style: textTheme.bodySmall,
                ),
        ),
        TbSectionCard(
          title: l10n.tr('Thông tin xác thực', 'Credentials'),
          trailing: TextButton(
            key: const Key('toggle-credentials-button'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                DesignTokens.minTouchTarget,
                DesignTokens.minTouchTarget,
              ),
            ),
            onPressed: onToggleCredentials,
            child: Text(
              showCredentials ? l10n.tr('Ẩn', 'Hide') : l10n.tr('Hiện', 'Show'),
            ),
          ),
          child: credsAsync == null
              ? const SizedBox.shrink()
              : credsAsync.when(
                  loading: () => const TbShimmer(height: 24),
                  error: (err, _) =>
                      _credentialsError(l10n, scheme, textTheme, err),
                  data: (creds) =>
                      _credentialsRow(context, l10n, textTheme, scheme, creds),
                ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        TbSectionCard(
          title: l10n.tr('Quan hệ liên kết', 'Relations'),
          child: outgoingAsync.isLoading && incomingAsync.isLoading
              ? const TbShimmerList(itemCount: 2)
              : combinedRelations.isEmpty
              ? Text(
                  l10n.tr('Không có thực thể liên kết', 'No linked entities'),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      for (final item in combinedRelations)
                        _relationTile(
                          context,
                          scheme,
                          item,
                          canAccessDebugDashboards: canAccessDebugDashboards,
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _credentialsError(
    TbStrings l10n,
    ColorScheme scheme,
    TextTheme textTheme,
    Object err,
  ) {
    final isForbidden =
        err is TbFailure && err.type == TbFailureType.permissionDenied;
    return Container(
      key: const Key('credentials-error-notice'),
      padding: DesignTokens.paddingSmall,
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: DesignTokens.borderRadiusMedium,
      ),
      child: Text(
        isForbidden
            ? l10n.tr(
                'Bị hạn chế — không đủ quyền truy cập',
                'Restricted — insufficient permissions',
              )
            : (err is TbFailure ? err.message : err.toString()),
        style: textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
      ),
    );
  }

  Widget _credentialsRow(
    BuildContext context,
    TbStrings l10n,
    TextTheme textTheme,
    ColorScheme scheme,
    TbDeviceCredentials creds,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                creds.credentialsType,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                creds.credentialsId,
                key: const Key('credentials-id-text'),
                style: TbTextStyles.tabular(
                  textTheme.bodyMedium ?? TbTextStyles.bodyMedium,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: l10n.tr('Sao chép thông tin xác thực', 'Copy credentials'),
          constraints: const BoxConstraints(
            minWidth: DesignTokens.minTouchTarget,
            minHeight: DesignTokens.minTouchTarget,
          ),
          padding: DesignTokens.paddingZero,
          icon: const Icon(Icons.copy_outlined),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: creds.credentialsId));
            if (!context.mounted) return;
            _showDeviceSnackBar(
              context,
              l10n.tr('Đã sao chép thông tin xác thực', 'Credentials copied'),
            );
          },
        ),
      ],
    );
  }

  Widget _relationTile(
    BuildContext context,
    ColorScheme scheme,
    ({TbEntityRelationInfo rel, bool outgoing}) item, {
    required bool canAccessDebugDashboards,
  }) {
    final rel = item.rel;
    final target = item.outgoing ? rel.to : rel.from;
    final name = item.outgoing ? rel.toName : rel.fromName;
    final canOpen = switch (target.entityType) {
      EntityType.device || EntityType.asset || EntityType.customer => true,
      EntityType.dashboard => canAccessDebugDashboards,
      _ => false,
    };
    return ListTile(
      key: Key('relation-${target.id}'),
      contentPadding: EdgeInsets.zero,
      minTileHeight: DesignTokens.minTouchTarget,
      leading: TbIcon(_iconForEntity(target.entityType), color: scheme.primary),
      title: Text(
        name.isNotEmpty ? name : target.id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${item.outgoing ? '→' : '←'} ${rel.type}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: canOpen ? const Icon(Icons.chevron_right) : null,
      onTap: canOpen
          ? () => _navigateToEntity(
              context,
              target,
              canAccessDebugDashboards: canAccessDebugDashboards,
            )
          : null,
    );
  }
}

class _AttributeEditorSheet extends StatefulWidget {
  const _AttributeEditorSheet({required this.scope, this.existing});

  final TbAttributeScope scope;
  final TbAttributeEntry? existing;

  @override
  State<_AttributeEditorSheet> createState() => _AttributeEditorSheetState();
}

class _AttributeEditorSheetState extends State<_AttributeEditorSheet> {
  late final TextEditingController _keyController;
  late final TextEditingController _valueController;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: widget.existing?.key ?? '');
    _valueController = TextEditingController(
      text: widget.existing?.displayValue ?? '',
    );
  }

  @override
  void dispose() {
    _keyController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  Object _parseAttrValue(String raw) {
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    final asNum = num.tryParse(raw);
    if (asNum != null) return asNum;
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final scopeText = _localizedScopeLabel(widget.scope, l10n);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        viewInsetsBottom + safeBottom + DesignTokens.spacing16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Text(
            widget.existing == null
                ? l10n.tr(
                    'Thêm thuộc tính $scopeText',
                    'Add ${widget.scope.label} attribute',
                  )
                : l10n.tr(
                    'Sửa ${widget.existing!.key}',
                    'Edit ${widget.existing!.key}',
                  ),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          TextField(
            key: const Key('attr-key-input'),
            controller: _keyController,
            readOnly: widget.existing != null,
            decoration: InputDecoration(labelText: l10n.tr('Khóa', 'Key')),
          ),
          TextField(
            key: const Key('attr-value-input'),
            controller: _valueController,
            decoration: InputDecoration(labelText: l10n.tr('Giá trị', 'Value')),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: DesignTokens.spacing8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const Key('attr-save-button'),
                onPressed: () {
                  final k = _keyController.text.trim();
                  final raw = _valueController.text.trim();
                  if (k.isEmpty) return;
                  final Object parsed = _parseAttrValue(raw);
                  Navigator.of(context).pop((key: k, value: parsed));
                },
                child: Text(l10n.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
