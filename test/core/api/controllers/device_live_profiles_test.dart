import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_live_status_controller.dart';
import 'package:thingsboard_democloud_app/core/api/ws/device_live_status.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

class _FakeProfiles extends DeviceProfilesNotifier {
  @override
  Future<PagedListState<TbDeviceProfileSummary>> build() async =>
      const PagedListState(
        items: [
          TbDeviceProfileSummary(
            id: 'p1',
            name: 'Flood',
            activeCount: 5,
            inactiveCount: 5,
          ),
        ],
      );
}

Map<String, dynamic> row(String id, String type, bool active) => {
  'entityId': {'id': id, 'entityType': 'DEVICE'},
  'latest': {
    'ENTITY_FIELD': {
      'type': {'ts': 1, 'value': type},
    },
    'SERVER_ATTRIBUTE': {
      'active': {'ts': 1, 'value': active},
    },
  },
};

Future<PagedListState<TbDeviceProfileSummary>> profilesWith(
  DeviceLiveSnapshot snapshot,
) async {
  final container = ProviderContainer(
    overrides: [
      deviceProfilesListProvider.overrideWith(_FakeProfiles.new),
      deviceProfileCountsProvider.overrideWith(
        (ref) async => {'Flood': (active: 5, inactive: 5)},
      ),
      deviceLiveStatusProvider.overrideWith((ref) => Stream.value(snapshot)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(deviceProfilesListProvider.future);
  await container.read(deviceLiveStatusProvider.future);
  await container.read(deviceProfileCountsProvider.future);
  return container.read(liveDeviceProfilesProvider).requireValue;
}

void main() {
  test('complete live snapshot replaces the REST counts per profile', () async {
    final snapshot = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'hasNext': false,
        'data': [
          row('a', 'Flood', true),
          row('b', 'Flood', false),
          row('c', 'Flood', false),
        ],
      },
    });
    final page = await profilesWith(snapshot);
    expect(page.items.single.activeCount, 1);
    expect(page.items.single.inactiveCount, 2);
  });

  test('an incomplete snapshot keeps the REST counts', () async {
    final snapshot = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'hasNext': true,
        'data': [row('a', 'Flood', true)],
      },
    });
    final page = await profilesWith(snapshot);
    expect(page.items.single.activeCount, 5);
    expect(page.items.single.inactiveCount, 5);
  });

  test('no live data keeps the REST counts', () async {
    final page = await profilesWith(const DeviceLiveSnapshot());
    expect(page.items.single.activeCount, 5);
    expect(page.items.single.inactiveCount, 5);
  });
}
