import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

import '../../../helpers/fake_secure_storage.dart';
import '../../../helpers/test_container.dart';

/// Holds each device page request open until the test completes it.
class _GatedDeviceRepository extends Fake implements DeviceRepository {
  final List<Completer<PageData<TbDeviceInfo>>> requests = [];

  @override
  Future<PageData<TbDeviceInfo>> getDevices(
    PageQuery query,
    TbDeviceQuery filter, {
    CancelToken? cancelToken,
  }) {
    final request = Completer<PageData<TbDeviceInfo>>();
    requests.add(request);
    return request.future;
  }
}

PageData<TbDeviceInfo> _page(String id) => PageData<TbDeviceInfo>(
  data: [TbDeviceInfo(id: id, name: id, type: 'Flood', active: false)],
  totalPages: 1,
  totalElements: 1,
  hasNext: false,
);

void main() {
  test(
    'a refresh superseded by a newer refresh does not overwrite its loading state',
    () async {
      final repo = _GatedDeviceRepository();
      final container = createTestContainer(
        overrides: [
          tbStorageProvider.overrideWithValue(FakeSecureStorage()),
          deviceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      const query = TbDeviceQuery();
      final provider = devicesListProvider(query);
      container.listen(provider, (previous, next) {});

      repo.requests[0].complete(_page('old'));
      await container.read(provider.future);

      final notifier = container.read(provider.notifier);
      final superseded = notifier.refresh();
      final current = notifier.refresh();
      expect(container.read(provider).isLoading, isTrue);

      repo.requests[1].complete(_page('stale'));
      await superseded;
      expect(container.read(provider).hasError, isFalse);
      expect(container.read(provider).isLoading, isTrue);

      repo.requests[2].complete(_page('fresh'));
      await current;
      expect(container.read(provider).requireValue.items.single.id, 'fresh');
    },
  );

  test(
    'a session reset with no newer request surfaces as an error, not a forever spinner',
    () async {
      final repo = _GatedDeviceRepository();
      final container = createTestContainer(
        overrides: [
          tbStorageProvider.overrideWithValue(FakeSecureStorage()),
          deviceRepositoryProvider.overrideWithValue(repo),
        ],
      );
      const query = TbDeviceQuery();
      final provider = devicesListProvider(query);
      container.listen(provider, (previous, next) {});

      repo.requests[0].complete(_page('old'));
      await container.read(provider.future);

      final refreshing = container.read(provider.notifier).refresh();
      container.read(tbApiClientProvider).resetSessionScope('Signed out');
      repo.requests[1].complete(_page('late'));
      await refreshing;
      expect(container.read(provider).hasError, isTrue);
      expect(container.read(provider).isLoading, isFalse);
    },
  );
}
