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
}
