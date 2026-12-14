import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/ws/device_live_status.dart';
import 'package:thingsboard_democloud_app/core/api/ws/telemetry_ws_service.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';
import '../../helpers/test_container.dart';

void main() {
  void settle(FakeAsync async) {
    async.flushMicrotasks();
    async.elapse(Duration.zero);
    async.flushMicrotasks();
  }

  group('WebSocket & Dashboard Live Status Stability', () {
    test(
      'TbWebSocketService backs off exponentially when server closes socket before valid frame, and resets after errorCode 0',
      () {
        fakeAsync((async) {
          final channels = <FakeWebSocketChannel>[];
          final service = TbWebSocketService(
            wsUriProvider: () => Uri.parse('wss://tb.example/api/ws'),
            tokenProvider: () async => 'valid-jwt',
            baseReconnectDelay: const Duration(milliseconds: 500),
            channelFactory: (_) {
              final ch = FakeWebSocketChannel();
              channels.add(ch);
              return ch;
            },
          );

          final sub = service
              .subscribe(
                type: WsCommandType.entityData,
                payload: const {'query': <String, dynamic>{}},
              )
              .listen((_) {});
          settle(async);
          expect(channels.length, 1);

          // Server immediately drops connection #1 (e.g. invalid query payload) before any errorCode: 0 frame.
          unawaited(channels[0].simulateServerClose(1007, 'Invalid payload'));
          settle(async);
          expect(service.currentState, WsConnectionState.reconnecting);

          // Attempt 0 -> 500ms base + up to 25% jitter (500..625ms).
          async.elapse(const Duration(milliseconds: 499));
          expect(channels.length, 1);
          async.elapse(const Duration(milliseconds: 126));
          settle(async);
          expect(channels.length, 2);

          // Server immediately drops connection #2 again -> must back off to 1000ms + jitter (1000..1250ms).
          unawaited(channels[1].simulateServerClose(1007, 'Invalid payload'));
          settle(async);
          async.elapse(const Duration(milliseconds: 500));
          settle(async);
          expect(
            channels.length,
            2,
            reason: 'Must not reconnect at 500ms on consecutive failure',
          );
          async.elapse(const Duration(milliseconds: 750));
          settle(async);
          expect(channels.length, 3);

          // Connection #3 receives a valid server frame (errorCode: 0), resetting backoff!
          channels[2].pushServerJson({'cmdId': 1, 'errorCode': 0});
          settle(async);

          // Later drop after healthy session reconnects at base 500ms + jitter again.
          unawaited(channels[2].simulateServerClose(1001, 'Going away'));
          settle(async);
          async.elapse(const Duration(milliseconds: 625));
          settle(async);
          expect(channels.length, 4);

          unawaited(sub.cancel());
          unawaited(service.dispose());
          settle(async);
        });
      },
    );

    test(
      'wsStableLiveProvider debounces <2.5s transient reconnect blips and requires 1.2s stability after drop',
      () {
        fakeAsync((async) {
          final stateCtrl = StreamController<WsConnectionState>.broadcast();
          final container = ProviderContainer(
            overrides: [
              wsConnectionStateProvider.overrideWith((ref) => stateCtrl.stream),
            ],
          );

          final emitted = <bool>[];
          container.listen<bool>(
            wsStableLiveProvider,
            (_, next) => emitted.add(next),
            fireImmediately: true,
          );

          expect(emitted.last, isFalse);

          // Initial authenticated -> immediately true.
          stateCtrl.add(WsConnectionState.authenticated);
          settle(async);
          expect(emitted.last, isTrue);

          // Brief 1.5s reconnecting blip -> stays true (no LIVE/OFFLINE flicker!).
          stateCtrl.add(WsConnectionState.reconnecting);
          settle(async);
          async.elapse(const Duration(milliseconds: 1500));
          expect(emitted.last, isTrue);

          stateCtrl.add(WsConnectionState.authenticated);
          settle(async);
          async.elapse(const Duration(seconds: 3));
          expect(emitted, [false, true]);

          // Sustained >= 2.5s disconnect transitions badge to false.
          stateCtrl.add(WsConnectionState.reconnecting);
          settle(async);
          async.elapse(const Duration(milliseconds: 2500));
          expect(emitted.last, isFalse);

          // Brief 400ms authenticated flash followed by reconnecting stays false!
          stateCtrl.add(WsConnectionState.authenticated);
          settle(async);
          async.elapse(const Duration(milliseconds: 400));
          expect(emitted.last, isFalse);

          stateCtrl.add(WsConnectionState.reconnecting);
          settle(async);
          async.elapse(const Duration(seconds: 2));
          expect(emitted.last, isFalse);

          // Stable authenticated for >= 1.2s flips back to true.
          stateCtrl.add(WsConnectionState.authenticated);
          settle(async);
          async.elapse(const Duration(milliseconds: 1199));
          expect(emitted.last, isFalse);
          async.elapse(const Duration(milliseconds: 1));
          expect(emitted.last, isTrue);

          container.dispose();
          unawaited(stateCtrl.close());
          settle(async);
        });
      },
    );

    test(
      'applyDeviceLiveFrame ignores empty active placeholder (ts: 0, value: "") so online devices never blink offline',
      () {
        const seedDevice = TbDeviceInfo(
          id: 'dev-1',
          name: 'River Gauge 1',
          type: 'WaterSensor',
          active: true,
        );

        // Initial ENTITY_DATA frame with unset SERVER_ATTRIBUTE active: {ts: 0, value: ""}
        final afterPlaceholder = applyDeviceLiveFrame(
          const DeviceLiveSnapshot(),
          {
            'data': {
              'hasNext': false,
              'data': [
                {
                  'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
                  'latest': {
                    'ENTITY_FIELD': {
                      'type': {'ts': 1700000000000, 'value': 'WaterSensor'},
                    },
                    'SERVER_ATTRIBUTE': {
                      'active': {'ts': 0, 'value': ''},
                    },
                  },
                },
              ],
            },
          },
        );

        // Unknown `active` must stay null so REST `active: true` stands.
        expect(afterPlaceholder.devices['dev-1']?.active, isNull);
        expect(afterPlaceholder.withStatus(seedDevice).active, isTrue);

        // Real server update `active: true` at ts 1000 sets live active = true.
        final afterOnline = applyDeviceLiveFrame(afterPlaceholder, {
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
              'latest': {
                'SERVER_ATTRIBUTE': {
                  'active': {'ts': 1000, 'value': 'true'},
                },
              },
            },
          ],
        });
        expect(afterOnline.withStatus(seedDevice).active, isTrue);

        // Subsequent telemetry update carrying placeholder `{ts: 0, value: ""}` must NOT flip active to false!
        final afterEmptyUpdate = applyDeviceLiveFrame(afterOnline, {
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
              'latest': {
                'SERVER_ATTRIBUTE': {
                  'active': {'ts': 0, 'value': ''},
                },
              },
            },
          ],
        });
        expect(afterEmptyUpdate.withStatus(seedDevice).active, isTrue);

        // Genuine newer `active: false` at ts 2000 transitions device to offline.
        final afterOffline = applyDeviceLiveFrame(afterEmptyUpdate, {
          'update': [
            {
              'entityId': {'entityType': 'DEVICE', 'id': 'dev-1'},
              'latest': {
                'SERVER_ATTRIBUTE': {
                  'active': {'ts': 2000, 'value': 'false'},
                },
              },
            },
          ],
        });
        expect(afterOffline.withStatus(seedDevice).active, isFalse);
      },
    );

    test(
      'deviceLiveStatusProvider and SensorMapController cap EntityDataQuery pageSize <= 100',
      () async {
        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage();
        await storage.write(
          TbStorageKeys.accessToken,
          // Non-expired JWT payload: {"sub":"u","exp":4102444800}
          'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJ1IiwiZXhwIjo0MTAyNDQ0ODAwfQ.sig',
        );
        final wsChannel = FakeWebSocketChannel();

        adapter.on(
          'POST',
          '/api/entitiesQuery/find',
          (_) => MockDioAdapter.jsonResponse({
            'data': const <Object?>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          }),
        );
        adapter.on(
          'GET',
          '/api/v2/alarms',
          (_) => MockDioAdapter.jsonResponse({
            'data': const <Object?>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          }),
        );

        final container = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue((_) => wsChannel),
          ],
        );
        addTearDown(container.dispose);

        container.listen(deviceLiveStatusProvider, (_, _) {});
        container.listen(sensorMapControllerProvider, (_, _) {});
        await container.read(sensorMapControllerProvider.future);
        await Future<void>.delayed(Duration.zero);

        // Check REST /api/entitiesQuery/find pageSize <= 100.
        final findReq = adapter.capturedRequests.firstWhere(
          (r) => r.path == '/api/entitiesQuery/find',
        );
        final findBody = findReq.data as Map<String, dynamic>;
        final findPageSize =
            (findBody['pageLink'] as Map<String, dynamic>)['pageSize'] as int;
        expect(findPageSize, lessThanOrEqualTo(100));

        // Check all WS ENTITY_DATA commands cap query.pageLink.pageSize <= 100.
        final entityCmds = <Map<String, dynamic>>[];
        for (final frame in wsChannel.decodedSentFrames) {
          final cmds = frame['cmds'] as List<dynamic>? ?? const [];
          for (final cmd in cmds.whereType<Map<String, dynamic>>()) {
            if (cmd['type'] == 'ENTITY_DATA') {
              entityCmds.add(cmd);
            }
          }
        }
        expect(entityCmds.length, greaterThanOrEqualTo(2));
        for (final cmd in entityCmds) {
          final query = cmd['query'] as Map<String, dynamic>;
          final pageLink = query['pageLink'] as Map<String, dynamic>;
          expect(pageLink['pageSize'] as int, lessThanOrEqualTo(100));
        }
      },
    );
  });
}
