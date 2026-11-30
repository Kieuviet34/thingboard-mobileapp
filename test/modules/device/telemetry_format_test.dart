import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/modules/device/telemetry_format.dart';

TbTsPoint point(int ts, Object? raw) =>
    TbTsPoint.fromJson({'ts': ts, 'value': raw});

void main() {
  group('formatTelemetryValue', () {
    test('true and false become ON and OFF with a boolean kind', () {
      final on = formatTelemetryValue('true');
      expect(on.kind, TelemetryValueKind.boolean);
      expect(on.text, 'ON');
      expect(on.on, isTrue);
      final off = formatTelemetryValue('FALSE');
      expect(off.text, 'OFF');
      expect(off.on, isFalse);
    });

    test('epoch milliseconds in range become a date', () {
      final d = formatTelemetryValue('1795700000000');
      expect(d.kind, TelemetryValueKind.timestamp);
      expect(d.text, matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));
    });

    test('integers get separators and decimals are capped at two places', () {
      expect(formatTelemetryValue('24').text, '24');
      expect(formatTelemetryValue('1234567').text, '1,234,567');
      expect(formatTelemetryValue('21.456').text, '21.46');
      expect(formatTelemetryValue('21.456').kind, TelemetryValueKind.number);
    });

    test(
      'years and short codes keep their digits; long numbers get separators',
      () {
        expect(formatTelemetryValue('2024').text, '2024');
        expect(formatTelemetryValue('12345').text, '12,345');
        expect(formatTelemetryNumber(9999), '9999');
        expect(formatTelemetryNumber(10000), '10,000');
      },
    );

    test('leading zeros are kept as a code, not a number', () {
      final code = formatTelemetryValue('0042');
      expect(code.kind, TelemetryValueKind.text);
      expect(code.text, '0042');
      expect(formatTelemetryValue('0.5').kind, TelemetryValueKind.number);
    });

    test('whole-valued doubles follow the same separator rule as integers', () {
      expect(formatTelemetryNumber(1234.0), '1234');
      expect(formatTelemetryNumber(12345.0), '12,345');
      expect(formatTelemetryNumber(21.5), '21.5');
      // Decimals under 10 000 match integers: no separators, but long ones get them.
      expect(formatTelemetryNumber(3284.17), '3284.17');
      expect(formatTelemetryNumber(12345.5), '12,345.5');
    });

    test('booleanShare reads TRUE and False in any case', () {
      expect(booleanShare([point(1, 'TRUE'), point(2, 'False')]), 0.5);
    });

    test(
      'booleanShare is the fraction of true values, null for other data',
      () {
        expect(
          booleanShare([point(1, true), point(2, false), point(3, 'true')]),
          closeTo(2 / 3, 1e-9),
        );
        expect(booleanShare([point(1, 3), point(2, true)]), isNull);
        expect(booleanShare(const []), isNull);
      },
    );

    test('anything else is shown as trimmed text', () {
      final t = formatTelemetryValue('  FAILED ');
      expect(t.kind, TelemetryValueKind.text);
      expect(t.text, 'FAILED');
    });
  });

  group('TelemetryStats', () {
    test('empty series has no numbers', () {
      final s = TelemetryStats.of(const []);
      expect(s.count, 0);
      expect(s.min, isNull);
      expect(s.latest, isNull);
    });

    test('min, max, average and latest by timestamp', () {
      final s = TelemetryStats.of([
        point(20, 30),
        point(10, 10),
        point(30, 20),
      ]);
      expect(s.count, 3);
      expect(s.min, 10);
      expect(s.max, 30);
      expect(s.avg, 20);
      expect(s.latest, '20');
    });

    test('non-numeric series keep count and latest only', () {
      final s = TelemetryStats.of([point(1, 'OK'), point(2, 'FAILED')]);
      expect(s.count, 2);
      expect(s.min, isNull);
      expect(s.latest, 'FAILED');
    });
  });
}
