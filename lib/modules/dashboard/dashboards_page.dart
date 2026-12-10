import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/modules/dashboard/dashboard_details_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_critical_alarm_banner.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_map_section.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

enum _DashboardsFilterMode { all, starred, sensorMap }

/// Material 3 dashboards gallery with search, All/Starred/Sensor Map modes,
/// pagination, and adaptive 2-pane master-detail on `width >= 840dp`.
class DashboardsPage extends ConsumerStatefulWidget {
  const DashboardsPage({super.key});

  @override
  ConsumerState<DashboardsPage> createState() => _DashboardsPageState();
}

class _DashboardsPageState extends ConsumerState<DashboardsPage> {
  final ScrollController _scrollController = ScrollController();
  bool _isSearching = false;
  _DashboardsFilterMode _mode = _DashboardsFilterMode.all;
  String? _searchQuery;
  String? _selectedDashboardId;

  bool get _starredOnly => _mode == _DashboardsFilterMode.starred;
  bool get _showSensorMap => _mode == _DashboardsFilterMode.sensorMap;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_showSensorMap || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      ref.read(dashboardsListProvider(_searchQuery).notifier).loadNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _mode = _DashboardsFilterMode.all;
      _searchQuery = null;
      _isSearching = false;
    });
  }

  void _maybeEnsureCoverage(
    PagedListState<TbDashboardInfo> paged,
    int visibleStarredCount,
  ) {
    if (!_starredOnly ||
        !paged.hasNext ||
        paged.isLoadingMore ||
        paged.loadMoreError != null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_starredOnly) return;
      final cannotScroll =
          visibleStarredCount == 0 ||
          (_scrollController.hasClients &&
              _scrollController.position.maxScrollExtent <= 0);
      if (cannotScroll) {
        ref.read(dashboardsListProvider(_searchQuery).notifier).loadNextPage();
      }
    });
  }

  void _onOpenDashboard(TbDashboardInfo dashboard, {required bool isTwoPane}) {
    if (isTwoPane) {
      setState(() => _selectedDashboardId = dashboard.id);
      return;
    }
    context.push(AppRoutes.dashboardDetailsPath(dashboard.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dashboardsAsync = ref.watch(dashboardsListProvider(_searchQuery));
    final width = MediaQuery.sizeOf(context).width;
    final isTwoPane = width >= DesignTokens.mediumMaxWidth;
    final scheme = Theme.of(context).colorScheme;
    final isDemo = ref.watch(
      serverConfigProvider.select((s) => s.mode == SessionMode.demo),
    );
    final isLive = isDemo || ref.watch(wsStableLiveProvider);
    final hasTopAlarm = ref.watch(
      alarmNotificationControllerProvider.select(
        (s) => s.valueOrNull?.topAlarm != null,
      ),
    );

    final PreferredSizeWidget appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.searchDashboards,
            leading: IconButton(
              tooltip: l10n.closeSearch,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                setState(() {
                  _isSearching = false;
                  _searchQuery = null;
                });
              },
            ),
            onSearch: (text) {
              final normalized = text.trim();
              setState(
                () => _searchQuery = normalized.isEmpty ? null : normalized,
              );
            },
          )
        : TbAppBar(
            title: Text(l10n.dashboardsTitle),
            actions: [
              const TbAlarmAuthorityIconButton(),
              IconButton(
                tooltip: l10n.searchDashboards,
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _isSearching = true),
              ),
            ],
          );

    final filterBar = _FilterChipBar(
      mode: _mode,
      onChanged: (nextMode) => setState(() => _mode = nextMode),
    );

    Widget buildSensorMapBody() {
      return RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(sensorMapControllerProvider);
          ref.invalidate(alarmNotificationControllerProvider);
          await ref.read(sensorMapControllerProvider.future);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing4,
            DesignTokens.spacing16,
            DesignTokens.bottomScrollPadding(context),
          ),
          child: const TbSensorMapSection(),
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        bottom: false,
        child: dashboardsAsync.when(
          loading: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              filterBar,
              Expanded(
                child: _showSensorMap
                    ? buildSensorMapBody()
                    : SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          DesignTokens.spacing16,
                          DesignTokens.spacing4,
                          DesignTokens.spacing16,
                          DesignTokens.bottomScrollPadding(context),
                        ),
                        child: const TbShimmerList(itemCount: 4),
                      ),
              ),
            ],
          ),
          error: (error, _) {
            final is403 =
                error is TbFailure &&
                error.type == TbFailureType.permissionDenied;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                filterBar,
                Expanded(
                  child: _showSensorMap
                      ? buildSensorMapBody()
                      : TbEmptyState(
                          icon: TbIconKind.dashboardTile,
                          title: is403
                              ? l10n.accessRestricted
                              : l10n.failedToLoad,
                          subtitle: is403
                              ? l10n.noDashboardPermission
                              : (error is TbFailure ? error.message : null),
                          actionLabel: is403 ? null : l10n.retry,
                          isError: true,
                          onAction: is403
                              ? null
                              : () => ref
                                    .read(
                                      dashboardsListProvider(
                                        _searchQuery,
                                      ).notifier,
                                    )
                                    .refresh(),
                        ),
                ),
              ],
            );
          },
          data: (paged) {
            final items = _starredOnly
                ? paged.items.where((d) => d.isStarred).toList(growable: false)
                : paged.items;

            _maybeEnsureCoverage(paged, items.length);

            final summaryAndFilters = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasTopAlarm)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(
                      DesignTokens.spacing16,
                      DesignTokens.spacing8,
                      DesignTokens.spacing16,
                      0,
                    ),
                    child: TbCriticalAlarmBanner(),
                  ),
                _DashboardsSummary(
                  total: paged.items.length,
                  starred: paged.items.where((d) => d.isStarred).length,
                  isLive: isLive,
                  isDemo: isDemo,
                ),
                filterBar,
              ],
            );

            if (_showSensorMap) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  summaryAndFilters,
                  Expanded(child: buildSensorMapBody()),
                ],
              );
            }

            Widget buildEmptyState() {
              if (_starredOnly &&
                  paged.hasNext &&
                  paged.loadMoreError == null) {
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    DesignTokens.spacing4,
                    DesignTokens.spacing16,
                    DesignTokens.bottomScrollPadding(context),
                  ),
                  child: const TbShimmerList(itemCount: 3),
                );
              }
              final hasFilters = _starredOnly || _searchQuery != null;
              return TbEmptyState(
                icon: TbIconKind.dashboardTile,
                title: _starredOnly
                    ? l10n.noStarredDashboards
                    : l10n.noDashboards,
                actionLabel: hasFilters ? l10n.clearFilters : l10n.refresh,
                onAction: hasFilters
                    ? _clearFilters
                    : () => ref
                          .read(dashboardsListProvider(_searchQuery).notifier)
                          .refresh(),
              );
            }

            if (!isTwoPane || paged.items.isEmpty) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  summaryAndFilters,
                  Expanded(
                    child: items.isEmpty
                        ? buildEmptyState()
                        : _buildCollection(
                            context,
                            paged: paged,
                            items: items,
                            isTwoPane: false,
                            selectedId: null,
                            isLive: isLive,
                            isDemo: isDemo,
                          ),
                  ),
                ],
              );
            }

            final activeId = items.any((d) => d.id == _selectedDashboardId)
                ? _selectedDashboardId!
                : paged.items.any((d) => d.id == _selectedDashboardId)
                ? _selectedDashboardId!
                : (items.firstOrNull ?? paged.items.first).id;

            return Row(
              children: [
                SizedBox(
                  width: 360,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summaryAndFilters,
                      Expanded(
                        child: items.isEmpty
                            ? buildEmptyState()
                            : _buildCollection(
                                context,
                                paged: paged,
                                items: items,
                                isTwoPane: true,
                                selectedId: activeId,
                                isLive: isLive,
                                isDemo: isDemo,
                              ),
                      ),
                    ],
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: scheme.outlineVariant,
                ),
                Expanded(
                  child: DashboardDetailsPage(
                    key: ValueKey<String>(activeId),
                    dashboardId: activeId,
                    embedded: true,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCollection(
    BuildContext context, {
    required PagedListState<TbDashboardInfo> paged,
    required List<TbDashboardInfo> items,
    required bool isTwoPane,
    required String? selectedId,
    required bool isLive,
    required bool isDemo,
  }) {
    final rowCount = items.length;
    final hasFooter = paged.isLoadingMore || paged.loadMoreError != null;

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(dashboardsListProvider(_searchQuery).notifier).refresh(),
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing4,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        itemCount: rowCount + (hasFooter ? 1 : 0),
        itemBuilder: (context, rowIndex) {
          if (rowIndex >= rowCount) {
            return _PaginationFooter(
              isLoadingMore: paged.isLoadingMore,
              loadMoreError: paged.loadMoreError,
              onRetry: () => ref
                  .read(dashboardsListProvider(_searchQuery).notifier)
                  .loadNextPage(),
            );
          }

          final item = items[rowIndex];
          return Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
            child: TbStaggeredEntry(
              index: rowIndex,
              child: _DashboardGalleryCard(
                dashboard: item,
                selected: item.id == selectedId,
                isLive: isLive,
                isDemo: isDemo,
                enableHero: !isTwoPane,
                onTap: () => _onOpenDashboard(item, isTwoPane: isTwoPane),
                onToggleStar: () => ref
                    .read(dashboardsListProvider(_searchQuery).notifier)
                    .toggleStar(item.id),
              ),
            ),
          );
        },
      ),
    );
  }
}

const double _kTileSize = 44;

/// DEMO / LIVE / OFFLINE chip; cross-fades when the stream state changes.
class _StreamChip extends StatelessWidget {
  const _StreamChip({super.key, required this.isLive, required this.isDemo});

  final bool isLive;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final badge = isDemo
        ? TbStatusBadge.demo(compact: true)
        : TbStatusBadge(
            label: isLive
                ? l10n.tr('TRỰC TUYẾN', 'LIVE')
                : l10n.tr('NGOẠI TUYẾN', 'OFFLINE'),
            icon: isLive ? TbIconKind.livePulse : TbIconKind.offlineNode,
            tone: isLive ? TbStatusTone.online : TbStatusTone.offline,
            compact: true,
          );
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : DesignTokens.motionMedium,
      child: KeyedSubtree(
        key: ValueKey<(bool, bool)>((isLive, isDemo)),
        child: badge,
      ),
    );
  }
}

/// Highlighted gallery header: total dashboards (animated), starred and live
/// counts. Gradient is built from scheme colors only.
class _DashboardsSummary extends StatelessWidget {
  const _DashboardsSummary({
    required this.total,
    required this.starred,
    required this.isLive,
    required this.isDemo,
  });

  final int total;
  final int starred;
  final bool isLive;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final numberStyle = (textTheme.headlineSmall ?? TbTextStyles.titleMedium)
        .copyWith(
          color: scheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        );
    final chipLabel = (textTheme.labelMedium ?? TbTextStyles.bodySmall)
        .copyWith(fontWeight: FontWeight.w600);

    return Container(
      key: const Key('dashboards-summary'),
      margin: const EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing8,
        DesignTokens.spacing16,
        0,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing16,
        vertical: DesignTokens.spacing12,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
        ),
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Container(
            width: _kTileSize,
            height: _kTileSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: DesignTokens.borderRadiusLarge,
            ),
            child: TbIcon(
              TbIconKind.dashboardTile,
              size: DesignTokens.iconMedium,
              color: scheme.onPrimary,
            ),
          ),
          const SizedBox(width: DesignTokens.spacing12),
          Expanded(
            child: Wrap(
              spacing: DesignTokens.spacing8,
              runSpacing: DesignTokens.spacing4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TbAnimatedNumber(
                  key: const Key('dashboards-summary-total'),
                  value: total,
                  style: numberStyle,
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.tertiaryContainer,
                    borderRadius: DesignTokens.borderRadiusLarge,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing8,
                      vertical: DesignTokens.spacing2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: DesignTokens.iconXs,
                          color: scheme.onTertiaryContainer,
                        ),
                        const SizedBox(width: DesignTokens.spacing4),
                        TbAnimatedNumber(
                          key: const Key('dashboards-summary-starred'),
                          value: starred,
                          style: chipLabel.copyWith(
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _StreamChip(
                  key: const Key('dashboards-summary-live'),
                  isLive: isLive,
                  isDemo: isDemo,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipBar extends StatelessWidget {
  const _FilterChipBar({required this.mode, required this.onChanged});

  final _DashboardsFilterMode mode;
  final ValueChanged<_DashboardsFilterMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing16,
        vertical: DesignTokens.spacing8,
      ),
      child: Row(
        spacing: DesignTokens.spacing8,
        children: [
          FilterChip(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            label: Text(l10n.allLabel),
            selected: mode == _DashboardsFilterMode.all,
            onSelected: (_) => onChanged(_DashboardsFilterMode.all),
          ),
          FilterChip(
            materialTapTargetSize: MaterialTapTargetSize.padded,
            label: Text(l10n.starredLabel),
            selected: mode == _DashboardsFilterMode.starred,
            onSelected: (_) => onChanged(_DashboardsFilterMode.starred),
          ),
          FilterChip(
            key: const Key('dashboards-mode-map'),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            avatar: const TbIcon(
              TbIconKind.gpsTracker,
              size: DesignTokens.iconXs,
            ),
            label: Text(l10n.tr('Bản đồ cảm biến', 'Sensor Map')),
            selected: mode == _DashboardsFilterMode.sensorMap,
            onSelected: (_) => onChanged(
              mode == _DashboardsFilterMode.sensorMap
                  ? _DashboardsFilterMode.all
                  : _DashboardsFilterMode.sensorMap,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardGalleryCard extends StatelessWidget {
  const _DashboardGalleryCard({
    required this.dashboard,
    required this.selected,
    required this.isLive,
    required this.isDemo,
    required this.enableHero,
    required this.onTap,
    required this.onToggleStar,
  });

  final TbDashboardInfo dashboard;
  final bool selected;
  final bool isLive;
  final bool isDemo;
  final bool enableHero;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;

  static bool _isCleanPreviewKey(String rawKey) {
    final k = rawKey.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
    return !k.startsWith('fw') &&
        !k.startsWith('sw') &&
        !k.startsWith('currentfw') &&
        !k.contains('firmware') &&
        k != 'latitude' &&
        k != 'longitude' &&
        k != 'lat' &&
        k != 'lon' &&
        k != 'lng';
  }

  /// Single meta line: first two clean metric values, else first assigned customer.
  String? get _meta {
    if (dashboard.metrics.isNotEmpty) {
      final clean = dashboard.metrics.entries
          .where((e) => _isCleanPreviewKey(e.key))
          .map((e) => e.value)
          .take(2)
          .toList(growable: false);
      if (clean.isNotEmpty) {
        return clean.join(' · ');
      }
      return dashboard.metrics.values.take(2).join(' · ');
    }
    return dashboard.assignedCustomers.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final meta = _meta;

    final (tileBg, tileFg) = selected
        ? (scheme.primary, scheme.onPrimary)
        : dashboard.isStarred
        ? (scheme.tertiaryContainer, scheme.onTertiaryContainer)
        : dashboard.metrics.isNotEmpty
        ? (scheme.primaryContainer, scheme.onPrimaryContainer)
        : (scheme.secondaryContainer, scheme.onSecondaryContainer);

    final badge = Container(
      key: Key('dashboard-tile-${dashboard.id}'),
      width: _kTileSize,
      height: _kTileSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: DesignTokens.borderRadiusLarge,
      ),
      child: TbIcon(
        TbIconKind.dashboardTile,
        size: DesignTokens.iconMedium,
        color: tileFg,
      ),
    );

    final liveChip = _StreamChip(
      key: Key('dashboard-live-${dashboard.id}'),
      isLive: isLive,
      isDemo: isDemo,
    );

    final starIcon = Icon(
      dashboard.isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
      color: dashboard.isStarred ? scheme.tertiary : scheme.onSurfaceVariant,
    );

    return Semantics(
      button: true,
      selected: selected,
      label: dashboard.title,
      child: Material(
        key: Key('dashboard-card-${dashboard.id}'),
        color: selected
            ? scheme.secondaryContainer.withValues(alpha: 0.65)
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: TbPressScale(
          onTap: onTap,
          borderRadius: DesignTokens.borderRadiusLarge,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing8,
                DesignTokens.spacing4,
                DesignTokens.spacing8,
              ),
              child: Row(
                children: [
                  if (enableHero)
                    Hero(tag: 'dashboard-${dashboard.id}', child: badge)
                  else
                    badge,
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: DesignTokens.spacing4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: DesignTokens.spacing2,
                        children: [
                          Text(
                            dashboard.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleSmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Wrap(
                            spacing: DesignTokens.spacing8,
                            runSpacing: DesignTokens.spacing2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              liveChip,
                              if (meta != null)
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 220,
                                  ),
                                  child: Text(
                                    meta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TbTextStyles.tabular(
                                      textTheme.bodySmall ??
                                          TbTextStyles.bodySmall,
                                    ).copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing4),
                  IconButton(
                    key: Key('dashboard-star-${dashboard.id}'),
                    tooltip: dashboard.isStarred
                        ? l10n.tr('Bỏ gắn sao', 'Unstar')
                        : l10n.tr('Gắn sao', 'Star'),
                    constraints: const BoxConstraints(
                      minWidth: DesignTokens.minTouchTarget,
                      minHeight: DesignTokens.minTouchTarget,
                    ),
                    padding: DesignTokens.paddingZero,
                    icon: disableAnimations
                        ? starIcon
                        : AnimatedScale(
                            scale: dashboard.isStarred ? 1.1 : 1.0,
                            duration: DesignTokens.motionFast,
                            curve: Curves.easeOutBack,
                            child: starIcon,
                          ),
                    onPressed: onToggleStar,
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

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({
    required this.isLoadingMore,
    required this.loadMoreError,
    required this.onRetry,
  });

  final bool isLoadingMore;
  final TbFailure? loadMoreError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: DesignTokens.spacing12),
        child: TbShimmer(height: 56),
      );
    }
    if (loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: DesignTokens.spacing12),
        child: Center(
          child: TextButton(
            onPressed: onRetry,
            child: Text(context.l10n.retry),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
