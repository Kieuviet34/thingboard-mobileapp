import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

/// Spans up to this long are read as raw points.
const int historyRawMaxSpanMs = 24 * 60 * 60 * 1000;

/// Most points a raw read asks for. A read that comes back full may be cut off,
/// so it is re-read averaged.
const int historyReadLimit = 1000;

/// Most buckets an averaged read is drawn with.
const int historyMaxBuckets = 240;

/// How a history read is shaped: raw points, or averages over fixed buckets so
/// a long range (a week, a month) still shows its recent data.
@immutable
class HistoryPlan {
  const HistoryPlan({
    required this.agg,
    required this.intervalMs,
    required this.limit,
  });

  /// Raw points for spans up to [historyRawMaxSpanMs], averaged above that.
  factory HistoryPlan.forSpan(int startTs, int endTs) {
    final span = endTs - startTs;
    if (span <= historyRawMaxSpanMs) {
      return const HistoryPlan(
        agg: TsAggregation.none,
        intervalMs: 0,
        limit: historyReadLimit,
      );
    }
    return HistoryPlan.averaged(startTs, endTs);
  }

  /// Averages over whole minutes, so the span fits [historyMaxBuckets].
  factory HistoryPlan.averaged(int startTs, int endTs) {
    final span = endTs - startTs;
    final minutes = ((span / historyMaxBuckets) / 60000).ceil().clamp(
      1,
      1 << 30,
    );
    return HistoryPlan(
      agg: TsAggregation.avg,
      intervalMs: minutes * 60000,
      limit: historyReadLimit,
    );
  }

  final TsAggregation agg;
  final int intervalMs;
  final int limit;

  bool get isAveraged => agg != TsAggregation.none;
}

/// Bounds of a picked calendar range, inclusive of both days and never after
/// [now]. Dates are local; the server takes epoch milliseconds.
({int startTs, int endTs}) customRangeBounds(
  DateTime start,
  DateTime end,
  DateTime now,
) {
  final from = DateTime(start.year, start.month, start.day);
  final to = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);
  final endTs = to.isAfter(now) ? now : to;
  return (
    startTs: from.millisecondsSinceEpoch,
    endTs: endTs.millisecondsSinceEpoch,
  );
}

/// A bucket size as a short label: "6 min", "3 h", "7 d".
String describeBucket(int ms) {
  final minutes = (ms / 60000).round();
  if (minutes < 60) return '$minutes min';
  final hours = (ms / 3600000).round();
  if (hours < 24) return '$hours h';
  return '${(ms / 86400000).round()} d';
}
