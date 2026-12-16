import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_network_inspector.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_secure_storage.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/alarm_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/modules/device/device_details_page.dart';

import '../../helpers/fake_app_preferences.dart';
import '../../helpers/fake_secure_storage.dart';
import '../../helpers/fake_ws_channel.dart';
import '../../helpers/mock_dio_adapter.dart';
import '../../helpers/test_container.dart';

String _buildJwt({required Duration expiresIn}) {
  final expSeconds =
      DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  final header = base64Url.encode(utf8.encode('{"alg":"HS512","typ":"JWT"}'));
  final payload = base64Url.encode(
    utf8.encode('{"sub":"tenant@tb.io","exp":$expSeconds}'),
  );
  return '$header.$payload.sig';
}

final class _CountingSlowStorage implements TbStorage {
  _CountingSlowStorage({required Map<String, String> initial})
    : _data = Map<String, String>.from(initial);

  static const _readDelay = Duration(milliseconds: 15);
  final Map<String, String> _data;
  int readCalls = 0;

  @override
  Future<String?> read(String key) async {
    readCalls++;
    await Future<void>.delayed(_readDelay);
    return _data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _data.clear();
  }
}

final class _DelayedDeviceRepo implements DeviceRepository {
  _DelayedDeviceRepo(this.devices);

  final List<TbDeviceInfo> devices;

  @override
  Future<Map<String, ({int active, int inactive})>> countDevicesByProfileName({
    CancelToken? cancelToken,
  }) async => const {};

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) async => PageData<TbDeviceInfo>(
    data: devices,
    totalPages: 1,
    totalElements: devices.length,
    hasNext: false,
  );

  @override
  Future<PageData<TbDeviceProfileSummary>> getDeviceProfiles(
    PageQuery query, {
    CancelToken? cancelToken,
    bool withCounts = true,
  }) async => const PageData<TbDeviceProfileSummary>(
    data: [],
    totalPages: 0,
    totalElements: 0,
    hasNext: false,
  );

  @override
  Future<TbDeviceInfo> getDeviceInfo(String deviceId) async =>
      devices.firstWhere((d) => d.id == deviceId);

  @override
  Future<TbDeviceCredentials> getDeviceCredentials(String deviceId) async =>
      TbDeviceCredentials(
        id: 'c-$deviceId',
        deviceId: deviceId,
        credentialsType: 'ACCESS_TOKEN',
        credentialsId: 'tok',
      );

  @override
  Future<TbClaimResult> claimDevice(
    String deviceName, {
    String? secretKey,
  }) async => const TbClaimResult(response: 'SUCCESS');

  @override
  Future<TbDeviceInfo?> findDeviceByAccessToken(String accessToken) async =>
      null;

  @override
  Future<TbDeviceInfo> importDeviceByAccessToken({
    required String accessToken,
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
  }) async => TbDeviceInfo(id: 'imported-1', name: name, type: 'SmartFlood');

  @override
  Future<void> deleteDevice(String deviceId) async {}

  @override
  Future<TbDeviceInfo> updateDeviceFirmware(
    String deviceId, {
    String? firmwareId,
  }) async => getDeviceInfo(deviceId);

  @override
  Future<TbDeviceInfo> updateDeviceDetails(
    String deviceId, {
    required String name,
    String? label,
    String? deviceProfileId,
    String? deviceProfileName,
    String? firmwareId,
    bool updateFirmware = false,
  }) async => getDeviceInfo(deviceId);
}

final class _DelayedTelemetryRepo implements TelemetryRepository {
  _DelayedTelemetryRepo({required this.delay});

  final Duration delay;
  int maxInFlight = 0;
  int _inFlight = 0;

  Future<T> _run<T>(T value) async {
    _inFlight++;
    if (_inFlight > maxInFlight) maxInFlight = _inFlight;
    await Future<void>.delayed(delay);
    _inFlight--;
    return value;
  }

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope,
  ) => _run(const <TbAttributeEntry>[]);

  @override
  Future<void> saveAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    Map<String, dynamic> attributes,
  ) async {}

  @override
  Future<void> deleteAttributes(
    EntityId entityId,
    TbAttributeScope scope,
    List<String> keys,
  ) async {}

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) => _run(const <String, TbTsPoint>{
    'water_level_cm': TbTsPoint(
      ts: 1700000000000,
      rawValue: 22,
      numericValue: 22,
    ),
  });

  @override
  Future<Map<String, List<TbTsPoint>>> getTimeseriesHistory(
    TbTsHistoryQuery query, {
    CancelToken? cancelToken,
  }) => _run(const <String, List<TbTsPoint>>{});
}

class _LiveServerConfig extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz/',
    mode: SessionMode.live,
  );
}

void main() {
  group('Device telemetry & API latency / waterfall benchmarks', () {
    test(
      'telemetry history caches 404 on /history and reuses keys across truncation retry and range switches',
      () async {
        const device = EntityId(entityType: EntityType.device, id: 'dev-1');
        const devicePath = '/api/plugins/telemetry/DEVICE/dev-1';
        const keysPath = '$devicePath/keys/timeseries';
        const latestPath = '$devicePath/values/timeseries';
        const historyPath = '$devicePath/values/timeseries/history';

        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage(
          initial: {
            TbStorageKeys.accessToken: _buildJwt(
              expiresIn: const Duration(hours: 2),
            ),
            TbStorageKeys.refreshToken: 'refresh-1',
          },
        );
        final container = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );

        adapter.on('GET', keysPath, (_) {
          return MockDioAdapter.jsonResponse(['water_level_cm', 'battery_pct']);
        });
        // Simulate pre-4.4 ThingsBoard: /values/timeseries/history returns 404.
        adapter.on(
          'GET',
          historyPath,
          (_) => MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
        );
        adapter.on('GET', latestPath, (opts) {
          final isHistoryFallback = opts.queryParameters.containsKey('startTs');
          if (!isHistoryFallback) {
            return MockDioAdapter.jsonResponse({
              'water_level_cm': [
                {'ts': 1700000000000, 'value': 24.5},
              ],
              'battery_pct': [
                {'ts': 1700000000000, 'value': 88},
              ],
            });
          }
          final agg = opts.queryParameters['agg'];
          if (agg == 'NONE') {
            // Return full 1000 points so TelemetryHistoryNotifier triggers averaged re-read.
            return MockDioAdapter.jsonResponse({
              'water_level_cm': [
                for (var i = 0; i < 1000; i++)
                  {'ts': 1700000000000 + i * 60000, 'value': 20.0 + (i % 5)},
              ],
            });
          }
          return MockDioAdapter.jsonResponse({
            'water_level_cm': [
              {'ts': 1700000000000, 'value': 22.0},
              {'ts': 1700003600000, 'value': 24.5},
            ],
          });
        });

        container.listen(entityLatestTelemetryProvider(device), (_, _) {});
        container.listen(entityTelemetryHistoryProvider(device), (_, _) {});

        // Load latest telemetry first (typical on DeviceDetailsPage), then history + 7d range.
        await container.read(entityLatestTelemetryProvider(device).future);
        await container.read(entityTelemetryHistoryProvider(device).future);

        final now = DateTime.now().millisecondsSinceEpoch;
        await container
            .read(entityTelemetryHistoryProvider(device).notifier)
            .loadRange(
              TbTsHistoryQuery(
                entityId: device,
                keys: const [],
                startTs: now - const Duration(days: 7).inMilliseconds,
                endTs: now,
                intervalMs: 3600000,
                limit: 1000,
                agg: TsAggregation.avg,
              ),
            );

        final keysCalls = adapter.capturedRequests
            .where((r) => r.path == keysPath)
            .length;
        final history404Calls = adapter.capturedRequests
            .where((r) => r.path == historyPath)
            .length;

        expect(
          history404Calls,
          1,
          reason:
              'After first 404 on /values/timeseries/history, host should skip dead 404 probes on retry and range switch',
        );
        expect(
          keysCalls,
          0,
          reason:
              'Latest telemetry already returned the entity keys, so history should not waste RTTs on /keys/timeseries',
        );
      },
    );

    test(
      'TbAuthSessionCoordinator avoids repeated secure-storage reads across concurrent requests',
      () async {
        final adapter = MockDioAdapter();
        final slowStorage = _CountingSlowStorage(
          initial: {
            TbStorageKeys.accessToken: _buildJwt(
              expiresIn: const Duration(hours: 2),
            ),
            TbStorageKeys.refreshToken: 'refresh-1',
          },
        );
        final client = TbApiClient(
          baseUrl: 'https://thingsboard.democloud.xyz/',
          storage: slowStorage,
          httpClientAdapter: adapter,
        );

        adapter.on(
          'GET',
          '/api/device/info/d1',
          (_) => MockDioAdapter.jsonResponse({
            'id': {'id': 'd1'},
          }),
        );

        await Future.wait([
          for (var i = 0; i < 12; i++)
            client.get<Map<String, dynamic>>('/api/device/info/d1'),
        ]);

        expect(
          slowStorage.readCalls,
          1,
          reason:
              '12 concurrent requests should share 1 cached access token read instead of hitting Keystore/Keychain 12 times',
        );
      },
    );

    test(
      'SensorMapController fetches alarms and entitiesQuery/find in parallel in Live mode',
      () async {
        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage(
          initial: {
            TbStorageKeys.accessToken: _buildJwt(
              expiresIn: const Duration(hours: 2),
            ),
            TbStorageKeys.refreshToken: 'refresh-1',
          },
        );
        final container = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(storage),
            tbAppPreferencesProvider.overrideWithValue(FakeAppPreferences()),
            tbHttpClientAdapterProvider.overrideWithValue(adapter),
            wsChannelFactoryProvider.overrideWithValue(
              (_) => FakeWebSocketChannel(),
            ),
          ],
        );

        var alarmsInFlight = false;
        var entitiesInFlight = false;
        var overlapped = false;

        adapter.on('GET', '/api/v2/alarms', (_) async {
          alarmsInFlight = true;
          if (entitiesInFlight) overlapped = true;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          alarmsInFlight = false;
          return MockDioAdapter.jsonResponse({
            'data': const <dynamic>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          });
        });
        adapter.on('POST', '/api/entitiesQuery/find', (_) async {
          entitiesInFlight = true;
          if (alarmsInFlight) overlapped = true;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          entitiesInFlight = false;
          return MockDioAdapter.jsonResponse({
            'data': const <dynamic>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          });
        });

        container.listen(sensorMapControllerProvider, (_, _) {});
        final sw = Stopwatch()..start();
        await container.read(sensorMapControllerProvider.future);
        sw.stop();

        expect(
          overlapped,
          isTrue,
          reason:
              'Alarms and entitiesQuery/find are independent and must start in parallel',
        );
        expect(
          sw.elapsedMilliseconds,
          lessThan(90),
          reason:
              'Parallel 50ms + 50ms calls should complete in ~1 RTT (<90ms), not sequential 2 RTTs (>=100ms)',
        );
      },
    );

    test(
      'SensorMapController repository fallback fetches per-device telemetry concurrently instead of serially',
      () async {
        final devices = [
          for (var i = 0; i < 6; i++)
            TbDeviceInfo(
              id: 'dev-$i',
              name: 'Sensor $i',
              type: 'Bringter Flood',
              active: true,
            ),
        ];
        final delayedTel = _DelayedTelemetryRepo(
          delay: const Duration(milliseconds: 25),
        );
        final container = createTestContainer(
          overrides: [
            tbStorageProvider.overrideWithValue(FakeSecureStorage()),
            tbAppPreferencesProvider.overrideWithValue(
              FakeAppPreferences(sessionMode: SessionMode.demo),
            ),
            deviceRepositoryProvider.overrideWithValue(
              _DelayedDeviceRepo(devices),
            ),
            telemetryRepositoryProvider.overrideWithValue(delayedTel),
            alarmRepositoryProvider.overrideWithValue(
              DemoAlarmRepository(const []),
            ),
          ],
        );

        container.listen(sensorMapControllerProvider, (_, _) {});
        final sw = Stopwatch()..start();
        final snapshot = await container.read(
          sensorMapControllerProvider.future,
        );
        sw.stop();

        expect(snapshot.nodes.length, 6);
        expect(
          delayedTel.maxInFlight,
          greaterThan(1),
          reason: 'Fallback repository calls must run concurrently, not 1-by-1',
        );
        expect(
          sw.elapsedMilliseconds,
          lessThan(220),
          reason:
              '6 devices x 4 calls at 25ms serially takes >=600ms; bounded parallelism should take <220ms',
        );
      },
    );

    testWidgets(
      'DeviceDetailsPage starts telemetry & attributes requests in parallel with getDeviceInfo',
      (tester) async {
        const deviceId = 'dev-fast-1';
        const devicePath = '/api/plugins/telemetry/DEVICE/$deviceId';

        final adapter = MockDioAdapter();
        final storage = FakeSecureStorage(
          initial: {
            TbStorageKeys.accessToken: _buildJwt(
              expiresIn: const Duration(hours: 2),
            ),
            TbStorageKeys.refreshToken: 'refresh-1',
          },
        );

        var deviceInfoInFlight = false;
        var telemetryOverlappedDeviceInfo = false;

        adapter.on('GET', '/api/device/info/$deviceId', (_) async {
          deviceInfoInFlight = true;
          await Future<void>.delayed(const Duration(milliseconds: 40));
          deviceInfoInFlight = false;
          return MockDioAdapter.jsonResponse({
            'id': {'entityType': 'DEVICE', 'id': deviceId},
            'name': 'Flood Node 1',
            'type': 'Bringter Flood',
            'active': true,
          });
        });
        adapter.on('GET', '$devicePath/values/timeseries', (_) {
          if (deviceInfoInFlight) telemetryOverlappedDeviceInfo = true;
          return MockDioAdapter.jsonResponse({
            'water_level_cm': [
              {'ts': 1700000000000, 'value': 18.0},
            ],
          });
        });
        for (final scope in const [
          'SERVER_SCOPE',
          'SHARED_SCOPE',
          'CLIENT_SCOPE',
        ]) {
          adapter.on(
            'GET',
            '$devicePath/values/attributes/$scope',
            (_) => MockDioAdapter.jsonResponse(const <dynamic>[]),
          );
        }
        adapter.on(
          'GET',
          '$devicePath/keys/timeseries',
          (_) => MockDioAdapter.jsonResponse(['water_level_cm']),
        );
        adapter.on(
          'GET',
          '$devicePath/values/timeseries/history',
          (_) => MockDioAdapter.jsonResponse({
            'water_level_cm': [
              {'ts': 1700000000000, 'value': 18.0},
            ],
          }),
        );

        await tester.runAsync(() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                tbStorageProvider.overrideWithValue(storage),
                tbAppPreferencesProvider.overrideWithValue(
                  FakeAppPreferences(sessionMode: SessionMode.live),
                ),
                serverConfigProvider.overrideWith(_LiveServerConfig.new),
                tbHttpClientAdapterProvider.overrideWithValue(adapter),
                wsChannelFactoryProvider.overrideWithValue(
                  (_) => FakeWebSocketChannel(),
                ),
              ],
              child: MaterialApp(
                theme: tbLightTheme(),
                home: const DeviceDetailsPage(deviceId: deviceId),
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await tester.pump();
        });

        expect(
          telemetryOverlappedDeviceInfo,
          isTrue,
          reason:
              'Latest telemetry should start immediately alongside getDeviceInfo instead of waiting for device info RTT',
        );
      },
    );

    test(
      'TbNetworkLog.record skips deep JSON redaction when no inspector sink is registered',
      () {
        TbNetworkLog.registerSink(null);
        addTearDown(() => TbNetworkLog.registerSink(null));

        // Construct a large 5,000-point telemetry response body
        final hugeBody = <String, dynamic>{
          'water_level_cm': [
            for (var i = 0; i < 5000; i++)
              {'ts': 1700000000000 + i * 1000, 'value': 15.2 + (i % 10)},
          ],
        };

        final sw = Stopwatch()..start();
        for (var i = 0; i < 20; i++) {
          TbNetworkLog.record(
            method: 'GET',
            url:
                'https://thingsboard.democloud.xyz/api/plugins/telemetry/DEVICE/d1/values/timeseries',
            statusCode: 200,
            durationMs: 12,
            responseBody: hugeBody,
          );
        }
        sw.stop();

        expect(
          sw.elapsedMilliseconds,
          lessThan(5),
          reason:
              'With no sink registered, TbNetworkLog.record must return immediately without deep-cloning 100,000 JSON nodes',
        );
      },
    );

    test(
      'TbNetworkLog.record caps large telemetry list previews when inspector sink is active',
      () {
        final recorded = <TbNetworkLogEntry>[];
        TbNetworkLog.registerSink(recorded.add);
        addTearDown(() => TbNetworkLog.registerSink(null));

        final hugeBody = <String, dynamic>{
          'token': 'secret-jwt',
          'water_level_cm': [
            for (var i = 0; i < 5000; i++)
              {'ts': 1700000000000 + i * 1000, 'value': 15.2 + (i % 10)},
          ],
        };

        final sw = Stopwatch()..start();
        for (var i = 0; i < 20; i++) {
          TbNetworkLog.record(
            method: 'GET',
            url:
                'https://thingsboard.democloud.xyz/api/plugins/telemetry/DEVICE/d1/values/timeseries',
            statusCode: 200,
            durationMs: 12,
            responseBody: hugeBody,
          );
        }
        sw.stop();

        expect(recorded, hasLength(20));
        final body = recorded.first.responseBody as Map<dynamic, dynamic>;
        expect(body['token'], '***');
        final series = body['water_level_cm'] as List<dynamic>;
        expect(series.length, 26); // 25 preview points + truncation marker
        expect(series.last, '... (4975 more items)');
        expect(
          sw.elapsedMilliseconds,
          lessThan(25),
          reason:
              'Preview-capped redaction should process 20 large telemetry responses in <25ms instead of >200ms',
        );
      },
    );

    test(
      'RestAlarmRepository caches /api/v2/alarms 404 across subsequent alarm queries',
      () async {
        final adapter = MockDioAdapter();
        final client = TbApiClient(
          baseUrl: 'https://thingsboard.democloud.xyz/',
          storage: FakeSecureStorage(),
          httpClientAdapter: adapter,
        );
        final repo = RestAlarmRepository(client: client);

        adapter.on(
          'GET',
          '/api/v2/alarms',
          (_) => MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
        );
        adapter.on(
          'GET',
          '/api/alarms',
          (_) => MockDioAdapter.jsonResponse({
            'data': const <dynamic>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          }),
        );

        await repo.getAlarms(const PageQuery(), const TbAlarmFilter());
        await repo.getAlarms(const PageQuery(), const TbAlarmFilter());
        await repo.getAlarms(const PageQuery(), const TbAlarmFilter());

        final v2Calls = adapter.capturedRequests
            .where((r) => r.path == '/api/v2/alarms')
            .length;
        final v1Calls = adapter.capturedRequests
            .where((r) => r.path == '/api/alarms')
            .length;
        expect(v2Calls, 1);
        expect(v1Calls, 3);
      },
    );
  });
}
