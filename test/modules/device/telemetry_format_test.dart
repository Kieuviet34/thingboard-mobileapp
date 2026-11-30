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
