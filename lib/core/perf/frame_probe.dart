import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Frame-time summary for one batch of frames, in microseconds.
@immutable
class FrameSummary {
  const FrameSummary({
    required this.frames,
    required this.janky,
    required this.p50,
    required this.p90,
    required this.p99,
  });

  final int frames;
  final int janky;
  final int p50;
  final int p90;
  final int p99;

  @override
  String toString() =>
      'PERF frames=$frames janky=$janky p50=${p50}us p90=${p90}us p99=${p99}us';
}

/// Summarises frame totals (µs). A frame is janky when it exceeds [budgetUs]
/// (default 16.7 ms, i.e. a 60 Hz display). Percentiles are nearest-rank
/// (upper) values: p50 of four frames is the third-smallest.
FrameSummary summarizeFrames(List<int> totalsUs, {int budgetUs = 16667}) {
  if (totalsUs.isEmpty) {
    return const FrameSummary(frames: 0, janky: 0, p50: 0, p90: 0, p99: 0);
  }
  final sorted = [...totalsUs]..sort();
  int at(double q) =>
      sorted[(sorted.length * q).floor().clamp(0, sorted.length - 1)];
  return FrameSummary(
    frames: sorted.length,
    janky: sorted.where((t) => t > budgetUs).length,
    p50: at(0.5),
    p90: at(0.9),
    p99: at(0.99),
  );
}

/// Profile builds only: logs a [FrameSummary] every [batch] frames under the
/// `PERF` tag. Read with `adb logcat -d | grep PERF`. No-op in debug/release.
void startFrameProbe({int batch = 60}) {
  if (!kProfileMode) return;
  final totals = <int>[];
  final builds = <int>[];
  final rasters = <int>[];
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      totals.add(t.totalSpan.inMicroseconds);
      builds.add(t.buildDuration.inMicroseconds);
      rasters.add(t.rasterDuration.inMicroseconds);
    }
    if (totals.length >= batch) {
      final split =
          'build_p90=${summarizeFrames(builds).p90}us '
          'raster_p90=${summarizeFrames(rasters).p90}us';
      debugPrint('${summarizeFrames(totals)} $split');
      totals.clear();
      builds.clear();
      rasters.clear();
    }
  });
}
