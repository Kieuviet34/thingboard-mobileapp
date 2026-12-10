import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/audit_log_controller.dart';
import 'package:thingsboard_democloud_app/core/models/audit_log_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/paged_list_helpers.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_search_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

const List<String> _kActionTypes = [
  'LOGIN',
  'LOGOUT',
  'ADDED',
  'UPDATED',
  'DELETED',
  'RPC_CALL',
  'ALARM_ACK',
  'ALARM_CLEAR',
];

/// Audit logs activity timeline with action-type filter chips, search,
/// formatted JSON bottom sheet inspection, and RBAC 403 handling.
class AuditLogsPage extends ConsumerStatefulWidget {
  const AuditLogsPage({super.key});

  @override
  ConsumerState<AuditLogsPage> createState() => _AuditLogsPageState();
}

class _AuditLogsPageState extends ConsumerState<AuditLogsPage> {
  final ScrollController _scrollController = ScrollController();
  String? _selectedAction;
  String? _searchQuery;
  bool _isSearching = false;

  TbAuditLogQuery get _query => TbAuditLogQuery(
    textSearch: _searchQuery,
    actionTypes: _selectedAction != null ? [_selectedAction!] : const [],
  );

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final current = _scrollController.offset;
    if (current >= max - 240) {
      ref.read(auditLogsListProvider(_query).notifier).loadNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleSearch(String query) {
    final newSearch = normalizeSearchQuery(query);
    if (newSearch != _searchQuery) {
      setState(() {
        _searchQuery = newSearch;
      });
    }
  }

  void _closeSearch() {
    setState(() {
      _isSearching = false;
      _searchQuery = null;
    });
  }

  void _openDetailsSheet(BuildContext context, TbAuditLog log) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final jsonStr = log.actionData.isNotEmpty
        ? const JsonEncoder.withIndent('  ').convert(log.actionData)
        : l10n.tr('Không có dữ liệu bổ sung', 'No extra payload recorded');

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (bottomSheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(DesignTokens.radiusXl),
                ),
              ),
              child: Column(
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: DesignTokens.spacing8),
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: DesignTokens.borderRadiusRound,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DesignTokens.spacing16,
                      DesignTokens.spacing12,
                      DesignTokens.spacing16,
                      DesignTokens.spacing8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.tr('Chi tiết nhật ký', 'Audit Log Details'),
                            style: textTheme.titleMedium?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.close,
                          constraints: const BoxConstraints(
                            minWidth: DesignTokens.minTouchTarget,
                            minHeight: DesignTokens.minTouchTarget,
                          ),
                          padding: DesignTokens.paddingZero,
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              Navigator.of(bottomSheetContext).pop(),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: scheme.outlineVariant,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      padding: DesignTokens.paddingMedium,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TbSectionCard(
                            title: l10n.tr('Chi tiết', 'Details'),
                            trailing: _statusBadge(log.isSuccess, l10n),
                            child: Column(
                              children: [
                                TbKvRow(
                                  label: l10n.tr('Thực thể', 'Entity'),
                                  value:
                                      '${log.entityName} (${log.entityType.wireValue})',
                                ),
                                TbKvRow(
                                  label: l10n.tr('Hành động', 'Action'),
                                  value: log.actionType,
                                ),
                                TbKvRow(
                                  label: l10n.tr('Người dùng', 'User'),
                                  value: log.userName.isNotEmpty
                                      ? log.userName
                                      : (log.userId ??
                                            l10n.tr('Hệ thống', 'System')),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: DesignTokens.spacing12),
                          if (log.failureDetails != null &&
                              log.failureDetails!.isNotEmpty) ...[
                            const SizedBox(height: DesignTokens.spacing8),
                            Text(
                              l10n.tr('Chi tiết lỗi', 'Failure Details'),
                              style: textTheme.labelMedium?.copyWith(
                                color: scheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: DesignTokens.spacing4),
                            Container(
                              padding: DesignTokens.cardPadding,
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: DesignTokens.borderRadiusMedium,
                              ),
                              child: Text(
                                log.failureDetails!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: DesignTokens.spacing12),
                          ],
                          const SizedBox(height: DesignTokens.spacing8),
                          Text(
                            l10n.tr(
                              'Dữ liệu hành động (JSON)',
                              'Action Payload (JSON)',
                            ),
                            style: textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: DesignTokens.spacing4),
                          Container(
                            padding: DesignTokens.cardPadding,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: DesignTokens.borderRadiusMedium,
                            ),
                            child: SelectableText(
                              jsonStr,
                              style: textTheme.bodySmall?.copyWith(
                                fontFamily: 'monospace',
                                color: scheme.onSurface,
                              ),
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
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final auditLogsAsync = ref.watch(auditLogsListProvider(_query));

    final appBar = _isSearching
        ? TbAppSearchBar(
            searchHint: l10n.tr('Tìm nhật ký...', 'Search audit logs...'),
            onSearch: _handleSearch,
            leading: IconButton(
              tooltip: l10n.closeSearch,
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.arrow_back),
              onPressed: _closeSearch,
            ),
          )
        : TbAppBar(
            canGoBack: true,
            title: Text(l10n.auditLogsTitle),
            actions: [
              IconButton(
                tooltip: l10n.tr('Tìm nhật ký', 'Search audit logs'),
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _isSearching = true),
              ),
            ],
          );

    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DesignTokens.maxReadableWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignTokens.spacing16,
                    vertical: DesignTokens.spacing8,
                  ),
                  child: Row(
                    spacing: DesignTokens.spacing8,
                    children: [
                      FilterChip(
                        label: Text(l10n.tr('Tất cả hành động', 'All Actions')),
                        selected: _selectedAction == null,
                        onSelected: (_) =>
                            setState(() => _selectedAction = null),
                      ),
                      for (final action in _kActionTypes)
                        FilterChip(
                          label: Text(action),
                          selected: _selectedAction == action,
                          onSelected: (_) =>
                              setState(() => _selectedAction = action),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: auditLogsAsync.when(
                    error: (error, _) {
                      final failure = error is TbFailure ? error : null;
                      final is403 =
                          failure?.type == TbFailureType.permissionDenied;
                      return TbEmptyState(
                        icon: TbIconKind.auditLog,
                        title: is403
                            ? l10n.accessRestricted
                            : l10n.tr(
                                'Không tải được nhật ký',
                                'Failed to load audit logs',
                              ),
                        subtitle: is403
                            ? l10n.tr(
                                'Bạn không có quyền xem nhật ký kiểm tra.',
                                'You do not have permission to view audit logs.',
                              )
                            : (failure?.message ?? error.toString()),
                        actionLabel: is403 ? null : l10n.retry,
                        onAction: is403
                            ? null
                            : () => ref
                                  .read(auditLogsListProvider(_query).notifier)
                                  .refresh(),
                        isError: true,
                      );
                    },
                    loading: () => SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        DesignTokens.spacing16,
                        DesignTokens.spacing4,
                        DesignTokens.spacing16,
                        DesignTokens.bottomScrollPadding(context),
                      ),
                      child: const TbShimmerList(itemCount: 6),
                    ),
                    data: (pagedState) {
                      if (pagedState.items.isEmpty) {
                        final isFiltered =
                            _searchQuery != null || _selectedAction != null;
                        return TbEmptyState(
                          icon: TbIconKind.auditLog,
                          title: isFiltered
                              ? l10n.tr(
                                  'Không có hoạt động phù hợp',
                                  'No matching activity',
                                )
                              : l10n.tr(
                                  'Chưa có nhật ký kiểm tra',
                                  'No audit logs recorded',
                                ),
                          subtitle: isFiltered
                              ? l10n.tr(
                                  'Thử xóa từ khóa hoặc bộ lọc hành động.',
                                  'Try clearing the search or action filter.',
                                )
                              : l10n.tr(
                                  'Các sự kiện hệ thống và người dùng sẽ hiển thị tại đây.',
                                  'System and user events will appear here.',
                                ),
                          actionLabel: isFiltered
                              ? l10n.clearFilters
                              : l10n.refresh,
                          onAction: isFiltered
                              ? () => setState(() {
                                  _searchQuery = null;
                                  _selectedAction = null;
                                  _isSearching = false;
                                })
                              : () => ref
                                    .read(
                                      auditLogsListProvider(_query).notifier,
                                    )
                                    .refresh(),
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _AuditSummary(
                            success: pagedState.items
                                .where((l) => l.isSuccess)
                                .length,
                            failed: pagedState.items
                                .where((l) => !l.isSuccess)
                                .length,
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: () => ref
                                  .read(auditLogsListProvider(_query).notifier)
                                  .refresh(),
                              child: ListView.separated(
                                controller: _scrollController,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(
                                  DesignTokens.spacing16,
                                  DesignTokens.spacing4,
                                  DesignTokens.spacing16,
                                  DesignTokens.bottomScrollPadding(context),
                                ),
                                itemCount:
                                    pagedState.items.length +
                                    (pagedState.isLoadingMore ? 1 : 0),
                                separatorBuilder: (_, _) => const SizedBox(
                                  height: DesignTokens.spacing8,
                                ),
                                itemBuilder: (context, index) {
                                  if (index >= pagedState.items.length) {
                                    return const Center(
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: DesignTokens.spacing16,
                                        ),
                                        child: CircularProgressIndicator(),
                                      ),
                                    );
                                  }

                                  final log = pagedState.items[index];
                                  return TbStaggeredEntry(
                                    index: index,
                                    child: _AuditLogRow(
                                      log: log,
                                      onTap: () =>
                                          _openDetailsSheet(context, log),
                                    ),
                                  );
                                },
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
          ),
        ),
      ),
    );
  }
}

const double _kTileSize = 44;

/// Highlighted header: animated success / failed counts for the loaded events.
class _AuditSummary extends StatelessWidget {
  const _AuditSummary({required this.success, required this.failed});

  final int success;
  final int failed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final status = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final numberStyle = (textTheme.headlineSmall ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.w700,
    );

    Widget stat(Key key, int value, String label, Color bg, Color fg) =>
        DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: DesignTokens.borderRadiusLarge,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DesignTokens.spacing12,
              vertical: DesignTokens.spacing8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: DesignTokens.spacing8,
              children: [
                TbAnimatedNumber(
                  key: key,
                  value: value,
                  style: numberStyle.copyWith(color: fg),
                ),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(color: fg),
                  ),
                ),
              ],
            ),
          ),
        );

    return Container(
      key: const Key('audit-summary'),
      margin: const EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing4,
        DesignTokens.spacing16,
        DesignTokens.spacing8,
      ),
      padding: const EdgeInsets.all(DesignTokens.spacing8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
        ),
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Wrap(
        spacing: DesignTokens.spacing8,
        runSpacing: DesignTokens.spacing8,
        children: [
          stat(
            const Key('audit-summary-success'),
            success,
            l10n.tr('thành công', 'ok'),
            status.clearedContainer,
            status.onClearedContainer,
          ),
          stat(
            const Key('audit-summary-failed'),
            failed,
            l10n.tr('lỗi', 'failed'),
            status.criticalContainer,
            status.onCriticalContainer,
          ),
        ],
      ),
    );
  }
}

TbStatusBadge _statusBadge(bool success, TbStrings l10n, {Key? key}) =>
    TbStatusBadge(
      key: key,
      label: success
          ? l10n.tr('THÀNH CÔNG', 'SUCCESS')
          : l10n.tr('THẤT BẠI', 'FAILED'),
      icon: success ? TbIconKind.statusCleared : TbIconKind.severityCritical,
      tone: success ? TbStatusTone.cleared : TbStatusTone.critical,
      compact: true,
    );

class _AuditLogRow extends StatelessWidget {
  const _AuditLogRow({required this.log, required this.onTap});

  final TbAuditLog log;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final status = TbStatusColors.of(context);
    final (tileBg, tileFg) = log.isSuccess
        ? (status.clearedContainer, status.onClearedContainer)
        : (status.criticalContainer, status.onCriticalContainer);

    final formattedTime = log.createdTime > 0
        ? DateFormat.MMMd().add_jm().format(
            DateTime.fromMillisecondsSinceEpoch(log.createdTime),
          )
        : '';
    final meta = [
      log.actionType,
      formattedTime,
      log.userName,
    ].where((e) => e.isNotEmpty).join(' · ');

    final iconKind = switch (log.entityType) {
      EntityType.device => TbIconKind.sensorNode,
      EntityType.asset => TbIconKind.assetBuilding,
      EntityType.customer => TbIconKind.customerOrg,
      EntityType.dashboard => TbIconKind.dashboardTile,
      EntityType.alarm => TbIconKind.severityCritical,
      _ => TbIconKind.auditLog,
    };

    return Semantics(
      button: true,
      label: l10n.tr(
        'Nhật ký ${log.actionType} trên ${log.entityName}',
        'Audit log ${log.actionType} on ${log.entityName}',
      ),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: TbPressScale(
          onTap: onTap,
          borderRadius: DesignTokens.borderRadiusLarge,
          child: TbListRow(
            title: log.entityName.isNotEmpty ? log.entityName : log.actionType,
            meta: meta,
            leading: Container(
              key: ValueKey('audit-tile-${log.id}'),
              width: _kTileSize,
              height: _kTileSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: DesignTokens.borderRadiusLarge,
              ),
              child: TbIcon(
                iconKind,
                size: DesignTokens.iconMedium,
                color: tileFg,
              ),
            ),
            trailing: _statusBadge(
              log.isSuccess,
              l10n,
              key: ValueKey('audit-status-${log.id}'),
            ),
          ),
        ),
      ),
    );
  }
}
