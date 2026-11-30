import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/models/history_plan.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

void main() {
  const hour = 60 * 60 * 1000;
  const day = 24 * hour;

  group('HistoryPlan.forSpan', () {
    test('reads raw points for spans up to a day', () {
      final plan = HistoryPlan.forSpan(0, day);
      expect(plan.isAveraged, isFalse);
      expect(plan.agg, TsAggregation.none);
      expect(plan.limit, historyReadLimit);
    });

    test('averages longer spans into at most the bucket budget', () {
      for (final span in [day + 1, 7 * day, 30 * day, 365 * day]) {
        final plan = HistoryPlan.forSpan(0, span);
        expect(plan.isAveraged, isTrue, reason: 'span $span');
        expect(plan.agg, TsAggregation.avg);
        expect(plan.intervalMs % 60000, 0, reason: 'whole minutes');
        expect(
          (span / plan.intervalMs).ceil(),
          lessThanOrEqualTo(historyMaxBuckets),
          reason: 'span $span',
        );
      }
    });

    test('a month uses buckets of a few hours, not minutes', () {
      final plan = HistoryPlan.forSpan(0, 30 * day);
      expect(plan.intervalMs, greaterThanOrEqualTo(2 * hour));
    });
  });

  test('describeBucket picks minutes, hours or days', () {
    expect(describeBucket(6 * 60000), '6 min');
    expect(describeBucket(3 * hour), '3 h');
    expect(describeBucket(7 * day), '7 d');
  });

  group('customRangeBounds', () {
    test('covers whole days, inclusive of the end day', () {
      final now = DateTime(2026, 11, 30, 12);
      final bounds = customRangeBounds(
        DateTime(2026, 11, 20, 15),
        DateTime(2026, 11, 25, 9),
        now,
      );
      expect(bounds.startTs, DateTime(2026, 11, 20).millisecondsSinceEpoch);
      expect(
        bounds.endTs,
        DateTime(2026, 11, 25, 23, 59, 59, 999).millisecondsSinceEpoch,
      );
    });

    test('never runs past now', () {
      final now = DateTime(2026, 11, 30, 12);
      final bounds = customRangeBounds(
        DateTime(2026, 11, 29),
        DateTime(2026, 11, 30),
        now,
      );
      expect(bounds.endTs, now.millisecondsSinceEpoch);
    });
  });
}
