import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';

/// Material 3 Device Profiles hub with synced "All devices" summary tile,
/// regional quick-filter chips, and adaptive 2-column profile cards using custom [TbIcon] glyphs.
class DevicesMainPage extends ConsumerWidget {
  const DevicesMainPage({super.key});

  void _openDeviceList(
    BuildContext context, {
    String? profileId,
    String? title,
    bool? active,
    bool search = false,
    String? region,
  }) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final params = <String, String>{
      if (profileId != null && profileId.isNotEmpty) 'profileId': profileId,
      if (title != null && title.isNotEmpty) 'title': title,
      if (active != null) 'active': active.toString(),
      if (search) 'search': 'true',
      if (region != null && region.isNotEmpty) 'region': region,
    };
    final uri = Uri(
      path: AppRoutes.deviceList,
      queryParameters: params.isEmpty ? null : params,
    );
    router.push(uri.toString());
  }

  List<({DeviceRegionInfo region, int count})> _buildRegionSummaries(
    List<SensorMapNode> nodes, {
    required bool isVi,
  }) {
    if (nodes.isEmpty) return const [];
    final counts = <String, ({DeviceRegionInfo region, int count})>{};
    for (final node in nodes) {
      final r = node.regionInfo;
      final prev = counts[r.key];
      counts[r.key] = (region: r, count: (prev?.count ?? 0) + 1);
    }
    return counts.values.toList(growable: false)..sort((a, b) {
      final rank = a.region.sortRank.compareTo(b.region.sortRank);
      if (rank != 0) return rank;
      return a.region
          .shortLabel(isVi: isVi)
          .compareTo(b.region.shortLabel(isVi: isVi));
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profilesAsync = ref.watch(liveDeviceProfilesProvider);
    final canAccessDebugDashboards = ref.watch(
      canAccessAdminDebugDashboardsProvider,
    );
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final crossAxisCount = width >= DesignTokens.mediumMaxWidth
        ? 4
        : width >= DesignTokens.compactMaxWidth
        ? 3
        : 2;
    final cardExtent = 188.0 + ((textScale - 1.0).clamp(0.0, 1.5) * 84.0);
    final bottomPadding = DesignTokens.bottomScrollPadding(context);

    return Scaffold(
      appBar: TbAppBar(
        canGoBack: false,
        title: Text(l10n.devicesTitle),
        actions: [
          if (canAccessDebugDashboards)
            IconButton(
              key: const Key('devices-admin-debug-dashboards-button'),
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
          IconButton(
            key: const Key('devices-main-search-button'),
            tooltip: l10n.searchDevices,
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.search),
            onPressed: () => _openDeviceList(context, search: true),
          ),
          IconButton(
            key: const Key('devices-main-qr-button'),
            tooltip: l10n.isVi
                ? 'Quét QR nhập thiết bị'
                : 'Scan QR to import device',
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: const TbIcon(TbIconKind.qrFrame),
            onPressed: () => GoRouter.maybeOf(context)?.push(AppRoutes.qrScan),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: profilesAsync.when(
          loading: () => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              bottomPadding,
            ),
            child: const TbShimmerList(itemCount: 4),
          ),
          error: (err, _) {
            final is403 =
                err is TbFailure && err.type == TbFailureType.permissionDenied;
            return TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: is403
                  ? l10n.accessRestricted
                  : (l10n.isVi
                        ? 'Không tải được thiết bị'
                        : 'Failed to load devices'),
              subtitle: is403
                  ? (l10n.isVi
                        ? 'Bạn không có quyền xem thiết bị.'
                        : 'You do not have permission to view devices.')
                  : (err is TbFailure ? err.message : err.toString()),
              isError: true,
              actionLabel: is403 ? null : l10n.retry,
              onAction: is403
                  ? null
                  : () =>
                        ref.read(deviceProfilesListProvider.notifier).refresh(),
            );
          },
          data: (paged) {
            if (paged.items.isEmpty) {
              return TbEmptyState(
                icon: TbIconKind.navDevices,
                title: l10n.isVi
                    ? 'Không có cấu hình thiết bị'
                    : 'No device profiles',
                subtitle: l10n.isVi
                    ? 'Thêm hoặc nhận thiết bị để bắt đầu'
                    : 'Claim or add a device to get started',
                actionLabel: l10n.refresh,
                onAction: () =>
                    ref.read(deviceProfilesListProvider.notifier).refresh(),
              );
            }

            final mapNodes =
                ref.watch(sensorMapControllerProvider).valueOrNull?.nodes ??
                const <SensorMapNode>[];
            final regionSummaries = _buildRegionSummaries(
              mapNodes,
              isVi: l10n.isVi,
            );

            final activeTotal = paged.items.fold<int>(
              0,
              (sum, p) => sum + p.activeCount,
            );
            final inactiveTotal = paged.items.fold<int>(
              0,
              (sum, p) => sum + p.inactiveCount,
            );

            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(sensorMapControllerProvider);
                await ref.read(deviceProfilesListProvider.notifier).refresh();
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      DesignTokens.spacing16,
                      DesignTokens.spacing16,
                      DesignTokens.spacing16,
                      DesignTokens.spacing12,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _QuickSearchEntryBar(
                            onTap: () => _openDeviceList(context, search: true),
                          ),
                          const SizedBox(height: DesignTokens.spacing12),
                          _AllDevicesSummaryTile(
                            activeCount: activeTotal,
                            inactiveCount: inactiveTotal,
                            onOpenAll: () => _openDeviceList(context),
                            onOpenOnline: () =>
                                _openDeviceList(context, active: true),
                            onOpenOffline: () =>
                                _openDeviceList(context, active: false),
                          ),
                          if (regionSummaries.isNotEmpty) ...[
                            const SizedBox(height: DesignTokens.spacing12),
                            SingleChildScrollView(
                              key: const Key('devices-main-regions-strip'),
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                spacing: DesignTokens.spacing8,
                                children: [
                                  for (final item in regionSummaries)
                                    ActionChip(
                                      key: Key(
                                        'devices-main-region-chip-${item.region.key}',
                                      ),
                                      avatar: const Icon(
                                        Icons.place_outlined,
                                        size: DesignTokens.iconXs,
                                      ),
                                      label: Text(
                                        '${item.region.shortLabel(isVi: l10n.isVi)} (${item.count})',
                                      ),
                                      onPressed: () => _openDeviceList(
                                        context,
                                        region: item.region.key,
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
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      DesignTokens.spacing16,
                      0,
                      DesignTokens.spacing16,
                      bottomPadding,
                    ),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: DesignTokens.spacing12,
                        crossAxisSpacing: DesignTokens.spacing12,
                        mainAxisExtent: cardExtent,
                      ),
                      itemCount: paged.items.length,
                      itemBuilder: (context, index) {
                        final profile = paged.items[index];
                        return TbStaggeredEntry(
                          index: index,
                          child: _DeviceProfileCard(
                            profile: profile,
                            index: index,
                            onTap: () => _openDeviceList(
                              context,
                              profileId: profile.id,
                              title: profile.name,
                            ),
                          ),
                        );
                      },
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

class _QuickSearchEntryBar extends StatelessWidget {
  const _QuickSearchEntryBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hint = l10n.tr(
      'Tìm thiết bị theo tên, nhãn, loại...',
      'Search devices by name, label, type...',
    );

    return Semantics(
      button: true,
      label: l10n.searchDevices,
      child: Material(
        key: const Key('devices-main-quick-search'),
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusRound,
          side: BorderSide(color: scheme.outlineVariant),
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
                horizontal: DesignTokens.spacing16,
                vertical: DesignTokens.spacing12,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.search,
                    size: DesignTokens.iconSmall,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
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

/// One style for every online/offline count on the devices pages.
TextStyle _statusCountStyle(BuildContext context, Color fg) =>
    (Theme.of(context).textTheme.labelLarge ?? TbTextStyles.labelMedium)
        .copyWith(color: fg, fontWeight: FontWeight.w700);

class _AllDevicesSummaryTile extends StatelessWidget {
  const _AllDevicesSummaryTile({
    required this.activeCount,
    required this.inactiveCount,
    required this.onOpenAll,
    required this.onOpenOnline,
    required this.onOpenOffline,
  });

  final int activeCount;
  final int inactiveCount;
  final VoidCallback onOpenAll;
  final VoidCallback onOpenOnline;
  final VoidCallback onOpenOffline;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColors = TbStatusColors.of(context);
    final total = activeCount + inactiveCount;
    final percent = total == 0 ? 0 : (activeCount * 100 / total).round();
    final onCard = scheme.onPrimaryContainer;

    return KeyedSubtree(
      key: const Key('all-devices-summary-card'),
      child: Material(
        color: scheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusXl,
        ),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
            ),
          ),
          child: TbPressScale(
            onTap: onOpenAll,
            borderRadius: DesignTokens.borderRadiusXl,
            child: Padding(
              padding: DesignTokens.cardPadding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        key: const Key('all-devices-tile'),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: DesignTokens.borderRadiusLarge,
                        ),
                        alignment: Alignment.center,
                        child: TbIcon(
                          TbIconKind.navDevices,
                          size: DesignTokens.iconMedium,
                          color: scheme.onPrimary,
                        ),
                      ),
                      const SizedBox(width: DesignTokens.spacing12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.allDevices,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: onCard,
                              ),
                            ),
                            TbAnimatedNumber(
                              key: const Key('all-devices-total-number'),
                              value: total,
                              suffix: l10n.isVi ? ' tổng' : ' total',
                              style:
                                  (textTheme.headlineSmall ??
                                          TbTextStyles.titleMedium)
                                      .copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: onCard,
                                      ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: onCard),
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spacing16),
                  Row(
                    children: [
                      Expanded(
                        child: _OnlineRatioBar(
                          key: const Key('all-devices-ratio-bar'),
                          active: activeCount,
                          total: total,
                          height: 10,
                        ),
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      TbAnimatedNumber(
                        key: const Key('all-devices-percent'),
                        value: percent,
                        suffix: '%',
                        style: TbTextStyles.tabular(
                          textTheme.labelLarge ?? TbTextStyles.labelMedium,
                        ).copyWith(fontWeight: FontWeight.w700, color: onCard),
                      ),
                    ],
                  ),
                  const SizedBox(height: DesignTokens.spacing12),
                  Wrap(
                    spacing: DesignTokens.spacing8,
                    runSpacing: DesignTokens.spacing8,
                    children: [
                      _CountFilterButton(
                        key: const Key('all-devices-online-pill'),
                        icon: TbIconKind.livePulse,
                        value: activeCount,
                        word: l10n.onlineLabel,
                        bg: statusColors.onlineContainer,
                        fg: statusColors.onOnlineContainer,
                        accent: statusColors.online,
                        onTap: onOpenOnline,
                      ),
                      _CountFilterButton(
                        key: const Key('all-devices-offline-pill'),
                        icon: TbIconKind.offlineNode,
                        value: inactiveCount,
                        word: l10n.offlineLabel,
                        bg: statusColors.offlineContainer,
                        fg: statusColors.onOfflineContainer,
                        accent: statusColors.offline,
                        onTap: onOpenOffline,
                      ),
                    ],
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

/// Online share of a device group: online color over an offline-tinted track.
class _OnlineRatioBar extends StatelessWidget {
  const _OnlineRatioBar({
    super.key,
    required this.active,
    required this.total,
    this.height = 6,
  });

  final int active;
  final int total;
  final double height;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final ratio = total <= 0 ? 0.0 : (active / total).clamp(0.0, 1.0);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : DesignTokens.motionSlow;

    return Semantics(
      label: l10n.tr(
        '$active trên $total trực tuyến',
        '$active of $total online',
      ),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: DesignTokens.borderRadiusRound,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: total <= 0
                    ? scheme.surfaceContainerHighest
                    : statusColors.offlineContainer,
              ),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: ratio),
                duration: duration,
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: value,
                  child: ColoredBox(color: statusColors.online),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountFilterButton extends StatelessWidget {
  const _CountFilterButton({
    super.key,
    required this.icon,
    required this.value,
    required this.word,
    required this.bg,
    required this.fg,
    required this.accent,
    required this.onTap,
  });

  final TbIconKind icon;
  final int value;
  final String word;
  final Color bg;
  final Color fg;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$value $word',
      child: Material(
        color: bg,
        borderRadius: DesignTokens.borderRadiusRound,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing12,
                vertical: DesignTokens.spacing8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TbIcon(icon, size: DesignTokens.iconSmall, color: accent),
                  const SizedBox(width: DesignTokens.spacing8),
                  Flexible(
                    child: TbAnimatedNumber(
                      value: value,
                      suffix: ' $word',
                      style: _statusCountStyle(context, fg),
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

class _DeviceProfileCard extends StatelessWidget {
  const _DeviceProfileCard({
    required this.profile,
    required this.index,
    required this.onTap,
  });

  final TbDeviceProfileSummary profile;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColors = TbStatusColors.of(context);
    final kind = TbIcons.kindForDeviceType(profile.name);
    final (tileBg, tileFg) = switch (index % 3) {
      0 => (scheme.primaryContainer, scheme.onPrimaryContainer),
      1 => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    final total = profile.activeCount + profile.inactiveCount;

    return Material(
      key: Key('device-profile-card-${profile.id}'),
      color: Color.alphaBlend(
        tileBg.withValues(alpha: 0.28),
        scheme.surfaceContainerLow,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: DesignTokens.borderRadiusLarge,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: TbPressScale(
        onTap: onTap,
        child: Padding(
          padding: DesignTokens.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    key: Key('device-profile-tile-${profile.id}'),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: tileBg,
                      borderRadius: DesignTokens.borderRadiusLarge,
                    ),
                    alignment: Alignment.center,
                    child: TbIcon(
                      kind,
                      size: DesignTokens.iconMedium,
                      color: tileFg,
                    ),
                  ),
                  const Spacer(),
                  TbAnimatedNumber(
                    value: total,
                    style: (textTheme.titleLarge ?? TbTextStyles.titleMedium)
                        .copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                  ),
                ],
              ),
              Text(
                profile.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              // Keep both counts on one line (a wrap adds a row that overflows
              // the fixed-height tile at narrow widths); scale down only if needed.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: DesignTokens.spacing8,
                  runSpacing: DesignTokens.spacing4,
                  children: [
                    _MiniStatusCount(
                      icon: TbIconKind.livePulse,
                      count: profile.activeCount,
                      color: statusColors.online,
                      bg: statusColors.onlineContainer,
                      fg: statusColors.onOnlineContainer,
                      semanticPrefix: l10n.onlineLabel.toLowerCase(),
                    ),
                    _MiniStatusCount(
                      icon: TbIconKind.offlineNode,
                      count: profile.inactiveCount,
                      color: statusColors.offline,
                      bg: statusColors.offlineContainer,
                      fg: statusColors.onOfflineContainer,
                      semanticPrefix: l10n.offlineLabel.toLowerCase(),
                    ),
                  ],
                ),
              ),
              _OnlineRatioBar(
                key: Key('device-profile-ratio-${profile.id}'),
                active: profile.activeCount,
                total: total,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStatusCount extends StatelessWidget {
  const _MiniStatusCount({
    required this.icon,
    required this.count,
    required this.color,
    required this.bg,
    required this.fg,
    required this.semanticPrefix,
  });

  final TbIconKind icon;
  final int count;
  final Color color;
  final Color bg;
  final Color fg;
  final String semanticPrefix;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$count $semanticPrefix',
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.spacing8,
          vertical: DesignTokens.spacing4,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: DesignTokens.borderRadiusRound,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TbIcon(icon, size: DesignTokens.iconSmall, color: color),
            const SizedBox(width: DesignTokens.spacing4),
            TbAnimatedNumber(
              value: count,
              style: _statusCountStyle(context, fg),
            ),
          ],
        ),
      ),
    );
  }
}
