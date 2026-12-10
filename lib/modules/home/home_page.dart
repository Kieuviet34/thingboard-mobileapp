import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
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

bool _isMetadataMetricKey(String rawKey) {
  final k = rawKey.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
  return k.startsWith('fw') ||
      k.startsWith('sw') ||
      k.startsWith('currentfw') ||
      k.startsWith('currentsw') ||
      k.contains('firmware') ||
      k == 'latitude' ||
      k == 'longitude' ||
      k == 'lat' ||
      k == 'lon' ||
      k == 'lng';
}

/// Minimal-text Material 3 IoT command center for Shell Branch 0 (`/home`).
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  Future<void> _refreshAll(WidgetRef ref) async {
    ref.read(alarmMutationOverlayProvider.notifier).clearAll();
    ref.invalidate(homeDashboardProvider);
    ref.invalidate(userDashboardsInfoProvider);
    ref.invalidate(alarmsListProvider(const TbAlarmFilter()));
    ref.invalidate(deviceProfilesListProvider);
    ref.invalidate(deviceProfileCountsProvider);
    ref.invalidate(sensorMapControllerProvider);
    ref.invalidate(alarmNotificationControllerProvider);
    await ref.read(dashboardsListProvider(null).notifier).refresh();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
    final isWsOnline = ref.watch(wsStableLiveProvider);
    final dashboardsAsync = ref.watch(dashboardsListProvider(null));
    final homeInfo = ref.watch(homeDashboardProvider).valueOrNull;
    final userDashInfo = ref.watch(userDashboardsInfoProvider).valueOrNull;
    final alarmsAsync = ref.watch(alarmsListProvider(const TbAlarmFilter()));
    final profilesAsync = ref.watch(liveDeviceProfilesProvider);
    final hasTopAlarm = ref.watch(
      alarmNotificationControllerProvider.select(
        (s) => s.valueOrNull?.topAlarm != null,
      ),
    );
    final hasMapNodes = ref.watch(
      sensorMapControllerProvider.select(
        (s) => s.valueOrNull?.nodes.isNotEmpty ?? false,
      ),
    );

    final isDemo = mode == SessionMode.demo;
    final scrollPadding = EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(context),
    );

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
                  : TbStatusBadge(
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
                    ),
            ),
          ),
          const TbAlarmAuthorityIconButton(),
          IconButton(
            tooltip: l10n.allDashboards,
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const TbIcon(TbIconKind.dashboardTile),
            onPressed: () => context.push(AppRoutes.dashboards),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: dashboardsAsync.when(
          loading: () => SingleChildScrollView(
            padding: scrollPadding,
            child: const TbShimmerList(itemCount: 3),
          ),
          error: (error, _) => TbEmptyState(
            icon: TbIconKind.dashboardTile,
            title: l10n.failedToLoad,
            subtitle: error is TbFailure ? error.message : null,
            actionLabel: l10n.retry,
            isError: true,
            onAction: () => _refreshAll(ref),
          ),
          data: (paged) {
            final dashboards = paged.items;
            final alarms = alarmsAsync.valueOrNull?.items ?? const [];
            final activeAlarms = alarms
                .where((a) => !a.cleared && !a.acknowledged)
                .length;
            final profiles = profilesAsync.valueOrNull?.items ?? const [];
            final onlineDevices = profiles.fold<int>(
              0,
              (acc, p) => acc + p.activeCount,
            );
            final offlineDevices = profiles.fold<int>(
              0,
              (acc, p) => acc + p.inactiveCount,
            );

            final spotlightId = homeInfo?.dashboardId;
            final spotlight = spotlightId != null
                ? dashboards.where((d) => d.id == spotlightId).firstOrNull ??
                      dashboards.firstOrNull
                : dashboards.firstOrNull;

            final recentOrder = <String, int>{
              for (var i = 0; i < (userDashInfo?.last.length ?? 0); i++)
                userDashInfo!.last[i].id: i,
            };
            final otherDashboards =
                dashboards
                    .where((d) => d.id != spotlight?.id)
                    .toList(growable: false)
                  ..sort((a, b) {
                    if (a.isStarred != b.isStarred) {
                      return a.isStarred ? -1 : 1;
                    }
                    final rankA = recentOrder[a.id] ?? 9999;
                    final rankB = recentOrder[b.id] ?? 9999;
                    return rankA.compareTo(rankB);
                  });

            return RefreshIndicator(
              onRefresh: () => _refreshAll(ref),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: scrollPadding,
                    sliver: SliverToBoxAdapter(
                      // Eager column: dashboard lists are small (one page).
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (hasTopAlarm) ...[
                            const TbCriticalAlarmBanner(),
                            const SizedBox(height: DesignTokens.spacing12),
                          ],
                          if (hasMapNodes) ...[
                            const TbSensorMapSection(),
                            const SizedBox(height: DesignTokens.spacing16),
                          ],
                          TbStaggeredEntry(
                            index: 0,
                            child: _HomeHero(
                              activeAlarms: activeAlarms,
                              onlineDevices: onlineDevices,
                              offlineDevices: offlineDevices,
                              isLoadingAlarms: alarmsAsync.isLoading,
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
                              isLoadingAlarms: alarmsAsync.isLoading,
                              isLoadingDevices: profilesAsync.isLoading,
                              devicesUnavailable: profilesAsync.hasError,
                            ),
                          ),
                          const SizedBox(height: DesignTokens.spacing16),
                          if (dashboards.isEmpty)
                            TbEmptyState(
                              icon: TbIconKind.dashboardTile,
                              title: l10n.noDashboards,
                              actionLabel: l10n.refresh,
                              onAction: () => _refreshAll(ref),
                            )
                          else ...[
                            if (spotlight != null) ...[
                              TbStaggeredEntry(
                                index: 2,
                                child: TbSectionCard(
                                  title: l10n.homeDashboard,
                                  trailing: TextButton(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(
                                        DesignTokens.minTouchTarget,
                                        DesignTokens.minTouchTarget,
                                      ),
                                    ),
                                    onPressed: () =>
                                        context.push(AppRoutes.dashboards),
                                    child: Text(l10n.seeAll),
                                  ),
                                  child: _HomeSpotlight(
                                    dashboard: spotlight,
                                    onOpen: () => context.push(
                                      AppRoutes.dashboardDetailsPath(
                                        spotlight.id,
                                      ),
                                    ),
                                    onToggleStar: () => ref
                                        .read(
                                          dashboardsListProvider(null).notifier,
                                        )
                                        .toggleStar(spotlight.id),
                                  ),
                                ),
                              ),
                              const SizedBox(height: DesignTokens.spacing16),
                            ],
                            if (otherDashboards.isNotEmpty)
                              TbSectionCard(
                                title: l10n.starredAndRecent,
                                child: Column(
                                  children: [
                                    for (
                                      var i = 0;
                                      i < otherDashboards.length;
                                      i++
                                    )
                                      TbStaggeredEntry(
                                        index: 3 + i,
                                        child: _DashboardRow(
                                          dashboard: otherDashboards[i],
                                          onOpen: () => context.push(
                                            AppRoutes.dashboardDetailsPath(
                                              otherDashboards[i].id,
                                            ),
                                          ),
                                          onToggleStar: () => ref
                                              .read(
                                                dashboardsListProvider(
                                                  null,
                                                ).notifier,
                                              )
                                              .toggleStar(
                                                otherDashboards[i].id,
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
    super.key,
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

/// Home dashboard summary inside a [TbSectionCard]: title, star and metric pills.
class _HomeSpotlight extends StatelessWidget {
  const _HomeSpotlight({
    required this.dashboard,
    required this.onOpen,
    required this.onToggleStar,
  });

  final TbDashboardInfo dashboard;
  final VoidCallback onOpen;
  final VoidCallback onToggleStar;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final filtered = dashboard.metrics.entries
        .where((e) => !_isMetadataMetricKey(e.key))
        .take(4)
        .toList(growable: false);
    final metrics = filtered.isNotEmpty
        ? filtered
        : dashboard.metrics.entries.take(4).toList(growable: false);

    return Semantics(
      button: true,
      label: l10n.tr(
        'Bảng điều khiển chính ${dashboard.title}',
        'Home dashboard ${dashboard.title}',
      ),
      child: TbPressScale(
        onTap: onOpen,
        borderRadius: DesignTokens.borderRadiusLarge,
        child: ColoredBox(
          key: Key('home-spotlight-${dashboard.id}'),
          color: Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'dashboard-${dashboard.id}',
                    child: _TonalIconTile(
                      key: Key('home-spotlight-tile-${dashboard.id}'),
                      icon: TbIconKind.dashboardTile,
                      background: scheme.primaryContainer,
                      foreground: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Text(
                      dashboard.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _StarButton(
                    buttonKey: Key('home-spotlight-star-${dashboard.id}'),
                    starred: dashboard.isStarred,
                    onPressed: onToggleStar,
                  ),
                ],
              ),
              if (metrics.isNotEmpty) ...[
                const SizedBox(height: DesignTokens.spacing8),
                Wrap(
                  spacing: DesignTokens.spacing8,
                  runSpacing: DesignTokens.spacing8,
                  children: [
                    for (final entry in metrics)
                      TbMetricPill(
                        icon: TbIcons.kindForTelemetryKey(entry.key),
                        label: entry.key,
                        value: entry.value,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardRow extends StatelessWidget {
  const _DashboardRow({
    required this.dashboard,
    required this.onOpen,
    required this.onToggleStar,
  });

  final TbDashboardInfo dashboard;
  final VoidCallback onOpen;
  final VoidCallback onToggleStar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final firstMetric =
        dashboard.metrics.entries
            .where((e) => !_isMetadataMetricKey(e.key))
            .firstOrNull ??
        dashboard.metrics.entries.firstOrNull;

    return TbListRow(
      key: Key('home-card-${dashboard.id}'),
      leading: _TonalIconTile(
        key: Key('home-tile-${dashboard.id}'),
        icon: TbIconKind.dashboardTile,
        background: dashboard.isStarred
            ? scheme.tertiaryContainer
            : scheme.secondaryContainer,
        foreground: dashboard.isStarred
            ? scheme.onTertiaryContainer
            : scheme.onSecondaryContainer,
      ),
      title: dashboard.title,
      meta: firstMetric == null
          ? null
          : '${firstMetric.key} ${firstMetric.value}',
      trailing: _StarButton(
        buttonKey: Key('home-star-${dashboard.id}'),
        starred: dashboard.isStarred,
        onPressed: onToggleStar,
      ),
      onTap: onOpen,
    );
  }
}

class _StarButton extends StatelessWidget {
  const _StarButton({
    required this.buttonKey,
    required this.starred,
    required this.onPressed,
  });

  final Key buttonKey;
  final bool starred;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: buttonKey,
      tooltip: starred
          ? l10n.tr('Bỏ gắn sao', 'Unstar')
          : l10n.tr('Gắn sao', 'Star'),
      padding: DesignTokens.paddingZero,
      constraints: const BoxConstraints(
        minWidth: DesignTokens.minTouchTarget,
        minHeight: DesignTokens.minTouchTarget,
      ),
      icon: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : DesignTokens.motionMedium,
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: Icon(
          starred ? Icons.star_rounded : Icons.star_outline_rounded,
          key: ValueKey<bool>(starred),
          color: starred ? scheme.tertiary : scheme.onSurfaceVariant,
        ),
      ),
      onPressed: onPressed,
    );
  }
}
