import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/tenant_repository.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/mock_dio_adapter.dart';

void main() {
  group(
    'Load #2 & Load #4: bounded concurrency, cancellation, LRU cache, v1 alarm pagination',
    () {
      test(
        'RestTelemetryRepository._cachedKeysById evicts least-recently-used entries at maxCachedKeyEntities',
        () async {
          final adapter = MockDioAdapter();
          final client = TbApiClient(
            baseUrl: 'https://demo.tb.io',
            storage: FakeSecureStorage(),
            httpClientAdapter: adapter,
          );
          final repo = RestTelemetryRepository(
            client: client,
            maxCachedKeyEntities: 2,
          );

          const devA = EntityId(entityType: EntityType.device, id: 'a');
          const devB = EntityId(entityType: EntityType.device, id: 'b');
          const devC = EntityId(entityType: EntityType.device, id: 'c');

          for (final id in ['a', 'b', 'c']) {
            adapter.on(
              'GET',
              '/api/plugins/telemetry/DEVICE/$id/values/timeseries',
              (_) => MockDioAdapter.jsonResponse({
                'temp': [
                  {'ts': 1000, 'value': '20'},
                ],
              }),
            );
            adapter.on(
              'GET',
              '/api/plugins/telemetry/DEVICE/$id/values/timeseries/history',
              (_) => MockDioAdapter.jsonResponse({
                'temp': [
                  {'ts': 1000, 'value': '20'},
                ],
              }),
            );
          }

          await repo.getLatestTimeseries(devA);
          await repo.getLatestTimeseries(devB);
          expect(repo.cachedKeysCount, 2);

          // Touch A via history lookup so B becomes least recently used.
          await repo.getTimeseriesHistory(
            const TbTsHistoryQuery(
              entityId: devA,
              keys: [],
              startTs: 0,
              endTs: 2000,
            ),
          );

          // Adding C must evict B and keep A & C.
          await repo.getLatestTimeseries(devC);
          expect(repo.cachedKeysCount, 2);
          expect(repo.hasCachedKeysFor(devA), isTrue);
          expect(repo.hasCachedKeysFor(devB), isFalse);
          expect(repo.hasCachedKeysFor(devC), isTrue);
        },
      );

      test(
        'RestTenantRepository.getTenantsByIds bounds fallback concurrency and respects CancelToken',
        () async {
          final adapter = MockDioAdapter();
          adapter.on(
            'GET',
            '/api/tenants/list',
            (_) =>
                MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
          );

          var inFlight = 0;
          var maxInFlight = 0;
          final ids = [for (var i = 0; i < 12; i++) 't-$i'];
          for (final id in ids) {
            adapter.on('GET', '/api/tenant/$id', (_) async {
              inFlight++;
              if (inFlight > maxInFlight) maxInFlight = inFlight;
              await Future<void>.delayed(const Duration(milliseconds: 5));
              inFlight--;
              return MockDioAdapter.jsonResponse({
                'id': {'entityType': 'TENANT', 'id': id},
                'title': 'Tenant $id',
              });
            });
          }

          final client = TbApiClient(
            baseUrl: 'https://demo.tb.io',
            storage: FakeSecureStorage(),
            httpClientAdapter: adapter,
          );
          final repo = RestTenantRepository(client: client);

          final tenants = await repo.getTenantsByIds(ids);
          expect(tenants, hasLength(12));
          expect(maxInFlight, lessThanOrEqualTo(6));

          // Cancellation before batching starts prevents any per-tenant GETs.
          final cancelToken = CancelToken()..cancel('Aborted');
          final beforeCount = adapter.capturedRequests.length;
          try {
            await repo.getTenantsByIds(ids, cancelToken: cancelToken);
          } catch (_) {}
          expect(
            adapter.capturedRequests.length - beforeCount,
            lessThanOrEqualTo(1),
          );
        },
      );

      test(
        'RestAlarmRepository v1 fallback filters by typeList and fixes empty-page pagination metadata',
        () async {
          final adapter = MockDioAdapter();
          adapter.on(
            'GET',
            '/api/v2/alarms',
            (_) =>
                MockDioAdapter.jsonResponse({'status': 404}, statusCode: 404),
          );

          // Page 0 has only non-matching type ('Battery') with hasNext: true;
          // Page 1 has matching type ('Flood') with hasNext: false.
          adapter.on('GET', '/api/alarms', (opts) {
            final page = int.tryParse('${opts.queryParameters['page']}') ?? 0;
            if (page == 0) {
              return MockDioAdapter.jsonResponse({
                'data': [
                  {
                    'id': {'entityType': 'ALARM', 'id': 'a-batt'},
                    'type': 'Battery',
                    'severity': 'MAJOR',
                    'status': 'ACTIVE_UNACK',
                    'acknowledged': false,
                    'cleared': false,
                    'createdTime': 1000,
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
                  'id': {'entityType': 'ALARM', 'id': 'a-flood'},
                  'type': 'Flood',
                  'severity': 'CRITICAL',
                  'status': 'ACTIVE_UNACK',
                  'acknowledged': false,
                  'cleared': false,
                  'createdTime': 2000,
                },
              ],
              'totalPages': 2,
              'totalElements': 2,
              'hasNext': false,
            });
          });

          final client = TbApiClient(
            baseUrl: 'https://demo.tb.io',
            storage: FakeSecureStorage(),
            httpClientAdapter: adapter,
          );
          final repo = RestAlarmRepository(client: client);

          final matched = await repo.getAlarms(
            const PageQuery(page: 0, pageSize: 20),
            const TbAlarmFilter(typeList: {'Flood'}),
          );
          expect(matched.data.map((a) => a.id), ['a-flood']);
          expect(matched.hasNext, isFalse);
          expect(matched.totalElements, 1);

          // Filter matching nothing returns clean empty pagination metadata.
          final empty = await repo.getAlarms(
            const PageQuery(page: 0, pageSize: 20),
            const TbAlarmFilter(typeList: {'NonExistent'}),
          );
          expect(empty.data, isEmpty);
          expect(empty.hasNext, isFalse);
          expect(empty.totalElements, 0);
          expect(empty.totalPages, 0);
        },
      );
    },
  );
}
