import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/notification_repository.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoNotificationRepository(ref.read(notificationsProvider));
  }
  return RestNotificationRepository(client: ref.watch(tbApiClientProvider));
});

/// Paginated notifications controller with mark-read, mark-all-read, delete, and race guard.
class NotificationsListNotifier
    extends PagedListNotifier<TbNotification, bool> {
  @override
  String get queryName => 'notifications';

  @override
  Future<PageData<TbNotification>> fetchPage(
    int page,
    bool arg,
    CancelToken cancelToken,
  ) => ref
      .read(notificationRepositoryProvider)
      .getNotifications(
        PageQuery(page: page, pageSize: 20),
        unreadOnly: arg,
        cancelToken: cancelToken,
      );
  Future<void> markAsRead(String notificationId) async {
    await ref.read(notificationRepositoryProvider).markAsRead(notificationId);
    final current = state.valueOrNull;
    if (current != null) {
      final updated = [
        for (final n in current.items)
          if (n.id == notificationId) n.copyWith(isRead: true) else n,
      ];
      state = AsyncData(
        current.copyWith(
          items: arg ? updated.where((n) => !n.isRead).toList() : updated,
        ),
      );
    }
    ref.invalidate(notificationsListProvider(!arg));
    ref.invalidate(unreadNotificationsCountProvider);
  }

  Future<void> markAllAsRead() async {
    await ref.read(notificationRepositoryProvider).markAllAsRead();
    final current = state.valueOrNull;
    if (current != null) {
      final updated = arg
          ? const <TbNotification>[]
          : [for (final n in current.items) n.copyWith(isRead: true)];
      state = AsyncData(current.copyWith(items: updated));
    }
    ref.invalidate(notificationsListProvider(!arg));
    ref.invalidate(unreadNotificationsCountProvider);
  }

  Future<void> deleteNotification(String notificationId) async {
    await ref
        .read(notificationRepositoryProvider)
        .deleteNotification(notificationId);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          items: current.items.where((n) => n.id != notificationId).toList(),
          totalElements: (current.totalElements - 1).clamp(0, 1 << 30),
        ),
      );
    }
    ref.invalidate(notificationsListProvider(!arg));
    ref.invalidate(unreadNotificationsCountProvider);
  }
}

final notificationsListProvider = AsyncNotifierProvider.autoDispose
    .family<NotificationsListNotifier, PagedListState<TbNotification>, bool>(
      NotificationsListNotifier.new,
    );

/// Live unread notification count stream (WS `NOTIFICATIONS_COUNT` in Live mode,
/// direct repository query in Demo mode invalidated on notification mutations).
final unreadNotificationsCountProvider = StreamProvider.autoDispose<int>((ref) {
  final mode = ref.watch(serverConfigProvider.select((s) => s.mode));
  final repo = ref.watch(notificationRepositoryProvider);

  if (mode == SessionMode.demo) {
    return Stream<int>.fromFuture(repo.getUnreadCount());
  }

  final ws = ref.watch(telemetryWsServiceProvider);
  return _liveUnreadCountStream(repo: repo, ws: ws);
});

Stream<int> _liveUnreadCountStream({
  required NotificationRepository repo,
  required TbWebSocketService ws,
}) async* {
  final initialCount = await repo.getUnreadCount();
  yield initialCount;

  final stream = ws.subscribe(type: WsCommandType.notificationsCount);
  await for (final frame in stream) {
    final count = (frame['totalUnreadCount'] as num?)?.toInt();
    if (count != null) {
      yield count;
    }
  }
}

class NotificationSettingsNotifier
    extends AutoDisposeAsyncNotifier<TbUserNotificationSettings> {
  @override
  Future<TbUserNotificationSettings> build() {
    return ref.watch(notificationRepositoryProvider).getNotificationSettings();
  }

  Future<void> save(TbUserNotificationSettings settings) async {
    final saved = await ref
        .read(notificationRepositoryProvider)
        .saveNotificationSettings(settings);
    state = AsyncData(saved);
  }
}

final notificationSettingsProvider =
    AsyncNotifierProvider.autoDispose<
      NotificationSettingsNotifier,
      TbUserNotificationSettings
    >(NotificationSettingsNotifier.new);
