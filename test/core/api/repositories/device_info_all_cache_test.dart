import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';

import '../../../helpers/fake_app_preferences.dart';
import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/mock_dio_adapter.dart';

void main() {
  late MockDioAdapter adapter;
  late TbApiClient client;

  setUp(() {
    adapter = MockDioAdapter();
    client = TbApiClient(
      baseUrl: 'https://thingsboard.democloud.xyz/',
      storage: FakeSecureStorage(),
      httpClientAdapter: adapter,
    );
  });

  test(
    'a 404 on /api/deviceInfos/all is remembered for later launches',
    () async {
      final prefs = FakeAppPreferences();
      var deviceInfosAllCalls = 0;
      adapter.on('GET', '/api/deviceInfos/all', (_) {
        deviceInfosAllCalls++;
        return MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404);
      });
      adapter.on(
        'GET',
        '/api/tenant/deviceInfos',
        (_) => MockDioAdapter.jsonResponse({
          'data': <Object>[],
          'totalPages': 0,
          'totalElements': 0,
          'hasNext': false,
        }),
      );

      await RestDeviceRepository(
        client: client,
        preferences: prefs,
      ).getDevices(const PageQuery(), const TbDeviceQuery());
      expect(deviceInfosAllCalls, 1);

      // A new repository (next launch) must not repeat the 404 round trip.
      await RestDeviceRepository(
        client: client,
        preferences: prefs,
      ).getDevices(const PageQuery(), const TbDeviceQuery());
      expect(deviceInfosAllCalls, 1);
    },
  );

  test('the stored 404 is per host: another server is probed again', () async {
    final prefs = FakeAppPreferences();
    var deviceInfosAllCalls = 0;
    adapter.on('GET', '/api/deviceInfos/all', (_) {
      deviceInfosAllCalls++;
      return MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404);
    });
    adapter.on(
      'GET',
      '/api/tenant/deviceInfos',
      (_) => MockDioAdapter.jsonResponse({
        'data': <Object>[],
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
      }),
    );
    await RestDeviceRepository(
      client: client,
      preferences: prefs,
    ).getDevices(const PageQuery(), const TbDeviceQuery());
    final other = TbApiClient(
      baseUrl: 'https://other.example.com/',
      storage: FakeSecureStorage(),
      httpClientAdapter: adapter,
    );
    await RestDeviceRepository(
      client: other,
      preferences: prefs,
    ).getDevices(const PageQuery(), const TbDeviceQuery());
    expect(deviceInfosAllCalls, 2);
  });

  test(
    'getDevices(active: true) falls back to unfiltered entitiesQuery/find when server active filter returns empty',
    () async {
      final adapter = MockDioAdapter()
        ..on(
          'GET',
          '/api/deviceInfos/all',
          (_) => MockDioAdapter.jsonResponse({
            'data': <Object>[],
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
          }),
        )
        ..on('POST', '/api/entitiesQuery/find', (opts) {
          final body = opts.data as Map<String, dynamic>;
          // Simulate server where keyFilters on active returns empty, while
          // unfiltered query exposes SERVER_ATTRIBUTE.active = true.
          if (body.containsKey('keyFilters')) {
            return MockDioAdapter.jsonResponse({
              'data': <Object>[],
              'totalPages': 0,
              'totalElements': 0,
              'hasNext': false,
            });
          }
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'entityId': {'entityType': 'DEVICE', 'id': 'dev-on-1'},
                'latest': {
                  'ENTITY_FIELD': {
                    'name': {'value': 'Flood-01'},
                    'type': {'value': 'SmartFlood'},
                    'label': {'value': 'Bridge A'},
                  },
                  'SERVER_ATTRIBUTE': {
                    'active': {'value': true},
                  },
                },
              },
              {
                'entityId': {'entityType': 'DEVICE', 'id': 'dev-off-2'},
                'latest': {
                  'ENTITY_FIELD': {
                    'name': {'value': 'Flood-02'},
                    'type': {'value': 'SmartFlood'},
                    'label': {'value': 'Bridge B'},
                  },
                  'SERVER_ATTRIBUTE': {
                    'active': {'value': false},
                  },
                },
              },
              {
                'entityId': {'entityType': 'DEVICE', 'id': 'dev-on-3'},
                'latest': {
                  'ENTITY_FIELD': {
                    'name': {'value': 'Flood-03'},
                    'type': {'value': 'SmartFlood'},
                    'label': {'value': 'Bridge C'},
                  },
                  'SERVER_ATTRIBUTE': {
                    'active': {'value': 'true'},
                  },
                },
              },
            ],
            'totalPages': 1,
            'totalElements': 3,
            'hasNext': false,
          });
        });

      final client = TbApiClient(
        baseUrl: 'https://demo.tb.io/',
        storage: FakeSecureStorage(),
        httpClientAdapter: adapter,
      );
      final repo = RestDeviceRepository(
        client: client,
        preferences: FakeAppPreferences(),
      );

      final online = await repo.getDevices(
        const PageQuery(),
        const TbDeviceQuery(active: true),
      );
      expect(online.data.map((d) => d.id), ['dev-on-1', 'dev-on-3']);
      expect(online.data.every((d) => d.active), isTrue);
      expect(online.totalElements, 2);
    },
  );
}
