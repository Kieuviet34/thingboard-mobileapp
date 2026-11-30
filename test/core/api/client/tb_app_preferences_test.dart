import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_app_preferences.dart';

void main() {
  group('isFreshMissingMark', () {
    const day = Duration(days: 1);
    test('a mark counts within the ttl and expires after it', () {
      expect(isFreshMissingMark(null, 100), isFalse);
      expect(
        isFreshMissingMark(
          0,
          6 * day.inMilliseconds,
          ttl: const Duration(days: 7),
        ),
        isTrue,
      );
      expect(
        isFreshMissingMark(
          0,
          8 * day.inMilliseconds,
          ttl: const Duration(days: 7),
        ),
        isFalse,
      );
    });

    test('a mark from the future is not trusted', () {
      expect(isFreshMissingMark(500, 100), isFalse);
    });
  });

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
