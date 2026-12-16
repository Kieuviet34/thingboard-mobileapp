part of '../device_details_page.dart';

// ---------------------------------------------------------------------------
// 3) FIRMWARE UPDATE SECTION
// ---------------------------------------------------------------------------
class _DeviceFirmwareSection extends ConsumerStatefulWidget {
  const _DeviceFirmwareSection({required this.device, required this.entityId});

  final TbDeviceInfo device;
  final EntityId entityId;

  @override
  ConsumerState<_DeviceFirmwareSection> createState() =>
      _DeviceFirmwareSectionState();
}

class _DeviceFirmwareSectionState
    extends ConsumerState<_DeviceFirmwareSection> {
  static const List<String> _otaTelemetryKeys = <String>[
    'fw_state',
    'fw_progress',
    'current_fw_title',
    'current_fw_version',
    'fw_error',
  ];

  final TextEditingController _filterController = TextEditingController();
  String _filter = '';
  bool _busy = false;

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  TbStatusTone _toneForFwState(String raw) {
    return switch (raw.trim().toUpperCase()) {
      'UPDATED' || 'VERIFIED' => TbStatusTone.online,
      'FAILED' => TbStatusTone.critical,
      'DOWNLOADING' ||
      'DOWNLOADED' ||
      'UPDATING' ||
      'INITIATED' => TbStatusTone.warning,
      _ => TbStatusTone.indeterminate,
    };
  }

  TbIconKind _iconForFwState(String raw) {
    return switch (raw.trim().toUpperCase()) {
      'UPDATED' || 'VERIFIED' => TbIconKind.statusCleared,
      'FAILED' => TbIconKind.severityCritical,
      _ => TbIconKind.navOta,
    };
  }

  Future<void> _confirmAssignFirmware(
    BuildContext context,
    TbOtaPackageInfo pkg,
  ) async {
    final l10n = context.l10n;
    final fallbackFile = l10n.tr('gói OTA', 'OTA package');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Gán firmware?', 'Assign firmware?')),
        content: Text(
          l10n.tr(
            'Gán ${pkg.displayTag} (${pkg.fileName ?? fallbackFile}) cho ${widget.device.name}?',
            'Assign ${pkg.displayTag} (${pkg.fileName ?? fallbackFile}) to ${widget.device.name}?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.tr('Gán', 'Assign')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(deviceRepositoryProvider)
          .updateDeviceFirmware(widget.device.id, firmwareId: pkg.id);
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      await ref.read(deviceDetailsProvider(widget.device.id).future);
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã gán ${pkg.displayTag}', 'Assigned ${pkg.displayTag}'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmClearFirmware(BuildContext context) async {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Bỏ gán firmware?', 'Clear target firmware?')),
        content: Text(
          l10n.tr(
            'Bỏ gán firmware mục tiêu khỏi ${widget.device.name}?',
            'Remove target firmware assignment from ${widget.device.name}?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.tr('Bỏ gán', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(deviceRepositoryProvider)
          .updateDeviceFirmware(widget.device.id, firmwareId: null);
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      await ref.read(deviceDetailsProvider(widget.device.id).future);
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã bỏ gán firmware', 'Firmware cleared'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final assignedId = widget.device.firmwareId?.trim() ?? '';
    final hasAssigned = assignedId.isNotEmpty;
    final profileId = widget.device.deviceProfileId?.trim() ?? '';

    final assignedPkgAsync = hasAssigned
        ? ref.watch(otaPackageInfoProvider(assignedId))
        : null;
    final compatibleKey = (
      deviceProfileId: profileId,
      type: OtaPackageType.firmware,
    );
    final compatibleAsync = ref.watch(
      compatibleOtaPackagesProvider(compatibleKey),
    );

    final latestAsync = ref.watch(
      entityLatestTelemetryProvider(widget.entityId),
    );
    final liveAsync = ref.watch(
      liveEntityTelemetryProvider((
        id: widget.entityId,
        keys: _otaTelemetryKeys,
      )),
    );
    final clientAttrsAsync = ref.watch(
      entityAttributesProvider((
        id: widget.entityId,
        scope: TbAttributeScope.clientScope,
      )),
    );

    final otaSignals = <String, String>{
      ...widget.device.telemetry,
      if (clientAttrsAsync.valueOrNull != null)
        for (final entry in clientAttrsAsync.valueOrNull!)
          entry.key: entry.displayValue,
      if (latestAsync.valueOrNull != null)
        for (final entry in latestAsync.valueOrNull!.entries)
          entry.key: entry.value.displayValue,
      if (liveAsync.valueOrNull != null)
        for (final entry in liveAsync.valueOrNull!.entries)
          entry.key: entry.value.displayValue,
    };

    String? nonEmptySignal(String key) {
      final v = otaSignals[key]?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    final fwState = nonEmptySignal('fw_state');
    final fwProgressRaw = nonEmptySignal('fw_progress');
    final fwProgress = fwProgressRaw != null
        ? double.tryParse(fwProgressRaw)
        : null;
    final currentTitle = nonEmptySignal('current_fw_title');
    final currentVersion = nonEmptySignal('current_fw_version');
    final runningFw = (currentTitle != null && currentVersion != null)
        ? '$currentTitle v$currentVersion'
        : (currentVersion != null ? 'v$currentVersion' : currentTitle);
    final fwError = nonEmptySignal('fw_error');
    final hasLiveOtaStatus =
        fwState != null ||
        fwProgress != null ||
        runningFw != null ||
        fwError != null;

    Future<void> refreshFirmware() async {
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      if (hasAssigned) {
        ref.invalidate(otaPackageInfoProvider(assignedId));
      }
      ref.invalidate(compatibleOtaPackagesProvider(compatibleKey));
      ref.invalidate(entityLatestTelemetryProvider(widget.entityId));
      ref.invalidate(
        entityAttributesProvider((
          id: widget.entityId,
          scope: TbAttributeScope.clientScope,
        )),
      );
    }

    final profileLabel = widget.device.deviceProfileName.isNotEmpty
        ? widget.device.deviceProfileName
        : widget.device.type;

    return RefreshIndicator(
      onRefresh: refreshFirmware,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        children: [
          TbSectionCard(
            title: l10n.tr('Firmware đã gán', 'Assigned Firmware'),
            trailing: hasAssigned
                ? TextButton(
                    key: const Key('clear-device-firmware-button'),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                      minimumSize: const Size(
                        DesignTokens.minTouchTarget,
                        DesignTokens.minTouchTarget,
                      ),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _confirmClearFirmware(context),
                    child: Text(l10n.tr('Bỏ gán', 'Clear')),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: DesignTokens.spacing8,
              children: [
                if (!hasAssigned)
                  Row(
                    children: [
                      TbIcon(
                        TbIconKind.navOta,
                        size: DesignTokens.iconSmall,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      Expanded(
                        child: Text(
                          l10n.tr(
                            'Chưa gán firmware mục tiêu',
                            'No target firmware assigned',
                          ),
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  assignedPkgAsync!.when(
                    loading: () => const TbShimmer(height: 36),
                    error: (_, _) => TbKvRow(
                      label: l10n.tr('Mã gói', 'Package ID'),
                      value: assignedId,
                    ),
                    data: (pkg) => Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: DesignTokens.borderRadiusMedium,
                          ),
                          alignment: Alignment.center,
                          child: TbIcon(
                            TbIconKind.navOta,
                            size: DesignTokens.iconSmall,
                            color: scheme.onPrimaryContainer,
                            filled: true,
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: DesignTokens.spacing2,
                            children: [
                              Text(
                                pkg.displayTag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [
                                  pkg.fileName ??
                                      pkg.url ??
                                      l10n.tr('Tệp OTA', 'OTA binary'),
                                  if (pkg.formattedSize.isNotEmpty)
                                    pkg.formattedSize,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TbTextStyles.tabular(
                                  textTheme.bodySmall ?? TbTextStyles.bodySmall,
                                ).copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hasLiveOtaStatus) ...[
                  const Divider(height: DesignTokens.spacing12),
                  if (fwState != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l10n.tr('Trạng thái', 'State'),
                          style: textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        TbStatusBadge(
                          label: fwState.toUpperCase(),
                          icon: _iconForFwState(fwState),
                          tone: _toneForFwState(fwState),
                          compact: true,
                        ),
                      ],
                    ),
                  if (fwProgress != null)
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: DesignTokens.borderRadiusRound,
                            child: LinearProgressIndicator(
                              value: (fwProgress.clamp(0.0, 100.0)) / 100.0,
                              minHeight: 6,
                            ),
                          ),
                        ),
                        const SizedBox(width: DesignTokens.spacing8),
                        Text(
                          '${fwProgress.round()}%',
                          style: TbTextStyles.tabular(
                            textTheme.labelMedium ?? TbTextStyles.labelMedium,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  if (runningFw != null)
                    TbKvRow(
                      label: l10n.tr('Đang chạy', 'Current'),
                      value: runningFw,
                    ),
                  if (fwError != null)
                    Container(
                      padding: DesignTokens.paddingSmall,
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: DesignTokens.borderRadiusMedium,
                      ),
                      child: Row(
                        children: [
                          TbIcon(
                            TbIconKind.severityCritical,
                            size: DesignTokens.iconSmall,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: DesignTokens.spacing8),
                          Expanded(
                            child: Text(
                              fwError,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
          TbSectionCard(
            title: l10n.tr('Firmware khả dụng', 'Available Firmware'),
            trailing: Flexible(
              child: Text(
                profileLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            child: profileId.isEmpty
                ? Text(
                    l10n.tr(
                      'Chưa liên kết hồ sơ thiết bị',
                      'No device profile linked',
                    ),
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : compatibleAsync.when(
                    loading: () => const TbShimmerList(itemCount: 2),
                    error: (err, _) => TbEmptyState(
                      icon: TbIconKind.severityCritical,
                      title: l10n.tr(
                        'Không tải được danh sách firmware',
                        'Firmware list unavailable',
                      ),
                      subtitle: err is TbFailure ? err.message : err.toString(),
                      isError: true,
                      actionLabel: l10n.retry,
                      onAction: () => ref.invalidate(
                        compatibleOtaPackagesProvider(compatibleKey),
                      ),
                    ),
                    data: (rawPackages) {
                      final uploaded = rawPackages
                          .where((p) => p.isUploaded)
                          .toList(growable: false);
                      if (uploaded.isEmpty) {
                        return Text(
                          l10n.tr(
                            'Chưa có firmware tải lên cho $profileLabel',
                            'No uploaded firmware for $profileLabel',
                          ),
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        );
                      }

                      final q = _filter.trim().toLowerCase();
                      final filtered = q.isEmpty
                          ? uploaded
                          : uploaded
                                .where(
                                  (p) =>
                                      p.title.toLowerCase().contains(q) ||
                                      p.version.toLowerCase().contains(q) ||
                                      p.displayTag.toLowerCase().contains(q) ||
                                      (p.fileName?.toLowerCase().contains(q) ??
                                          false),
                                )
                                .toList(growable: false);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: DesignTokens.spacing8,
                        children: [
                          if (uploaded.length > 4)
                            TextField(
                              key: const Key('device-fw-search-input'),
                              controller: _filterController,
                              onChanged: (v) => setState(() => _filter = v),
                              decoration: InputDecoration(
                                hintText: l10n.tr(
                                  'Lọc phiên bản hoặc tệp…',
                                  'Filter version or file…',
                                ),
                                isDense: true,
                                prefixIcon: const Icon(
                                  Icons.search,
                                  size: DesignTokens.iconSmall,
                                ),
                                suffixIcon: _filter.isNotEmpty
                                    ? IconButton(
                                        tooltip: l10n.tr(
                                          'Xóa lọc',
                                          'Clear filter',
                                        ),
                                        icon: const Icon(
                                          Icons.clear,
                                          size: DesignTokens.iconSmall,
                                        ),
                                        onPressed: () {
                                          _filterController.clear();
                                          setState(() => _filter = '');
                                        },
                                      )
                                    : null,
                              ),
                            ),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: DesignTokens.spacing8,
                              ),
                              child: Text(
                                l10n.tr(
                                  'Không có gói firmware phù hợp',
                                  'No matching firmware packages',
                                ),
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          else
                            for (final pkg in filtered)
                              _AvailableFirmwareRow(
                                pkg: pkg,
                                isAssigned: pkg.id == assignedId,
                                busy: _busy,
                                onSelect: () =>
                                    _confirmAssignFirmware(context, pkg),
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

class _AvailableFirmwareRow extends StatelessWidget {
  const _AvailableFirmwareRow({
    required this.pkg,
    required this.isAssigned,
    required this.busy,
    required this.onSelect,
  });

  final TbOtaPackageInfo pkg;
  final bool isAssigned;
  final bool busy;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fileSummary = [
      pkg.fileName ?? pkg.url ?? l10n.tr('Tệp OTA', 'OTA binary'),
      if (pkg.formattedSize.isNotEmpty) pkg.formattedSize,
    ].join(' · ');

    return Container(
      key: Key('ota-pkg-row-${pkg.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing12,
        vertical: DesignTokens.spacing8,
      ),
      decoration: BoxDecoration(
        color: isAssigned
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerLowest,
        borderRadius: DesignTokens.borderRadiusMedium,
        border: Border.all(
          color: isAssigned ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: DesignTokens.borderRadiusMedium,
            ),
            alignment: Alignment.center,
            child: TbIcon(
              TbIconKind.navOta,
              size: DesignTokens.iconSmall,
              color: scheme.onPrimaryContainer,
              filled: isAssigned,
            ),
          ),
          const SizedBox(width: DesignTokens.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: DesignTokens.spacing2,
              children: [
                Wrap(
                  spacing: DesignTokens.spacing8,
                  runSpacing: DesignTokens.spacing4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      pkg.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignTokens.spacing8,
                        vertical: DesignTokens.spacing2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: DesignTokens.borderRadiusSmall,
                      ),
                      child: Text(
                        'v${pkg.version}',
                        style:
                            TbTextStyles.tabular(
                              textTheme.labelSmall ?? TbTextStyles.labelSmall,
                            ).copyWith(
                              color: scheme.onSecondaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                  ],
                ),
                Text(
                  fileSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TbTextStyles.tabular(
                    textTheme.bodySmall ?? TbTextStyles.bodySmall,
                  ).copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: DesignTokens.spacing8),
          if (isAssigned)
            TbStatusBadge(
              label: l10n.tr('ĐÃ GÁN', 'ASSIGNED'),
              icon: TbIconKind.statusCleared,
              tone: TbStatusTone.online,
              compact: true,
            )
          else
            FilledButton.tonal(
              key: Key('assign-fw-${pkg.id}'),
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                minimumSize: const Size(
                  DesignTokens.minTouchTarget,
                  DesignTokens.minTouchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignTokens.spacing12,
                ),
              ),
              onPressed: busy ? null : onSelect,
              child: Text(l10n.tr('Chọn', 'Select')),
            ),
        ],
      ),
    );
  }
}
