import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/modules/alarm/alarm_details_page.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/alarm_summary_strip.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/alarm_tone.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/user_info_avatar_widget.dart';
import 'package:thingsboard_democloud_app/widgets/alarm_quick_actions.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/paged_list_helpers.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Material 3 Alarms list with debounced search, status/severity FilterChips,
/// quick Ack/Clear actions, pagination, and adaptive 2-pane master-detail (>=840dp).
class AlarmsPage extends ConsumerStatefulWidget {
  const AlarmsPage({
    super.key,
    this.searchMode = false,
    this.originatorId,
    this.initialSelectedAlarmId,
  });

  final bool searchMode;
  final EntityId? originatorId;
  final String? initialSelectedAlarmId;

  @override
  ConsumerState<AlarmsPage> createState() => _AlarmsPageState();
}

class _AlarmsPageState extends ConsumerState<AlarmsPage> {
  final ScrollController _scrollController = ScrollController();
  late bool _isSearching;
  String? _selectedAlarmId;

  @override
  void initState() {
    super.initState();
    _isSearching = widget.searchMode;
    _selectedAlarmId = widget.initialSelectedAlarmId;
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Originator pages ignore the Alarms chips; the main page follows them.
  TbAlarmFilter get _listFilter => widget.originatorId != null
      ? TbAlarmFilter(
          originatorId: widget.originatorId,
          statusList: const {AlarmSearchStatus.active},
        )
      : ref.read(alarmFilterProvider);

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (isNearBottom(pos)) {
      ref.read(alarmsListProvider(_listFilter).notifier).loadNextPage();
    }
  }

  void _updateFilter(TbAlarmFilter Function(TbAlarmFilter current) transform) {
    final current = ref.read(alarmFilterProvider);
    ref.read(alarmFilterProvider.notifier).state = transform(current);
  }

  void _toggleStatus(AlarmSearchStatus status) {
    _updateFilter((current) {
      if (status == AlarmSearchStatus.any) {
        return current.copyWith(statusList: const {});
      }
      final next = Set<AlarmSearchStatus>.from(current.statusList)
        ..remove(AlarmSearchStatus.any);
      if (next.remove(status)) {
        return current.copyWith(statusList: next);
      }
      if (status == AlarmSearchStatus.active) {
        next.remove(AlarmSearchStatus.cleared);
      } else if (status == AlarmSearchStatus.cleared) {
        if (setEquals(
          current.statusList,
          TbAlarmFilter.defaultActiveUnack.statusList,
        )) {
          next.remove(AlarmSearchStatus.unack);
        }
        next.remove(AlarmSearchStatus.active);
      } else if (status == AlarmSearchStatus.ack) {
        next.remove(AlarmSearchStatus.unack);
      } else if (status == AlarmSearchStatus.unack) {
        next.remove(AlarmSearchStatus.ack);
      }
      next.add(status);
      return current.copyWith(statusList: next);
    });
  }

  void _toggleSeverity(AlarmSeverity severity) {
    _updateFilter((current) {
      final next = Set<AlarmSeverity>.from(current.severityList);
      if (!next.remove(severity)) {
        next.add(severity);
      }
      return current.copyWith(severityList: next);
    });
  }

  void _clearAllFilters() {
    ref.read(alarmFilterProvider.notifier).state =
        TbAlarmFilter.defaultActiveUnack;
  }

  Future<void> _quickAck(String alarmId) async {
    final ackMsg = context.l10n.alarmAcknowledged;
    try {
      await ref
          .read(alarmsListProvider(_listFilter).notifier)
          .acknowledge(alarmId);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(ackMsg)));
    } catch (e) {
      if (!mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _quickClear(String alarmId) async {
    final clearMsg = context.l10n.alarmCleared;
    try {
      await ref.read(alarmsListProvider(_listFilter).notifier).clear(alarmId);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(clearMsg)));
    } catch (e) {
      if (!mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  void _openAlarm(TbAlarmInfo alarm, {required bool useTwoPane}) {
    if (useTwoPane) {
      setState(() => _selectedAlarmId = alarm.id);
      return;
    }
    final router = GoRouter.maybeOf(context);
    router?.push(AppRoutes.alarmDetailsPath(alarm.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final filter = ref.watch(alarmFilterProvider);
    final alarmsAsync = ref.watch(alarmsListProvider(_listFilter));
    final width = MediaQuery.sizeOf(context).width;
    final useTwoPane = width >= DesignTokens.mediumMaxWidth;
    final scheme = Theme.of(context).colorScheme;
    final bottomPadding = DesignTokens.bottomScrollPadding(context);

    final hasFilters =
        !setEquals(
          filter.statusList,
          TbAlarmFilter.defaultActiveUnack.statusList,
        ) ||
        filter.severityList.isNotEmpty ||
        (filter.textSearch != null && filter.textSearch!.isNotEmpty);

    final PreferredSizeWidget appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.searchAlarms,
            leading: IconButton(
              key: const Key('alarms-search-close-button'),
              tooltip: l10n.closeSearch,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                _updateFilter((f) => f.copyWith(clearTextSearch: true));
                if (widget.searchMode) {
                  GoRouter.maybeOf(context)?.pop();
                } else {
                  setState(() => _isSearching = false);
                }
              },
            ),
            onSearch: (q) {
              final trimmed = q.trim();
              _updateFilter(
                (f) => trimmed.isEmpty
                    ? f.copyWith(clearTextSearch: true)
                    : f.copyWith(textSearch: trimmed),
              );
            },
          )
        : TbAppBar(
            canGoBack: widget.originatorId != null,
            title: Text(l10n.alarmsTitle),
            actions: [
              IconButton(
                key: const Key('alarms-search-toggle-button'),
                tooltip: l10n.searchAlarms,
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _isSearching = true),
              ),
            ],
          );

    final filterStrip = widget.originatorId != null
        ? const SizedBox.shrink()
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacing16,
              vertical: DesignTokens.spacing8,
            ),
            child: Row(
              spacing: DesignTokens.spacing8,
              children: [
                FilterChip(
                  key: Key(
                    'alarm-status-chip-${AlarmSearchStatus.any.wireValue}',
                  ),
                  label: Text(l10n.statusChipLabel(AlarmSearchStatus.any)),
                  selected: filter.statusList.isEmpty,
                  onSelected: (_) => _toggleStatus(AlarmSearchStatus.any),
                ),
                for (final status in const [
                  AlarmSearchStatus.active,
                  AlarmSearchStatus.unack,
                  AlarmSearchStatus.ack,
                  AlarmSearchStatus.cleared,
                ])
                  FilterChip(
                    key: Key('alarm-status-chip-${status.wireValue}'),
                    label: Text(l10n.statusChipLabel(status)),
                    selected: filter.statusList.contains(status),
                    onSelected: (_) => _toggleStatus(status),
                  ),
                for (final severity in AlarmSeverity.values)
                  FilterChip(
                    key: Key('alarm-severity-chip-${severity.wireValue}'),
                    avatar: TbIcon(
                      TbIcons.kindForSeverity(severity),
                      size: DesignTokens.iconXs,
                    ),
                    label: Text(l10n.severityChipLabel(severity)),
                    selected: filter.severityList.contains(severity),
                    onSelected: (_) => _toggleSeverity(severity),
                  ),
                if (hasFilters)
                  ActionChip(
                    key: const Key('alarm-clear-filters-chip'),
                    label: Text(l10n.reset),
                    onPressed: _clearAllFilters,
                  ),
              ],
            ),
          );

    Widget wrapWithFilters(Widget child, {Widget? summary}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        filterStrip,
        ?summary,
        Expanded(child: child),
      ],
    );

    final bodyContent = alarmsAsync.when(
      loading: () => wrapWithFilters(
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            DesignTokens.spacing16,
            DesignTokens.spacing4,
            DesignTokens.spacing16,
            bottomPadding,
          ),
          child: const TbShimmerList(itemCount: 5),
        ),
      ),
      error: (err, _) {
        final is403 =
            err is TbFailure && err.type == TbFailureType.permissionDenied;
        return wrapWithFilters(
          TbEmptyState(
            icon: TbIconKind.severityCritical,
            title: is403 ? l10n.accessRestricted : l10n.failedToLoadAlarms,
            subtitle: is403
                ? l10n.noAlarmPermission
                : (err is TbFailure ? err.message : err.toString()),
            isError: true,
            actionLabel: is403 ? null : l10n.retry,
            onAction: is403
                ? null
                : () => ref
                      .read(alarmsListProvider(_listFilter).notifier)
                      .refresh(),
          ),
        );
      },
      data: (paged) {
        if (paged.items.isEmpty && paged.hasNext) {
          // A filtered page can be empty while later pages still match.
          if (paged.loadMoreError == null) {
            if (!paged.isLoadingMore) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                ref
                    .read(alarmsListProvider(_listFilter).notifier)
                    .loadNextPage();
              });
            }
            return wrapWithFilters(
              const Center(child: CircularProgressIndicator()),
            );
          }
          return wrapWithFilters(
            TbEmptyState(
              icon: TbIconKind.statusCleared,
              title: l10n.noAlarms,
              isError: true,
              actionLabel: l10n.retry,
              onAction: () => ref
                  .read(alarmsListProvider(_listFilter).notifier)
                  .loadNextPage(),
            ),
          );
        }
        if (paged.items.isEmpty) {
          return wrapWithFilters(
            TbEmptyState(
              icon: TbIconKind.statusCleared,
              title: l10n.noAlarms,
              subtitle: hasFilters
                  ? l10n.adjustFiltersToSeeAlarms
                  : l10n.allSystemsNominal,
              actionLabel: hasFilters ? l10n.clearFilters : l10n.refresh,
              onAction: hasFilters
                  ? _clearAllFilters
                  : () => ref
                        .read(alarmsListProvider(_listFilter).notifier)
                        .refresh(),
            ),
          );
        }

        final effectiveSelectedId = useTwoPane
            ? (_selectedAlarmId != null &&
                      paged.items.any((a) => a.id == _selectedAlarmId)
                  ? _selectedAlarmId
                  : paged.items.first.id)
            : _selectedAlarmId;

        final listView = RefreshIndicator(
          onRefresh: () =>
              ref.read(alarmsListProvider(_listFilter).notifier).refresh(),
          child: ListView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              DesignTokens.spacing4,
              DesignTokens.spacing16,
              bottomPadding,
            ),
            itemCount: paged.items.length + (paged.hasNext ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= paged.items.length) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: DesignTokens.spacing12,
                  ),
                  child: Center(
                    child: paged.loadMoreError != null
                        ? TextButton(
                            onPressed: () => ref
                                .read(alarmsListProvider(_listFilter).notifier)
                                .loadNextPage(),
                            child: Text(l10n.retryLoadingMore),
                          )
                        : const TbShimmer(width: 140, height: 18),
                  ),
                );
              }
              final alarm = paged.items[index];
              final isSelected = useTwoPane && effectiveSelectedId == alarm.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
                child: TbStaggeredEntry(
                  key: ValueKey<String>('alarm-entry-${alarm.id}'),
                  index: index,
                  child: _AlarmRowCard(
                    alarm: alarm,
                    selected: isSelected,
                    enableHero: !useTwoPane,
                    onTap: () => _openAlarm(alarm, useTwoPane: useTwoPane),
                    onAck: alarm.acknowledged
                        ? null
                        : () => _quickAck(alarm.id),
                    onClear: alarm.cleared ? null : () => _quickClear(alarm.id),
                  ),
                ),
              );
            },
          ),
        );

        final listPane = wrapWithFilters(
          listView,
          summary: AlarmSummaryStrip(alarms: paged.items),
        );
        if (!useTwoPane) return listPane;

        return Row(
          children: [
            Expanded(flex: 4, child: listPane),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: scheme.outlineVariant,
            ),
            Expanded(
              flex: 6,
              child: effectiveSelectedId != null
                  ? AlarmDetailsPage(
                      key: ValueKey<String>('pane-alarm-$effectiveSelectedId'),
                      id: effectiveSelectedId,
                      embedded: true,
                    )
                  : TbEmptyState(
                      icon: TbIconKind.navAlarms,
                      title: l10n.tr('Chọn cảnh báo', 'Select an alarm'),
                    ),
            ),
          ],
        );
      },
    );

    return Scaffold(
      appBar: appBar,
      body: SafeArea(bottom: false, child: bodyContent),
    );
  }
}

class _AlarmRowCard extends StatelessWidget {
  const _AlarmRowCard({
    required this.alarm,
    required this.selected,
    required this.enableHero,
    required this.onTap,
    this.onAck,
    this.onClear,
  });

  final TbAlarmInfo alarm;
  final bool selected;
  final bool enableHero;
  final VoidCallback onTap;
  final VoidCallback? onAck;
  final VoidCallback? onClear;

  String _relativeTime(int epochMs, TbStrings l10n) {
    if (epochMs <= 0) return l10n.tr('vừa xong', 'now');
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(epochMs),
    );
    if (diff.inSeconds < 60) return l10n.tr('vừa xong', 'now');
    if (diff.inMinutes < 60) {
      return l10n.tr('${diff.inMinutes}p trước', '${diff.inMinutes}m ago');
    }
    if (diff.inHours < 24) {
      return l10n.tr('${diff.inHours}g trước', '${diff.inHours}h ago');
    }
    return l10n.tr('${diff.inDays}ng trước', '${diff.inDays}d ago');
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final tone = AlarmTone.of(
      TbStatusColors.of(context),
      alarm.severity,
      cleared: alarm.cleared,
    );

    final iconTile = Container(
      key: Key('alarm-tile-${alarm.id}'),
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: DesignTokens.borderRadiusLarge,
      ),
      alignment: Alignment.center,
      child: TbIcon(
        TbIcons.kindForSeverity(alarm.severity),
        size: DesignTokens.iconMedium,
        color: tone.onContainer,
        semanticLabel: l10n.tr(
          'Cảnh báo ${l10n.severityChipLabel(alarm.severity)}',
          '${alarm.severity.label} alarm',
        ),
      ),
    );
    final leading = enableHero
        ? Hero(tag: 'alarm-${alarm.id}', child: iconTile)
        : iconTile;

    final hasAssignee =
        alarm.assigneeName != null && alarm.assigneeName!.isNotEmpty;

    return TbPressScale(
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer.withValues(alpha: 0.45)
              : null,
          gradient: selected
              ? null
              : LinearGradient(
                  colors: [
                    tone.container.withValues(alpha: 0.5),
                    scheme.surfaceContainerLow,
                  ],
                  stops: const [0, 0.55],
                ),
          borderRadius: DesignTokens.borderRadiusLarge,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TbListRow(
              leading: leading,
              title: alarm.type,
              meta:
                  '${alarm.displayOriginator} · ${_relativeTime(alarm.createdTime, l10n)}',
              metaMaxLines: 2,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : DesignTokens.motionMedium,
                    child: KeyedSubtree(
                      key: ValueKey<String>(
                        '${alarm.severity.wireValue}-${alarm.cleared}',
                      ),
                      child: alarm.cleared
                          ? TbStatusBadge.cleared(compact: true)
                          : TbStatusBadge.severity(
                              alarm.severity,
                              compact: true,
                            ),
                    ),
                  ),
                  if (hasAssignee) ...[
                    const SizedBox(width: DesignTokens.spacing4),
                    UserInfoAvatarWidget(
                      shortName: _initials(alarm.assigneeName!),
                      size: 24,
                      semanticLabel: l10n.tr(
                        'Giao cho ${alarm.assigneeName}',
                        'Assigned to ${alarm.assigneeName}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Quick actions on their own wrapping line so narrow rows never overflow.
            if (onAck != null || onClear != null)
              Padding(
                padding: const EdgeInsets.only(
                  right: DesignTokens.spacing8,
                  bottom: DesignTokens.spacing4,
                ),
                child: AlarmQuickActions(
                  ackKey: Key('quick-ack-${alarm.id}'),
                  clearKey: Key('quick-clear-${alarm.id}'),
                  onAck: onAck,
                  onClear: onClear,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
