part of '../device_details_page.dart';

// ---------------------------------------------------------------------------
// 1) TELEMETRY SECTION
// ---------------------------------------------------------------------------
class _TelemetrySection extends ConsumerWidget {
  const _TelemetrySection({
    required this.device,
    required this.entityId,
    required this.syncKeys,
    required this.stableKeys,
    required this.windowLabel,
    required this.onReloadHistory,
  });

  static final RegExp _numPattern = RegExp(r'-?\d+(?:\.\d+)?');

  final TbDeviceInfo device;
  final EntityId entityId;
  final void Function(Iterable<String> keys) syncKeys;
  final List<String> stableKeys;

  /// Range picked on the History tab; the sensor trend charts share it.
  final String windowLabel;
  final Future<void> Function() onReloadHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final latestAsync = ref.watch(entityLatestTelemetryProvider(entityId));
    final historyAsync = ref.watch(entityTelemetryHistoryProvider(entityId));
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final serverAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.serverScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];
    final sharedAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.sharedScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];
    final clientAttrs =
        ref
            .watch(
              entityAttributesProvider((
                id: entityId,
                scope: TbAttributeScope.clientScope,
              )),
            )
            .valueOrNull ??
        const <TbAttributeEntry>[];

    final mergedKeys = <String>{
      ...device.telemetry.keys,
      if (latestAsync.valueOrNull != null) ...latestAsync.valueOrNull!.keys,
    };
    syncKeys(mergedKeys);

    final liveAsync = stableKeys.isEmpty
        ? const AsyncData<Map<String, TbTsPoint>>(<String, TbTsPoint>{})
        : ref.watch(
            liveEntityTelemetryProvider((id: entityId, keys: stableKeys)),
          );

    final combinedPoints = <String, TbTsPoint>{
      for (final entry in device.telemetry.entries)
        entry.key: TbTsPoint(
          ts: 0,
          rawValue: entry.value,
          numericValue: double.tryParse(
            _numPattern.firstMatch(entry.value)?.group(0) ?? '',
          ),
        ),
      if (latestAsync.valueOrNull != null) ...latestAsync.valueOrNull!,
      if (liveAsync.valueOrNull != null) ...liveAsync.valueOrNull!,
    };
    final combinedLatest = <String, String>{
      for (final entry in combinedPoints.entries)
        entry.key: entry.value.displayValue,
    };
    // Newest reading time, when the server sent timestamps.
    final stamps = [
      for (final p in [
        ...?latestAsync.valueOrNull?.values,
        ...?liveAsync.valueOrNull?.values,
      ])
        p.ts,
    ];
    final updated = stamps.isEmpty ? null : stamps.reduce(math.max);

    // The Firmware tab owns OTA controls; drop the static SERVER_SCOPE
    // firmwareVersion so non-OTA sensors do not show a firmware card here.
    final attributesMap = <String, Object?>{
      for (final a in clientAttrs) a.key: a.value,
      for (final a in sharedAttrs) a.key: a.value,
      for (final a in serverAttrs)
        if (a.key.toLowerCase() != 'firmwareversion') a.key: a.value,
    };
    final snapshot = SensorTelemetryInterpreter.interpret(
      latest: combinedPoints,
      history: historyAsync.valueOrNull ?? const <String, List<TbTsPoint>>{},
      attributes: attributesMap,
      fallbackLabel: device.label,
      isVi: l10n.isVi,
    );
    final hasSensorView =
        snapshot.waterLevel != null ||
        snapshot.primaryTrends.isNotEmpty ||
        snapshot.kpiItems.isNotEmpty ||
        snapshot.batteryUsageTrend != null ||
        snapshot.firmware != null;

    Future<void> refreshTelemetry() async {
      ref.invalidate(entityLatestTelemetryProvider(entityId));
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.serverScope,
        )),
      );
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.sharedScope,
        )),
      );
      ref.invalidate(
        entityAttributesProvider((
          id: entityId,
          scope: TbAttributeScope.clientScope,
        )),
      );
      // Reload with the chosen range; a plain invalidate resets it to 24h.
      await onReloadHistory();
    }

    return RefreshIndicator(
      onRefresh: refreshTelemetry,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
            child: _SensorLocationBar(
              device: device,
              geoPoint: snapshot.geoPoint,
              onSaved: refreshTelemetry,
            ),
          ),
          if (latestAsync.isLoading && combinedLatest.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: DesignTokens.spacing12),
              child: TbShimmerList(itemCount: 1),
            ),
          if (combinedLatest.isEmpty && !latestAsync.isLoading)
            TbEmptyState(
              icon: TbIconKind.temperature,
              title: l10n.tr('Chưa có dữ liệu đo', 'No telemetry yet'),
              subtitle: l10n.tr(
                'Giá trị sẽ hiển thị khi thiết bị gửi dữ liệu.',
                'Values appear here once the device reports them.',
              ),
            ),
          if (hasSensorView)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing16),
              child: TbSimplifiedTelemetryView(
                key: const Key('device-simplified-telemetry'),
                snapshot: snapshot,
                windowLabel: windowLabel,
              ),
            ),
          if (combinedLatest.isNotEmpty)
            _CurrentValuesHeader(
              count: combinedLatest.length,
              updated: updated,
            ),
          if (combinedLatest.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: DesignTokens.spacing16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final tileWidth =
                      (constraints.maxWidth - DesignTokens.spacing8) / 2;
                  var i = 0;
                  return Wrap(
                    spacing: DesignTokens.spacing8,
                    runSpacing: DesignTokens.spacing8,
                    children: [
                      for (final entry in combinedLatest.entries)
                        SizedBox(
                          key: ValueKey<String>('metric-${entry.key}'),
                          width:
                              _isWideTile(
                                keyLabelFor(labels, entry.key),
                                entry.value,
                              )
                              ? constraints.maxWidth
                              : tileWidth,
                          child: TbStaggeredEntry(
                            index: i++,
                            child: TbTelemetryTile(
                              metricKey: entry.key,
                              label: keyLabelFor(labels, entry.key),
                              value: entry.value,
                              onLongPress: () =>
                                  showKeyLabelDialog(context, ref, entry.key),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SensorLocationBar extends StatelessWidget {
  const _SensorLocationBar({
    required this.device,
    required this.geoPoint,
    required this.onSaved,
  });

  final TbDeviceInfo device;
  final SensorGeoPoint? geoPoint;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasCoords = geoPoint != null;
    final emptyText = l10n.tr(
      'Đặt tọa độ bản đồ cảm biến',
      'Set sensor map location',
    );
    final subtitle = hasCoords
        ? (geoPoint!.address != null && geoPoint!.address!.isNotEmpty
              ? '${geoPoint!.address!} (${geoPoint!.formattedCoordinates})'
              : geoPoint!.formattedCoordinates)
        : emptyText;

    return Semantics(
      button: true,
      label: hasCoords
          ? l10n.tr(
              'Vị trí cảm biến: $subtitle. Chạm để sửa',
              'Sensor map location: $subtitle. Tap to edit',
            )
          : emptyText,
      child: Material(
        key: const Key('device-sensor-location-bar'),
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final saved = await showTbSensorLocationSheet(
              context,
              deviceId: device.id,
              deviceName: device.name,
              currentGeoPoint: geoPoint,
            );
            if (saved == true) onSaved();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: DesignTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing12,
                vertical: DesignTokens.spacing8,
              ),
              child: Row(
                children: [
                  TbIcon(
                    TbIconKind.gpsTracker,
                    size: DesignTokens.iconSmall,
                    color: hasCoords ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(
                    child: Text(
                      hasCoords ? subtitle : emptyText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: hasCoords
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontWeight: hasCoords
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Icon(
                    hasCoords
                        ? Icons.edit_location_alt_outlined
                        : Icons.add_location_alt_outlined,
                    size: DesignTokens.iconSmall,
                    color: scheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Long values (timestamps, codes) and long names take a full row so they are
/// not cut off; short readings share a row.
bool _isWideTile(String label, String value) =>
    formatTelemetryValue(value).text.length > 6 || label.length > 12;

/// "N values now" with the time of the newest reading.
class _CurrentValuesHeader extends StatelessWidget {
  const _CurrentValuesHeader({required this.count, required this.updated});

  final int count;
  final int? updated;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final time = updated == null
        ? null
        : DateFormat(
            'HH:mm:ss',
          ).format(DateTime.fromMillisecondsSinceEpoch(updated!));
    return Padding(
      padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.tr('$count chỉ số hiện tại', '$count values now'),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (time != null)
            Text(l10n.tr('Cập nhật $time', 'Updated $time'), style: muted),
        ],
      ),
    );
  }
}

/// Telemetry colour group for a metric: container background, matching
/// on-colour and an accent for charts. All roles come from the theme.
typedef TbMetricTone = ({Color bg, Color fg, Color accent});

/// Tonal telemetry tile (icon tile, key, big tabular value) coloured per metric
/// group. The value cross-fades when it changes.
class TbTelemetryTile extends StatelessWidget {
  const TbTelemetryTile({
    super.key,
    required this.metricKey,
    required this.value,
    this.label,
    this.onLongPress,
  });

  final String metricKey;
  final String value;

  /// The user's display name for [metricKey]; the key is shown when null.
  final String? label;

  /// Opens the rename dialog. Long-press is the only gesture here.
  final VoidCallback? onLongPress;

  static TbMetricTone toneFor(BuildContext context, String metricKey) {
    final scheme = Theme.of(context).colorScheme;
    final status = TbStatusColors.of(context);
    return switch (TbIcons.kindForTelemetryKey(metricKey)) {
      TbIconKind.temperature => (
        bg: status.warningContainer,
        fg: status.onWarningContainer,
        accent: status.warning,
      ),
      TbIconKind.humidity || TbIconKind.flowRate => (
        bg: scheme.tertiaryContainer,
        fg: scheme.onTertiaryContainer,
        accent: scheme.tertiary,
      ),
      TbIconKind.voltagePower => (
        bg: scheme.primaryContainer,
        fg: scheme.onPrimaryContainer,
        accent: scheme.primary,
      ),
      TbIconKind.signalRssi => (
        bg: scheme.secondaryContainer,
        fg: scheme.onSecondaryContainer,
        accent: scheme.secondary,
      ),
      TbIconKind.battery => (
        bg: status.onlineContainer,
        fg: status.onOnlineContainer,
        accent: status.online,
      ),
      _ => (
        bg: scheme.surfaceContainerHigh,
        fg: scheme.onSurface,
        accent: scheme.primary,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tone = toneFor(context, metricKey);
    final display = formatTelemetryValue(value);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final valueStyle = TbTextStyles.tabular(
      textTheme.titleLarge ?? TbTextStyles.titleMedium,
    ).copyWith(color: tone.fg, fontWeight: FontWeight.w700);

    return GestureDetector(
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        label: '${label ?? metricKey} $value',
        child: Container(
          padding: const EdgeInsets.all(DesignTokens.spacing12),
          decoration: BoxDecoration(
            color: tone.bg,
            borderRadius: DesignTokens.borderRadiusLarge,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tone.fg.withValues(alpha: 0.12),
                  borderRadius: DesignTokens.borderRadiusMedium,
                ),
                alignment: Alignment.center,
                child: TbIcon(
                  TbIcons.kindForTelemetryKey(metricKey),
                  size: DesignTokens.iconSmall,
                  color: tone.fg,
                ),
              ),
              const SizedBox(width: DesignTokens.spacing8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label ?? metricKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(color: tone.fg),
                    ),
                    AnimatedSwitcher(
                      duration: disableAnimations
                          ? Duration.zero
                          : DesignTokens.motionMedium,
                      transitionBuilder: (child, anim) =>
                          FadeTransition(opacity: anim, child: child),
                      child: Text(
                        display.text,
                        key: ValueKey<String>(display.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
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
