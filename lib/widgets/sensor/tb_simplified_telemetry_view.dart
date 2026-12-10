import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_water_level_gauge_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Shared simplified telemetry view for both `DashboardDetailsPage` and `DeviceDetailsPage`.
/// Eliminates noisy per-key sparklines in favor of:
/// 1. Visual cylinder level gauge + rate-of-rise (when water/flood level exists)
/// 2. Single readable primary evolution chart (with metric selector if >1 process metric)
/// 3. Readable 2-column KPI tiles (Battery as `%`, Signal as `Good/Fair/Weak`, simplified rates)
/// 4. Dedicated Battery Usage (%) trend chart
/// 5. Compact Firmware version + state card (zero firmware graphs)
class TbSimplifiedTelemetryView extends StatefulWidget {
  const TbSimplifiedTelemetryView({
    super.key,
    required this.snapshot,
    this.windowLabel = '24h',
    this.showFirmwareCard = true,
  });

  final SimplifiedTelemetrySnapshot snapshot;
  final String windowLabel;
  final bool showFirmwareCard;

  @override
  State<TbSimplifiedTelemetryView> createState() =>
      _TbSimplifiedTelemetryViewState();
}

class _TbSimplifiedTelemetryViewState extends State<TbSimplifiedTelemetryView> {
  String? _selectedTrendKey;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final snap = widget.snapshot;
    final hasAnyContent =
        snap.waterLevel != null ||
        snap.primaryTrends.isNotEmpty ||
        snap.kpiItems.isNotEmpty ||
        snap.batteryUsageTrend != null ||
        (widget.showFirmwareCard && snap.firmware != null);

    if (!hasAnyContent) {
      return TbEmptyState(
        icon: TbIconKind.sensorNode,
        title: l10n.tr('Chưa có dữ liệu đo', 'No telemetry yet'),
        subtitle: l10n.tr(
          'Đang chờ dữ liệu từ cảm biến',
          'Waiting for sensor readings',
        ),
      );
    }

    CuratedTrendSeries? activeTrend;
    if (snap.primaryTrends.isNotEmpty) {
      activeTrend =
          snap.primaryTrends
              .where((t) => t.key == _selectedTrendKey)
              .firstOrNull ??
          snap.primaryTrends.first;
    }

    final batteryPill = snap.battery != null
        ? (snap.battery!.formattedVoltageSubtitle != null
              ? '${snap.battery!.formattedPercent} · ${snap.battery!.formattedVoltageSubtitle}'
              : snap.battery!.formattedPercent)
        : '%';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: DesignTokens.spacing12,
      children: [
        if (snap.waterLevel != null)
          TbWaterLevelGaugeCard(summary: snap.waterLevel!),
        if (activeTrend != null)
          TbSectionCard(
            key: const Key('primary-trend-card'),
            title: '${activeTrend.title} (${widget.windowLabel})',
            trailing: activeTrend.unit.isNotEmpty
                ? _UnitPill(unit: activeTrend.unit)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (snap.primaryTrends.length > 1) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < snap.primaryTrends.length; i++) ...[
                          if (i > 0)
                            const SizedBox(width: DesignTokens.spacing8),
                          ChoiceChip(
                            key: Key(
                              'trend-selector-${snap.primaryTrends[i].key}',
                            ),
                            label: Text(
                              snap.primaryTrends[i].unit.isEmpty
                                  ? l10n.tr(
                                      'Xu hướng ${snap.primaryTrends[i].title}',
                                      '${snap.primaryTrends[i].title} trend',
                                    )
                                  : '${snap.primaryTrends[i].title} (${snap.primaryTrends[i].unit})',
                            ),
                            selected:
                                snap.primaryTrends[i].key == activeTrend.key,
                            onSelected: (_) => setState(
                              () =>
                                  _selectedTrendKey = snap.primaryTrends[i].key,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing12),
                ],
                _ReadableTrendChart(series: activeTrend),
              ],
            ),
          ),
        if (snap.kpiItems.isNotEmpty)
          _SimplifiedKpiGrid(
            key: const Key('simplified-kpi-grid'),
            items: snap.kpiItems,
          ),
        if (snap.batteryUsageTrend != null)
          TbSectionCard(
            key: const Key('battery-usage-chart-card'),
            title: l10n.tr(
              'Mức pin (${widget.windowLabel})',
              'Battery Usage (${widget.windowLabel})',
            ),
            trailing: _UnitPill(unit: batteryPill),
            child: _ReadableTrendChart(
              series: snap.batteryUsageTrend!,
              fixedMin: 0,
              fixedMax: 100,
              useSuccessAccent: true,
            ),
          ),
        if (widget.showFirmwareCard && snap.firmware != null)
          _CompactFirmwareCard(
            key: const Key('simplified-firmware-card'),
            firmware: snap.firmware!,
          ),
      ],
    );
  }
}

class _UnitPill extends StatelessWidget {
  const _UnitPill({required this.unit});

  final String unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing8,
        vertical: DesignTokens.spacing2,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: DesignTokens.borderRadiusRound,
      ),
      child: Text(
        unit,
        style: TbTextStyles.tabular(
          textTheme.labelSmall ?? const TextStyle(),
        ).copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _SimplifiedKpiGrid extends StatelessWidget {
  const _SimplifiedKpiGrid({super.key, required this.items});

  final List<SimplifiedKpiItem> items;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumn = constraints.maxWidth >= 300 && textScale < 1.55;
        if (!twoColumn) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: DesignTokens.spacing8,
            children: [
              for (var i = 0; i < items.length; i++)
                _SimplifiedKpiTile(item: items[i]),
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < items.length; i += 2) {
          final first = items[i];
          final second = (i + 1 < items.length) ? items[i + 1] : null;
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _SimplifiedKpiTile(item: first)),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(
                    child: second != null
                        ? _SimplifiedKpiTile(item: second)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: DesignTokens.spacing8,
          children: rows,
        );
      },
    );
  }
}

class _SimplifiedKpiTile extends StatelessWidget {
  const _SimplifiedKpiTile({required this.item});

  final SimplifiedKpiItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    final accentColor = switch (item.tone) {
      SensorReadingTone.critical => statusColors.critical,
      SensorReadingTone.watch => statusColors.warning,
      SensorReadingTone.offline => statusColors.offline,
      SensorReadingTone.normal =>
        item.iconKind == TbIconKind.battery
            ? statusColors.online
            : scheme.primary,
    };

    return Semantics(
      container: true,
      label: '${item.label}: ${item.value}',
      child: DecoratedBox(
        key: Key('kpi-tile-${item.key}'),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: DesignTokens.borderRadiusLarge,
          border: Border.all(
            color: item.tone == SensorReadingTone.critical
                ? statusColors.critical.withValues(alpha: 0.45)
                : scheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(DesignTokens.spacing12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  item.iconKind,
                  size: DesignTokens.iconSmall,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing2),
                    Text(
                      item.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TbTextStyles.tabular(
                            textTheme.titleMedium ?? const TextStyle(),
                          ).copyWith(
                            color: item.tone == SensorReadingTone.critical
                                ? statusColors.critical
                                : scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactFirmwareCard extends StatelessWidget {
  const _CompactFirmwareCard({super.key, required this.firmware});

  final FirmwareSummary firmware;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final badgeTone = switch (firmware.tone) {
      SensorReadingTone.critical => TbStatusTone.critical,
      SensorReadingTone.watch => TbStatusTone.warning,
      _ => TbStatusTone.online,
    };
    final badgeIcon = switch (firmware.tone) {
      SensorReadingTone.critical => TbIconKind.severityCritical,
      SensorReadingTone.watch => TbIconKind.severityWarning,
      _ => TbIconKind.statusCleared,
    };

    final titlePart =
        (firmware.title != null && firmware.title!.trim().isNotEmpty)
        ? '${firmware.title!.trim()} · ${firmware.displayVersion}'
        : firmware.displayVersion;

    return Semantics(
      container: true,
      label: l10n.tr(
        'Firmware $titlePart, trạng thái ${firmware.normalizedState}',
        'Firmware $titlePart, state ${firmware.normalizedState}',
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: DesignTokens.borderRadiusLarge,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing16,
            vertical: DesignTokens.spacing12,
          ),
          child: Row(
            children: [
              TbIcon(
                TbIconKind.navOta,
                size: DesignTokens.iconMedium,
                color: scheme.primary,
              ),
              const SizedBox(width: DesignTokens.spacing12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.tr('Firmware đang chạy', 'Current Firmware'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      titlePart,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TbTextStyles.tabular(
                        textTheme.titleSmall ?? const TextStyle(),
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              TbStatusBadge(
                label: firmware.normalizedState,
                icon: badgeIcon,
                tone: badgeTone,
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadableTrendChart extends StatelessWidget {
  const _ReadableTrendChart({
    required this.series,
    this.fixedMin,
    this.fixedMax,
    this.useSuccessAccent = false,
  });

  final CuratedTrendSeries series;
  final double? fixedMin;
  final double? fixedMax;
  final bool useSuccessAccent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColors = TbStatusColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    final values = [
      for (final p in series.points)
        if (p.numericValue != null) p.numericValue!,
    ];
    if (values.length < 2) {
      return const SizedBox(height: 96);
    }

    var minVal = fixedMin ?? values.reduce(math.min);
    var maxVal = fixedMax ?? values.reduce(math.max);
    if (series.dangerThreshold != null && fixedMax == null) {
      maxVal = math.max(maxVal, series.dangerThreshold! * 1.1);
    }
    if ((maxVal - minVal).abs() < 0.001) {
      minVal -= 1.0;
      maxVal += 1.0;
    } else if (fixedMin == null && fixedMax == null) {
      final pad = (maxVal - minVal) * 0.12;
      minVal = minVal >= 0 ? math.max(0, minVal - pad) : minVal - pad;
      maxVal += pad;
    }

    final midVal = (minVal + maxVal) / 2.0;
    final lineColor = useSuccessAccent ? statusColors.online : scheme.primary;
    final labelStyle = TbTextStyles.tabular(
      textTheme.labelSmall ?? const TextStyle(),
    ).copyWith(color: scheme.onSurfaceVariant);

    String fmtAxis(double v) {
      final numStr = (maxVal - minVal) >= 10
          ? v.round().toString()
          : v.toStringAsFixed(1);
      if (series.unit == '%') return '$numStr%';
      return series.unit.isEmpty ? numStr : '$numStr ${series.unit}';
    }

    return SizedBox(
      height: 144,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 68),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fmtAxis(maxVal),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
                Text(
                  fmtAxis(midVal),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
                Text(
                  fmtAxis(minVal),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ],
            ),
          ),
          const SizedBox(width: DesignTokens.spacing8),
          Expanded(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ReadableTrendPainter(
                  values: values,
                  minVal: minVal,
                  maxVal: maxVal,
                  lineColor: lineColor,
                  gridColor: scheme.outlineVariant,
                  dangerThreshold: series.dangerThreshold,
                  dangerColor: statusColors.critical,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadableTrendPainter extends CustomPainter {
  const _ReadableTrendPainter({
    required this.values,
    required this.minVal,
    required this.maxVal,
    required this.lineColor,
    required this.gridColor,
    this.dangerThreshold,
    required this.dangerColor,
  });

  final List<double> values;
  final double minVal;
  final double maxVal;
  final Color lineColor;
  final Color gridColor;
  final double? dangerThreshold;
  final Color dangerColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;

    const topPad = 6.0;
    const bottomPad = 6.0;
    final usableH = size.height - topPad - bottomPad;
    final span = (maxVal - minVal) <= 0 ? 1.0 : (maxVal - minVal);

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 1.0;

    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = topPad + usableH * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (dangerThreshold != null &&
        dangerThreshold! >= minVal &&
        dangerThreshold! <= maxVal) {
      final norm = (dangerThreshold! - minVal) / span;
      final y = topPad + usableH * (1.0 - norm);
      final dangerPaint = Paint()
        ..color = dangerColor.withValues(alpha: 0.7)
        ..strokeWidth = 1.2;
      var x = 0.0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 5.0, size.width), y),
          dangerPaint,
        );
        x += 9.0;
      }
    }

    final pts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = ((values[i] - minVal) / span).clamp(0.0, 1.0);
      final y = topPad + usableH * (1.0 - norm);
      pts.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final midX = (prev.dx + curr.dx) / 2.0;
      linePath.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(pts.last.dx, size.height - bottomPad)
      ..lineTo(pts.first.dx, size.height - bottomPad)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.28),
          lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Offset.zero & size);

    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(linePath, strokePaint);
    canvas.drawCircle(pts.last, 3.5, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _ReadableTrendPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.minVal != minVal ||
      oldDelegate.maxVal != maxVal ||
      oldDelegate.lineColor != lineColor;
}
