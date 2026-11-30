import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_app_preferences.dart';

void main() {
  group('parseKeyLabels', () {
    test('reads a saved JSON map', () {
      expect(parseKeyLabels('{"fw_state":"Firmware state"}'), {
        'fw_state': 'Firmware state',
      });
    });

    test('missing or empty data reads as no names', () {
      expect(parseKeyLabels(null), isEmpty);
      expect(parseKeyLabels(''), isEmpty);
    });

    test('corrupt JSON reads as no names instead of throwing', () {
      expect(parseKeyLabels('{"fw_state":'), isEmpty);
    });

    test('a non-map value or non-string entries are skipped', () {
      expect(parseKeyLabels('["a","b"]'), isEmpty);
      expect(parseKeyLabels('{"ok":"Name","bad":5}'), {'ok': 'Name'});
    });
  });
}
