import 'dart:async';

import 'package:dio/dio.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/notification_repository.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/modules/notification/notifications_page.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';

class _FakeNotificationRepo implements NotificationRepository {
  _FakeNotificationRepo({List<TbNotification>? initial})
    : items = initial ?? [];

  List<TbNotification> items;
  TbFailure? throwFailure;
  TbFailure? markFailure;
  TbFailure? deleteFailure;
  TbFailure? markAllFailure;
  Completer<void>? deleteGate;
  Completer<void>? markGate;
  // One-shot: the next getNotifications answers with what it saw at call time,
  // but only after this completes.
  Completer<void>? getGate;
  int markAsReadCalls = 0;
  int markAllAsReadCalls = 0;
  int deleteCalls = 0;

  @override
  Future<PageData<TbNotification>> getNotifications(
    PageQuery query, {
    bool unreadOnly = false,
    CancelToken? cancelToken,
  }) async {
    if (throwFailure != null) throw throwFailure!;
    final gate = getGate;
    getGate = null;

    final filtered = items.where((n) {
      if (unreadOnly && n.isRead) return false;
      return true;
    }).toList();

    await gate?.future;
    return PageData<TbNotification>(
      data: filtered,
      totalPages: 1,
      totalElements: filtered.length,
      hasNext: false,
    );
  }

  @override
  Future<int> getUnreadCount() async => items.where((n) => !n.isRead).length;

  @override
  Future<void> markAsRead(String notificationId) async {
    markAsReadCalls++;
    await markGate?.future;
    if (markFailure != null) throw markFailure!;
    final idx = items.indexWhere((n) => n.id == notificationId);
    if (idx != -1) {
      items[idx] = items[idx].copyWith(isRead: true);
    }
  }

  @override
  Future<void> markAllAsRead() async {
    markAllAsReadCalls++;
    if (markAllFailure != null) throw markAllFailure!;
    items = [for (final n in items) n.copyWith(isRead: true)];
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    deleteCalls++;
    await deleteGate?.future;
    if (deleteFailure != null) throw deleteFailure!;
    items.removeWhere((n) => n.id == notificationId);
  }

  @override
  Future<TbUserNotificationSettings> getNotificationSettings() async =>
      const TbUserNotificationSettings();

  @override
  Future<TbUserNotificationSettings> saveNotificationSettings(
    TbUserNotificationSettings settings,
  ) async => settings;

  @override
  Future<void> registerMobileSession(String fcmToken) async {}

  @override
  Future<void> removeMobileSession(String fcmToken) async {}
}

final _sampleNotifications = [
  const TbNotification(
    id: 'n-1',
    subject: 'Critical: Inverter Offline',
    text: 'Solar Inverter 01 lost connection',
    createdTime: 1700000000000,
    isRead: false,
    severity: AlarmSeverity.critical,
  ),
  const TbNotification(
    id: 'n-2',
    subject: 'System Maintenance Scheduled',
    text: 'Upgrades planned for Sunday at midnight',
    createdTime: 1700000100000,
    isRead: true,
  ),
];

const _busy = TbFailure(
  type: TbFailureType.serverError,
  message: 'Server busy',
);
const _denied = TbFailure(
  type: TbFailureType.permissionDenied,
  message: 'Not allowed',
);

List<TbNotification> _twoUnread() => [
  const TbNotification(
    id: 'a',
    subject: 'Alpha',
    text: '',
    createdTime: 1700000100000,
    isRead: false,
  ),
  const TbNotification(
    id: 'b',
    subject: 'Bravo',
    text: '',
    createdTime: 1700000000000,
    isRead: false,
  ),
];

void main() {
  Widget buildApp({
    required NotificationRepository repo,
    ThemeData? theme,
    double textScale = 1.0,
    bool disableAnimations = false,
    List<Override> extraOverrides = const [],
  }) {
    return ProviderScope(
      overrides: [
        ...extraOverrides,
        tbStorageProvider.overrideWithValue(FakeSecureStorage()),
        tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
        tbHttpClientAdapterProvider.overrideWithValue(MockDioAdapter()),
        wsChannelFactoryProvider.overrideWithValue(
          (_) => FakeWebSocketChannel(),
        ),
        notificationRepositoryProvider.overrideWithValue(repo),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: MaterialApp(
          theme: theme ?? tbLightTheme(),
          home: const NotificationsPage(),
        ),
      ),
    );
  }

  group('NotificationsPage', () {
    testWidgets(
      'renders inbox notifications and toggles between All and Unread',
      (tester) async {
        final repo = _FakeNotificationRepo(
          initial: List.of(_sampleNotifications),
        );
        await tester.pumpWidget(buildApp(repo: repo));
        await tester.pumpAndSettle();

        expect(find.text('Notifications'), findsOneWidget);
        expect(find.text('Critical: Inverter Offline'), findsOneWidget);
        expect(find.text('System Maintenance Scheduled'), findsOneWidget);
        expect(find.byType(TbIcon), findsWidgets);

        // Toggle to Unread
        await tester.tap(find.text('Unread'));
        await tester.pumpAndSettle();

        expect(find.text('Critical: Inverter Offline'), findsOneWidget);
        expect(find.text('System Maintenance Scheduled'), findsNothing);
      },
    );

    testWidgets('rows use TbListRow with channel meta and unread badge', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      expect(find.byType(TbListRow), findsNWidgets(2));
      final rows = tester.widgetList<TbListRow>(find.byType(TbListRow));
      for (final row in rows) {
        expect(row.meta, endsWith(' · WEB'));
      }
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('notification-unread-n-2')),
        findsNothing,
      );
      expect(find.byType(TbStatusBadge), findsOneWidget);

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsNothing,
      );
    });

    testWidgets('mark all as read action triggers repository call', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Mark all as read'));
      await tester.pumpAndSettle();

      expect(repo.markAllAsReadCalls, 1);
    });

    testWidgets('tapping an unread notification marks it as read', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      expect(repo.markAsReadCalls, 1);
    });

    testWidgets('marking a row read on the Unread tab removes it', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unread'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      expect(find.text('Critical: Inverter Offline'), findsNothing);
      expect(find.text('No unread notifications'), findsOneWidget);
    });

    testWidgets('a row marked read on All shows under Read', (tester) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read'));
      await tester.pumpAndSettle();

      expect(find.text('Critical: Inverter Offline'), findsOneWidget);
      expect(find.text('System Maintenance Scheduled'), findsOneWidget);
    });

    testWidgets('a failed mark-read keeps the row unread and says why', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..markFailure = const TbFailure(
          type: TbFailureType.serverError,
          message: 'Server busy',
        );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Server busy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsOneWidget,
      );
    });

    testWidgets('a failed mark-read on the Unread tab brings the row back', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..markFailure = _busy;
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unread'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Server busy'), findsOneWidget);
      expect(find.text('Critical: Inverter Offline'), findsOneWidget);
    });

    testWidgets('a failed selection mark-read says why', (tester) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..markFailure = _busy;
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Mark selected as read'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Server busy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsOneWidget,
      );
    });

    testWidgets('selection mark-read skips rows that are already read', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('System Maintenance Scheduled'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Mark selected as read'));
      await tester.pumpAndSettle();

      expect(repo.markAsReadCalls, 1);
    });

    testWidgets('a failed selection delete says why and keeps the row', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..deleteFailure = _denied;
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete selected'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Not allowed'), findsOneWidget);
      expect(find.text('Critical: Inverter Offline'), findsOneWidget);
    });

    testWidgets('a failed mark-all says why', (tester) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..markAllFailure = _busy;
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Mark all as read'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Server busy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsOneWidget,
      );
    });

    testWidgets('a failed delete of A does not undo a read B', (tester) async {
      final repo = _FakeNotificationRepo(initial: _twoUnread())
        ..deleteGate = Completer<void>();
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.fling(find.text('Alpha'), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bravo'));
      await tester.pumpAndSettle();

      repo.deleteFailure = _denied;
      repo.deleteGate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byKey(const ValueKey('notification-unread-b')), findsNothing);
    });

    testWidgets('a late recovery read does not overwrite a later success', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: _twoUnread())
        ..deleteGate = Completer<void>();
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.fling(find.text('Alpha'), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
      repo.markGate = Completer<void>();
      await tester.tap(find.text('Bravo'));
      await tester.pump();

      // A fails; its recovery read is held, and sees B still unread.
      final oldGet = repo.getGate = Completer<void>();
      repo.deleteFailure = _denied;
      repo.deleteGate!.complete();
      await tester.pump();
      await tester.pump();

      // B succeeds and re-reads; then the old read arrives.
      repo.markGate!.complete();
      await tester.pumpAndSettle();
      oldGet.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byKey(const ValueKey('notification-unread-b')), findsNothing);
    });

    testWidgets('a mark-read that fails after mark-all leaves the row read', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..markGate = Completer<void>();
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Critical: Inverter Offline'));
      await tester.pump();
      await tester.tap(find.byTooltip('Mark all as read'));
      await tester.pumpAndSettle();

      repo.markFailure = _busy;
      repo.markGate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Server busy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('notification-unread-n-1')),
        findsNothing,
      );
    });

    testWidgets('swipe delete removes the row before the server answers', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..deleteGate = Completer<void>();
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.fling(
        find.text('Critical: Inverter Offline'),
        const Offset(-600, 0),
        2000,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Critical: Inverter Offline'), findsNothing);

      repo.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Critical: Inverter Offline'), findsNothing);
    });

    testWidgets('a failed swipe delete brings the row back and says why', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: List.of(_sampleNotifications))
        ..deleteFailure = const TbFailure(
          type: TbFailureType.permissionDenied,
          message: 'Not allowed',
        );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.fling(
        find.text('Critical: Inverter Offline'),
        const Offset(-600, 0),
        2000,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Not allowed'), findsOneWidget);
      expect(find.text('Critical: Inverter Offline'), findsOneWidget);
    });

    testWidgets('multi-select mode allows selecting and deleting items', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      // Long press first item to enter multi-select
      await tester.longPress(find.text('Critical: Inverter Offline'));
      await tester.pumpAndSettle();

      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byTooltip('Delete selected'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete selected'));
      await tester.pumpAndSettle();

      expect(repo.deleteCalls, 1);
      expect(find.text('1 selected'), findsNothing);
    });

    testWidgets('empty unread list renders empty state', (tester) async {
      final repo = _FakeNotificationRepo(initial: []);
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      expect(find.byType(TbEmptyState), findsOneWidget);
      expect(find.text('Inbox is empty'), findsOneWidget);
    });

    testWidgets('a server without a notification list says so, with no retry', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: [])
        ..throwFailure = const TbFailure(
          type: TbFailureType.notFound,
          message: 'Not Found',
        );
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      expect(find.text('Notifications unavailable'), findsOneWidget);
      // Nothing to act on when the server has no list.
      expect(find.byTooltip('Mark all as read'), findsNothing);
      expect(find.text('Unread'), findsNothing);
      expect(
        find.text(
          'This server does not provide a notification list to the app.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('empty inbox explains unread items the list cannot show', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: []);
      await tester.pumpWidget(
        buildApp(
          repo: repo,
          extraOverrides: [
            unreadNotificationsCountProvider.overrideWith(
              (ref) => Stream.value(9),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Inbox is empty'), findsOneWidget);
      expect(
        find.text(
          'You have 9 unread. This server does not return the list to the app.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('empty Unread tab offers exactly one action: Show all', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(initial: []);
      await tester.pumpWidget(buildApp(repo: repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unread'));
      await tester.pumpAndSettle();
      expect(find.text('No unread notifications'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Show all'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Show all'));
      await tester.pumpAndSettle();
      // Back on the All tab: its own empty state with its own action.
      expect(find.text('Inbox is empty'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Refresh'), findsOneWidget);
    });

    testWidgets('renders in Dark theme at 2.0x text scale without overflow', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(
        buildApp(
          repo: repo,
          theme: tbDarkTheme(),
          textScale: 2.0,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Notifications'), findsOneWidget);
    });

    testWidgets('summary counts unread; unread tile uses severity container', (
      tester,
    ) async {
      final repo = _FakeNotificationRepo(
        initial: List.of(_sampleNotifications),
      );
      await tester.pumpWidget(buildApp(repo: repo, disableAnimations: true));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TbAnimatedNumber>(
              find.byKey(const Key('notifications-summary-unread')),
            )
            .value,
        1,
      );
      expect(
        tester
            .widget<TbAnimatedNumber>(
              find.byKey(const Key('notifications-summary-total')),
            )
            .value,
        2,
      );
      final tile = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('notification-tile-n-1')),
      );
      expect(
        (tile.decoration as BoxDecoration).color,
        TbStatusColors.light().criticalContainer,
      );
      final readTile = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('notification-tile-n-2')),
      );
      expect(
        (readTile.decoration as BoxDecoration).color,
        tbLightTheme().colorScheme.surfaceContainerHighest,
      );
      expect(
        find.descendant(
          of: find.byType(TbListRow),
          matching: find.byIcon(Icons.done_all_rounded),
        ),
        findsOneWidget,
      );
    });
  });
}
