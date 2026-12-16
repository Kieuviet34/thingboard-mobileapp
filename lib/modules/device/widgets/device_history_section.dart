part of '../device_details_page.dart';

/// Window chips for History: presets, then a calendar range.
class _TelemetryWindowChips extends StatelessWidget {
  const _TelemetryWindowChips({
    required this.window,
    required this.customRange,
    required this.onSelected,
    required this.onPickCustom,
  });

  final _TelemetryWindow window;
  final DateTimeRange? customRange;
  final Future<void> Function(_TelemetryWindow next) onSelected;
  final VoidCallback onPickCustom;

  static final DateFormat _dayFormat = DateFormat('d MMM');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final custom = customRange;
    final customLabel = custom == null
        ? l10n.tr('Chọn ngày', 'Dates')
        : '${_dayFormat.format(custom.start)} – ${_dayFormat.format(custom.end)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: DesignTokens.spacing4,
            children: [
              for (final w in _TelemetryWindow.values)
                ChoiceChip(
                  key: Key('telemetry-window-${w.label}'),
                  label: Text(w.label),
                  selected: custom == null && window == w,
                  onSelected: (_) => onSelected(w),
                ),
              ChoiceChip(
                key: const Key('telemetry-window-custom'),
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text(customLabel),
                selected: custom != null,
                onSelected: (_) => onPickCustom(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// History tab: one trend card per telemetry key for the selected range.
/// Each card shows the time-axis chart, min/avg/max and a table of raw points.
class _HistorySection extends ConsumerWidget {
  const _HistorySection({
    required this.entityId,
    required this.window,
    required this.customRange,
    required this.bucketNote,
    required this.onWindowSelected,
    required this.onPickCustom,
    required this.onReload,
  });

  final EntityId entityId;
  final _TelemetryWindow window;
  final DateTimeRange? customRange;
  final String? bucketNote;
  final Future<void> Function(_TelemetryWindow next) onWindowSelected;
  final VoidCallback onPickCustom;
  final Future<void> Function() onReload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final historyAsync = ref.watch(entityTelemetryHistoryProvider(entityId));
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return RefreshIndicator(
      // Keep the chosen range: a plain invalidate would reload the 24h default.
      onRefresh: onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          _TelemetryWindowChips(
            window: window,
            customRange: customRange,
            onSelected: onWindowSelected,
            onPickCustom: onPickCustom,
          ),
          if (bucketNote != null)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing8),
              child: Text(bucketNote!, style: muted),
            ),
          historyAsync.when(
            loading: () => const TbShimmerList(itemCount: 2),
            error: (err, _) => TbEmptyState(
              icon: TbIconKind.severityCritical,
              title: l10n.tr('Không tải được lịch sử', 'History unavailable'),
              subtitle: err is TbFailure ? err.message : err.toString(),
              isError: true,
              actionLabel: l10n.retry,
              onAction: onReload,
            ),
            data: (series) {
              final keys = [
                for (final e in series.entries)
                  if (e.value.isNotEmpty) e,
              ]..sort((a, b) => a.key.compareTo(b.key));
              if (keys.isEmpty) {
                return TbEmptyState(
                  icon: TbIconKind.historyClock,
                  title: l10n.tr(
                    'Không có lịch sử trong khoảng này',
                    'No history in this range',
                  ),
                );
              }
              return Column(
                spacing: DesignTokens.spacing12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in keys)
                    _HistoryKeyCard(
                      seriesKey: e.key,
                      label: keyLabelFor(labels, e.key),
                      points: e.value,
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HistoryKeyCard extends StatelessWidget {
  const _HistoryKeyCard({
    required this.seriesKey,
    required this.label,
    required this.points,
  });

  final String seriesKey;
  final String label;
  final List<TbTsPoint> points;

  void _openTable(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _HistoryTableSheet(
        seriesKey: seriesKey,
        label: label,
        points: points,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tone = TbTelemetryTile.toneFor(context, seriesKey);
    final footer = Row(
      children: [
        Expanded(
          child: Text(
            l10n.tr('${points.length} mẫu', '${points.length} points'),
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        TextButton(
          key: Key('history-table-$seriesKey'),
          onPressed: () => _openTable(context),
          child: Text(l10n.tr('Xem bảng', 'View table')),
        ),
      ],
    );

    final share = booleanShare(points);
    if (share != null) {
      return TbSectionCard(
        title: label,
        trailing: Text(
          '${(share * 100).round()}% ON',
          style: textTheme.titleSmall,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: DesignTokens.borderRadiusSmall,
              child: LinearProgressIndicator(value: share, minHeight: 8),
            ),
            const SizedBox(height: DesignTokens.spacing8),
            footer,
          ],
        ),
      );
    }

    final ordered = [...points]..sort((a, b) => a.ts.compareTo(b.ts));
    final samples = <TbTrendSample>[
      for (final p in ordered)
        if (p.numericValue != null) (ts: p.ts, value: p.numericValue!),
    ];
    if (samples.isEmpty) {
      final stats = TelemetryStats.of(points);
      final latest = stats.latest == null
          ? '—'
          : formatTelemetryValue(stats.latest!).text;
      return TbSectionCard(
        title: label,
        trailing: Text(latest, style: textTheme.titleSmall),
        child: footer,
      );
    }

    final stats = TelemetryStats.of(points);
    final latestText = formatTelemetryValue(stats.latest!).text;
    return Container(
      key: Key('sparkline-card-$seriesKey'),
      padding: DesignTokens.cardPadding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: DesignTokens.borderRadiusLarge,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIcons.kindForTelemetryKey(seriesKey),
                  size: DesignTokens.iconSmall,
                  color: tone.fg,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing8,
                  vertical: DesignTokens.spacing4,
                ),
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                child: Text(
                  latestText,
                  maxLines: 1,
                  style: TbTextStyles.tabular(
                    textTheme.titleSmall ?? TbTextStyles.titleSmall,
                  ).copyWith(color: tone.fg, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          TbTrendChart(
            samples: samples,
            color: tone.accent,
            formatValue: formatTelemetryNumber,
            semanticLabel: l10n.tr(
              'Xu hướng $label, ${samples.length} mẫu',
              '$label trend, ${samples.length} points',
            ),
          ),
          Row(
            children: [
              _StatBlock(
                label: l10n.tr('Thấp', 'Min'),
                value: formatTelemetryNumber(stats.min!),
              ),
              _StatBlock(
                label: l10n.tr('TB', 'Avg'),
                value: formatTelemetryNumber(stats.avg!),
              ),
              _StatBlock(
                label: l10n.tr('Cao', 'Max'),
                value: formatTelemetryNumber(stats.max!),
              ),
            ],
          ),
          footer,
        ],
      ),
    );
  }
}

/// A small caption over a value, used for the min, average and max row.
class _StatBlock extends StatelessWidget {
  const _StatBlock({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TbTextStyles.tabular(
              textTheme.titleSmall ?? TbTextStyles.titleSmall,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Raw points for one key, newest first, with a header and a close button.
class _HistoryTableSheet extends StatelessWidget {
  const _HistoryTableSheet({
    required this.seriesKey,
    required this.label,
    required this.points,
  });

  final String seriesKey;
  final String label;
  final List<TbTsPoint> points;

  static final DateFormat _timeFormat = DateFormat('MM-dd HH:mm:ss');
  static const int _maxRows = 200;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final newest = [...points]..sort((a, b) => b.ts.compareTo(a.ts));
    final rows = newest.take(_maxRows).toList(growable: false);
    final note = points.length > _maxRows
        ? l10n.tr(
            '$_maxRows mẫu mới nhất / ${points.length}',
            'Newest $_maxRows of ${points.length} points',
          )
        : l10n.tr(
            '${points.length} mẫu, mới nhất trước',
            '${points.length} points, newest first',
          );

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: DesignTokens.spacing8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: DesignTokens.borderRadiusSmall,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing12,
                DesignTokens.spacing4,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(note, style: muted),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('history-table-close'),
                    tooltip: l10n.close,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            const Divider(height: DesignTokens.spacing16),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing16,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(l10n.tr('Thời gian', 'Time'), style: muted),
                  ),
                  Text(l10n.tr('Giá trị', 'Value'), style: muted),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.spacing16,
                  DesignTokens.spacing4,
                  DesignTokens.spacing16,
                  DesignTokens.spacing16 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final p = rows[i];
                  final shown = formatTelemetryValue(p.displayValue).text;
                  return SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _timeFormat.format(
                              DateTime.fromMillisecondsSinceEpoch(p.ts),
                            ),
                            style: textTheme.bodyMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          shown,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
