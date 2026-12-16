import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';

import '../../../helpers/fake_app_preferences.dart';
import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/fake_ws_channel.dart';
import '../../../helpers/mock_dio_adapter.dart';
import '../../../helpers/test_container.dart';

void main() {
  late MockDioAdapter adapter;
  late FakeSecureStorage storage;
  late FakeAppPreferences prefs;
  late ProviderContainer container;

  setUp(() {
    adapter = MockDioAdapter();
    storage = FakeSecureStorage();
    prefs = FakeAppPreferences();
    container = createTestContainer(
      overrides: [
        tbStorageProvider.overrideWithValue(storage),
        tbAppPreferencesProvider.overrideWithValue(prefs),
        tbHttpClientAdapterProvider.overrideWithValue(adapter),
        wsChannelFactoryProvider.overrideWithValue(
          (_) => FakeWebSocketChannel(),
        ),
      ],
    );
  });

  group('AlarmController & DeviceController', () {
    test(
      'Demo mode alarm ack/clear/assign/unassign and comment work end-to-end',
      () async {
        await container.read(authProvider.notifier).loginDemo();

        final listState = await container.read(
          alarmsListProvider(const TbAlarmFilter()).future,
        );
        expect(listState.items, isNotEmpty);

        final firstId = listState.items.first.id;
        await container
            .read(alarmsListProvider(const TbAlarmFilter()).notifier)
            .acknowledge(firstId);
        final afterAck = container
            .read(alarmsListProvider(const TbAlarmFilter()))
            .requireValue;
        expect(
          afterAck.items.firstWhere((a) => a.id == firstId).acknowledged,
          isTrue,
        );

        await container
            .read(alarmsListProvider(const TbAlarmFilter()).notifier)
            .assign(firstId, null);
        final afterUnassign = container
            .read(alarmsListProvider(const TbAlarmFilter()))
            .requireValue;
        expect(
          afterUnassign.items.firstWhere((a) => a.id == firstId).assigneeName,
          isNull,
        );

        await container
            .read(alarmCommentsProvider(firstId).notifier)
            .addComment('Checked damper');
        final comments = container
            .read(alarmCommentsProvider(firstId))
            .requireValue;
        expect(comments.items.any((c) => c.text == 'Checked damper'), isTrue);
      },
    );

    test(
      'Live mode alarm ack re-reads server state on 403 and guards stale refresh races',
      () async {
        adapter.on('GET', '/api/v2/alarms', (opts) {
          final page = opts.queryParameters['page'] as int? ?? 0;
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'ALARM', 'id': 'alm-$page'},
                'type': 'Overheat',
                'severity': 'CRITICAL',
                'acknowledged': false,
                'cleared': false,
                'createdTime': 1000,
                'originatorName': 'Dev-$page',
              },
            ],
            'totalPages': 2,
            'totalElements': 2,
            'hasNext': page == 0,
          });
        });

        adapter.on(
          'POST',
          '/api/alarm/alm-0/ack',
          (_) => MockDioAdapter.jsonResponse({
            'status': 403,
            'errorCode': 20,
            'message': 'Forbidden',
          }, statusCode: 403),
        );

        container.listen(alarmsListProvider(const TbAlarmFilter()), (_, _) {});
        final initial = await container.read(
          alarmsListProvider(const TbAlarmFilter()).future,
        );
        expect(initial.items.single.acknowledged, isFalse);

        await expectLater(
          container
              .read(alarmsListProvider(const TbAlarmFilter()).notifier)
              .acknowledge('alm-0'),
          throwsA(isA<TbFailure>()),
        );
        // The failed mutation invalidated the list; server truth is unacked.
        final reread = await container.read(
          alarmsListProvider(const TbAlarmFilter()).future,
        );
        expect(reread.items.single.acknowledged, isFalse);

        // Stale page refresh race: loadNextPage delayed, refresh supersedes it
        final slowGate = Completer<void>();
        final slowEntered = Completer<void>();
        adapter.enqueue('GET', '/api/v2/alarms', (_) async {
          slowEntered.complete();
          await slowGate.future;
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'ALARM', 'id': 'stale-page-1'},
                'type': 'Stale',
                'severity': 'MINOR',
                'acknowledged': false,
                'cleared': false,
                'createdTime': 500,
                'originatorName': 'Old',
              },
            ],
            'totalPages': 2,
            'totalElements': 2,
            'hasNext': false,
          });
        });
        adapter.enqueue('GET', '/api/v2/alarms', (_) {
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'ALARM', 'id': 'fresh-page-0'},
                'type': 'Fresh',
                'severity': 'MAJOR',
                'acknowledged': false,
                'cleared': false,
                'createdTime': 2000,
                'originatorName': 'New',
              },
            ],
            'totalPages': 1,
            'totalElements': 1,
            'hasNext': false,
          });
        });

        final loadMoreFuture = container
            .read(alarmsListProvider(const TbAlarmFilter()).notifier)
            .loadNextPage();
        // Deterministic: wait until the slow request actually hit the adapter,
        // so the FIFO queue is consumed in the intended order (no fixed sleep).
        await slowEntered.future.timeout(const Duration(seconds: 10));
        await container
            .read(alarmsListProvider(const TbAlarmFilter()).notifier)
            .refresh();
        slowGate.complete();
        await loadMoreFuture;

        final finalItems = container
            .read(alarmsListProvider(const TbAlarmFilter()))
            .requireValue
            .items;
        expect(finalItems.map((e) => e.id), ['fresh-page-0']);
      },
    );

    test(
      'Demo alarm lists with different filters stay independent but refresh together',
      () async {
        await container.read(authProvider.notifier).loginDemo();
        const all = TbAlarmFilter();
        const unack = TbAlarmFilter(statusList: {AlarmSearchStatus.unack});
        final originator = TbAlarmFilter(
          originatorId: EntityId(entityType: EntityType.device, id: 'dev-2'),
        );
        for (final f in [all, unack, originator]) {
          container.listen(alarmsListProvider(f), (_, _) {});
        }
        final allBefore = await container.read(alarmsListProvider(all).future);
        final unackBefore = await container.read(
          alarmsListProvider(unack).future,
        );
        await container.read(alarmsListProvider(originator).future);
        expect(unackBefore.items.every((a) => !a.acknowledged), isTrue);

        // A chip change must not touch the unfiltered list.
        var allUpdates = 0;
        container.listen(alarmsListProvider(all), (_, _) => allUpdates++);
        container.read(alarmFilterProvider.notifier).state = unack;
        await Future<void>.delayed(Duration.zero);
        expect(allUpdates, 0);

        // Ack through the Unack list drops the row there and refreshes the rest.
        final id = unackBefore.items.first.id;
        await container
            .read(alarmsListProvider(unack).notifier)
            .acknowledge(id);
        final unackAfter = await container.read(
          alarmsListProvider(unack).future,
        );
        expect(unackAfter.items.any((a) => a.id == id), isFalse);
        final allAfter = await container.read(alarmsListProvider(all).future);
        expect(
          allAfter.items.firstWhere((a) => a.id == id).acknowledged,
          isTrue,
        );
        expect(allAfter.items.length, allBefore.items.length);
        final originatorAfter = await container.read(
          alarmsListProvider(originator).future,
        );
        expect(
          originatorAfter.items.firstWhere((a) => a.id == id).acknowledged,
          isTrue,
        );
      },
    );

    test(
      'Live mode: Ack failing after Clear succeeded shows the server state',
      () async {
        var cleared = false;
        Map<String, dynamic> alarm() => {
          'id': {'entityType': 'ALARM', 'id': 'alm-0'},
          'type': 'Overheat',
          'severity': 'CRITICAL',
          'acknowledged': false,
          'cleared': cleared,
          'createdTime': 1000,
          'originatorName': 'Dev',
        };
        adapter.on(
          'GET',
          '/api/v2/alarms',
          (_) => MockDioAdapter.jsonResponse({
            'data': [alarm()],
            'totalPages': 1,
            'totalElements': 1,
            'hasNext': false,
          }),
        );
        final ackGate = Completer<void>();
        adapter.on('POST', '/api/alarm/alm-0/ack', (_) async {
          await ackGate.future;
          return MockDioAdapter.jsonResponse({
            'status': 403,
            'message': 'Forbidden',
          }, statusCode: 403);
        });
        adapter.on('POST', '/api/alarm/alm-0/clear', (_) {
          cleared = true;
          return MockDioAdapter.jsonResponse(alarm());
        });

        const filter = TbAlarmFilter();
        container.listen(alarmsListProvider(filter), (_, _) {});
        await container.read(alarmsListProvider(filter).future);
        final notifier = container.read(alarmsListProvider(filter).notifier);

        final ack = notifier.acknowledge('alm-0');
        final ackResult = expectLater(ack, throwsA(isA<TbFailure>()));
        await notifier.clear('alm-0');
        ackGate.complete();
        await ackResult;

        final row = (await container.read(
          alarmsListProvider(filter).future,
        )).items.single;
        expect(row.cleared, isTrue);
        expect(row.acknowledged, isFalse);
      },
    );

    test(
      'Live mode: ThingsBoard 3.x empty-body 200 OK ack and status-only clear remove alarms immediately',
      () async {
        var alm1Status = 'ACTIVE_UNACK';
        var alm2Status = 'ACTIVE_UNACK';

        Map<String, dynamic> row1() => {
          'id': {'entityType': 'ALARM', 'id': 'alm-3x-1'},
          'type': 'Overheat',
          'severity': 'CRITICAL',
          'status': alm1Status,
          'createdTime': 1000,
          'originatorName': 'Boiler 1',
        };

        Map<String, dynamic> row2() => {
          'id': {'entityType': 'ALARM', 'id': 'alm-3x-2'},
          'type': 'Leak',
          'severity': 'CRITICAL',
          'status': alm2Status,
          'createdTime': 2000,
          'originatorName': 'Valve 2',
        };

        adapter.on(
          'GET',
          '/api/notification/settings/user',
          (_) => MockDioAdapter.jsonResponse({'prefs': <String, dynamic>{}}),
        );

        adapter.on('GET', '/api/v2/alarms', (_) {
          final allRows = [row1(), row2()];
          final activeUnack = allRows
              .where((r) => r['status'] == 'ACTIVE_UNACK')
              .toList();
          return MockDioAdapter.jsonResponse({
            'data': activeUnack,
            'totalPages': 1,
            'totalElements': activeUnack.length,
            'hasNext': false,
          });
        });

        // ThingsBoard 3.x returns 200 OK with empty body on POST /ack, then
        // falls back to /api/alarm/info/{id} or /api/alarm/{id}.
        adapter.on('POST', '/api/alarm/alm-3x-1/ack', (_) {
          alm1Status = 'ACTIVE_ACK';
          return MockDioAdapter.emptyResponse();
        });
        adapter.on(
          'GET',
          '/api/alarm/info/alm-3x-1',
          (_) => MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
        );
        adapter.on(
          'GET',
          '/api/alarm/alm-3x-1',
          (_) => MockDioAdapter.jsonResponse(row1()),
        );

        // ThingsBoard 3.x status-only JSON response without boolean cleared field.
        adapter.on('POST', '/api/alarm/alm-3x-2/clear', (_) {
          alm2Status = 'CLEARED_UNACK';
          return MockDioAdapter.jsonResponse(row2());
        });

        const activeFilter = TbAlarmFilter.defaultActiveUnack;
        container.listen(alarmsListProvider(activeFilter), (_, _) {});
        container.listen(alarmNotificationControllerProvider, (_, _) {});

        final initialList = await container.read(
          alarmsListProvider(activeFilter).future,
        );
        final initialBanner = await container.read(
          alarmNotificationControllerProvider.future,
        );
        expect(initialList.items.map((a) => a.id), ['alm-3x-1', 'alm-3x-2']);
        // Banner sorts active unacknowledged alarms by severity + newest createdTime first.
        expect(initialBanner.activeUnacknowledgedAlarms.map((a) => a.id), [
          'alm-3x-2',
          'alm-3x-1',
        ]);

        await container
            .read(alarmsListProvider(activeFilter).notifier)
            .acknowledge('alm-3x-1');

        expect(
          container
              .read(alarmsListProvider(activeFilter))
              .requireValue
              .items
              .map((a) => a.id),
          ['alm-3x-2'],
        );
        expect(
          container
              .read(alarmNotificationControllerProvider)
              .requireValue
              .activeUnacknowledgedAlarms
              .map((a) => a.id),
          ['alm-3x-2'],
        );

        await container
            .read(alarmsListProvider(activeFilter).notifier)
            .clear('alm-3x-2');

        expect(
          container.read(alarmsListProvider(activeFilter)).requireValue.items,
          isEmpty,
        );
        expect(
          container
              .read(alarmNotificationControllerProvider)
              .requireValue
              .activeUnacknowledgedAlarms,
          isEmpty,
        );
      },
    );

    test(
      'Demo DeviceProfiles list matches Demo Devices active/inactive counts',
      () async {
        await container.read(authProvider.notifier).loginDemo();

        final profiles = await container.read(
          deviceProfilesListProvider.future,
        );
        final devices = await container.read(
          devicesListProvider(const TbDeviceQuery()).future,
        );

        for (final p in profiles.items) {
          final matching = devices.items
              .where((d) => d.type == p.name)
              .toList();
          expect(p.activeCount, matching.where((d) => d.active).length);
          expect(p.inactiveCount, matching.where((d) => !d.active).length);
        }
      },
    );

    test(
      'alarmCommentsProvider falls back to originator device audit logs around alarm time when comments are unsupported',
      () async {
        const alarmId = '784f394c-42b6-435a-983c-b7beff2784f9';
        const deviceId = 'dev-flood-42';
        const alarmStartTs = 1700005000000;

        adapter
          ..on(
            'GET',
            '/api/alarm/info/$alarmId',
            (_) => MockDioAdapter.jsonResponse({
              'id': {'entityType': 'ALARM', 'id': alarmId},
              'type': 'High Water',
              'severity': 'CRITICAL',
              'status': 'ACTIVE_UNACK',
              'createdTime': alarmStartTs,
              'startTs': alarmStartTs,
              'originator': {'entityType': 'DEVICE', 'id': deviceId},
              'originatorName': 'Flood-Sensor-42',
            }),
          )
          ..on(
            'GET',
            '/api/alarm/$alarmId/comment',
            (_) => MockDioAdapter.jsonResponse({
              'status': 400,
              'message':
                  'No enum constant org.thingsboard.server.common.data.EntityType.$alarmId',
            }, statusCode: 400),
          )
          ..on('GET', '/api/audit/logs/entity/DEVICE/$deviceId', (opts) {
            expect(opts.queryParameters['startTime'], alarmStartTs - 3600000);
            expect(opts.queryParameters['endTime'], alarmStartTs + 3600000);
            return MockDioAdapter.jsonResponse({
              'data': [
                {
                  'id': {'entityType': 'AUDIT_LOG', 'id': 'log-1'},
                  'entityId': {'entityType': 'DEVICE', 'id': deviceId},
                  'entityName': 'Flood-Sensor-42',
                  'userName': 'operator@tb.io',
                  'actionType': 'ALARM_ACK',
                  'actionStatus': 'SUCCESS',
                  'createdTime': alarmStartTs + 12000,
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            });
          });

        final detailsSub = container.listen(
          alarmDetailsProvider(alarmId),
          (_, _) {},
        );
        addTearDown(detailsSub.close);
        await container.read(alarmDetailsProvider(alarmId).future);

        final commentsSub = container.listen(
          alarmCommentsProvider(alarmId),
          (_, _) {},
        );
        addTearDown(commentsSub.close);
        final activity = await container.read(
          alarmCommentsProvider(alarmId).future,
        );

        expect(activity.items, hasLength(1));
        expect(activity.items.single.isSystem, isTrue);
        expect(
          activity.items.single.text,
          'ALARM_ACK · Flood-Sensor-42 · operator@tb.io',
        );
        expect(activity.items.single.authorName, 'System');
      },
    );
  });
}
