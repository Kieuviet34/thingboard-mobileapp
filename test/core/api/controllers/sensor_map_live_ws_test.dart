import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';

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
  });
}
