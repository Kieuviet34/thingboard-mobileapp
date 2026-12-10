import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Visual Cylinder Water Level Gauge + companion Rate-of-Rise card
/// inspired by flood command-center stations while honoring M3 tokens.
class TbWaterLevelGaugeCard extends StatelessWidget {
  const TbWaterLevelGaugeCard({super.key, required this.summary});

  final WaterLevelSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final (
      accent,
      containerBg,
      containerFg,
      statusLabel,
      statusTone,
    ) = switch (summary.tone) {
      SensorReadingTone.critical => (
        statusColors.critical,
        statusColors.criticalContainer,
        statusColors.onCriticalContainer,
        l10n.tr('NGUY HIỂM', 'DANGER'),
        TbStatusTone.critical,
      ),
      SensorReadingTone.watch => (
        statusColors.warning,
        statusColors.warningContainer,
        statusColors.onWarningContainer,
        l10n.tr('THEO DÕI', 'WATCH'),
        TbStatusTone.warning,
      ),
      _ => (
        scheme.primary,
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        l10n.tr('BÌNH THƯỜNG', 'NORMAL'),
        TbStatusTone.online,
      ),
    };

    final maxScale = math.max(
      summary.dangerThreshold * 1.6,
      summary.levelValue * 1.2,
    );
    final fillFraction = maxScale > 0
        ? (summary.levelValue / maxScale).clamp(0.06, 0.96)
        : 0.2;
    final watchFraction = maxScale > 0
        ? (summary.watchThreshold / maxScale).clamp(0.05, 0.95)
        : 0.25;
    final dangerFraction = maxScale > 0
        ? (summary.dangerThreshold / maxScale).clamp(0.1, 0.95)
        : 0.5;

    final gaugeWidget = Semantics(
      label: l10n.tr(
        'Mực nước ${summary.formattedLevel}, trạng thái $statusLabel, theo dõi ${summary.watchThreshold.round()} ${summary.unit}, nguy hiểm ${summary.dangerThreshold.round()} ${summary.unit}',
        'Water level ${summary.formattedLevel}, status $statusLabel, watch ${summary.watchThreshold.round()} ${summary.unit}, danger ${summary.dangerThreshold.round()} ${summary.unit}',
      ),
      child: SizedBox(
        height: 196,
        width: 148,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                size: const Size(148, 196),
                painter: _WaterCylinderPainter(
                  fillFraction: fillFraction,
                  watchFraction: watchFraction,
                  dangerFraction: dangerFraction,
                  liquidColor: accent,
                  watchColor: statusColors.warning,
                  dangerColor: statusColors.critical,
                  rimColor: scheme.outline,
                  shellColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
            Positioned(
              top: 22,
              left: 16,
              right: 16,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  summary.formattedLevel,
                  key: const Key('water-level-gauge-value'),
                  style:
                      TbTextStyles.tabular(
                        textTheme.headlineSmall ?? const TextStyle(),
                      ).copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final rateText = summary.formattedRisingRate;
    final isRising = (summary.rateOfRisePerHour ?? 0) > 0.05;

    final detailsColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TbStatusBadge(
            label: statusLabel,
            icon: summary.tone == SensorReadingTone.critical
                ? TbIconKind.severityCritical
                : summary.tone == SensorReadingTone.watch
                ? TbIconKind.severityWarning
                : TbIconKind.livePulse,
            tone: statusTone,
          ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        if (rateText != null) ...[
          DecoratedBox(
            key: const Key('water-rising-rate-card'),
            decoration: BoxDecoration(
              color: containerBg,
              borderRadius: DesignTokens.borderRadiusMedium,
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(DesignTokens.spacing12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.tr('Tốc độ nước dâng', 'Rate-of-Rise'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: containerFg.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isRising ? Icons.north_rounded : Icons.south_rounded,
                        size: DesignTokens.iconSmall,
                        color: accent,
                      ),
                      const SizedBox(width: DesignTokens.spacing4),
                      Flexible(
                        child: Text(
                          rateText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TbTextStyles.tabular(
                                textTheme.titleMedium ?? const TextStyle(),
                              ).copyWith(
                                color: containerFg,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
        ],
        _ThresholdLegendRow(
          color: statusColors.critical,
          label: l10n.tr(
            '${summary.dangerThreshold.round()} ${summary.unit} Nguy hiểm',
            '${summary.dangerThreshold.round()} ${summary.unit} Danger',
          ),
        ),
        const SizedBox(height: DesignTokens.spacing4),
        _ThresholdLegendRow(
          color: statusColors.warning,
          label: l10n.tr(
            '${summary.watchThreshold.round()} ${summary.unit} Theo dõi',
            '${summary.watchThreshold.round()} ${summary.unit} Watch',
          ),
        ),
      ],
    );

    final useStacked = textScale >= 1.5;

    return DecoratedBox(
      key: const Key('water-level-gauge-card'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: DesignTokens.cardPadding,
        child: useStacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: gaugeWidget),
                  const SizedBox(height: DesignTokens.spacing12),
                  detailsColumn,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  gaugeWidget,
                  const SizedBox(width: DesignTokens.spacing16),
                  Expanded(child: detailsColumn),
                ],
              ),
      ),
    );
  }
}

class _ThresholdLegendRow extends StatelessWidget {
  const _ThresholdLegendRow({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: DesignTokens.borderRadiusRound,
          ),
        ),
        const SizedBox(width: DesignTokens.spacing8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TbTextStyles.tabular(
              textTheme.labelMedium ?? const TextStyle(),
            ).copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _WaterCylinderPainter extends CustomPainter {
  const _WaterCylinderPainter({
    required this.fillFraction,
    required this.watchFraction,
    required this.dangerFraction,
    required this.liquidColor,
    required this.watchColor,
    required this.dangerColor,
    required this.rimColor,
    required this.shellColor,
  });

  final double fillFraction;
  final double watchFraction;
  final double dangerFraction;
  final Color liquidColor;
  final Color watchColor;
  final Color dangerColor;
  final Color rimColor;
  final Color shellColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 18.0;
    const topY = 14.0;
    final bottomY = size.height - 14.0;
    final cylWidth = size.width - padX * 2;
    const ellipseH = 18.0;
    final usableH = bottomY - topY - ellipseH;

    final bodyRect = Rect.fromLTWH(
      padX,
      topY + ellipseH / 2,
      cylWidth,
      bottomY - topY - ellipseH / 2,
    );
    final topOval = Rect.fromLTWH(padX, topY, cylWidth, ellipseH);
    final bottomOval = Rect.fromLTWH(
      padX,
      bottomY - ellipseH,
      cylWidth,
      ellipseH,
    );

    // Cylinder shell background
    final shellPaint = Paint()
      ..color = shellColor.withValues(alpha: 0.55)
      ..style = PaintingStyle.fill;
    canvas.drawRect(bodyRect, shellPaint);
    canvas.drawOval(bottomOval, shellPaint);

    // Liquid column
    final liquidTopY = (bottomY - ellipseH / 2) - (usableH * fillFraction);
    final liquidRect = Rect.fromLTRB(
      padX,
      liquidTopY,
      padX + cylWidth,
      bottomY - ellipseH / 2,
    );
    final liquidShader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        liquidColor.withValues(alpha: 0.85),
        liquidColor.withValues(alpha: 0.40),
      ],
    ).createShader(liquidRect);

    final liquidPaint = Paint()..shader = liquidShader;
    canvas.drawRect(liquidRect, liquidPaint);
    canvas.drawOval(
      bottomOval,
      Paint()..color = liquidColor.withValues(alpha: 0.55),
    );

    // Liquid top meniscus oval
    final meniscusRect = Rect.fromLTWH(
      padX,
      liquidTopY - ellipseH / 2,
      cylWidth,
      ellipseH,
    );
    canvas.drawOval(
      meniscusRect,
      Paint()..color = liquidColor.withValues(alpha: 0.92),
    );

    // Dashed Watch & Danger reference lines across full width
    _drawDashedLine(
      canvas,
      y: (bottomY - ellipseH / 2) - (usableH * watchFraction),
      left: 4,
      right: size.width - 4,
      color: watchColor,
    );
    _drawDashedLine(
      canvas,
      y: (bottomY - ellipseH / 2) - (usableH * dangerFraction),
      left: 4,
      right: size.width - 4,
      color: dangerColor,
    );

    // Cylinder rim strokes
    final stroke = Paint()
      ..color = rimColor.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    canvas.drawOval(topOval, stroke);
    canvas.drawLine(
      Offset(padX, topY + ellipseH / 2),
      Offset(padX, bottomY - ellipseH / 2),
      stroke,
    );
    canvas.drawLine(
      Offset(padX + cylWidth, topY + ellipseH / 2),
      Offset(padX + cylWidth, bottomY - ellipseH / 2),
      stroke,
    );
    canvas.drawArc(bottomOval, 0, math.pi, false, stroke);
  }

  void _drawDashedLine(
    Canvas canvas, {
    required double y,
    required double left,
    required double right,
    required Color color,
  }) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const dashW = 4.0;
    const gapW = 4.0;
    var x = left;
    while (x < right) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashW, right), y),
        paint,
      );
      x += dashW + gapW;
    }
  }

  @override
  bool shouldRepaint(covariant _WaterCylinderPainter oldDelegate) =>
      oldDelegate.fillFraction != fillFraction ||
      oldDelegate.watchFraction != watchFraction ||
      oldDelegate.dangerFraction != dangerFraction ||
      oldDelegate.liquidColor != liquidColor;
}
