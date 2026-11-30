import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/ws/device_live_status.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';

Map<String, dynamic> row(String id, {String? type, Object? active}) => {
  'entityId': {'id': id, 'entityType': 'DEVICE'},
  'latest': {
    if (type != null)
      'ENTITY_FIELD': {
        'type': {'ts': 1, 'value': type},
      },
    if (active != null)
      'SERVER_ATTRIBUTE': {
        'active': {'ts': 1, 'value': active},
      },
  },
};

TbDeviceInfo device(String id, {bool active = false}) =>
    TbDeviceInfo(id: id, name: id, type: 'Flood', active: active);

void main() {
  test('data rows set type and active, accepting bool and string values', () {
    final s = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'data': [
          row('a', type: 'Flood', active: true),
          row('b', type: 'Flood', active: 'false'),
        ],
      },
    });
    expect(s.devices['a']!.type, 'Flood');
    expect(s.devices['a']!.active, isTrue);
    expect(s.devices['b']!.active, isFalse);
  });

  test('an update that omits a field keeps the previous value', () {
    final first = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'data': [row('a', type: 'Flood', active: false)],
      },
    });
    final next = applyDeviceLiveFrame(first, {
      'update': [row('a', active: true)],
    });
    expect(next.devices['a']!.type, 'Flood');
    expect(next.devices['a']!.active, isTrue);
  });

  test('a frame with no rows leaves the snapshot unchanged', () {
    const start = DeviceLiveSnapshot();
    expect(applyDeviceLiveFrame(start, {'cmdId': 3}), same(start));
  });

  test('countsByType groups active and inactive devices by profile name', () {
    final s = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'data': [
          row('a', type: 'Flood', active: true),
          row('b', type: 'Flood', active: false),
          row('c', type: 'Gate', active: true),
          row('d', active: true),
        ],
      },
    });
    final counts = s.countsByType();
    expect(counts['Flood'], (active: 1, inactive: 1));
    expect(counts['Gate'], (active: 1, inactive: 0));
    expect(counts.containsKey('null'), isFalse);
  });

  test('an older active point never overwrites a newer one', () {
    Map<String, dynamic> update(bool active, int ts) => {
      'update': [
        {
          'entityId': {'id': 'a', 'entityType': 'DEVICE'},
          'latest': {
            'SERVER_ATTRIBUTE': {
              'active': {'ts': ts, 'value': active},
            },
          },
        },
      ],
    };
    final newer = applyDeviceLiveFrame(
      const DeviceLiveSnapshot(),
      update(true, 9),
    );
    final late = applyDeviceLiveFrame(newer, update(false, 3));
    expect(late.devices['a']!.active, isTrue);
    final fresher = applyDeviceLiveFrame(late, update(false, 12));
    expect(fresher.devices['a']!.active, isFalse);
  });

  test('a fresh data page replaces devices that are no longer reported', () {
    final before = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'hasNext': false,
        'data': [
          row('a', type: 'Flood', active: true),
          row('gone', type: 'Flood', active: true),
        ],
      },
    });
    final after = applyDeviceLiveFrame(before, {
      'data': {
        'hasNext': false,
        'data': [row('a', type: 'Flood', active: true)],
      },
    });
    expect(after.devices.keys, ['a']);
  });

  test('complete is true only after a page with hasNext false', () {
    final partial = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'hasNext': true,
        'data': [row('a', type: 'Flood', active: true)],
      },
    });
    expect(partial.complete, isFalse);
    final whole = applyDeviceLiveFrame(partial, {
      'data': {'hasNext': false, 'data': []},
    });
    expect(whole.complete, isTrue);
    expect(whole.devices, isEmpty);
  });

  test('withStatus overrides active only when the socket knows the device', () {
    final s = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'data': [row('a', type: 'Flood', active: true)],
      },
    });
    expect(s.withStatus(device('a')).active, isTrue);
    expect(s.withStatus(device('x', active: true)).active, isTrue);
    expect(s.withStatus(device('x')).active, isFalse);
  });

  test('mismatchedDeviceIds lists only loaded rows that disagree, sorted', () {
    final live = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
      'data': {
        'hasNext': false,
        'data': [
          row('b', type: 'Flood', active: true),
          row('a', type: 'Flood', active: true),
          row('c', type: 'Flood', active: false),
        ],
      },
    });
    expect(
      mismatchedDeviceIds(live, [
        device('b'),
        device('a', active: true),
        device('c'),
        device('x'),
      ]),
      ['b'],
    );
    expect(
      mismatchedDeviceIds(const DeviceLiveSnapshot(), [device('a')]),
      isEmpty,
    );
  });

  test(
    'filteredListRefetchKey asks for a refetch only when the page disagrees',
    () {
      final live = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
        'data': {
          'hasNext': false,
          'data': [
            row('a', type: 'Flood', active: true),
            row('b', type: 'Flood', active: true),
            row('c', type: 'Flood', active: false),
          ],
        },
      });
      // Loaded rows agree with live state, and 2 online devices match the total.
      expect(
        filteredListRefetchKey(
          live,
          rows: [device('a', active: true), device('c')],
          totalElements: 2,
          activeFilter: true,
        ),
        isNull,
      );
      // A device came online outside the loaded page: the server total is stale.
      expect(
        filteredListRefetchKey(
          live,
          rows: [device('a', active: true)],
          totalElements: 1,
          activeFilter: true,
        ),
        'true|count:2',
      );
      // A loaded row disagrees with live state.
      expect(
        filteredListRefetchKey(
          live,
          rows: [device('a')],
          totalElements: 2,
          activeFilter: true,
        ),
        'true|rows:a',
      );
      // A list narrowed by type or search has no comparable total: only the
      // loaded rows count, and they agree with live state here.
      expect(
        filteredListRefetchKey(
          live,
          rows: [device('a', active: true)],
          totalElements: null,
          activeFilter: true,
        ),
        isNull,
      );
      // No filter means no refetch.
      expect(
        filteredListRefetchKey(
          live,
          rows: [device('a')],
          totalElements: 0,
          activeFilter: null,
        ),
        isNull,
      );
      // An incomplete snapshot cannot be compared with the server total.
      final partial = applyDeviceLiveFrame(const DeviceLiveSnapshot(), {
        'data': {
          'hasNext': true,
          'data': [row('a', type: 'Flood', active: true)],
        },
      });
      expect(
        filteredListRefetchKey(
          partial,
          rows: [device('a', active: true)],
          totalElements: 9,
          activeFilter: true,
        ),
        isNull,
      );
    },
  );
}
