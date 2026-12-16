import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/notifications/alarm_notification_service.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';

class _DemoServerConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz',
    mode: SessionMode.demo,
  );
}

const _validJwt =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
    'eyJzdWIiOiJ0ZW5hbnRAdGhpbmdzYm9hcmQub3JnIiwiZXhwIjo0MTAyNDQ0ODAwfQ.'
    'sig';

void main() {
  group('FlutterLocalAlarmNotificationGateway device alarm details', () {
    test(
      'configures Android alarm audio stream, system alarm ringtone, insistent loop, full-screen intent, and iOS time-sensitive alert',
      () {
        final details =
            FlutterLocalAlarmNotificationGateway.buildDeviceAlarmDetails();
        final android = details.android!;
        final ios = details.iOS!;

        expect(
          android.channelId,
          FlutterLocalAlarmNotificationGateway.alarmChannelId,
        );
        expect(android.importance, Importance.max);
        expect(android.priority, Priority.max);
        expect(android.category, AndroidNotificationCategory.alarm);
        expect(android.audioAttributesUsage, AudioAttributesUsage.alarm);
        expect(android.playSound, isTrue);
        expect(
          (android.sound as UriAndroidNotificationSound).sound,
          FlutterLocalAlarmNotificationGateway.systemAlarmSoundUri,
        );
        expect(android.enableVibration, isTrue);
        expect(android.vibrationPattern, isNotEmpty);
        expect(
          android.additionalFlags,
          contains(FlutterLocalAlarmNotificationGateway.androidFlagInsistent),
        );
        expect(android.fullScreenIntent, isTrue);
        expect(android.ongoing, isTrue);
        expect(android.autoCancel, isFalse);
        expect(android.channelBypassDnd, isTrue);
        expect(android.visibility, NotificationVisibility.public);
        expect(
          android.actions?.any(
            (a) =>
                a.id == FlutterLocalAlarmNotificationGateway.stopAlarmActionId,
          ),
          isTrue,
        );

        expect(ios.presentAlert, isTrue);
        expect(ios.presentBanner, isTrue);
        expect(ios.presentSound, isTrue);
        expect(ios.interruptionLevel, InterruptionLevel.timeSensitive);
      },
    );

    test(
      'formats water threshold alarm body with live level and threshold',
      () {
        const alarm = TbAlarmInfo(
          id: 'water-threshold:dev-7',
          type: 'Water Level Over Threshold',
          severity: AlarmSeverity.critical,
          acknowledged: false,
          cleared: false,
          createdTime: 1000,
          originator: EntityId(entityType: EntityType.device, id: 'dev-7'),
          originatorName: 'SmartFlood-DaNang-02',
          details: <String, dynamic>{
            'waterLevelText': '184 cm',
            'thresholdText': '180 cm',
          },
        );
        expect(
          FlutterLocalAlarmNotificationGateway.formatAlarmBody(alarm),
          'SmartFlood-DaNang-02: 184 cm (threshold 180 cm)',
        );
      },
    );
  });

  group('AlarmNotificationController', () {
    test(
      'prioritizes unacknowledged active alarms and dispatches OS alerts once granted',
      () async {
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: false,
        );
        final container = ProviderContainer(
          overrides: [
            serverConfigProvider.overrideWith(_DemoServerConfigController.new),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(container.dispose);

        await container.read(alarmsListProvider(const TbAlarmFilter()).future);
        final initial = await container.read(
          alarmNotificationControllerProvider.future,
        );

        expect(initial.osPermissionGranted, isFalse);
        expect(initial.isFullyAuthorized, isFalse);
        expect(initial.topAlarm, isNotNull);
        expect(initial.topAlarm!.severity, AlarmSeverity.critical);
        expect(gateway.dispatchedAlarms, isEmpty);

        final granted = await container
            .read(alarmNotificationControllerProvider.notifier)
            .grantAlarmAuthority();

        expect(granted, isTrue);
        expect(gateway.requestCount, 1);
        expect(gateway.dispatchedAlarms, isNotEmpty);
        expect(gateway.dispatchedAlarms.first.severity, AlarmSeverity.critical);

        final afterGrant = container
            .read(alarmNotificationControllerProvider)
            .valueOrNull!;
        expect(afterGrant.isFullyAuthorized, isTrue);

        // Toggling ThingsBoard ALARM delivery updates authority state and cancels active device alarms.
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .setThingsBoardAlarmDelivery(false);
        expect(
          container
              .read(alarmNotificationControllerProvider)
              .valueOrNull!
              .isFullyAuthorized,
          isFalse,
        );
        expect(gateway.activeNotificationIds, isEmpty);

        // Acknowledging top alarm removes it from activeUnacknowledgedAlarms and stops its notification.
        final topId = afterGrant.topAlarm!.id;
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm(topId);

        final afterAck = await container.read(
          alarmNotificationControllerProvider.future,
        );
        expect(
          afterAck.activeUnacknowledgedAlarms.any((a) => a.id == topId),
          isFalse,
        );
        expect(gateway.cancelledAlarmIds, contains(topId));
      },
    );

    test('ignores the Alarms page status chips', () async {
      final container = ProviderContainer(
        overrides: [
          serverConfigProvider.overrideWith(_DemoServerConfigController.new),
          alarmNotificationGatewayProvider.overrideWithValue(
            MemoryAlarmNotificationGateway(osPermissionGranted: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(alarmFilterProvider, (_, _) {});
      container.read(alarmFilterProvider.notifier).state = const TbAlarmFilter(
        statusList: {AlarmSearchStatus.cleared},
      );

      final state = await container.read(
        alarmNotificationControllerProvider.future,
      );

      expect(state.topAlarm, isNotNull);
      expect(state.topAlarm!.cleared, isFalse);
    });

    test(
      'starts device alarm when live water telemetry crosses over threshold, stops when water recedes, and re-arms on next spike',
      () async {
        late FakeWebSocketChannel wsChannel;
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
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
            '/api/notification/settings/user',
            (_) => MockDioAdapter.jsonResponse({'prefs': <String, dynamic>{}}),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'SmartFlood-Station-01'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                      'label': {'ts': 1000, 'value': 'Bridge A'},
                      'createdTime': {'ts': 1000, 'value': '1700000000000'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                      'install_height_cm': {'ts': 1000, 'value': 200},
                      'threshold_pct': {'ts': 1000, 'value': 90},
                    },
                    'TIME_SERIES': {
                      'water_level_cm': {'ts': 1000, 'value': 120},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          );

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: _validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
            wsChannelFactoryProvider.overrideWithValue((_) {
              wsChannel = FakeWebSocketChannel();
              return wsChannel;
            }),
          ],
        );
        addTearDown(container.dispose);

        final mapSub = container.listen(sensorMapControllerProvider, (_, _) {});
        final notifSub = container.listen(
          alarmNotificationControllerProvider,
          (_, _) {},
        );
        addTearDown(mapSub.close);
        addTearDown(notifSub.close);

        await container.read(sensorMapControllerProvider.future);
        final initial = await container.read(
          alarmNotificationControllerProvider.future,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // 1. Water at 120 cm (< 180 cm danger threshold) -> no device alarm started.
        expect(initial.activeUnacknowledgedAlarms, isEmpty);
        expect(gateway.dispatchedAlarms, isEmpty);

        // Grab live entityData cmdId from outbound WS frame.
        final entityCmd = wsChannel.decodedSentFrames
            .expand((m) => (m['cmds'] as List? ?? const <dynamic>[]))
            .cast<Map<String, dynamic>>()
            .firstWhere((c) => c['type'] == 'ENTITY_DATA');
        final cmdId = entityCmd['cmdId'] as int;

        // 2. Water spikes to 186 cm (>= 180 cm danger threshold) -> device alarm starts immediately!
        wsChannel.pushServerJson({
          'cmdId': cmdId,
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'water_level_cm': {'ts': 2000, 'value': 186},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final expectedId = AlarmNotificationController.waterThresholdAlarmIdFor(
          'flood-dev-1',
        );
        final afterSpike = container
            .read(alarmNotificationControllerProvider)
            .valueOrNull!;
        expect(afterSpike.topAlarm?.id, expectedId);
        expect(afterSpike.topAlarm?.severity, AlarmSeverity.critical);
        expect(afterSpike.topAlarm?.details['waterLevelText'], '186 cm');
        expect(afterSpike.topAlarm?.details['thresholdText'], '180 cm');
        expect(gateway.dispatchedAlarms.map((a) => a.id), [expectedId]);
        expect(gateway.activeNotificationIds, contains(expectedId));

        // 3. Operator stops/acknowledges the local threshold alarm -> stops ringing with NO server /ack POST!
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm(expectedId);
        await Future<void>.delayed(const Duration(milliseconds: 10));

        expect(gateway.cancelledAlarmIds, contains(expectedId));
        expect(gateway.activeNotificationIds, isEmpty);
        expect(
          dioAdapter.capturedRequests.any((r) => r.path.contains('/ack')),
          isFalse,
        );

        // 4. Water stays high (190 cm) -> stays silenced while still over threshold.
        wsChannel.pushServerJson({
          'cmdId': cmdId,
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'water_level_cm': {'ts': 3000, 'value': 190},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(gateway.dispatchedAlarms, hasLength(1));

        // 5. Water recedes to 130 cm (< 180 cm) -> re-arms threshold trigger.
        wsChannel.pushServerJson({
          'cmdId': cmdId,
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'water_level_cm': {'ts': 4000, 'value': 130},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));

        // 6. Second flood wave (195 cm >= 180 cm) -> device alarm starts again!
        wsChannel.pushServerJson({
          'cmdId': cmdId,
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'water_level_cm': {'ts': 5000, 'value': 195},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(gateway.dispatchedAlarms, hasLength(2));
        expect(gateway.activeNotificationIds, contains(expectedId));

        // 7. Water drops back to 110 cm automatically -> device alarm cancels automatically!
        wsChannel.pushServerJson({
          'cmdId': cmdId,
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
              'latest': {
                'TIME_SERIES': {
                  'water_level_cm': {'ts': 6000, 'value': 110},
                },
              },
            },
          ],
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(gateway.activeNotificationIds, isEmpty);
        expect(
          container
              .read(alarmNotificationControllerProvider)
              .valueOrNull!
              .activeUnacknowledgedAlarms,
          isEmpty,
        );
      },
    );

    test(
      'does not duplicate threshold alarm when an active critical server alarm already exists for the same device',
      () async {
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'id': {'entityType': 'ALARM', 'id': 'srv-alarm-1'},
                  'type': 'High Water Level',
                  'originator': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
                  'originatorName': 'SmartFlood-Station-01',
                  'severity': 'CRITICAL',
                  'status': 'ACTIVE_UNACK',
                  'acknowledged': false,
                  'cleared': false,
                  'createdTime': 2000,
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          )
          ..on(
            'GET',
            '/api/notification/settings/user',
            (_) => MockDioAdapter.jsonResponse({'prefs': <String, dynamic>{}}),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'SmartFlood-Station-01'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                      'label': {'ts': 1000, 'value': 'Bridge A'},
                      'createdTime': {'ts': 1000, 'value': '1700000000000'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                      'install_height_cm': {'ts': 1000, 'value': 200},
                      'threshold_pct': {'ts': 1000, 'value': 90},
                    },
                    'TIME_SERIES': {
                      'water_level_cm': {'ts': 2000, 'value': 192},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          );

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: _validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final mapSub = container.listen(sensorMapControllerProvider, (_, _) {});
        final notifSub = container.listen(
          alarmNotificationControllerProvider,
          (_, _) {},
        );
        addTearDown(mapSub.close);
        addTearDown(notifSub.close);

        await container.read(sensorMapControllerProvider.future);
        final state = await container.read(
          alarmNotificationControllerProvider.future,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(state.activeUnacknowledgedAlarms.map((a) => a.id), [
          'srv-alarm-1',
        ]);
        expect(gateway.dispatchedAlarms.map((a) => a.id), ['srv-alarm-1']);
      },
    );

    test(
      'FlutterLocalAlarmNotificationGateway cancels alarms even when called before ensureInitialized()',
      () async {
        final plugin = _FakeLocalNotificationsPlugin();
        final gateway = FlutterLocalAlarmNotificationGateway(plugin: plugin);

        await gateway.cancelAlarmNotification('alarm-pre-init');
        expect(plugin.initialized, isTrue);
        expect(
          plugin.cancelledIds,
          contains(
            FlutterLocalAlarmNotificationGateway.notificationIdFor(
              'alarm-pre-init',
            ),
          ),
        );

        await gateway.cancelAllAlarmNotifications();
        expect(plugin.cancelAllCalls, 1);
      },
    );

    test(
      'refreshing alarms and sensor map does not wipe silenced water-threshold alarms or re-ring OS alert',
      () async {
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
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
            '/api/notification/settings/user',
            (_) => MockDioAdapter.jsonResponse({
              'prefs': {
                'ALARM': {'MOBILE_APP': true, 'WEB': true},
              },
            }),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'dev-flood-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'Flood Sensor 1'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                      'label': {'ts': 1000, 'value': 'Bridge 1'},
                      'createdTime': {'ts': 1000, 'value': '1700000000000'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                      'install_height_cm': {'ts': 1000, 'value': 200},
                      'threshold_pct': {'ts': 1000, 'value': 80},
                    },
                    'TIME_SERIES': {
                      'water_level_cm': {'ts': 2000, 'value': '180'},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          );

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: _validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final mapSub = container.listen(sensorMapControllerProvider, (_, _) {});
        final notifSub = container.listen(
          alarmNotificationControllerProvider,
          (_, _) {},
        );
        addTearDown(mapSub.close);
        addTearDown(notifSub.close);

        await container.read(sensorMapControllerProvider.future);
        await container.read(alarmNotificationControllerProvider.future);
        await Future<void>.delayed(Duration.zero);

        final localId = AlarmNotificationController.waterThresholdAlarmIdFor(
          'dev-flood-1',
        );
        expect(gateway.dispatchedAlarms.map((a) => a.id), [localId]);

        // Silence the active water-threshold alarm.
        await container
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm(localId);
        expect(gateway.activeNotificationIds, isEmpty);

        // Simulate Home pull-to-refresh (without invalidating alarmNotificationControllerProvider).
        container.read(alarmMutationOverlayProvider.notifier).clearAll();
        container.invalidate(alarmsListProvider(const TbAlarmFilter()));
        await container.read(sensorMapControllerProvider.notifier).refresh();
        await Future<void>.delayed(Duration.zero);

        // Alarm must remain silenced and NOT re-ring.
        expect(gateway.dispatchedAlarms, hasLength(1));
        expect(gateway.activeNotificationIds, isEmpty);
      },
    );

    test(
      'disposing sensorMapControllerProvider and caller mid-ack does not throw',
      () async {
        final gateway = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
        final ackStarted = Completer<void>();
        final ackGate = Completer<void>();

        final dioAdapter = MockDioAdapter()
          ..on(
            'GET',
            '/api/v2/alarms',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'id': {'entityType': 'ALARM', 'id': 'srv-ack-1'},
                  'type': 'High Water',
                  'severity': 'CRITICAL',
                  'status': 'ACTIVE_UNACK',
                  'acknowledged': false,
                  'cleared': false,
                  'originator': {'entityType': 'DEVICE', 'id': 'dev-1'},
                  'originatorName': 'Sensor 1',
                  'createdTime': 1000,
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          )
          ..on(
            'GET',
            '/api/notification/settings/user',
            (_) => MockDioAdapter.jsonResponse({
              'prefs': {
                'ALARM': {'MOBILE_APP': true, 'WEB': true},
              },
            }),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 1,
              'totalElements': 0,
              'hasNext': false,
            }),
          )
          ..on('POST', '/api/alarm/srv-ack-1/ack', (_) async {
            if (!ackStarted.isCompleted) ackStarted.complete();
            await ackGate.future;
            return MockDioAdapter.jsonResponse({
              'id': {'entityType': 'ALARM', 'id': 'srv-ack-1'},
              'type': 'High Water',
              'severity': 'CRITICAL',
              'status': 'ACTIVE_ACK',
              'acknowledged': true,
              'cleared': false,
            });
          });

        final container = ProviderContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(
              FakeSecureStorage(
                initial: {
                  TbStorageKeys.accessToken: _validJwt,
                  TbStorageKeys.refreshToken: 'refresh-1',
                },
              ),
            ),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
            alarmNotificationGatewayProvider.overrideWithValue(gateway),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final mapSub = container.listen(sensorMapControllerProvider, (_, _) {});
        final notifSub = container.listen(
          alarmNotificationControllerProvider,
          (_, _) {},
        );
        await container.read(sensorMapControllerProvider.future);
        await container.read(alarmNotificationControllerProvider.future);

        final pendingAck = container
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm('srv-ack-1');
        await ackStarted.future;

        // Navigate away: both autoDispose providers dispose mid-request.
        mapSub.close();
        notifSub.close();
        await Future<void>.delayed(Duration.zero);

        ackGate.complete();
        await pendingAck;
        expect(
          container
              .read(alarmMutationOverlayProvider)['srv-ack-1']
              ?.acknowledged,
          isTrue,
        );
      },
    );

    test(
      'notificationIdFor produces deterministic 31-bit FNV-1a IDs across restarts',
      () {
        expect(
          FlutterLocalAlarmNotificationGateway.notificationIdFor(
            '550e8400-e29b-41d4-a716-446655440000',
          ),
          144586024,
        );
        expect(
          FlutterLocalAlarmNotificationGateway.notificationIdFor(
            '7c9e6679-7425-40de-944b-e07fc1f90ae7',
          ),
          151384211,
        );
        expect(
          FlutterLocalAlarmNotificationGateway.notificationIdFor(
            'water-threshold:dev-7',
          ),
          805671651,
        );
      },
    );

    test(
      'acknowledged water-threshold alarm stays silenced across app restarts until water recedes',
      () async {
        final prefs = FakeAppPreferences();
        final gateway1 = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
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
            '/api/notification/settings/user',
            (_) => MockDioAdapter.jsonResponse({'prefs': <String, dynamic>{}}),
          )
          ..on(
            'POST',
            '/api/entitiesQuery/find',
            (_) => MockDioAdapter.jsonResponse({
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'flood-dev-9'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'name': {'ts': 1000, 'value': 'Culvert Sensor 9'},
                      'type': {'ts': 1000, 'value': 'SmartFlood'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 1000, 'value': true},
                    },
                    'SHARED_ATTRIBUTE': {
                      'install_height_cm': {'ts': 1000, 'value': 200},
                      'threshold_pct': {'ts': 1000, 'value': 90},
                    },
                    'TIME_SERIES': {
                      'water_level_cm': {'ts': 1000, 'value': 195},
                    },
                  },
                },
              ],
              'totalPages': 1,
              'totalElements': 1,
              'hasNext': false,
            }),
          );

        ProviderContainer makeContainer(MemoryAlarmNotificationGateway gw) {
          return ProviderContainer(
            overrides: [
              tbStorageProvider.overrideWithValue(
                FakeSecureStorage(
                  initial: {
                    TbStorageKeys.accessToken: _validJwt,
                    TbStorageKeys.refreshToken: 'refresh-1',
                  },
                ),
              ),
              tbAppPreferencesProvider.overrideWithValue(prefs),
              tbHttpClientAdapterProvider.overrideWithValue(dioAdapter),
              alarmNotificationGatewayProvider.overrideWithValue(gw),
              wsChannelFactoryProvider.overrideWithValue(
                (_) => FakeWebSocketChannel(),
              ),
            ],
          );
        }

        // First app session: alarm pops up, user acknowledges it.
        final c1 = makeContainer(gateway1);
        final m1 = c1.listen(sensorMapControllerProvider, (_, _) {});
        final n1 = c1.listen(alarmNotificationControllerProvider, (_, _) {});
        await c1.read(sensorMapControllerProvider.future);
        await c1.read(alarmNotificationControllerProvider.future);
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final expectedId = AlarmNotificationController.waterThresholdAlarmIdFor(
          'flood-dev-9',
        );
        expect(gateway1.dispatchedAlarms.map((a) => a.id), [expectedId]);

        await c1
            .read(alarmNotificationControllerProvider.notifier)
            .acknowledgeAlarm(expectedId);
        await Future<void>.delayed(Duration.zero);
        expect(prefs.silencedWaterAlarmIds, contains(expectedId));

        m1.close();
        n1.close();
        c1.dispose();

        // Second app session (fresh container, same persisted prefs): alarm stays silenced!
        final gateway2 = MemoryAlarmNotificationGateway(
          osPermissionGranted: true,
        );
        final c2 = makeContainer(gateway2);
        addTearDown(c2.dispose);
        final m2 = c2.listen(sensorMapControllerProvider, (_, _) {});
        final n2 = c2.listen(alarmNotificationControllerProvider, (_, _) {});
        addTearDown(m2.close);
        addTearDown(n2.close);

        await c2.read(sensorMapControllerProvider.future);
        final rebootState = await c2.read(
          alarmNotificationControllerProvider.future,
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        expect(rebootState.activeUnacknowledgedAlarms, isEmpty);
        expect(gateway2.dispatchedAlarms, isEmpty);
      },
    );
  });
}

class _FakeLocalNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  bool initialized = false;
  final List<int> cancelledIds = <int>[];
  int cancelAllCalls = 0;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    initialized = true;
    return true;
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelledIds.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
  }
}
