import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

/// How a raw telemetry value is shown: switch state, date, number or text.
enum TelemetryValueKind { boolean, timestamp, number, text }

@immutable
class TelemetryDisplay {
  const TelemetryDisplay(this.kind, this.text, {this.on});

  final TelemetryValueKind kind;
  final String text;

  /// Set for [TelemetryValueKind.boolean] only.
  final bool? on;
}

/// Epoch milliseconds between 2000-01-01 and 2100-01-01 read as a timestamp.
const _minTimestampMs = 946684800000;
const _maxTimestampMs = 4102444800000;

final DateFormat _timestampFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
final NumberFormat _integerFormat = NumberFormat('#,##0');
final NumberFormat _decimalFormat = NumberFormat('#,##0.##');
final NumberFormat _plainDecimalFormat = NumberFormat('0.##');

/// Formats a number the same way telemetry values are shown. Integers under
/// 10 000 stay as typed (years and short codes); longer ones get separators.
String formatTelemetryNumber(num number) {
  if (number is int) {
    return number.abs() < 10000
        ? number.toString()
        : _integerFormat.format(number);
  }
  if (number.abs() < 10000) {
    return number == number.truncateToDouble()
        ? number.toInt().toString()
        : _plainDecimalFormat.format(number);
  }
  return _decimalFormat.format(number);
}

/// Share of `true` values in a boolean series, 0.0 to 1.0. Null when the
/// series is empty or holds anything other than booleans.
double? booleanShare(List<TbTsPoint> points) {
  if (points.isEmpty) return null;
  var on = 0;
  for (final p in points) {
    final raw = p.rawValue;
    final bool value;
    if (raw is bool) {
      value = raw;
    } else if (raw is String &&
        (raw.toLowerCase() == 'true' || raw.toLowerCase() == 'false')) {
      value = raw.toLowerCase() == 'true';
    } else {
      return null;
    }
    if (value) on++;
  }
  return on / points.length;
}

/// Turns a raw telemetry string into the form a person reads:
///
/// - `true`/`false` (any case) become ON/OFF.
/// - An integer between 2000 and 2100 in epoch ms becomes a date.
/// - Leading-zero codes such as `0042` stay as typed.
/// - Other numbers follow [formatTelemetryNumber].
///
/// The key is not consulted, so the date rule applies to any key.
TelemetryDisplay formatTelemetryValue(String raw) {
  final value = raw.trim();
  final lower = value.toLowerCase();
  if (lower == 'true' || lower == 'false') {
    final on = lower == 'true';
    return TelemetryDisplay(
      TelemetryValueKind.boolean,
      on ? 'ON' : 'OFF',
      on: on,
    );
  }
  // A leading zero is a code (e.g. 0042), not a number: keep it as typed.
  if (RegExp(r'^[+-]?0\d').hasMatch(value)) {
    return TelemetryDisplay(TelemetryValueKind.text, value);
  }
  final number = num.tryParse(value);
  if (number != null) {
    if (number is int &&
        number >= _minTimestampMs &&
        number <= _maxTimestampMs) {
      return TelemetryDisplay(
        TelemetryValueKind.timestamp,
        _timestampFormat.format(DateTime.fromMillisecondsSinceEpoch(number)),
      );
    }
    return TelemetryDisplay(
      TelemetryValueKind.number,
      formatTelemetryNumber(number),
    );
  }
  return TelemetryDisplay(TelemetryValueKind.text, value);
}

/// Min, average and max of a series, plus its most recent point.
@immutable
class TelemetryStats {
  const TelemetryStats({
    required this.count,
    this.min,
    this.max,
    this.avg,
    this.latest,
  });

  final int count;
  final double? min;
  final double? max;
  final double? avg;

  /// Raw value of the point with the largest timestamp.
  final String? latest;

  factory TelemetryStats.of(List<TbTsPoint> points) {
    if (points.isEmpty) return const TelemetryStats(count: 0);
    final numbers = [
      for (final p in points)
        if (p.numericValue != null) p.numericValue!,
    ];
    final newest = points.reduce((a, b) => b.ts >= a.ts ? b : a);
    final latest = newest.rawValue?.toString();
    if (numbers.isEmpty) {
      return TelemetryStats(count: points.length, latest: latest);
    }
    var sum = 0.0;
    var min = numbers.first;
    var max = numbers.first;
    for (final n in numbers) {
      sum += n;
      if (n < min) min = n;
      if (n > max) max = n;
    }
    return TelemetryStats(
      count: points.length,
      min: min,
      max: max,
      avg: sum / numbers.length,
      latest: latest,
    );
  }
}
