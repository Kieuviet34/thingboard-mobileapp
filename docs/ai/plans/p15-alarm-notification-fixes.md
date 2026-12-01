# Plan: alarm ack/filter and notification mutation fixes (P15)

Branch: `sync/master-into-main-p15` (after merge commit 9ef9833).

## Confirmed defects (each reproduced by a failing test)
1. Alarms: with the Unack chip on, tapping Ack leaves the row in the list
   (`AlarmsNotifier._mutateAlarm` keeps rows that no longer match the filter).
2. Alarm status chips: Demo repo and the v1 (404) fallback combine statuses
   with OR. ThingsBoard `/api/v2/alarms` reads them as
   (ACTIVE|CLEARED) AND (ACK|UNACK), so Active+Unack shows cleared or acked rows.
3. Notifications: a failed mark-read throws an unhandled exception and the user
   gets no message (`onTap` drops the Future).
4. Notifications: a failed swipe delete throws unhandled, the row is gone and
   nothing says why; delete only updates state after the server answers.
5. `alarmsListProvider(null)` is shared by the Alarms page (filtered by the
   chips) and by Home counts, the nav badge, the critical alarm banner and the
   sensor map. Ticking a chip changes all of those.

## Changes
- `lib/core/models/alarm_models.dart`: `TbAlarmFilter.matchesStatus(alarm)`
  with ThingsBoard semantics (ANY or both chips of an axis leave it open).
- `lib/core/api/repositories/alarm_repository.dart`: Demo and v1 fallback use
  `matchesStatus` (removes the two duplicated OR switches).
- `lib/core/api/controllers/alarm_controller.dart`:
  - family key becomes `TbAlarmFilter` (originator goes in the filter);
    `build` no longer watches `alarmFilterProvider`.
  - `_mutateAlarm`: after success drop rows that no longer match the filter
    (fix 1), then `ref.invalidate(alarmsListProvider)` so every live list
    (Home, badge, banner, map, device tab) refreshes.
- Call sites: Alarms page passes `ref.watch(alarmFilterProvider)` (or the
  originator filter); Home, nav, banner controller, sensor map use
  `const TbAlarmFilter()`; device/asset tabs use `TbAlarmFilter(originatorId:)`;
  alarm details invalidates the whole family.
- `lib/core/api/controllers/notification_controller.dart`: markAsRead and
  deleteNotification update state first, roll back and rethrow on failure.
- `lib/modules/notification/notifications_page.dart`: every mutation
  (tap, selection read/delete, mark all, swipe) goes through one helper that
  shows the TbFailure message in a SnackBar.

## Round 1 review changes (accepted)
- Swipe rollback: the Dismissible key carries a page-level attempt counter
  (`ValueKey((id, _dismissEpoch))`), bumped when a failed delete restores a
  row, so a restored row is a new Dismissible, not the dismissed one.
- Rollback undoes only the failed operation: delete re-inserts that one item
  (at its old index, if still absent); mark-read sets only that id back to
  unread. No whole-list snapshot restore. Same rule in `_mutateAlarm` (restore
  the one alarm, not `previous`).
- v1 fallback with AND filter can return an empty page with `hasNext`: the
  Alarms page loads the next page post-frame when the filtered page is empty
  and `hasNext` is true (same pattern as the notifications Read filter).
- `refresh()` and `loadNextPage()` use the family's filter argument;
  `alarmFilterProvider` is read only by the Alarms page.
- Existing test callers move from `alarmsListProvider(null)` to
  `alarmsListProvider(const TbAlarmFilter())`.

## Round 2 review changes (accepted)
- Rollback no longer restores snapshots at all. On a failed mutation the
  notifier rethrows and invalidates its whole family, so every list re-reads
  server truth. This covers same-record overlaps (Ack fails after Clear
  succeeded; mark-read fails after mark-all), Unread-list membership and the
  original read state. Replaces the per-item rollback from round 1.
- Selection "mark read" skips items that are already read.
- Empty filtered page: auto-load the next page only when `hasNext`, not
  `isLoadingMore` and no `loadMoreError`; with a `loadMoreError` the empty
  state shows Retry (calls `loadNextPage`).
- Extra tests: alarm details Ack refreshes the list instances; Home and the
  alarm notification controller ignore Alarms chips (in
  test/modules/home/home_page_test.dart and
  test/core/notifications/alarm_notification_controller_test.dart);
  Ack fails after Clear succeeded → row shows server state; mark-read fails
  after mark-all → row read; failed mark-read on Unread → row back; empty
  page + failed next page → no loop, Retry reaches the match.

## Round 3 review change (accepted, no further round)
- Notification success paths also invalidate the whole notifications family
  (not only the opposite instance), so a recovery read started before a later
  success is superseded. Test: delete A gated, mark B read, fail A, delay the
  recovery GET, B succeeds, deliver the old GET → A back, B read.

## Tests (already written, red now)
- notifications_page_test: Unread-tab removal, Read tab after mark, failed
  mark-read, swipe delete before reply, failed swipe delete.
- alarms_page_test: Ack under the Unack chip removes the row.
- demo_alarm_filter_test: ThingsBoard status semantics.
- NEW test/core/api/controllers/alarms_and_devices_controller_test.dart:
  filtered, unfiltered and originator instances alive together; chip change
  leaves the unfiltered one alone; an ack through one refreshes the others.
- NEW notifications_page_test: delete A gated, mark B read, fail A → A back,
  B stays read; failed selection read/delete and failed mark-all show a SnackBar.
- NEW repositories_fallback_test: v1 page mixing non-matching statuses is
  filtered with AND.

## Verify
`flutter analyze --fatal-infos`, full `flutter test`,
`dart format --output=none --set-exit-if-changed .`.

## Ceiling
- Invalidating the family after a mutation reloads page 1 of the open list.
  Upgrade path: patch other instances in place if paging position matters.
