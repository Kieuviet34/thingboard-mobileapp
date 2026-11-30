import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';

/// One reading for [TbTrendChart]: epoch milliseconds and a numeric value.
typedef TbTrendSample = ({int ts, double value});

/// Line chart on a time axis: x is the timestamp, so a gap in readings shows as
/// a gap. The value range is labelled on the left; start, middle and end times
/// are labelled below the plot.
class TbTrendChart extends StatelessWidget {
  const TbTrendChart({
    super.key,
    required this.samples,
    required this.color,
    required this.formatValue,
    required this.semanticLabel,
    this.height = 120,
  }) : assert(samples.length > 0, 'TbTrendChart needs at least one sample');

  /// Sorted by [TbTrendSample.ts], oldest first.
  final List<TbTrendSample> samples;
  final Color color;

  /// Formats the range labels, e.g. telemetry number formatting.
  final String Function(double value) formatValue;
  final String semanticLabel;
  final double height;

  static final DateFormat _sameDay = DateFormat('HH:mm');
  static final DateFormat _multiDay = DateFormat('MM-dd HH:mm');
  static const int _multiDayMs = 36 * 60 * 60 * 1000;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final first = samples.first;
    final last = samples.last;
    var minV = first.value;
    var maxV = first.value;
    for (final s in samples) {
      minV = math.min(minV, s.value);
      maxV = math.max(maxV, s.value);
    }
    final span = last.ts - first.ts;
    final fmt = span > _multiDayMs ? _multiDay : _sameDay;
    String at(int ts) => fmt.format(DateTime.fromMillisecondsSinceEpoch(ts));
    final labelStyle = textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Semantics(
      label: semanticLabel,
      image: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatValue(maxV), style: labelStyle, maxLines: 1),
                Text(formatValue(minV), style: labelStyle, maxLines: 1),
              ],
            ),
          ),
          const SizedBox(width: DesignTokens.spacing8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RepaintBoundary(
                  child: SizedBox(
                    height: height,
                    child: CustomPaint(
                      painter: _TrendPainter(
                        samples: samples,
                        color: color,
                        gridColor: scheme.outlineVariant,
                        minV: minV,
                        maxV: maxV,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: DesignTokens.spacing4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        at(first.ts),
                        style: labelStyle,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                      ),
                    ),
                    if (span > 0) ...[
                      Text(
                        at(first.ts + span ~/ 2),
                        style: labelStyle,
                        maxLines: 1,
                      ),
                      Expanded(
                        child: Text(
                          at(last.ts),
                          style: labelStyle,
                          maxLines: 1,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.samples,
    required this.color,
    required this.gridColor,
    required this.minV,
    required this.maxV,
  });

  final List<TbTrendSample> samples;
  final Color color;
  final Color gridColor;
  final double minV;
  final double maxV;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final f in const [0.0, 0.5, 1.0]) {
      final y = size.height * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final start = samples.first.ts;
    final span = samples.last.ts - start;
    final range = maxV - minV;
    Offset at(TbTrendSample s) {
      final x = span == 0 ? size.width / 2 : (s.ts - start) / span * size.width;
      final y = range == 0
          ? size.height / 2
          : size.height - (s.value - minV) / range * size.height;
      return Offset(x, y);
    }

    final line = Path();
    final firstPoint = at(samples.first);
    line.moveTo(firstPoint.dx, firstPoint.dy);
    for (final s in samples.skip(1)) {
      final p = at(s);
      line.lineTo(p.dx, p.dy);
    }

    final area = Path.from(line)
      ..lineTo(at(samples.last).dx, size.height)
      ..lineTo(firstPoint.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.25), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(at(samples.last), 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.samples != samples ||
      old.color != color ||
      old.gridColor != gridColor ||
      old.minV != minV ||
      old.maxV != maxV;
}
