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

/// Formats a number the same way telemetry values are shown.
String formatTelemetryNumber(num number) => number is int
    ? _integerFormat.format(number)
    : _decimalFormat.format(number);

/// Turns a raw telemetry string into the form a person reads:
///
/// - `true`/`false` become ON/OFF.
/// - An integer between 2000 and 2100 in epoch ms becomes a date.
/// - Other numbers get separators and at most two decimals.
///
/// The key is not consulted: any integer in that date range reads as a date,
/// and 4-digit codes get separators. Keys that hold IDs are the trade-off.
/// `true`/`false` become ON/OFF, epoch-ms values become a date, numbers get
/// separators and at most two decimals (so `1795700000000` is not clipped).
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
