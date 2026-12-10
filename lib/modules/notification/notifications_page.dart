import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_reveal_on_mount.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Notifications inbox screen with All/Unread filter, mark-all-read action,
/// multi-select delete/mark-read, Dismissible swipe delete, and live WS sync.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final ScrollController _scrollController = ScrollController();
  NotificationFilter _filter = NotificationFilter.all;
  bool get _unreadOnly => _filter == NotificationFilter.unread;
  final Set<String> _selectedIds = <String>{};
  // Bumped when a swipe delete fails, so the restored row is a new Dismissible.
  int _dismissEpoch = 0;

  bool get _isSelectionMode => _selectedIds.isNotEmpty;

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
      ref.read(notificationsListProvider(_unreadOnly).notifier).loadNextPage();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedIds.clear();
    });
  }

  NotificationsListNotifier get _notifier =>
      ref.read(notificationsListProvider(_unreadOnly).notifier);

  /// Awaits [action]; on error shows why in a SnackBar. True when it worked.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is TbFailure ? error.message : error.toString(),
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _markSelectedAsRead() async {
    final unread = {
      for (final n
          in ref
                  .read(notificationsListProvider(_unreadOnly))
                  .valueOrNull
                  ?.items ??
              const <TbNotification>[])
        if (!n.isRead) n.id,
    };
    final ids = _selectedIds.where(unread.contains).toList();
    _clearSelection();
    await _run(() async {
      for (final id in ids) {
        await _notifier.markAsRead(id);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList();
    _clearSelection();
    await _run(() async {
      for (final id in ids) {
        await _notifier.deleteNotification(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final unreadTotal =
        ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final notificationsAsync = ref.watch(
      notificationsListProvider(_unreadOnly),
    );

    final failure = notificationsAsync.error;
    final unavailable =
        failure is TbFailure && failure.type == TbFailureType.notFound;

    final PreferredSizeWidget appBar = _isSelectionMode
        ? AppBar(
            leading: IconButton(
              tooltip: l10n.tr('Bỏ chọn', 'Cancel selection'),
              constraints: const BoxConstraints(
                minWidth: DesignTokens.minTouchTarget,
                minHeight: DesignTokens.minTouchTarget,
              ),
              icon: const Icon(Icons.close),
              onPressed: _clearSelection,
            ),
            title: Text(
              l10n.tr(
                'Đã chọn ${_selectedIds.length}',
                '${_selectedIds.length} selected',
              ),
            ),
            actions: [
              IconButton(
                tooltip: l10n.tr(
                  'Đánh dấu đã đọc mục chọn',
                  'Mark selected as read',
                ),
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.mark_email_read_outlined),
                onPressed: _markSelectedAsRead,
              ),
              IconButton(
                tooltip: l10n.tr('Xóa mục đã chọn', 'Delete selected'),
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.delete_outline),
                onPressed: _deleteSelected,
              ),
            ],
          )
        : TbAppBar(
            canGoBack: true,
            title: Text(l10n.notificationsTitle),
            actions: [
              if (!unavailable)
                IconButton(
                  tooltip: l10n.tr(
                    'Đánh dấu tất cả đã đọc',
                    'Mark all as read',
                  ),
                  constraints: const BoxConstraints(
                    minWidth: DesignTokens.minTouchTarget,
                    minHeight: DesignTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.done_all_rounded),
                  onPressed: () => _run(() => _notifier.markAllAsRead()),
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
                if (!unavailable)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing16,
                      vertical: DesignTokens.spacing8,
                    ),
                    child: SegmentedButton<NotificationFilter>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment<NotificationFilter>(
                          value: NotificationFilter.all,
                          label: Text(l10n.all),
                          icon: const Icon(Icons.inbox_outlined),
                        ),
                        ButtonSegment<NotificationFilter>(
                          value: NotificationFilter.unread,
                          label: Text(l10n.tr('Chưa đọc', 'Unread')),
                          icon: const Icon(Icons.mark_email_unread_outlined),
                        ),
                        ButtonSegment<NotificationFilter>(
                          value: NotificationFilter.read,
                          label: Text(l10n.tr('Đã đọc', 'Read')),
                          icon: const Icon(Icons.drafts_outlined),
                        ),
                      ],
                      selected: {_filter},
                      onSelectionChanged: (selected) {
                        setState(() {
                          _filter = selected.first;
                          _clearSelection();
                        });
                      },
                    ),
                  ),
                Expanded(
                  child: notificationsAsync.when(
                    error: (error, _) {
                      final failure = error is TbFailure ? error : null;
                      final is403 =
                          failure?.type == TbFailureType.permissionDenied;
                      final isMissing = failure?.type == TbFailureType.notFound;
                      final unread = unreadTotal;
                      if (isMissing) {
                        return TbEmptyState(
                          icon: TbIconKind.notificationInbox,
                          title: l10n.tr(
                            'Thông báo không khả dụng',
                            'Notifications unavailable',
                          ),
                          subtitle: unread > 0
                              ? l10n.tr(
                                  'Bạn có $unread thông báo chưa đọc. Máy chủ này không cung cấp danh sách thông báo cho ứng dụng.',
                                  'You have $unread unread. This server does not provide a notification list to the app.',
                                )
                              : l10n.tr(
                                  'Máy chủ này không cung cấp danh sách thông báo cho ứng dụng.',
                                  'This server does not provide a notification list to the app.',
                                ),
                        );
                      }
                      return TbEmptyState(
                        icon: TbIconKind.notificationInbox,
                        title: is403
                            ? l10n.accessRestricted
                            : l10n.tr(
                                'Không tải được thông báo',
                                'Failed to load notifications',
                              ),
                        subtitle: is403
                            ? l10n.tr(
                                'Bạn không có quyền xem thông báo.',
                                'You do not have permission to view notifications.',
                              )
                            : (failure?.message ?? error.toString()),
                        actionLabel: is403 ? null : l10n.retry,
                        onAction: is403
                            ? null
                            : () => ref
                                  .read(
                                    notificationsListProvider(
                                      _unreadOnly,
                                    ).notifier,
                                  )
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
                      final visible = notificationsForFilter(
                        pagedState.items,
                        _filter,
                      );
                      if (visible.isEmpty &&
                          _filter == NotificationFilter.read) {
                        // Read items may sit on a later page: keep loading
                        // instead of claiming there are none.
                        if (pagedState.hasNext) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              ref
                                  .read(
                                    notificationsListProvider(false).notifier,
                                  )
                                  .loadNextPage();
                            }
                          });
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(DesignTokens.spacing16),
                              child: CircularProgressIndicator(),
                            ),
                          );
                        }
                      }
                      if (visible.isEmpty) {
                        return TbEmptyState(
                          icon: TbIconKind.notificationInbox,
                          title: switch (_filter) {
                            NotificationFilter.unread => l10n.tr(
                              'Không có thông báo chưa đọc',
                              'No unread notifications',
                            ),
                            NotificationFilter.read => l10n.tr(
                              'Chưa có thông báo đã đọc',
                              'No read notifications',
                            ),
                            NotificationFilter.all => l10n.tr(
                              'Hộp thư trống',
                              'Inbox is empty',
                            ),
                          },
                          subtitle: switch (_filter) {
                            NotificationFilter.unread => l10n.tr(
                              'Bạn đã đọc hết! Hãy kiểm tra lại sau.',
                              'All caught up! Check back later.',
                            ),
                            NotificationFilter.read => l10n.tr(
                              'Thông báo đã mở hoặc đánh dấu đã đọc sẽ hiện tại đây.',
                              'Notifications you open or mark as read appear here.',
                            ),
                            NotificationFilter.all =>
                              unreadTotal > 0
                                  ? l10n.tr(
                                      'Bạn có $unreadTotal chưa đọc. Máy chủ này không trả về danh sách cho ứng dụng.',
                                      'You have $unreadTotal unread. This server does not return the list to the app.',
                                    )
                                  : l10n.tr(
                                      'Cảnh báo và tin nhắn hệ thống sẽ hiển thị tại đây.',
                                      'System alerts and messages will arrive here.',
                                    ),
                          },
                          // Every empty state offers exactly one action.
                          actionLabel: _filter == NotificationFilter.all
                              ? l10n.refresh
                              : l10n.tr('Xem tất cả', 'Show all'),
                          onAction: _filter == NotificationFilter.all
                              ? () => ref
                                    .read(
                                      notificationsListProvider(
                                        _unreadOnly,
                                      ).notifier,
                                    )
                                    .refresh()
                              : () => setState(
                                  () => _filter = NotificationFilter.all,
                                ),
                        );
                      }
                      final rows = groupNotificationsByDay(
                        visible,
                        DateTime.now(),
                        todayLabel: l10n.tr('Hôm nay', 'Today'),
                        yesterdayLabel: l10n.tr('Hôm qua', 'Yesterday'),
                      );

                      final unreadCount = pagedState.items
                          .where((n) => !n.isRead)
                          .length;
                      return TbRevealOnMount(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _NotificationsSummary(
                              unread: unreadCount,
                              total: pagedState.items.length,
                            ),
                            Expanded(
                              child: RefreshIndicator(
                                onRefresh: () => ref
                                    .read(
                                      notificationsListProvider(
                                        _unreadOnly,
                                      ).notifier,
                                    )
                                    .refresh(),
                                child: ListView.separated(
                                  controller: _scrollController,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.fromLTRB(
                                    DesignTokens.spacing16,
                                    DesignTokens.spacing4,
                                    DesignTokens.spacing16,
                                    DesignTokens.bottomScrollPadding(context),
                                  ),
                                  itemCount:
                                      rows.length +
                                      (pagedState.isLoadingMore ? 1 : 0),
                                  separatorBuilder: (_, _) => const SizedBox(
                                    height: DesignTokens.spacing8,
                                  ),
                                  itemBuilder: (context, index) {
                                    if (index >= rows.length) {
                                      return const Center(
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                            vertical: DesignTokens.spacing16,
                                          ),
                                          child: CircularProgressIndicator(),
                                        ),
                                      );
                                    }

                                    final row = rows[index];
                                    if (row is String) {
                                      return Semantics(
                                        header: true,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: DesignTokens.spacing8,
                                            bottom: DesignTokens.spacing4,
                                          ),
                                          child: Text(
                                            row,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.labelLarge,
                                          ),
                                        ),
                                      );
                                    }
                                    final notification = row as TbNotification;
                                    final isSelected = _selectedIds.contains(
                                      notification.id,
                                    );

                                    return TbStaggeredEntry(
                                      index: index,
                                      child: Dismissible(
                                        key: ValueKey((
                                          notification.id,
                                          _dismissEpoch,
                                        )),
                                        direction: DismissDirection.endToStart,
                                        background: Container(
                                          alignment: Alignment.centerRight,
                                          padding: const EdgeInsets.only(
                                            right: DesignTokens.spacing20,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.error,
                                            borderRadius:
                                                DesignTokens.borderRadiusLarge,
                                          ),
                                          child: Icon(
                                            Icons.delete_outline,
                                            color: scheme.onError,
                                          ),
                                        ),
                                        onDismissed: (_) async {
                                          final ok = await _run(
                                            () => _notifier.deleteNotification(
                                              notification.id,
                                            ),
                                          );
                                          if (!ok && mounted) {
                                            setState(() => _dismissEpoch++);
                                          }
                                        },
                                        child: _NotificationCard(
                                          notification: notification,
                                          isSelected: isSelected,
                                          isSelectionMode: _isSelectionMode,
                                          onTap: () {
                                            if (_isSelectionMode) {
                                              _toggleSelection(notification.id);
                                            } else if (!notification.isRead) {
                                              _run(
                                                () => _notifier.markAsRead(
                                                  notification.id,
                                                ),
                                              );
                                            }
                                          },
                                          onLongPress: () =>
                                              _toggleSelection(notification.id),
                                        ),
                                      ),
                                    );
                                  },
                                ),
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
        ),
      ),
    );
  }
}

/// Highlighted inbox header: animated unread count and total chip.
class _NotificationsSummary extends StatelessWidget {
  const _NotificationsSummary({required this.unread, required this.total});

  final int unread;
  final int total;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final numberStyle = (textTheme.headlineSmall ?? const TextStyle()).copyWith(
      color: scheme.onPrimaryContainer,
      fontWeight: FontWeight.w700,
    );

    return Container(
      key: const Key('notifications-summary'),
      margin: const EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing4,
        DesignTokens.spacing16,
        DesignTokens.spacing8,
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
              TbIconKind.notificationInbox,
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
                  key: const Key('notifications-summary-unread'),
                  value: unread,
                  style: numberStyle,
                ),
                Text(
                  l10n.tr('chưa đọc', 'unread'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: DesignTokens.borderRadiusLarge,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing8,
                      vertical: DesignTokens.spacing2,
                    ),
                    child: TbAnimatedNumber(
                      key: const Key('notifications-summary-total'),
                      value: total,
                      suffix: l10n.tr(' tổng', ' total'),
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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

const double _kTileSize = 44;

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.isSelected,
    required this.isSelectionMode,
    required this.onTap,
    required this.onLongPress,
  });

  final TbNotification notification;
  final bool isSelected;
  final bool isSelectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);

    final formattedTime = notification.createdTime > 0
        ? DateFormat.MMMd().add_jm().format(
            DateTime.fromMillisecondsSinceEpoch(notification.createdTime),
          )
        : '';
    final meta = [
      formattedTime,
      notification.deliveryMethod,
    ].where((e) => e.isNotEmpty).join(' · ');

    final isUnread = !notification.isRead;
    // Tile: severity container when present, else primaryContainer while
    // unread; read rows fall back to a muted neutral tile.
    final (tileBg, tileFg, iconKind) = notification.severity != null
        ? switch (notification.severity!) {
            AlarmSeverity.critical => (
              statusColors.criticalContainer,
              statusColors.onCriticalContainer,
              TbIconKind.severityCritical,
            ),
            AlarmSeverity.major => (
              statusColors.majorContainer,
              statusColors.onMajorContainer,
              TbIconKind.severityMajor,
            ),
            AlarmSeverity.minor => (
              statusColors.minorContainer,
              statusColors.onMinorContainer,
              TbIconKind.severityMinor,
            ),
            AlarmSeverity.warning => (
              statusColors.warningContainer,
              statusColors.onWarningContainer,
              TbIconKind.severityWarning,
            ),
            AlarmSeverity.indeterminate => (
              statusColors.indeterminateContainer,
              statusColors.onIndeterminateContainer,
              TbIconKind.severityIndeterminate,
            ),
          }
        : isUnread
        ? (
            scheme.primaryContainer,
            scheme.onPrimaryContainer,
            TbIconKind.notificationInbox,
          )
        : (
            scheme.surfaceContainerHighest,
            scheme.onSurfaceVariant,
            TbIconKind.notificationInbox,
          );

    final cardColor = isSelected
        ? scheme.primaryContainer.withValues(alpha: 0.5)
        : isUnread
        ? scheme.primaryContainer.withValues(alpha: 0.25)
        : scheme.surfaceContainerLow;

    return Semantics(
      button: true,
      label: l10n.tr(
        'Thông báo ${notification.subject}${notification.isRead ? ", đã đọc" : ", chưa đọc"}',
        'Notification ${notification.subject}${notification.isRead ? ", read" : ", unread"}',
      ),
      child: Material(
        color: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(
            color: isSelected || isUnread
                ? scheme.primary
                : scheme.outlineVariant,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: TbListRow(
            title: notification.subject,
            meta: meta,
            leading: SizedBox(
              width: _kTileSize,
              height: _kTileSize,
              child: isSelectionMode
                  ? Checkbox(value: isSelected, onChanged: (_) => onTap())
                  : DecoratedBox(
                      key: ValueKey('notification-tile-${notification.id}'),
                      decoration: BoxDecoration(
                        color: tileBg,
                        borderRadius: DesignTokens.borderRadiusLarge,
                      ),
                      child: Center(
                        child: TbIcon(
                          iconKind,
                          size: DesignTokens.iconMedium,
                          color: tileFg,
                        ),
                      ),
                    ),
            ),
            trailing: isUnread
                ? TbStatusBadge(
                    key: ValueKey('notification-unread-${notification.id}'),
                    label: l10n.tr('MỚI', 'NEW'),
                    icon: TbIconKind.notificationInbox,
                    tone: TbStatusTone.indeterminate,
                    compact: true,
                  )
                : Icon(
                    Icons.done_all_rounded,
                    size: DesignTokens.iconSmall,
                    color: scheme.onSurfaceVariant,
                  ),
          ),
        ),
      ),
    );
  }
}

enum NotificationFilter { all, unread, read }

/// The loaded notifications the [filter] shows. Read is filtered from what is
/// already loaded, so callers must page on when this is empty.
List<TbNotification> notificationsForFilter(
  List<TbNotification> items,
  NotificationFilter filter,
) => switch (filter) {
  NotificationFilter.all => items,
  NotificationFilter.unread => items.where((n) => !n.isRead).toList(),
  NotificationFilter.read => items.where((n) => n.isRead).toList(),
};

/// Groups [items] under [todayLabel], [yesterdayLabel] or a date header, newest first.
/// Returns header strings and notifications in one list.
List<Object> groupNotificationsByDay(
  List<TbNotification> items,
  DateTime now, {
  String todayLabel = 'Today',
  String yesterdayLabel = 'Yesterday',
}) {
  final dateFormat = DateFormat.yMMMd();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final sorted = [...items]
    ..sort((a, b) => b.createdTime.compareTo(a.createdTime));
  final rows = <Object>[];
  String? lastHeader;
  for (final n in sorted) {
    final when = DateTime.fromMillisecondsSinceEpoch(n.createdTime);
    final day = DateTime(when.year, when.month, when.day);
    final header = day == today
        ? todayLabel
        : day == yesterday
        ? yesterdayLabel
        : dateFormat.format(day);
    if (header != lastHeader) {
      rows.add(header);
      lastHeader = header;
    }
    rows.add(n);
  }
  return rows;
}
