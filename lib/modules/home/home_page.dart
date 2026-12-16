import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_critical_alarm_banner.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_map_section.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_metric_pill.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Minimal-text Material 3 IoT command center for Shell Branch 0 (`/home`).
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  Future<void> _refreshAll(WidgetRef ref) async {
    ref.read(alarmMutationOverlayProvider.notifier).clearAll();
    ref.invalidate(alarmsListProvider(const TbAlarmFilter()));
    ref.invalidate(deviceProfilesListProvider);
    ref.invalidate(deviceProfileCountsProvider);
    await ref.read(sensorMapControllerProvider.notifier).refresh();
  }

  static int _waterSortRank(SensorMapNode node) => switch (node.status) {
    SensorNodeStatus.alarm => 0,
    SensorNodeStatus.watch => 1,
    SensorNodeStatus.active => 2,
    SensorNodeStatus.offline => 3,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final mapAsync = ref.watch(sensorMapControllerProvider);
    final alarmSummary = ref.watch(
      alarmsListProvider(const TbAlarmFilter()).select(
        (a) => (
          activeCount: (a.valueOrNull?.items ?? const <TbAlarmInfo>[])
              .where((x) => !x.cleared && !x.acknowledged)
              .length,
          isLoading: a.isLoading,
        ),
      ),
    );
    final profilesAsync = ref.watch(liveDeviceProfilesProvider);
    final hasTopAlarm = ref.watch(
      alarmNotificationControllerProvider.select(
        (s) => s.valueOrNull?.topAlarm != null,
      ),
    );

    final isDemo = mode == SessionMode.demo;
    final scrollPadding = EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(context),
    );

    final mapSnapshot = mapAsync.valueOrNull;
    final showInitialShimmer =
        mapAsync.isLoading && mapSnapshot == null && profilesAsync.isLoading;
    final primaryError = mapAsync.error ?? profilesAsync.error;
    final showFatalError =
        mapSnapshot == null && mapAsync.hasError && profilesAsync.hasError;

    return Scaffold(
      appBar: TbAppBar(
        canGoBack: false,
        title: Text(l10n.navHome),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: DesignTokens.spacing4),
            child: Center(
              child: isDemo
                  ? TbStatusBadge.demo(compact: true)
                  : Consumer(
                      builder: (context, badgeRef, _) {
                        final isWsOnline = badgeRef.watch(wsStableLiveProvider);
                        return TbStatusBadge(
                          label: isWsOnline
                              ? l10n.tr('TRỰC TUYẾN', 'LIVE')
                              : l10n.tr('NGOẠI TUYẾN', 'OFFLINE'),
                          icon: isWsOnline
                              ? TbIconKind.livePulse
                              : TbIconKind.offlineNode,
                          tone: isWsOnline
                              ? TbStatusTone.online
                              : TbStatusTone.offline,
                          compact: true,
                        );
                      },
                    ),
            ),
          ),
          const TbAlarmAuthorityIconButton(),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: showInitialShimmer
            ? SingleChildScrollView(
                padding: scrollPadding,
                child: const TbShimmerList(itemCount: 3),
              )
            : showFatalError
            ? TbEmptyState(
                icon: TbIconKind.sensorNode,
                title: l10n.failedToLoad,
                subtitle: primaryError is TbFailure
                    ? primaryError.message
                    : null,
                actionLabel: l10n.retry,
                isError: true,
                onAction: () => _refreshAll(ref),
              )
            : Builder(
                builder: (context) {
                  final nodes = mapSnapshot?.nodes ?? const <SensorMapNode>[];
                  final activeAlarms = alarmSummary.activeCount;
                  final profiles = profilesAsync.valueOrNull?.items ?? const [];
                  final onlineDevices = profiles.isNotEmpty
                      ? profiles.fold<int>(0, (acc, p) => acc + p.activeCount)
                      : nodes.where((n) => n.device.active).length;
                  final offlineDevices = profiles.isNotEmpty
                      ? profiles.fold<int>(0, (acc, p) => acc + p.inactiveCount)
                      : nodes.where((n) => !n.device.active).length;

                  final waterNodes =
                      nodes
                          .where((n) => n.snapshot.waterLevel != null)
                          .toList(growable: false)
                        ..sort((a, b) {
                          final r = _waterSortRank(
                            a,
                          ).compareTo(_waterSortRank(b));
                          if (r != 0) return r;
                          final lvA = a.snapshot.waterLevel?.levelValue ?? 0;
                          final lvB = b.snapshot.waterLevel?.levelValue ?? 0;
                          return lvB.compareTo(lvA);
                        });

                  final batteryNodes =
                      nodes
                          .where((n) => n.snapshot.battery != null)
                          .toList(growable: false)
                        ..sort((a, b) {
                          final pctA = a.snapshot.battery!.percent;
                          final pctB = b.snapshot.battery!.percent;
                          final c = pctA.compareTo(pctB);
                          if (c != 0) return c;
                          return a.device.name.compareTo(b.device.name);
                        });

                  return RefreshIndicator(
                    onRefresh: () => _refreshAll(ref),
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: scrollPadding,
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (hasTopAlarm) ...[
                                  const TbCriticalAlarmBanner(),
                                  const SizedBox(
                                    height: DesignTokens.spacing12,
                                  ),
                                ],
                                if (nodes.isNotEmpty) ...[
                                  const TbSensorMapSection(),
                                  const SizedBox(
                                    height: DesignTokens.spacing16,
                                  ),
                                ],
                                TbStaggeredEntry(
                                  index: 0,
                                  child: _HomeHero(
                                    activeAlarms: activeAlarms,
                                    onlineDevices: onlineDevices,
                                    offlineDevices: offlineDevices,
                                    isLoadingAlarms: alarmSummary.isLoading,
                                    isLoadingDevices: profilesAsync.isLoading,
                                    devicesUnavailable: profilesAsync.hasError,
                                  ),
                                ),
                                const SizedBox(height: DesignTokens.spacing12),
                                TbStaggeredEntry(
                                  index: 1,
                                  child: _HomeKpiStrip(
                                    activeAlarms: activeAlarms,
                                    onlineDevices: onlineDevices,
                                    offlineDevices: offlineDevices,
                                    isLoadingAlarms: alarmSummary.isLoading,
                                    isLoadingDevices: profilesAsync.isLoading,
                                    devicesUnavailable: profilesAsync.hasError,
                                  ),
                                ),
                                const SizedBox(height: DesignTokens.spacing16),
                                TbStaggeredEntry(
                                  index: 2,
                                  child: _LiveWaterLevelSection(
                                    nodes: waterNodes,
                                    isLoading:
                                        mapAsync.isLoading &&
                                        mapSnapshot == null,
                                  ),
                                ),
                                const SizedBox(height: DesignTokens.spacing16),
                                TbStaggeredEntry(
                                  index: 3,
                                  child: _LiveBatterySection(
                                    nodes: batteryNodes,
                                    isLoading:
                                        mapAsync.isLoading &&
                                        mapSnapshot == null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// Overview: hero summary card plus tonal navigation tiles.
class _HomeKpiStrip extends StatelessWidget {
  const _HomeKpiStrip({
    required this.activeAlarms,
    required this.onlineDevices,
    required this.offlineDevices,
    required this.isLoadingAlarms,
    required this.isLoadingDevices,
    required this.devicesUnavailable,
  });

  final int activeAlarms;
  final int onlineDevices;
  final int offlineDevices;
  final bool isLoadingAlarms;
  final bool isLoadingDevices;
  final bool devicesUnavailable;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);
    final totalDevices = onlineDevices + offlineDevices;

    return TbSectionCard(
      title: l10n.tr('Tổng quan', 'Overview'),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _KpiTile(
                tileKey: const Key('home-kpi-alarms'),
                icon: TbIconKind.navAlarms,
                accent: activeAlarms > 0
                    ? statusColors.critical
                    : statusColors.cleared,
                onAccent: activeAlarms > 0
                    ? statusColors.onCritical
                    : statusColors.onCleared,
                container: activeAlarms > 0
                    ? statusColors.criticalContainer
                    : statusColors.clearedContainer,
                onContainer: activeAlarms > 0
                    ? statusColors.onCriticalContainer
                    : statusColors.onClearedContainer,
                label: l10n.activeAlarmsKpi,
                value: '$activeAlarms',
                unit: l10n.isVi
                    ? (activeAlarms > 0 ? 'bật' : 'ổn')
                    : (activeAlarms > 0 ? 'active' : 'clear'),
                semanticLabel: l10n.tr(
                  'Cảnh báo: $activeAlarms đang hoạt động',
                  'Alarms: $activeAlarms active',
                ),
                isLoading: isLoadingAlarms,
                onTap: () => context.go(AppRoutes.alarms),
              ),
            ),
            const SizedBox(width: DesignTokens.spacing12),
            Expanded(
              child: _KpiTile(
                tileKey: const Key('home-kpi-devices'),
                icon: TbIconKind.navDevices,
                accent: onlineDevices > 0
                    ? statusColors.online
                    : statusColors.offline,
                onAccent: onlineDevices > 0
                    ? statusColors.onOnline
                    : statusColors.onOffline,
                container: onlineDevices > 0
                    ? statusColors.onlineContainer
                    : statusColors.offlineContainer,
                onContainer: onlineDevices > 0
                    ? statusColors.onOnlineContainer
                    : statusColors.onOfflineContainer,
                label: l10n.devicesTitle,
                value: devicesUnavailable
                    ? '—'
                    : '$onlineDevices/$totalDevices',
                unit: '',
                semanticLabel: devicesUnavailable
                    ? l10n.tr('Thiết bị không khả dụng', 'Devices unavailable')
                    : l10n.tr(
                        'Thiết bị: $onlineDevices trực tuyến, $offlineDevices ngoại tuyến',
                        'Devices: $onlineDevices online, $offlineDevices offline',
                      ),
                isLoading: isLoadingDevices,
                onTap: () => context.go(AppRoutes.devices),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hero summary: animated alarm count, online devices and an online ratio bar.
class _HomeHero extends StatelessWidget {
  const _HomeHero({
    required this.activeAlarms,
    required this.onlineDevices,
    required this.offlineDevices,
    required this.isLoadingAlarms,
    required this.isLoadingDevices,
    required this.devicesUnavailable,
  });

  final int activeAlarms;
  final int onlineDevices;
  final int offlineDevices;
  final bool isLoadingAlarms;
  final bool isLoadingDevices;
  final bool devicesUnavailable;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final total = onlineDevices + offlineDevices;
    final ratio = total == 0 ? 0.0 : onlineDevices / total;

    return DecoratedBox(
      key: const Key('home-hero'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.primaryContainer,
            Color.lerp(scheme.primaryContainer, scheme.surface, 0.5)!,
          ],
        ),
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: DesignTokens.cardPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _HeroStat(
                    icon: TbIconKind.navAlarms,
                    label: l10n.activeAlarmsKpi,
                    value: activeAlarms,
                    isLoading: isLoadingAlarms,
                    chip: activeAlarms > 0
                        ? TbStatusBadge(
                            label: l10n.tr('HOẠT ĐỘNG', 'ACTIVE'),
                            icon: TbIconKind.navAlarms,
                            tone: TbStatusTone.critical,
                            compact: true,
                          )
                        : TbStatusBadge.cleared(compact: true),
                  ),
                ),
                const SizedBox(width: DesignTokens.spacing12),
                Expanded(
                  child: _HeroStat(
                    icon: TbIconKind.navDevices,
                    label: l10n.onlineLabel,
                    value: onlineDevices,
                    suffix: '/$total',
                    unavailable: devicesUnavailable,
                    isLoading: isLoadingDevices,
                    chip: devicesUnavailable
                        ? const SizedBox.shrink()
                        : TbStatusBadge.online(
                            onlineDevices > 0,
                            compact: true,
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DesignTokens.spacing12),
            Semantics(
              label: l10n.tr(
                '$onlineDevices trên $total thiết bị trực tuyến',
                '$onlineDevices of $total devices online',
              ),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: ratio),
                duration: disableAnimations
                    ? Duration.zero
                    : DesignTokens.motionSlow,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: DesignTokens.borderRadiusRound,
                  child: LinearProgressIndicator(
                    key: const Key('home-hero-progress'),
                    value: value,
                    minHeight: 8,
                    color: statusColors.online,
                    backgroundColor: scheme.onPrimaryContainer.withValues(
                      alpha: 0.14,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.isLoading,
    required this.chip,
    this.suffix = '',
    this.unavailable = false,
  });

  final TbIconKind icon;
  final String label;
  final int value;
  final String suffix;
  final bool unavailable;
  final bool isLoading;
  final Widget chip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final chipLabel = chip is TbStatusBadge
        ? (chip as TbStatusBadge).label
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            TbIcon(
              icon,
              size: DesignTokens.iconSmall,
              color: scheme.onPrimaryContainer,
            ),
            const SizedBox(width: DesignTokens.spacing8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelLarge?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: DesignTokens.spacing4),
        if (isLoading)
          const TbShimmer(width: 64, height: 36)
        else if (unavailable)
          Text(
            '—',
            style: textTheme.headlineMedium?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          )
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TbAnimatedNumber(
              value: value,
              suffix: suffix,
              style: textTheme.headlineMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(height: DesignTokens.spacing8),
        Align(
          alignment: Alignment.centerLeft,
          child: AnimatedSwitcher(
            duration: disableAnimations
                ? Duration.zero
                : DesignTokens.motionMedium,
            child: KeyedSubtree(key: ValueKey<String>(chipLabel), child: chip),
          ),
        ),
      ],
    );
  }
}

/// Square tonal icon tile (44dp) tied to a category or status.
class _TonalIconTile extends StatelessWidget {
  const _TonalIconTile({
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final TbIconKind icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DesignTokens.radiusLarge),
      ),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: TbIcon(icon, size: DesignTokens.iconMedium, color: foreground),
        ),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.tileKey,
    required this.icon,
    required this.accent,
    required this.onAccent,
    required this.container,
    required this.onContainer,
    required this.label,
    required this.value,
    required this.unit,
    required this.semanticLabel,
    required this.isLoading,
    required this.onTap,
  });

  final Key tileKey;
  final TbIconKind icon;
  final Color accent;
  final Color onAccent;
  final Color container;
  final Color onContainer;
  final String label;
  final String value;
  final String unit;
  final String semanticLabel;
  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: container,
        borderRadius: DesignTokens.borderRadiusLarge,
        clipBehavior: Clip.antiAlias,
        child: TbPressScale(
          key: tileKey,
          onTap: onTap,
          borderRadius: DesignTokens.borderRadiusLarge,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.all(DesignTokens.spacing12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _TonalIconTile(
                        icon: icon,
                        background: accent,
                        foreground: onAccent,
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            color: onContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spacing8),
                  if (isLoading)
                    const TbShimmer(width: 64, height: 36)
                  else
                    TbMetricPill(
                      icon: icon,
                      value: value,
                      unit: unit,
                      accentColor: accent,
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

/// Shared compact pager for Home telemetry lists (10 items per page).
class _HomeTelemetryPager extends StatelessWidget {
  const _HomeTelemetryPager({
    super.key,
    required this.page,
    required this.totalPages,
    required this.onPageChanged,
  });

  final int page;
  final int totalPages;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: DesignTokens.spacing8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            key: Key('${(key as ValueKey<String>?)?.value ?? 'pager'}-prev'),
            tooltip: l10n.tr('Trang trước', 'Previous page'),
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.chevron_left),
            onPressed: page > 0 ? () => onPageChanged(page - 1) : null,
          ),
          Text(
            l10n.tr(
              'Trang ${page + 1} / $totalPages',
              'Page ${page + 1} / $totalPages',
            ),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          IconButton(
            key: Key('${(key as ValueKey<String>?)?.value ?? 'pager'}-next'),
            tooltip: l10n.tr('Trang sau', 'Next page'),
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.chevron_right),
            onPressed: page + 1 < totalPages
                ? () => onPageChanged(page + 1)
                : null,
          ),
        ],
      ),
    );
  }
}

/// Live fleet water-level telemetry across water/flood sensors (10 items/page).
class _LiveWaterLevelSection extends StatefulWidget {
  const _LiveWaterLevelSection({required this.nodes, required this.isLoading});

  final List<SensorMapNode> nodes;
  final bool isLoading;

  @override
  State<_LiveWaterLevelSection> createState() => _LiveWaterLevelSectionState();
}

class _LiveWaterLevelSectionState extends State<_LiveWaterLevelSection> {
  static const int _pageSize = 10;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final nodes = widget.nodes;
    final totalPages = nodes.isEmpty ? 1 : (nodes.length / _pageSize).ceil();
    final safePage = _page.clamp(0, totalPages - 1);
    final pageNodes = nodes
        .skip(safePage * _pageSize)
        .take(_pageSize)
        .toList(growable: false);
    final alertCount = nodes
        .where(
          (n) =>
              n.status == SensorNodeStatus.alarm ||
              n.status == SensorNodeStatus.watch,
        )
        .length;

    return TbSectionCard(
      key: const Key('home-live-water-level-section'),
      title: l10n.tr('Mực nước cảm biến', 'Sensor Water Levels'),
      trailing: nodes.isEmpty
          ? null
          : TbMetricPill(
              icon: TbIconKind.waterSensor,
              value: alertCount > 0
                  ? '$alertCount/${nodes.length}'
                  : '${nodes.length}',
              accentColor: alertCount > 0
                  ? statusColors.warning
                  : scheme.primary,
            ),
      child: widget.isLoading
          ? const TbShimmerList(itemCount: 2)
          : nodes.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(
                vertical: DesignTokens.spacing8,
              ),
              child: Text(
                l10n.tr('Chưa có cảm biến mực nước', 'No water level sensors'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          : Column(
              children: [
                for (final node in pageNodes)
                  _LiveWaterSensorRow(
                    key: Key('home-water-row-${node.device.id}'),
                    node: node,
                    onTap: () => context.push(
                      AppRoutes.deviceDetailsPath(node.device.id),
                    ),
                  ),
                if (totalPages > 1)
                  _HomeTelemetryPager(
                    key: const ValueKey<String>('home-water-pager'),
                    page: safePage,
                    totalPages: totalPages,
                    onPageChanged: (p) => setState(() => _page = p),
                  ),
              ],
            ),
    );
  }
}

class _LiveWaterSensorRow extends StatelessWidget {
  const _LiveWaterSensorRow({
    super.key,
    required this.node,
    required this.onTap,
  });

  final SensorMapNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);
    final water = node.snapshot.waterLevel!;
    final regionLabel = node.regionInfo.shortLabel(isVi: l10n.isVi);

    final (Color tileBg, Color tileFg, Color accent) = switch (node.status) {
      SensorNodeStatus.alarm => (
        statusColors.criticalContainer,
        statusColors.onCriticalContainer,
        statusColors.critical,
      ),
      SensorNodeStatus.watch => (
        statusColors.warningContainer,
        statusColors.onWarningContainer,
        statusColors.warning,
      ),
      SensorNodeStatus.offline => (
        statusColors.offlineContainer,
        statusColors.onOfflineContainer,
        statusColors.offline,
      ),
      SensorNodeStatus.active => (
        statusColors.onlineContainer,
        statusColors.onOnlineContainer,
        statusColors.online,
      ),
    };

    return TbListRow(
      leading: _TonalIconTile(
        icon: TbIconKind.waterSensor,
        background: tileBg,
        foreground: tileFg,
      ),
      title: node.device.name,
      meta: '$regionLabel · ${node.localizedStatus(isVi: l10n.isVi)}',
      trailing: TbMetricPill(
        icon: TbIconKind.waterSensor,
        value: water.formattedLevel,
        accentColor: accent,
      ),
      onTap: onTap,
    );
  }
}

/// Live fleet battery percentage telemetry across sensors (10 items/page, lowest % first).
class _LiveBatterySection extends StatefulWidget {
  const _LiveBatterySection({required this.nodes, required this.isLoading});

  final List<SensorMapNode> nodes;
  final bool isLoading;

  @override
  State<_LiveBatterySection> createState() => _LiveBatterySectionState();
}

class _LiveBatterySectionState extends State<_LiveBatterySection> {
  static const int _pageSize = 10;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final nodes = widget.nodes;
    final totalPages = nodes.isEmpty ? 1 : (nodes.length / _pageSize).ceil();
    final safePage = _page.clamp(0, totalPages - 1);
    final pageNodes = nodes
        .skip(safePage * _pageSize)
        .take(_pageSize)
        .toList(growable: false);
    final avgPct = nodes.isEmpty
        ? 0
        : (nodes.fold<double>(
                    0,
                    (sum, n) => sum + n.snapshot.battery!.percent,
                  ) /
                  nodes.length)
              .round();
    final lowCount = nodes
        .where((n) => n.snapshot.battery!.percent <= 30)
        .length;

    return TbSectionCard(
      key: const Key('home-live-battery-section'),
      title: l10n.tr('Pin cảm biến', 'Sensor Battery'),
      trailing: nodes.isEmpty
          ? null
          : TbMetricPill(
              icon: TbIconKind.battery,
              value: '$avgPct%',
              accentColor: lowCount > 0 ? statusColors.warning : scheme.primary,
            ),
      child: widget.isLoading
          ? const TbShimmerList(itemCount: 2)
          : nodes.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(
                vertical: DesignTokens.spacing8,
              ),
              child: Text(
                l10n.tr(
                  'Chưa có dữ liệu pin cảm biến',
                  'No sensor battery data',
                ),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          : Column(
              children: [
                for (final node in pageNodes)
                  _LiveBatterySensorRow(
                    key: Key('home-battery-row-${node.device.id}'),
                    node: node,
                    onTap: () => context.push(
                      AppRoutes.deviceDetailsPath(node.device.id),
                    ),
                  ),
                if (totalPages > 1)
                  _HomeTelemetryPager(
                    key: const ValueKey<String>('home-battery-pager'),
                    page: safePage,
                    totalPages: totalPages,
                    onPageChanged: (p) => setState(() => _page = p),
                  ),
              ],
            ),
    );
  }
}

class _LiveBatterySensorRow extends StatelessWidget {
  const _LiveBatterySensorRow({
    super.key,
    required this.node,
    required this.onTap,
  });

  final SensorMapNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusColors = TbStatusColors.of(context);
    final battery = node.snapshot.battery!;
    final regionLabel = node.regionInfo.shortLabel(isVi: l10n.isVi);

    final (Color tileBg, Color tileFg, Color accent) = !node.device.active
        ? (
            statusColors.offlineContainer,
            statusColors.onOfflineContainer,
            statusColors.offline,
          )
        : switch (battery.tone) {
            SensorReadingTone.critical => (
              statusColors.criticalContainer,
              statusColors.onCriticalContainer,
              statusColors.critical,
            ),
            SensorReadingTone.watch => (
              statusColors.warningContainer,
              statusColors.onWarningContainer,
              statusColors.warning,
            ),
            SensorReadingTone.normal => (
              statusColors.onlineContainer,
              statusColors.onOnlineContainer,
              statusColors.online,
            ),
            SensorReadingTone.offline => (
              statusColors.offlineContainer,
              statusColors.onOfflineContainer,
              statusColors.offline,
            ),
          };

    return TbListRow(
      leading: _TonalIconTile(
        icon: TbIconKind.battery,
        background: tileBg,
        foreground: tileFg,
      ),
      title: node.device.name,
      meta: '$regionLabel · ${node.localizedStatus(isVi: l10n.isVi)}',
      trailing: TbMetricPill(
        icon: TbIconKind.battery,
        value: battery.formattedPercent,
        accentColor: accent,
      ),
      onTap: onTap,
    );
  }
}
