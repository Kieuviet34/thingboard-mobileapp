import 'package:flutter/material.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/modules/alarm/widgets/alarm_tone.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_animated_number.dart';

/// Highlighted summary header for the alarm list: big active total plus one
/// tonal chip (icon + animated count) per severity and for cleared alarms.
/// Counts cover the loaded items only.
class AlarmSummaryStrip extends StatelessWidget {
  const AlarmSummaryStrip({super.key, required this.alarms});

  final List<TbAlarmInfo> alarms;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final colors = TbStatusColors.of(context);

    final active = alarms.where((a) => !a.cleared).toList();
    final clearedCount = alarms.length - active.length;
    final counts = <AlarmSeverity, int>{
      for (final s in AlarmSeverity.values)
        s: active.where((a) => a.severity == s).length,
    };

    final chips = <Widget>[
      for (final s in AlarmSeverity.values)
        if (counts[s]! > 0)
          _CountChip(
            key: Key('alarm-summary-${s.wireValue}'),
            kind: TbIcons.kindForSeverity(s),
            tone: AlarmTone.of(colors, s),
            count: counts[s]!,
            label: l10n.severityChipLabel(s),
          ),
      if (clearedCount > 0)
        _CountChip(
          key: const Key('alarm-summary-CLEARED'),
          kind: TbIconKind.statusCleared,
          tone: AlarmTone.forCleared(colors),
          count: clearedCount,
          label: l10n.tr('Đã xóa', 'Cleared'),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing4,
        DesignTokens.spacing16,
        DesignTokens.spacing8,
      ),
      child: Container(
        key: const Key('alarm-summary-strip'),
        padding: const EdgeInsets.all(DesignTokens.spacing12),
        decoration: BoxDecoration(
          borderRadius: DesignTokens.borderRadiusLarge,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Semantics(
              container: true,
              label: l10n.tr(
                '${active.length} cảnh báo đang hoạt động',
                '${active.length} active alarms',
              ),
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: DesignTokens.spacing8,
                children: [
                  TbIcon(
                    TbIconKind.navAlarms,
                    size: DesignTokens.iconMedium,
                    color: scheme.onPrimaryContainer,
                  ),
                  TbAnimatedNumber(
                    key: const Key('alarm-summary-total'),
                    value: active.length,
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: DesignTokens.spacing12),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: DesignTokens.spacing8,
                runSpacing: DesignTokens.spacing8,
                children: chips,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    super.key,
    required this.kind,
    required this.tone,
    required this.count,
    required this.label,
  });

  final TbIconKind kind;
  final AlarmTone tone;
  final int count;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$count $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.spacing8,
          vertical: DesignTokens.spacing4,
        ),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: DesignTokens.borderRadiusRound,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: DesignTokens.spacing4,
          children: [
            TbIcon(kind, size: DesignTokens.iconXs, color: tone.onContainer),
            TbAnimatedNumber(
              value: count,
              style: textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: tone.onContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
