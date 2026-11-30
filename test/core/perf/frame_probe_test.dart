import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/perf/frame_probe.dart';

void main() {
  test('summarizeFrames reports count, janky frames and percentiles', () {
    final s = summarizeFrames(const [1000, 2000, 20000, 3000]);
    expect(s.frames, 4);
    expect(s.janky, 1);
    expect(s.p50, 3000);
    expect(s.p90, 20000);
    expect(s.p99, 20000);
  });

  test('summarizeFrames with one frame reports it at every percentile', () {
    final s = summarizeFrames(const [5000]);
    expect(s.frames, 1);
    expect(s.janky, 0);
    expect(s.p50, 5000);
    expect(s.p99, 5000);
  });

  test('summarizeFrames on an empty batch is all zero', () {
    final s = summarizeFrames(const []);
    expect(s.frames, 0);
    expect(s.janky, 0);
    expect(s.p99, 0);
  });
}
