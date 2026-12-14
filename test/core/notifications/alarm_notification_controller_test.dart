import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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
  });
}
