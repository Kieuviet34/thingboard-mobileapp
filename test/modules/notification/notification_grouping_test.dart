import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/modules/notification/notifications_page.dart';

TbNotification note(String id, DateTime at) => TbNotification(
  id: id,
  subject: id,
  text: '',
  createdTime: at.millisecondsSinceEpoch,
);

void main() {
  test('groups newest first under Today, Yesterday and a date header', () {
    final now = DateTime(2026, 11, 30, 10);
    final rows = groupNotificationsByDay([
      note('old', DateTime(2026, 11, 20, 8)),
      note('today-late', DateTime(2026, 11, 30, 9)),
      note('yesterday', DateTime(2026, 11, 29, 22)),
      note('today-early', DateTime(2026, 11, 30, 1)),
    ], now);

    final labels = [
      for (final r in rows) r is String ? r : (r as TbNotification).id,
    ];
    expect(labels, [
      'Today',
      'today-late',
      'today-early',
      'Yesterday',
      'yesterday',
      'Nov 20, 2026',
      'old',
    ]);
  });

  test('read filter keeps only read items, unread filter the rest', () {
    final items = [
      note('a', DateTime(2026, 11, 30)).copyWith(isRead: true),
      note('b', DateTime(2026, 11, 30)),
    ];
    expect(
      notificationsForFilter(items, NotificationFilter.read).map((n) => n.id),
      ['a'],
    );
    expect(
      notificationsForFilter(items, NotificationFilter.unread).map((n) => n.id),
      ['b'],
    );
    expect(notificationsForFilter(items, NotificationFilter.all), items);
  });

  test('no items gives no rows', () {
    expect(groupNotificationsByDay(const [], DateTime(2026, 11, 30)), isEmpty);
  });
}
