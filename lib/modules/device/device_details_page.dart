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

part 'widgets/device_telemetry_section.dart';
part 'widgets/device_history_section.dart';
part 'widgets/device_attributes_section.dart';
part 'widgets/device_firmware_section.dart';
part 'widgets/device_rpc_section.dart';
part 'widgets/device_info_section.dart';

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
  List<String>? _pendingLiveKeys;

  EntityId get _entityId =>
      EntityId(entityType: EntityType.device, id: widget.deviceId);

  void _syncStableKeys(Iterable<String> nextKeys) {
    final sorted = List<String>.unmodifiable(nextKeys.toList()..sort());
    if (listEquals(_liveKeys, sorted) || listEquals(_pendingLiveKeys, sorted)) {
      return;
    }
    _pendingLiveKeys = sorted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !listEquals(_pendingLiveKeys, sorted)) return;
      _pendingLiveKeys = null;
      if (!listEquals(_liveKeys, sorted)) {
        setState(() => _liveKeys = sorted);
      }
    });
  }

  Future<void> _confirmAndDeleteDevice(TbDeviceInfo device) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Xóa thiết bị?', 'Delete device?')),
        content: Text(
          l10n.tr(
            'Bạn có chắc muốn xóa "${device.name}" khỏi hệ thống? Hành động này không thể hoàn tác.',
            'Are you sure you want to delete "${device.name}"? This action cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirm-delete-device-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
              foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.tr('Xóa', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(deviceRepositoryProvider).deleteDevice(device.id);
      if (!mounted) return;
      ref.invalidate(devicesListProvider);
      ref.invalidate(deviceProfilesListProvider);
      ref.invalidate(deviceProfileCountsProvider);
      ref.invalidate(sensorMapControllerProvider);
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã xóa thiết bị ${device.name}', 'Deleted ${device.name}'),
      );
      final router = GoRouter.maybeOf(context);
      if (router != null && router.canPop()) {
        router.pop();
      } else {
        router?.go(AppRoutes.devices);
      }
    } catch (e) {
      if (!mounted) return;
      _showDeviceSnackBar(context, e is TbFailure ? e.message : e.toString());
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
                    onDeleteDevice: () => _confirmAndDeleteDevice(device),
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
