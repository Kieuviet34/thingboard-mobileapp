import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';

import '../../../helpers/fake_app_preferences.dart';
import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/fake_ws_channel.dart';
import '../../../helpers/mock_dio_adapter.dart';

void main() {
  group('SensorMapController live WebSocket streaming', () {
    test(
      'streams live coordinates, telemetry readings, active status, and alarms over WebSocket and unsubscribes on dispose',
      () async {
        late FakeWebSocketChannel wsChannel;
        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 0,
              'totalElements': 0,
              'hasNext': false,
            }),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'dev-live-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'Tracker Truck 01'},
                      'type': {'ts': 1000, 'value': 'GPS Tracker'},
                      'label': {'ts': 1000, 'value': 'Fleet North'},
                      'createdTime': {'ts': 1000, 'value': '1700000000000'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                      'latitude': {'ts': 1000, 'value': 21.0100},
                      'longitude': {'ts': 1000, 'value': 105.8000},
                    },
                    'TIME_SERIES': {
                      'temperature': {'ts': 1000, 'value': '24.5'},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          );

        // Unexpired mock JWT so coordinator returns it without refresh
        const validJwt =
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
            'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
            'sig';

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            wsChannelFactoryProvider.overrideWithValue((_) {
              wsChannel = FakeWebSocketChannel();
              return wsChannel;
            }),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(sensorMapControllerProvider, (_, _) {});
        final initial = await container.read(
          sensorMapControllerProvider.future,
        );

        expect(initial.nodes, hasLength(1));
        expect(initial.nodes.single.geoPoint?.latitude, closeTo(21.0100, 1e-5));
        expect(
          initial.nodes.single.geoPoint?.longitude,
          closeTo(105.8000, 1e-5),
        );
        expect(initial.nodes.single.status, SensorNodeStatus.active);
        expect(initial.activeCount, 1);

        // Flush async WS connect + command frames
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final sentFrames = wsChannel.decodedSentFrames;
        int? entityCmdId;
        int? alarmCmdId;
        Map<String, dynamic>? entityCmdPayload;
        for (final frame in sentFrames) {
          final cmds = frame['cmds'] as List<dynamic>?;
          if (cmds == null) continue;
          for (final rawCmd in cmds.whereType<Map<String, dynamic>>()) {
            if (rawCmd['type'] == 'ENTITY_DATA') {
              entityCmdId = (rawCmd['cmdId'] as num).toInt();
              entityCmdPayload = rawCmd;
            } else if (rawCmd['type'] == 'ALARM_DATA') {
              alarmCmdId = (rawCmd['cmdId'] as num).toInt();
            }
          }
        }

        expect(entityCmdId, isNotNull);
        expect(alarmCmdId, isNotNull);
        expect(entityCmdPayload?['latestCmd'], isA<Map<String, dynamic>>());

        // 1. Push real-time GPS movement + newer temperature over ENTITY_DATA WS
        wsChannel.pushServerJson({
          'cmdId': entityCmdId,
          'errorCode': 0,
          'cmdUpdateType': 'ENTITY_DATA',
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-live-1'},
              'latest': {
                'TIME_SERIES': {
                  'latitude': {'ts': 2000, 'value': '21.0355'},
                  'longitude': {'ts': 2000, 'value': '105.8250'},
                  'temperature': {'ts': 2000, 'value': '26.8'},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(Duration.zero);

        final afterMove = container.read(sensorMapControllerProvider).value!;
        expect(afterMove.isLiveStreaming, isTrue);
        expect(
          afterMove.nodes.single.geoPoint?.latitude,
          closeTo(21.0355, 1e-5),
        );
        expect(
          afterMove.nodes.single.geoPoint?.longitude,
          closeTo(105.8250, 1e-5),
        );
        expect(afterMove.nodes.single.badgeValue, contains('26.8'));

        // 2. Out-of-order older timestamp must NOT overwrite newer coordinate
        wsChannel.pushServerJson({
          'cmdId': entityCmdId,
          'errorCode': 0,
          'cmdUpdateType': 'ENTITY_DATA',
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-live-1'},
              'latest': {
                'TIME_SERIES': {
                  'latitude': {'ts': 1500, 'value': '20.0000'},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(Duration.zero);
        expect(
          container
              .read(sensorMapControllerProvider)
              .value!
              .nodes
              .single
              .geoPoint
              ?.latitude,
          closeTo(21.0355, 1e-5),
        );

        // 3. Push real-time CRITICAL alarm over ALARM_DATA WS -> status flips to alarm
        wsChannel.pushServerJson({
          'cmdId': alarmCmdId,
          'errorCode': 0,
          'cmdUpdateType': 'ALARM_DATA',
          'update': [
            {
              'id': {'entityType': 'ALARM', 'id': 'alm-live-1'},
              'type': 'High Temperature',
              'severity': 'CRITICAL',
              'acknowledged': false,
              'cleared': false,
              'createdTime': 2500,
              'originator': {'entityType': 'DEVICE', 'id': 'dev-live-1'},
              'originatorName': 'Tracker Truck 01',
            },
          ],
        });
        await Future<void>.delayed(Duration.zero);

        final afterAlarm = container.read(sensorMapControllerProvider).value!;
        expect(afterAlarm.alarmCount, 1);
        expect(afterAlarm.nodes.single.status, SensorNodeStatus.alarm);

        // 4. Push alarm CLEARED over ALARM_DATA WS -> status returns to active
        wsChannel.pushServerJson({
          'cmdId': alarmCmdId,
          'errorCode': 0,
          'cmdUpdateType': 'ALARM_DATA',
          'update': [
            {
              'id': {'entityType': 'ALARM', 'id': 'alm-live-1'},
              'type': 'High Temperature',
              'severity': 'CRITICAL',
              'acknowledged': true,
              'cleared': true,
              'createdTime': 2500,
              'originator': {'entityType': 'DEVICE', 'id': 'dev-live-1'},
              'originatorName': 'Tracker Truck 01',
            },
          ],
        });
        await Future<void>.delayed(Duration.zero);

        final afterCleared = container.read(sensorMapControllerProvider).value!;
        expect(afterCleared.alarmCount, 0);
        expect(afterCleared.nodes.single.status, SensorNodeStatus.active);

        // 5. Closing listener disposes autoDispose provider -> sends *_UNSUBSCRIBE frames
        sub.close();
        await Future<void>.delayed(Duration.zero);

        final unsubTypes = wsChannel.decodedSentFrames
            .expand((f) => (f['cmds'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((c) => c['type'])
            .toList();
        expect(
          unsubTypes,
          containsAll(['ENTITY_DATA_UNSUBSCRIBE', 'ALARM_DATA_UNSUBSCRIBE']),
        );
      },
    );

    test(
      'repeated SensorMapController.refresh() unsubscribes previous WS commands and mid-fetch disposal leaks zero WS subscriptions',
      () async {
        const validJwt =
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
            'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
            'sig';
        final channels = <FakeWebSocketChannel>[];
        Completer<void>? fetchGate;

        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 0,
              'totalElements': 0,
              'hasNext': false,
            }),
          )
          ..on('POST', '/api/entitiesQuery/find', (_) async {
            if (fetchGate != null) {
              await fetchGate.future;
            }
            return MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 1,
              'totalElements': 0,
              'hasNext': false,
            });
          });

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            wsChannelFactoryProvider.overrideWithValue((_) {
              final ch = FakeWebSocketChannel();
              channels.add(ch);
              return ch;
            }),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(sensorMapControllerProvider, (_, _) {});
        await container.read(sensorMapControllerProvider.future);
        await Future<void>.delayed(Duration.zero);

        // Trigger two refreshes; each refresh must clean up prior WS subs via invalidateSelf().
        await container.read(sensorMapControllerProvider.notifier).refresh();
        await Future<void>.delayed(Duration.zero);
        await container.read(sensorMapControllerProvider.notifier).refresh();
        await Future<void>.delayed(Duration.zero);

        sub.close();
        await Future<void>.delayed(Duration.zero);

        final allCmds = channels
            .expand((c) => c.decodedSentFrames)
            .expand((f) => (f['cmds'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        final subCount = allCmds
            .where(
              (c) => c['type'] == 'ENTITY_DATA' || c['type'] == 'ALARM_DATA',
            )
            .length;
        final unsubCount = allCmds
            .where(
              (c) =>
                  c['type'] == 'ENTITY_DATA_UNSUBSCRIBE' ||
                  c['type'] == 'ALARM_DATA_UNSUBSCRIBE',
            )
            .length;
        expect(subCount, greaterThanOrEqualTo(2));
        expect(unsubCount, subCount);

        // Mid-fetch disposal: dispose while HTTP fetch is pending -> zero new WS channels opened.
        final channelsBeforeDisposeTest = channels.length;
        fetchGate = Completer<void>();
        final midFetchSub = container.listen(
          sensorMapControllerProvider,
          (_, _) {},
        );
        await Future<void>.delayed(Duration.zero);
        midFetchSub.close();
        fetchGate.complete();
        await Future<void>.delayed(Duration.zero);

        expect(channels.length, channelsBeforeDisposeTest);
      },
    );

    test(
      'unreadNotificationsCountProvider cancels WS NOTIFICATIONS_COUNT on invalidation without hanging on silent TB 3.3 servers',
      () async {
        const validJwt =
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
            'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
            'sig';
        final channels = <FakeWebSocketChannel>[];
        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/notifications/unread/count',
            (_) => MockDioAdapter.jsonResponse({'totalUnreadCount': 3}),
          );

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            wsChannelFactoryProvider.overrideWithValue((_) {
              final ch = FakeWebSocketChannel();
              channels.add(ch);
              return ch;
            }),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(
          unreadNotificationsCountProvider,
          (_, _) {},
        );
        final count = await container.read(
          unreadNotificationsCountProvider.future,
        );
        expect(count, 3);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(telemetryWsServiceProvider).currentState,
          WsConnectionState.authenticated,
        );

        // Even with ZERO WS frames ever pushed (TB 3.3 behavior), disposing
        // immediately cancels the WS subscription and closes the idle socket.
        sub.close();
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(telemetryWsServiceProvider).currentState,
          WsConnectionState.disconnected,
        );
      },
    );

    test(
      'paginates >100 devices without truncation, trims WS latestCmd keys, and avoids duplicate ENTITY_DATA subscription with liveDeviceProfilesProvider',
      () async {
        const validJwt =
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
            'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
            'sig';
        final channels = <FakeWebSocketChannel>[];

        List<Map<String, dynamic>> buildRows(int start, int count) => [
          for (var i = start; i < start + count; i++)
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-$i'},
              'latest': {
                'ENTITY_FIELD': {
                  'name': {'ts': 1000, 'value': 'Sensor $i'},
                  'type': {'ts': 1000, 'value': 'SmartFlood'},
                },
                'SERVER_ATTRIBUTE': {
                  'active': {'ts': 1000, 'value': i.isEven},
                },
              },
            },
        ];

        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 0,
              'totalElements': 0,
              'hasNext': false,
            }),
          )
          ..on(
            'GET',
            '/api/deviceProfileInfos',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'id': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
                  'name': 'SmartFlood',
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          )
          ..on('POST', '/api/entitiesQuery/find', (opts) {
            final body = opts.data is String
                ? jsonDecode(opts.data as String) as Map<String, dynamic>
                : opts.data as Map<String, dynamic>;
            final page = (body['pageLink'] as Map)['page'] as int;
            return MockDioAdapter.jsonResponse({
              'data': page == 0 ? buildRows(0, 100) : buildRows(100, 25),
              'totalPages': 2,
              'totalElements': 125,
              'hasNext': page == 0,
            });
          });

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            wsChannelFactoryProvider.overrideWithValue((_) {
              final ch = FakeWebSocketChannel();
              channels.add(ch);
              return ch;
            }),
          ],
        );
        addTearDown(container.dispose);

        final mapSub = container.listen(sensorMapControllerProvider, (_, _) {});
        final profilesSub = container.listen(
          liveDeviceProfilesProvider,
          (_, _) {},
        );
        addTearDown(mapSub.close);
        addTearDown(profilesSub.close);

        final snapshot = await container.read(
          sensorMapControllerProvider.future,
        );
        await Future<void>.delayed(Duration.zero);

        // All 125 devices loaded (no 100-device truncation).
        expect(snapshot.nodes, hasLength(125));

        // Only ONE ENTITY_DATA subscription opened (liveDeviceProfilesProvider reuses SensorMapController).
        final entityCmds = channels
            .expand((c) => c.decodedSentFrames)
            .expand((f) => (f['cmds'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .where((c) => c['type'] == 'ENTITY_DATA')
            .toList();
        expect(entityCmds, hasLength(1));

        // Trimmed live WS key set (far below the old 96 keys).
        final wsKeys =
            ((entityCmds.single['latestCmd'] as Map<String, dynamic>)['keys']
                as List<dynamic>);
        expect(wsKeys.length, lessThanOrEqualTo(25));

        // Profile counts derived from all 125 devices (63 active, 62 inactive).
        final profiles = container.read(liveDeviceProfilesProvider).value;
        expect(profiles?.items.single.activeCount, 63);
        expect(profiles?.items.single.inactiveCount, 62);
      },
    );

    test(
      'RestDeviceRepository.countDevicesByProfileName bounds page scan to maxProfileCountPages (never 10,000 POSTs)',
      () async {
        final adapter = MockDioAdapter();
        var postCount = 0;
        adapter.on('POST', '/api/entitiesQuery/find', (_) {
          postCount++;
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'entityId': {'entityType': 'DEVICE', 'id': 'd-$postCount'},
                'latest': {
                  'ENTITY_FIELD': {
                    'type': {'value': 'SmartFlood'},
                  },
                  'SERVER_ATTRIBUTE': {
                    'active': {'value': true},
                  },
                },
              },
            ],
            'hasNext': true,
          });
        });

        final client = TbApiClient(
          baseUrl: 'https://demo.tb.io',
          storage: FakeSecureStorage(),
          httpClientAdapter: adapter,
        );
        final repo = RestDeviceRepository(client: client);
        final counts = await repo.countDevicesByProfileName();

        expect(postCount, RestDeviceRepository.maxProfileCountPages);
        expect(
          counts['SmartFlood']?.active,
          RestDeviceRepository.maxProfileCountPages,
        );
      },
    );

    test(
      'coalesces rapid WS frame bursts without dropping updates and cancels pending timer on dispose',
      () async {
        late FakeWebSocketChannel wsChannel;
        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 0,
              'totalElements': 0,
              'hasNext': false,
            }),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'Sensor 1'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                    },
                    'TIME_SERIES': {
                      'temperature': {'ts': 1000, 'value': '20.0'},
                    },
                  },
                },
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'dev-2'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'Sensor 2'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                    },
                    'TIME_SERIES': {
                      'temperature': {'ts': 1000, 'value': '21.0'},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 2,
              'hasNext': false,
            }),
          );

        const validJwt =
            'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
            'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
            'sig';

        final container = ProviderContainer(
          overrides: [
            sensorMapWsCoalesceDurationProvider.overrideWithValue(
              const Duration(milliseconds: 40),
            ),
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            wsChannelFactoryProvider.overrideWithValue((_) {
              wsChannel = FakeWebSocketChannel();
              return wsChannel;
            }),
          ],
        );
        addTearDown(container.dispose);

        var emissions = 0;
        final sub = container.listen(sensorMapControllerProvider, (_, next) {
          if (next.hasValue) emissions++;
        });
        await container.read(sensorMapControllerProvider.future);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final entityCmdId =
            wsChannel.decodedSentFrames
                    .expand((f) => (f['cmds'] as List? ?? const <dynamic>[]))
                    .whereType<Map<String, dynamic>>()
                    .firstWhere((c) => c['type'] == 'ENTITY_DATA')['cmdId']
                as int;

        final emissionsBeforeBurst = emissions;
        final initialNode2 = container
            .read(sensorMapControllerProvider)
            .requireValue
            .nodes
            .firstWhere((n) => n.device.id == 'dev-2');

        // Push a burst of 6 frames updating dev-1; only 1 coalesced emit should fire.
        for (var i = 1; i <= 6; i++) {
          wsChannel.pushServerJson({
            'cmdId': entityCmdId,
            'errorCode': 0,
            'cmdUpdateType': 'ENTITY_DATA',
            'update': [
              {
                'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
                'latest': {
                  'TIME_SERIES': {
                    'temperature': {'ts': 1000 + i, 'value': '${25 + i}.0'},
                  },
                },
              },
            ],
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(emissions - emissionsBeforeBurst, 1);
        final afterBurst = container
            .read(sensorMapControllerProvider)
            .requireValue;
        final node1 = afterBurst.nodes.firstWhere(
          (n) => n.device.id == 'dev-1',
        );
        final node2 = afterBurst.nodes.firstWhere(
          (n) => n.device.id == 'dev-2',
        );
        expect(node1.badgeValue, contains('31'));
        // Untouched dev-2 node was reused without recomposing.
        expect(identical(initialNode2, node2), isTrue);

        // Push another frame and immediately dispose before the coalesce timer fires.
        wsChannel.pushServerJson({
          'cmdId': entityCmdId,
          'errorCode': 0,
          'cmdUpdateType': 'ENTITY_DATA',
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'temperature': {'ts': 9999, 'value': '40.0'},
                },
              },
            },
          ],
        });
        sub.close();
        await Future<void>.delayed(const Duration(milliseconds: 80));
      },
    );
  });
}
