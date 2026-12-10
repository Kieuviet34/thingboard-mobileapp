import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/alarm_tone.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/user_info_avatar_widget.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Material 3 alarm detail screen with Hero transition, dynamic assignee picker,
/// Ack/Clear confirmations, activity refresh, and live comments composer.
class AlarmDetailsPage extends ConsumerStatefulWidget {
  const AlarmDetailsPage({super.key, required this.id, this.embedded = false});

  final String id;
  final bool embedded;

  @override
  ConsumerState<AlarmDetailsPage> createState() => _AlarmDetailsPageState();
}

class _AlarmDetailsPageState extends ConsumerState<AlarmDetailsPage> {
  final TextEditingController _commentController = TextEditingController();
  static final DateFormat _dateTimeFormat = DateFormat('yyyy-MM-dd HH:mm');
  bool _mutating = false;
  bool _postingComment = false;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    ref.invalidate(alarmDetailsProvider(widget.id));
    ref.invalidate(alarmCommentsProvider(widget.id));
  }

  Future<void> _confirmAndRun({
    required String title,
    required String actionLabel,
    required String confirmKeyId,
    required Future<void> Function() action,
    required String successText,
  }) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: Key('confirm-$confirmKeyId-button'),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _mutating = true);
    try {
      await action();
      ref.invalidate(alarmsListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(successText)));
    } catch (e) {
      if (!mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _openAssigneePicker(TbAlarmInfo alarm) async {
    final l10n = context.l10n;
    final picked =
        await showModalBottomSheet<({bool unassign, TbUserEmailInfo? user})>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          builder: (sheetCtx) => _AssigneePickerSheet(
            alarmId: alarm.id,
            currentAssigneeId: alarm.assigneeId,
          ),
        );
    if (picked == null || !mounted) return;

    setState(() => _mutating = true);
    try {
      await ref
          .read(alarmDetailsProvider(widget.id).notifier)
          .assign(picked.unassign ? null : picked.user);
      ref.invalidate(alarmsListProvider);
      if (!mounted) return;
      final label = picked.unassign
          ? l10n.tr('Đã bỏ gán cảnh báo', 'Alarm unassigned')
          : l10n.tr(
              'Đã giao cho ${picked.user?.displayName ?? ''}',
              'Assigned to ${picked.user?.displayName ?? ''}',
            );
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(label)));
    } catch (e) {
      if (!mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _postingComment) return;
    setState(() => _postingComment = true);
    try {
      await ref
          .read(alarmCommentsProvider(widget.id).notifier)
          .addComment(text);
      _commentController.clear();
    } catch (e) {
      if (!mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _postingComment = false);
    }
  }

  String _formatTs(int epochMs) {
    if (epochMs <= 0) return '—';
    return _dateTimeFormat.format(DateTime.fromMillisecondsSinceEpoch(epochMs));
  }

  String _initialsFromName(String? name) {
    if (name == null || name.trim().isEmpty) return 'U';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final alarmAsync = ref.watch(alarmDetailsProvider(widget.id));
    final commentsAsync = ref.watch(alarmCommentsProvider(widget.id));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColors = TbStatusColors.of(context);

    final titleText =
        alarmAsync.valueOrNull?.type ?? l10n.tr('Cảnh báo', 'Alarm');

    return Scaffold(
      appBar: widget.embedded
          ? null
          : TbAppBar(
              title: Text(titleText),
              showLoadingIndicator: _mutating,
              actions: [
                IconButton(
                  key: const Key('alarm-details-refresh-button'),
                  tooltip: l10n.tr('Làm mới cảnh báo', 'Refresh alarm'),
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.refresh),
                  onPressed: _refreshAll,
                ),
              ],
            ),
      body: SafeArea(
        bottom: false,
        child: alarmAsync.when(
          loading: () => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              DesignTokens.spacing16,
              DesignTokens.bottomScrollPadding(context),
            ),
            child: const TbShimmerList(itemCount: 3),
          ),
          error: (err, _) {
            final is403 =
                err is TbFailure && err.type == TbFailureType.permissionDenied;
            return TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: is403
                  ? l10n.accessRestricted
                  : l10n.tr('Không tải được cảnh báo', 'Failed to load alarm'),
              subtitle: is403
                  ? l10n.tr(
                      'Bạn không có quyền xem cảnh báo này.',
                      'You do not have permission to view this alarm.',
                    )
                  : (err is TbFailure ? err.message : err.toString()),
              isError: true,
              actionLabel: is403 ? null : l10n.retry,
              onAction: is403 ? null : _refreshAll,
            );
          },
          data: (alarm) {
            final tone = AlarmTone.of(
              statusColors,
              alarm.severity,
              cleared: alarm.cleared,
            );
            final severityIconBox = Container(
              key: const Key('alarm-details-tile'),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: tone.container,
                borderRadius: DesignTokens.borderRadiusLarge,
                border: Border.all(color: tone.accent.withValues(alpha: 0.5)),
              ),
              alignment: Alignment.center,
              child: TbIcon(
                TbIcons.kindForSeverity(alarm.severity),
                size: DesignTokens.iconMedium,
                color: tone.onContainer,
                semanticLabel: l10n.tr(
                  'Mức độ ${l10n.severityChipLabel(alarm.severity)}',
                  '${alarm.severity.label} severity',
                ),
              ),
            );

            final hasActions =
                !alarm.acknowledged ||
                !alarm.cleared ||
                (alarm.dashboardId != null && alarm.dashboardId!.isNotEmpty);
            final heroIcon = widget.embedded
                ? severityIconBox
                : Hero(tag: 'alarm-${alarm.id}', child: severityIconBox);

            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshAll,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: DesignTokens.paddingMedium,
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: DesignTokens.spacing12,
                              children: [
                                // Concise header pill card
                                Container(
                                  key: const Key('alarm-details-header'),
                                  padding: DesignTokens.cardPadding,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        tone.container,
                                        scheme.surfaceContainerLow,
                                      ],
                                    ),
                                    borderRadius:
                                        DesignTokens.borderRadiusLarge,
                                    border: Border.all(
                                      color: tone.accent.withValues(
                                        alpha: 0.35,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: DesignTokens.spacing12,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          heroIcon,
                                          const SizedBox(
                                            width: DesignTokens.spacing12,
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              spacing: DesignTokens.spacing4,
                                              children: [
                                                Text(
                                                  alarm.type,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: textTheme.titleMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: tone.onContainer,
                                                      ),
                                                ),
                                                Text(
                                                  alarm.displayOriginator,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: textTheme.bodyMedium
                                                      ?.copyWith(
                                                        color: tone.onContainer,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (widget.embedded)
                                            IconButton(
                                              key: const Key(
                                                'alarm-embedded-refresh-button',
                                              ),
                                              tooltip: l10n.tr(
                                                'Làm mới cảnh báo',
                                                'Refresh alarm',
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth:
                                                    DesignTokens.minTouchTarget,
                                                minHeight:
                                                    DesignTokens.minTouchTarget,
                                              ),
                                              padding: DesignTokens.paddingZero,
                                              icon: const Icon(Icons.refresh),
                                              onPressed: _refreshAll,
                                            ),
                                        ],
                                      ),
                                      Wrap(
                                        spacing: DesignTokens.spacing8,
                                        runSpacing: DesignTokens.spacing8,
                                        children: [
                                          TbStatusBadge.severity(
                                            alarm.severity,
                                          ),
                                          if (alarm.cleared)
                                            TbStatusBadge.cleared()
                                          else
                                            TbStatusBadge(
                                              label: alarm.acknowledged
                                                  ? l10n.tr('ĐÃ XN', 'ACK')
                                                  : l10n.tr('CHƯA XN', 'UNACK'),
                                              icon: alarm.acknowledged
                                                  ? TbIconKind.statusCleared
                                                  : TbIconKind.navAlarms,
                                              tone: alarm.acknowledged
                                                  ? TbStatusTone.online
                                                  : TbStatusTone.warning,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),

                                if (hasActions)
                                  TbSectionCard(
                                    title: l10n.tr('Thao tác', 'Actions'),
                                    child: Wrap(
                                      spacing: DesignTokens.spacing8,
                                      runSpacing: DesignTokens.spacing8,
                                      children: [
                                        if (!alarm.acknowledged)
                                          FilledButton.tonalIcon(
                                            key: const Key('alarm-ack-button'),
                                            onPressed: _mutating
                                                ? null
                                                : () => _confirmAndRun(
                                                    title: l10n.tr(
                                                      'Xác nhận cảnh báo?',
                                                      'Acknowledge alarm?',
                                                    ),
                                                    actionLabel: l10n.tr(
                                                      'Xác nhận',
                                                      'Acknowledge',
                                                    ),
                                                    confirmKeyId: 'acknowledge',
                                                    action: () => ref
                                                        .read(
                                                          alarmDetailsProvider(
                                                            widget.id,
                                                          ).notifier,
                                                        )
                                                        .acknowledge(),
                                                    successText:
                                                        l10n.alarmAcknowledged,
                                                  ),
                                            icon: const Icon(
                                              Icons.check,
                                              size: DesignTokens.iconSmall,
                                            ),
                                            label: Text(
                                              l10n.tr(
                                                'Xác nhận',
                                                'Acknowledge',
                                              ),
                                            ),
                                          ),
                                        if (!alarm.cleared)
                                          FilledButton.icon(
                                            key: const Key(
                                              'alarm-clear-button',
                                            ),
                                            onPressed: _mutating
                                                ? null
                                                : () => _confirmAndRun(
                                                    title: l10n.tr(
                                                      'Xóa cảnh báo?',
                                                      'Clear alarm?',
                                                    ),
                                                    actionLabel: l10n.tr(
                                                      'Xóa',
                                                      'Clear',
                                                    ),
                                                    confirmKeyId: 'clear',
                                                    action: () => ref
                                                        .read(
                                                          alarmDetailsProvider(
                                                            widget.id,
                                                          ).notifier,
                                                        )
                                                        .clear(),
                                                    successText:
                                                        l10n.alarmCleared,
                                                  ),
                                            icon: const Icon(
                                              Icons.done_all,
                                              size: DesignTokens.iconSmall,
                                            ),
                                            label: Text(
                                              l10n.tr('Xóa', 'Clear'),
                                            ),
                                          ),
                                        if (ref.watch(
                                              canAccessAdminDebugDashboardsProvider,
                                            ) &&
                                            alarm.dashboardId != null &&
                                            alarm.dashboardId!.isNotEmpty)
                                          OutlinedButton.icon(
                                            onPressed: () {
                                              final router = GoRouter.maybeOf(
                                                context,
                                              );
                                              router?.push(
                                                AppRoutes.dashboardDetailsPath(
                                                  alarm.dashboardId!,
                                                ),
                                              );
                                            },
                                            icon: TbIcon(
                                              TbIconKind.dashboardTile,
                                              size: DesignTokens.iconSmall,
                                              color: scheme.primary,
                                            ),
                                            label: Text(
                                              l10n.tr(
                                                'Bảng điều khiển',
                                                'Dashboard',
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                TbSectionCard(
                                  title: l10n.tr('Người phụ trách', 'Assignee'),
                                  child: TbListRow(
                                    key: const Key('alarm-assignee-tile'),
                                    leading: UserInfoAvatarWidget(
                                      shortName: _initialsFromName(
                                        alarm.assigneeName,
                                      ),
                                      semanticLabel: alarm.assigneeName != null
                                          ? l10n.tr(
                                              'Giao cho ${alarm.assigneeName}',
                                              'Assigned to ${alarm.assigneeName}',
                                            )
                                          : l10n.tr('Chưa gán', 'Unassigned'),
                                    ),
                                    title:
                                        alarm.assigneeName ??
                                        l10n.tr('Chưa gán', 'Unassigned'),
                                    meta:
                                        alarm.assigneeEmail ??
                                        l10n.tr('Chạm để gán', 'Tap to assign'),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: _mutating
                                        ? null
                                        : () => _openAssigneePicker(alarm),
                                  ),
                                ),
                                TbSectionCard(
                                  title: l10n.tr(
                                    'Dòng thời gian & chi tiết',
                                    'Timeline & details',
                                  ),
                                  child: Column(
                                    children: [
                                      TbKvRow(
                                        label: l10n.tr('Đã tạo', 'Created'),
                                        value: _formatTs(alarm.createdTime),
                                      ),
                                      if (alarm.ackTs > 0)
                                        TbKvRow(
                                          label: l10n.tr(
                                            'Đã xác nhận',
                                            'Acknowledged',
                                          ),
                                          value: _formatTs(alarm.ackTs),
                                        ),
                                      if (alarm.clearTs > 0)
                                        TbKvRow(
                                          label: l10n.tr('Đã xóa', 'Cleared'),
                                          value: _formatTs(alarm.clearTs),
                                        ),
                                      if (alarm.originator != null)
                                        TbKvRow(
                                          label: l10n.tr(
                                            'Nguồn phát',
                                            'Originator',
                                          ),
                                          value: alarm
                                              .originator!
                                              .entityType
                                              .wireValue,
                                        ),
                                      for (final entry in alarm.details.entries)
                                        TbKvRow(
                                          label: entry.key,
                                          value: '${entry.value}',
                                        ),
                                    ],
                                  ),
                                ),
                                TbSectionCard(
                                  title: l10n.tr('Hoạt động', 'Activity'),
                                  trailing: IconButton(
                                    key: const Key(
                                      'alarm-activity-refresh-button',
                                    ),
                                    tooltip: l10n.tr(
                                      'Làm mới hoạt động',
                                      'Refresh activity',
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: DesignTokens.minTouchTarget,
                                      minHeight: DesignTokens.minTouchTarget,
                                    ),
                                    padding: DesignTokens.paddingZero,
                                    icon: const Icon(Icons.refresh),
                                    onPressed: () => ref.invalidate(
                                      alarmCommentsProvider(widget.id),
                                    ),
                                  ),
                                  child: commentsAsync.when(
                                    loading: () =>
                                        const TbShimmerList(itemCount: 2),
                                    error: (err, _) => TbEmptyState(
                                      icon: TbIconKind.severityCritical,
                                      title: l10n.tr(
                                        'Không tải được hoạt động',
                                        'Activity unavailable',
                                      ),
                                      subtitle: err is TbFailure
                                          ? err.message
                                          : err.toString(),
                                      isError: true,
                                      actionLabel: l10n.retry,
                                      onAction: () => ref.invalidate(
                                        alarmCommentsProvider(widget.id),
                                      ),
                                    ),
                                    data: (commentsState) {
                                      if (commentsState.items.isEmpty) {
                                        return TbEmptyState(
                                          icon: TbIconKind.auditLog,
                                          title: l10n.tr(
                                            'Chưa có hoạt động',
                                            'No activity yet',
                                          ),
                                        );
                                      }
                                      return Column(
                                        spacing: DesignTokens.spacing8,
                                        children: [
                                          for (final comment
                                              in commentsState.items)
                                            _AlarmCommentTile(
                                              comment: comment,
                                              formattedTime: _formatTs(
                                                comment.createdTime,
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
                      ],
                    ),
                  ),
                ),
                // Pinned comment composer
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(
                      DesignTokens.spacing16,
                      DesignTokens.spacing8,
                      DesignTokens.spacing8,
                      DesignTokens.spacing8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      border: Border(
                        top: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('alarm-comment-input'),
                            controller: _commentController,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _submitComment(),
                            decoration: InputDecoration(
                              hintText: l10n.tr(
                                'Thêm bình luận...',
                                'Add comment...',
                              ),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing8),
                        IconButton(
                          key: const Key('alarm-comment-send-button'),
                          tooltip: l10n.tr('Gửi bình luận', 'Send comment'),
                          constraints: const BoxConstraints(
                            minWidth: DesignTokens.minTouchTarget,
                            minHeight: DesignTokens.minTouchTarget,
                          ),
                          icon: const Icon(Icons.send),
                          onPressed: _postingComment ? null : _submitComment,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AlarmCommentTile extends StatelessWidget {
  const _AlarmCommentTile({required this.comment, required this.formattedTime});

  final TbAlarmComment comment;
  final String formattedTime;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: DesignTokens.paddingSmall,
      decoration: BoxDecoration(
        color: comment.isSystem
            ? scheme.surfaceContainerLowest
            : scheme.surfaceContainerLow,
        borderRadius: DesignTokens.borderRadiusMedium,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (comment.isSystem)
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: DesignTokens.borderRadiusRound,
              ),
              alignment: Alignment.center,
              child: TbIcon(
                TbIconKind.auditLog,
                size: DesignTokens.iconSmall,
                color: scheme.onSurfaceVariant,
              ),
            )
          else
            UserInfoAvatarWidget(shortName: comment.initials),
          const SizedBox(width: DesignTokens.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: DesignTokens.spacing2,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      Expanded(
                        child: Text(
                          comment.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      // Time scales down on narrow (280dp) or 2x-text rows.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.6,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            formattedTime,
                            style: TbTextStyles.tabular(
                              textTheme.labelSmall ?? TbTextStyles.labelSmall,
                            ).copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  comment.text,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AssigneePickerSheet extends ConsumerStatefulWidget {
  const _AssigneePickerSheet({required this.alarmId, this.currentAssigneeId});

  final String alarmId;
  final String? currentAssigneeId;

  @override
  ConsumerState<_AssigneePickerSheet> createState() =>
      _AssigneePickerSheetState();
}

class _AssigneePickerSheetState extends ConsumerState<_AssigneePickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final assigneesAsync = ref.watch(
      alarmAssigneesProvider((alarmId: widget.alarmId, search: _search)),
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        bottomInset + DesignTokens.spacing16,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: DesignTokens.spacing12,
          children: [
            Text(
              l10n.tr('Gán cảnh báo', 'Assign alarm'),
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            TextField(
              key: const Key('assignee-search-input'),
              controller: _searchController,
              onChanged: (value) => setState(() => _search = value.trim()),
              decoration: InputDecoration(
                hintText: l10n.tr('Tìm người dùng', 'Search user'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
            ),
            ListTile(
              key: const Key('assignee-unassign-option'),
              minTileHeight: DesignTokens.minTouchTarget,
              leading: const Icon(Icons.person_off_outlined),
              title: Text(l10n.tr('Chưa gán', 'Unassigned')),
              trailing: widget.currentAssigneeId == null
                  ? const Icon(Icons.check)
                  : null,
              onTap: () =>
                  Navigator.of(context).pop((unassign: true, user: null)),
            ),
            Flexible(
              child: assigneesAsync.when(
                loading: () => const SingleChildScrollView(
                  child: TbShimmerList(itemCount: 3),
                ),
                error: (err, _) => TbEmptyState(
                  icon: TbIconKind.severityCritical,
                  title: l10n.tr(
                    'Không tải được người dùng',
                    'Failed to load users',
                  ),
                  subtitle: err is TbFailure ? err.message : err.toString(),
                  isError: true,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(
                    alarmAssigneesProvider((
                      alarmId: widget.alarmId,
                      search: _search,
                    )),
                  ),
                ),
                data: (users) {
                  if (users.isEmpty) {
                    return TbEmptyState(
                      icon: TbIconKind.customerOrg,
                      title: l10n.tr(
                        'Không có người dùng phù hợp',
                        'No matching users',
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: users.length,
                    itemBuilder: (context, index) {
                      final user = users[index];
                      final initials = user.displayName.isNotEmpty
                          ? user.displayName.substring(0, 1).toUpperCase()
                          : 'U';
                      return ListTile(
                        key: Key('assignee-option-${user.id}'),
                        minTileHeight: DesignTokens.minTouchTarget,
                        leading: UserInfoAvatarWidget(shortName: initials),
                        title: Text(
                          user.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          user.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: widget.currentAssigneeId == user.id
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.of(
                          context,
                        ).pop((unassign: false, user: user)),
                      );
                    },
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
