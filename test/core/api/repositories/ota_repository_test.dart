import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/ota_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';

import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/mock_dio_adapter.dart';

void main() {
  late MockDioAdapter adapter;
  late FakeSecureStorage storage;
  late TbApiClient client;

  setUp(() {
    adapter = MockDioAdapter();
    storage = FakeSecureStorage();
    client = TbApiClient(
      baseUrl: 'https://thingsboard.democloud.xyz/',
      storage: storage,
      httpClientAdapter: adapter,
    );
  });

  group('RestOtaRepository', () {
    test(
      'getOtaPackages parses live DemoCloud /api/otaPackages response and query parameters',
      () async {
        final repo = RestOtaRepository(client: client);
        Map<String, dynamic>? capturedQuery;

        adapter.on('GET', '/api/otaPackages', (opts) {
          capturedQuery = opts.queryParameters;
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {
                  'entityType': 'OTA_PACKAGE',
                  'id': 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb',
                },
                'createdTime': 1796021589272,
                'additionalInfo': {'description': ''},
                'tenantId': {
                  'entityType': 'TENANT',
                  'id': '3c1c4990-6a2f-11f1-a5d9-33385914568a',
                },
                'deviceProfileId': {
                  'entityType': 'DEVICE_PROFILE',
                  'id': 'b82be9f0-df41-11f1-991a-2ba0e9cc8ebb',
                },
                'type': 'FIRMWARE',
                'title': 'Test',
                'version': '1.9',
                'tag': 'Test 1.9',
                'url': null,
                'hasData': true,
                'fileName': 'zephyr.signed.bin',
                'contentType': 'application/octet-stream',
                'checksumAlgorithm': 'SHA256',
                'checksum':
                    'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
                'dataSize': 106736,
              },
              {
                'id': {
                  'entityType': 'OTA_PACKAGE',
                  'id': 'be40daa0-e331-11f1-991a-2ba0e9cc8ebb',
                },
                'createdTime': 1794993821002,
                'additionalInfo': {'description': ''},
                'tenantId': {
                  'entityType': 'TENANT',
                  'id': '3c1c4990-6a2f-11f1-a5d9-33385914568a',
                },
                'deviceProfileId': {
                  'entityType': 'DEVICE_PROFILE',
                  'id': '3c24d510-6a2f-11f1-a5d9-33385914568a',
                },
                'type': 'FIRMWARE',
                'title': 'Test',
                'version': '1.8',
                'tag': 'Test 1.8',
                'url': null,
                'hasData': true,
                'fileName': 'zephyr.signed.bin',
                'contentType': 'application/octet-stream',
                'checksumAlgorithm': 'SHA256',
                'checksum':
                    '8a41b9e2d105c72e49f036a1cc418e7b1102a59d72ce01ab84f5129dd3e4c019',
                'dataSize': 104192,
              },
            ],
            'totalPages': 2,
            'totalElements': 11,
            'hasNext': true,
          });
        });

        final page = await repo.getOtaPackages(
          const PageQuery(
            page: 0,
            pageSize: 10,
            sortProperty: 'createdTime',
            sortOrder: SortOrder.desc,
            textSearch: 'zephyr',
          ),
        );

        expect(capturedQuery, {
          'page': 0,
          'pageSize': 10,
          'sortProperty': 'createdTime',
          'sortOrder': 'DESC',
          'textSearch': 'zephyr',
        });
        expect(page.totalPages, 2);
        expect(page.totalElements, 11);
        expect(page.hasNext, isTrue);
        expect(page.data, hasLength(2));

        final first = page.data.first;
        expect(first.id, 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb');
        expect(first.tenantId, '3c1c4990-6a2f-11f1-a5d9-33385914568a');
        expect(first.deviceProfileId, 'b82be9f0-df41-11f1-991a-2ba0e9cc8ebb');
        expect(first.type, OtaPackageType.firmware);
        expect(first.title, 'Test');
        expect(first.version, '1.9');
        expect(first.displayTag, 'Test 1.9');
        expect(first.isUploaded, isTrue);
        expect(first.fileName, 'zephyr.signed.bin');
        expect(first.checksumAlgorithm, 'SHA256');
        expect(first.dataSize, 106736);
        expect(first.formattedSize, '104.2 KB');
      },
    );

    test(
      'getCompatibleOtaPackages queries /api/otaPackages/{profileId}/{type} and filters unuploaded drafts',
      () async {
        final repo = RestOtaRepository(client: client);

        adapter.on('GET', '/api/otaPackages/dp-1/FIRMWARE', (opts) {
          expect(opts.queryParameters['sortProperty'], 'createdTime');
          expect(opts.queryParameters['sortOrder'], 'DESC');
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'OTA_PACKAGE', 'id': 'pkg-uploaded'},
                'deviceProfileId': {
                  'entityType': 'DEVICE_PROFILE',
                  'id': 'dp-1',
                },
                'type': 'FIRMWARE',
                'title': 'Test',
                'version': '1.9',
                'hasData': true,
                'fileName': 'zephyr.signed.bin',
                'dataSize': 106736,
              },
              {
                'id': {'entityType': 'OTA_PACKAGE', 'id': 'pkg-draft'},
                'deviceProfileId': {
                  'entityType': 'DEVICE_PROFILE',
                  'id': 'dp-1',
                },
                'type': 'FIRMWARE',
                'title': 'Draft',
                'version': '2.0',
                'hasData': false,
                'url': null,
              },
              {
                'id': {'entityType': 'OTA_PACKAGE', 'id': 'pkg-url'},
                'deviceProfileId': {
                  'entityType': 'DEVICE_PROFILE',
                  'id': 'dp-1',
                },
                'type': 'FIRMWARE',
                'title': 'Remote',
                'version': '2.1',
                'hasData': false,
                'url': 'https://cdn.example.com/fw.bin',
              },
            ],
            'totalPages': 1,
            'totalElements': 3,
            'hasNext': false,
          });
        });

        final compatible = await repo.getCompatibleOtaPackages(
          deviceProfileId: 'dp-1',
          type: OtaPackageType.firmware,
        );

        expect(compatible.map((p) => p.id), ['pkg-uploaded', 'pkg-url']);
      },
    );

    test(
      'getOtaPackageInfo and deleteOtaPackage hit /api/otaPackage endpoints and propagate 400/403 failures',
      () async {
        final repo = RestOtaRepository(client: client);

        adapter.on('GET', '/api/otaPackage/info/pkg-1', (_) {
          return MockDioAdapter.jsonResponse({
            'id': {'entityType': 'OTA_PACKAGE', 'id': 'pkg-1'},
            'type': 'FIRMWARE',
            'title': 'Test',
            'version': '1.9',
            'tag': 'Test 1.9',
            'hasData': true,
          });
        });

        final info = await repo.getOtaPackageInfo('pkg-1');
        expect(info.id, 'pkg-1');
        expect(info.displayTag, 'Test 1.9');

        var deleted = false;
        adapter.on('DELETE', '/api/otaPackage/pkg-1', (_) {
          deleted = true;
          return MockDioAdapter.emptyResponse(statusCode: 200);
        });
        await repo.deleteOtaPackage('pkg-1');
        expect(deleted, isTrue);

        adapter.on('DELETE', '/api/otaPackage/pkg-in-use', (_) {
          return MockDioAdapter.jsonResponse({
            'status': 400,
            'errorCode': 31,
            'message':
                'The OTA package referenced by the device cannot be deleted!',
          }, statusCode: 400);
        });
        await expectLater(
          repo.deleteOtaPackage('pkg-in-use'),
          throwsA(
            isA<TbFailure>()
                .having((f) => f.type, 'type', TbFailureType.validation)
                .having(
                  (f) => f.message,
                  'message',
                  contains('referenced by the device'),
                ),
          ),
        );

        adapter.on('DELETE', '/api/otaPackage/pkg-forbidden', (_) {
          return MockDioAdapter.jsonResponse({
            'status': 403,
            'errorCode': 20,
            'message': 'Permission denied',
          }, statusCode: 403);
        });
        await expectLater(
          repo.deleteOtaPackage('pkg-forbidden'),
          throwsA(
            isA<TbFailure>().having(
              (f) => f.type,
              'type',
              TbFailureType.permissionDenied,
            ),
          ),
        );
      },
    );
  });

  group('DeviceRepository.updateDeviceFirmware', () {
    test(
      'RestDeviceRepository GETs /api/device/{id}, mutates firmwareId preserving device fields, POSTs /api/device, and returns refreshed DeviceInfo',
      () async {
        final repo = RestDeviceRepository(client: client);
        Map<String, dynamic>? savedBody;
        String? currentFwId;

        adapter.on('GET', '/api/device/dev-1', (_) {
          return MockDioAdapter.jsonResponse({
            'id': {'entityType': 'DEVICE', 'id': 'dev-1'},
            'createdTime': 1700000000000,
            'tenantId': {'entityType': 'TENANT', 'id': 't-1'},
            'customerId': {'entityType': 'CUSTOMER', 'id': 'cust-1'},
            'name': 'Thermostat-01',
            'type': 'Thermostat',
            'label': 'Lobby',
            'deviceProfileId': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
            'firmwareId': currentFwId == null
                ? null
                : {'entityType': 'OTA_PACKAGE', 'id': currentFwId},
            'softwareId': {'entityType': 'OTA_PACKAGE', 'id': 'sw-1'},
            'version': 7,
            'deviceData': {
              'configuration': {'type': 'DEFAULT'},
            },
          });
        });

        adapter.on('POST', '/api/device', (opts) {
          savedBody = Map<String, dynamic>.from(
            opts.data as Map<String, dynamic>,
          );
          final fwObj = savedBody!['firmwareId'] as Map<String, dynamic>?;
          currentFwId = fwObj?['id'] as String?;
          return MockDioAdapter.jsonResponse(savedBody!);
        });

        adapter.on('GET', '/api/device/info/dev-1', (_) {
          return MockDioAdapter.jsonResponse({
            'id': {'entityType': 'DEVICE', 'id': 'dev-1'},
            'name': 'Thermostat-01',
            'type': 'Thermostat',
            'deviceProfileId': {'entityType': 'DEVICE_PROFILE', 'id': 'dp-1'},
            'deviceProfileName': 'Thermostat',
            'active': true,
            'firmwareId': currentFwId == null
                ? null
                : {'entityType': 'OTA_PACKAGE', 'id': currentFwId},
            'softwareId': {'entityType': 'OTA_PACKAGE', 'id': 'sw-1'},
          });
        });

        // 1) Assign firmware
        final assigned = await repo.updateDeviceFirmware(
          'dev-1',
          firmwareId: 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb',
        );
        expect(savedBody?['version'], 7);
        expect(savedBody?['softwareId'], {
          'entityType': 'OTA_PACKAGE',
          'id': 'sw-1',
        });
        expect(savedBody?['firmwareId'], {
          'entityType': 'OTA_PACKAGE',
          'id': 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb',
        });
        expect(assigned.firmwareId, 'b3e13980-ec8a-11f1-991a-2ba0e9cc8ebb');
        expect(assigned.softwareId, 'sw-1');

        // 2) Clear firmware
        final cleared = await repo.updateDeviceFirmware(
          'dev-1',
          firmwareId: null,
        );
        expect(savedBody?.containsKey('firmwareId'), isTrue);
        expect(savedBody?['firmwareId'], isNull);
        expect(cleared.firmwareId, isNull);
      },
    );

    test(
      'DemoOtaRepository and DemoDeviceRepository support in-memory firmware assignment and guard deleting assigned packages',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final demoDevices = DemoDeviceRepository(
          container.read(devicesProvider),
        );
        final demoOta = DemoOtaRepository(
          demoOtaPackages,
          assignedPackageIdsProvider: demoDevices.assignedPackageIds,
        );

        final initialDev = await demoDevices.getDeviceInfo('dev-1');
        expect(initialDev.firmwareId, 'ota-fw-2');

        // Cannot delete ota-fw-2 while assigned to dev-1
        await expectLater(
          demoOta.deleteOtaPackage('ota-fw-2'),
          throwsA(
            isA<TbFailure>().having(
              (f) => f.type,
              'type',
              TbFailureType.validation,
            ),
          ),
        );

        // Assign ota-fw-1 to dev-1
        final updated = await demoDevices.updateDeviceFirmware(
          'dev-1',
          firmwareId: 'ota-fw-1',
        );
        expect(updated.firmwareId, 'ota-fw-1');

        // Now ota-fw-2 can be deleted cleanly
        await demoOta.deleteOtaPackage('ota-fw-2');
        final remaining = await demoOta.getCompatibleOtaPackages(
          deviceProfileId: 'dp-1',
          type: OtaPackageType.firmware,
        );
        expect(remaining.map((p) => p.id), ['ota-fw-1']);
      },
    );
  });

  group('OtaPackagesNotifier', () {
    test(
      'auto-fetches subsequent pages when client-side type filter has 0 matches on page 0 while hasNext is true',
      () async {
        final repo = RestOtaRepository(client: client);
        adapter.on('GET', '/api/otaPackages', (opts) {
          final page = opts.queryParameters['page'] as int;
          if (page == 0) {
            return MockDioAdapter.jsonResponse({
              'data': [
                {
                  'id': {'entityType': 'OTA_PACKAGE', 'id': 'fw-only'},
                  'type': 'FIRMWARE',
                  'title': 'FW',
                  'version': '1.0',
                  'hasData': true,
                },
              ],
              'totalPages': 2,
              'totalElements': 2,
              'hasNext': true,
            });
          }
          return MockDioAdapter.jsonResponse({
            'data': [
              {
                'id': {'entityType': 'OTA_PACKAGE', 'id': 'sw-page-1'},
                'type': 'SOFTWARE',
                'title': 'Agent',
                'version': '2.0',
                'hasData': true,
              },
            ],
            'totalPages': 2,
            'totalElements': 2,
            'hasNext': false,
          });
        });

        final container = ProviderContainer(
          overrides: [
            tbApiClientProvider.overrideWithValue(client),
            otaRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        const query = TbOtaPackageQuery(type: OtaPackageType.software);
        final sub = container.listen(otaPackagesListProvider(query), (_, _) {});
        addTearDown(sub.close);

        final state = await container.read(
          otaPackagesListProvider(query).future,
        );

        expect(state.items.map((p) => p.id), ['sw-page-1']);
        expect(state.hasNext, isFalse);
      },
    );
  });
}
