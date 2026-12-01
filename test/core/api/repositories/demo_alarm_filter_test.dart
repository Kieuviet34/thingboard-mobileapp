import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

/// ThingsBoard reads statusList as (ACTIVE or CLEARED) and (ACK or UNACK).
void main() {
  final seed = [
    for (final (id, active, ack) in [
      ('a-u', true, false),
      ('a-a', true, true),
      ('c-u', false, false),
      ('c-a', false, true),
    ])
      MockAlarm(
        id: id,
        type: id,
        originatorName: 'Node',
        severity: AlarmSeverityType.major,
        isActive: active,
        isAcknowledged: ack,
        createdTime: DateTime(2026),
      ),
  ];

  Future<List<String>> ids(Set<AlarmSearchStatus> statuses) async {
    final page = await DemoAlarmRepository(seed).getAlarms(
      const PageQuery(pageSize: 50),
      TbAlarmFilter(statusList: statuses),
    );
    return page.data.map((a) => a.id).toList()..sort();
  }

  test('Active and Unack together mean active AND unacknowledged', () async {
    expect(await ids({AlarmSearchStatus.active, AlarmSearchStatus.unack}), [
      'a-u',
    ]);
  });

  test('one chip filters on its own axis only', () async {
    expect(await ids({AlarmSearchStatus.unack}), ['a-u', 'c-u']);
    expect(await ids({AlarmSearchStatus.ack}), ['a-a', 'c-a']);
    expect(await ids({AlarmSearchStatus.cleared}), ['c-a', 'c-u']);
  });

  test('both chips of one axis do not narrow that axis', () async {
    expect(await ids({AlarmSearchStatus.ack, AlarmSearchStatus.unack}), [
      'a-a',
      'a-u',
      'c-a',
      'c-u',
    ]);
    expect(
      await ids({
        AlarmSearchStatus.active,
        AlarmSearchStatus.cleared,
        AlarmSearchStatus.ack,
      }),
      ['a-a', 'c-a'],
    );
  });
}
