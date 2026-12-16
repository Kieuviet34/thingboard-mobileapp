import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/ota_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';

/// Material 3 `SmartFlood` (`doc_v1.md`) configuration form (`SHARED_SCOPE`)
/// paired with live `CLIENT_SCOPE` (`active_*`) comparison and `reboot_req_id` reboot trigger.
class DeviceConfigSection extends ConsumerStatefulWidget {
  const DeviceConfigSection({
    super.key,
    required this.deviceId,
    required this.device,
    required this.onShowFeedback,
    required this.onEditDeviceInfo,
  });

  final String deviceId;
  final TbDeviceInfo? device;
  final void Function(String message) onShowFeedback;
  final Future<void> Function() onEditDeviceInfo;

  @override
  ConsumerState<DeviceConfigSection> createState() =>
      _DeviceConfigSectionState();
}

class _DeviceConfigSectionState extends ConsumerState<DeviceConfigSection> {
  final Map<String, TextEditingController> _controllers = {};
  Map<String, String> _baselineValues = const {};
  Map<String, String> _fieldErrors = const {};
  List<String> _orderingErrors = const [];
  bool _isDirty = false;
  bool _isSaving = false;
  bool _isRebooting = false;
  String? _hydratedSignature;
  String? _pendingHydrationSignature;

  EntityId get _entityId =>
      EntityId(entityType: EntityType.device, id: widget.deviceId);

  @override
  void initState() {
    super.initState();
    for (final spec in SmartFloodConfig.fields) {
      _controllers[spec.key] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _attributesSignature(
    List<TbAttributeEntry> shared,
    List<TbAttributeEntry> client,
  ) => [
    for (final a in shared) '${a.key}=${a.value}',
    '|',
    for (final a in client) '${a.key}=${a.value}',
  ].join(';');

  void _scheduleHydrationIfClean(
    List<TbAttributeEntry> shared,
    List<TbAttributeEntry> client,
  ) {
    final sig = _attributesSignature(shared, client);
    if (_hydratedSignature == sig || _pendingHydrationSignature == sig) return;
    if (_isDirty && _hydratedSignature != null) return;

    _pendingHydrationSignature = sig;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingHydrationSignature != sig) return;
      _pendingHydrationSignature = null;
      if (_hydratedSignature == sig) return;
      if (_isDirty && _hydratedSignature != null) return;

      final nextValues = SmartFloodConfig.initialFormValues(
        sharedAttributes: shared,
        clientAttributes: client,
      );
      for (final spec in SmartFloodConfig.fields) {
        final text = nextValues[spec.key] ?? '';
        final ctrl = _controllers[spec.key]!;
        if (ctrl.text != text) {
          ctrl.text = text;
        }
      }
      setState(() {
        _hydratedSignature = sig;
        _baselineValues = Map<String, String>.unmodifiable(nextValues);
        _isDirty = false;
        _fieldErrors = const {};
        _orderingErrors = const [];
      });
    });
  }

  Map<String, String> _collectFormValues() => {
    for (final spec in SmartFloodConfig.fields)
      spec.key: _controllers[spec.key]?.text ?? '',
  };

  void _onFieldEdited(String key, {required bool isVi}) {
    final current = _collectFormValues();
    final validation = SmartFloodConfig.validate(current, isVi: isVi);
    final dirty = SmartFloodConfig.fields.any(
      (f) =>
          (current[f.key] ?? '').trim() !=
          (_baselineValues[f.key] ?? '').trim(),
    );
    setState(() {
      _isDirty = dirty;
      _fieldErrors = validation.fieldErrors;
      _orderingErrors = validation.orderingErrors;
    });
  }

  void _resetToBaseline() {
    for (final spec in SmartFloodConfig.fields) {
      _controllers[spec.key]!.text = _baselineValues[spec.key] ?? '';
    }
    setState(() {
      _isDirty = false;
      _fieldErrors = const {};
      _orderingErrors = const [];
    });
  }

  Future<void> _saveConfiguration({
    required int? currentCfgVer,
    required List<TbAttributeEntry> sharedAttributes,
    required TbStrings l10n,
  }) async {
    final values = _collectFormValues();
    final validation = SmartFloodConfig.validate(values, isVi: l10n.isVi);
    if (!validation.isValid) {
      setState(() {
        _fieldErrors = validation.fieldErrors;
        _orderingErrors = validation.orderingErrors;
      });
      widget.onShowFeedback(
        l10n.tr(
          'Vui lòng kiểm tra lại giá trị và ràng buộc thứ tự.',
          'Please fix invalid values or ordering constraints.',
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final payload = SmartFloodConfig.buildSavePayload(
        values: values,
        currentCfgVer: currentCfgVer,
      );
      final clearedKeys = SmartFloodConfig.clearedOptionalKeys(
        values: values,
        sharedAttributes: sharedAttributes,
      );
      final nextVer = payload[SmartFloodConfig.cfgVerKey];
      final attrsNotifier = ref.read(
        entityAttributesProvider((
          id: _entityId,
          scope: TbAttributeScope.sharedScope,
        )).notifier,
      );
      await attrsNotifier.saveAttributes(payload);
      if (clearedKeys.isNotEmpty) {
        await attrsNotifier.deleteAttributes(clearedKeys);
      }
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isDirty = false;
        _hydratedSignature = null;
        _pendingHydrationSignature = null;
        _fieldErrors = const {};
        _orderingErrors = const [];
      });
      widget.onShowFeedback(
        l10n.tr(
          'Đã lưu cấu hình (cfg_ver = $nextVer)',
          'Configuration saved (cfg_ver = $nextVer)',
        ),
      );
    } on TbFailure catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      widget.onShowFeedback(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      widget.onShowFeedback(
        l10n.tr(
          'Không thể lưu cấu hình thiết bị',
          'Could not save device configuration',
        ),
      );
    }
  }

  Future<void> _confirmAndReboot({
    required int? currentRebootReqId,
    required TbStrings l10n,
  }) async {
    final nextId = (currentRebootReqId ?? 0) + 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.rebootDevice),
        content: Text(
          l10n.tr(
            'Tăng reboot_req_id lên $nextId để yêu cầu thiết bị khởi động lại ở lần kết nối tiếp theo?',
            'Increment reboot_req_id to $nextId to reboot the device on next check-in?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('smartflood-confirm-reboot-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isRebooting = true);
    try {
      final payload = SmartFloodConfig.buildRebootPayload(
        currentRebootReqId: currentRebootReqId,
      );
      await ref
          .read(
            entityAttributesProvider((
              id: _entityId,
              scope: TbAttributeScope.sharedScope,
            )).notifier,
          )
          .saveAttributes(payload);
      if (!mounted) return;
      setState(() => _isRebooting = false);
      widget.onShowFeedback(
        l10n.tr(
          'Đã gửi yêu cầu khởi động lại (reboot_req_id = $nextId)',
          'Reboot requested (reboot_req_id = $nextId)',
        ),
      );
    } on TbFailure catch (e) {
      if (!mounted) return;
      setState(() => _isRebooting = false);
      widget.onShowFeedback(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isRebooting = false);
      widget.onShowFeedback(
        l10n.tr(
          'Không thể gửi lệnh khởi động lại',
          'Could not trigger device reboot',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sharedAsync = ref.watch(
      entityAttributesProvider((
        id: _entityId,
        scope: TbAttributeScope.sharedScope,
      )),
    );
    final clientAsync = ref.watch(
      entityAttributesProvider((
        id: _entityId,
        scope: TbAttributeScope.clientScope,
      )),
    );

    return sharedAsync.when(
      loading: () => Padding(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          0,
          DesignTokens.spacing16,
          DesignTokens.bottomScrollPadding(context),
        ),
        child: const TbShimmerList(itemCount: 4),
      ),
      error: (err, _) {
        final failure = err is TbFailure ? err : null;
        final is403 = failure?.type == TbFailureType.permissionDenied;
        return Center(
          child: TbEmptyState(
            icon: TbIconKind.attributesTag,
            title: is403
                ? l10n.accessRestricted
                : l10n.tr(
                    'Không tải được cấu hình',
                    'Failed to load configuration',
                  ),
            subtitle: failure?.message ?? err.toString(),
            isError: true,
            actionLabel: is403 ? null : l10n.retry,
            onAction: is403
                ? null
                : () => ref.invalidate(
                    entityAttributesProvider((
                      id: _entityId,
                      scope: TbAttributeScope.sharedScope,
                    )),
                  ),
          ),
        );
      },
      data: (sharedAttrs) {
        final clientAttrs = clientAsync.valueOrNull ?? const [];
        _scheduleHydrationIfClean(sharedAttrs, clientAttrs);

        final cfgVer = SmartFloodConfig.readIntAttribute(
          sharedAttrs,
          SmartFloodConfig.cfgVerKey,
        );
        final activeCfgVer = SmartFloodConfig.readIntAttribute(
          clientAttrs,
          SmartFloodConfig.activeCfgVerKey,
        );
        final rebootReqId = SmartFloodConfig.readIntAttribute(
          sharedAttrs,
          SmartFloodConfig.rebootReqIdKey,
        );

        final cs = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final statusColors = TbStatusColors.of(context);
        final bottomInset = DesignTokens.bottomScrollPadding(context);

        final isSynced =
            cfgVer != null && activeCfgVer != null && cfgVer == activeCfgVer;
        final syncColor = cfgVer == null
            ? cs.onSurfaceVariant
            : (isSynced ? statusColors.online : statusColors.warning);
        final syncBg = cfgVer == null
            ? cs.surfaceContainerHighest
            : (isSynced
                  ? statusColors.onlineContainer
                  : statusColors.warningContainer);
        final syncFg = cfgVer == null
            ? cs.onSurfaceVariant
            : (isSynced
                  ? statusColors.onOnlineContainer
                  : statusColors.onWarningContainer);
        final syncIcon = cfgVer == null
            ? Icons.info_outline_rounded
            : (isSynced ? Icons.check_circle_rounded : Icons.sync_rounded);
        final syncLabel = cfgVer == null
            ? l10n.tr('Mặc định mẫu', 'Sample defaults')
            : (isSynced
                  ? l10n.tr('Đã đồng bộ', 'Synced')
                  : l10n.tr('Chờ đồng bộ', 'Pending sync'));

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(
              entityAttributesProvider((
                id: _entityId,
                scope: TbAttributeScope.sharedScope,
              )),
            );
            ref.invalidate(
              entityAttributesProvider((
                id: _entityId,
                scope: TbAttributeScope.clientScope,
              )),
            );
          },
          child: ListView(
            key: const Key('smartflood-config-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              DesignTokens.spacing16,
              0,
              DesignTokens.spacing16,
              bottomInset,
            ),
            children: [
              // 1. Sync & Quick Actions Header Card
              TbSectionCard(
                title: l10n.tr('Cấu hình SmartFlood', 'SmartFlood Config'),
                trailing: Container(
                  key: const Key('smartflood-sync-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignTokens.spacing8,
                    vertical: DesignTokens.spacing4,
                  ),
                  decoration: BoxDecoration(
                    color: syncBg,
                    borderRadius: DesignTokens.borderRadiusRound,
                    border: Border.all(
                      color: syncColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(syncIcon, size: 14, color: syncFg),
                      const SizedBox(width: DesignTokens.spacing4),
                      Text(
                        syncLabel,
                        style: textTheme.labelSmall?.copyWith(
                          color: syncFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: DesignTokens.spacing8,
                      runSpacing: DesignTokens.spacing8,
                      children: [
                        _VersionPill(
                          label: 'cfg_ver',
                          value: cfgVer?.toString() ?? '—',
                        ),
                        _VersionPill(
                          label: 'active_cfg_ver',
                          value: activeCfgVer?.toString() ?? '—',
                        ),
                        _VersionPill(
                          label: 'reboot_req_id',
                          value: rebootReqId?.toString() ?? '0',
                        ),
                        if (widget.device != null)
                          _VersionPill(
                            label: l10n.tr('Hồ sơ', 'Profile'),
                            value: widget.device!.deviceProfileName.isEmpty
                                ? SmartFloodConfig.profileName
                                : widget.device!.deviceProfileName,
                          ),
                      ],
                    ),
                    const SizedBox(height: DesignTokens.spacing12),
                    Wrap(
                      spacing: DesignTokens.spacing8,
                      runSpacing: DesignTokens.spacing8,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('smartflood-reboot-btn'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(
                              DesignTokens.minTouchTarget,
                              DesignTokens.minTouchTarget,
                            ),
                          ),
                          onPressed: _isRebooting
                              ? null
                              : () => _confirmAndReboot(
                                  currentRebootReqId: rebootReqId,
                                  l10n: l10n,
                                ),
                          icon: _isRebooting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.restart_alt_rounded, size: 18),
                          label: Text(l10n.rebootDevice),
                        ),
                        FilledButton.tonalIcon(
                          key: const Key('smartflood-edit-device-btn'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(
                              DesignTokens.minTouchTarget,
                              DesignTokens.minTouchTarget,
                            ),
                          ),
                          onPressed: widget.device == null
                              ? null
                              : widget.onEditDeviceInfo,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(l10n.editDeviceInfo),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (_orderingErrors.isNotEmpty) ...[
                const SizedBox(height: DesignTokens.spacing12),
                Container(
                  key: const Key('smartflood-ordering-error-banner'),
                  padding: const EdgeInsets.all(DesignTokens.spacing12),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: DesignTokens.borderRadiusMedium,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: cs.onErrorContainer,
                        size: 20,
                      ),
                      const SizedBox(width: DesignTokens.spacing8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final err in _orderingErrors)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: DesignTokens.spacing4,
                                ),
                                child: Text(
                                  err,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: cs.onErrorContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 2. Grouped Parameter Cards
              for (final group in SmartFloodFieldGroup.values) ...[
                const SizedBox(height: DesignTokens.spacing12),
                _buildGroupCard(
                  context,
                  group: group,
                  clientAttrs: clientAttrs,
                  l10n: l10n,
                ),
              ],

              // 3. Save / Reset Action Row
              const SizedBox(height: DesignTokens.spacing16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: DesignTokens.spacing12,
                runSpacing: DesignTokens.spacing8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('smartflood-reset-config-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        DesignTokens.minTouchTarget,
                        DesignTokens.minTouchTarget,
                      ),
                    ),
                    onPressed: (!_isDirty || _isSaving)
                        ? null
                        : _resetToBaseline,
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: Text(l10n.reset),
                  ),
                  FilledButton.icon(
                    key: const Key('smartflood-save-config-btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(
                        DesignTokens.minTouchTarget,
                        DesignTokens.minTouchTarget,
                      ),
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => _saveConfiguration(
                            currentCfgVer: cfgVer,
                            sharedAttributes: sharedAttrs,
                            l10n: l10n,
                          ),
                    icon: _isSaving
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: cs.onPrimary,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      l10n.tr(
                        'Lưu & tăng cfg_ver (+1)',
                        'Save & bump cfg_ver (+1)',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGroupCard(
    BuildContext context, {
    required SmartFloodFieldGroup group,
    required List<TbAttributeEntry> clientAttrs,
    required TbStrings l10n,
  }) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final groupFields = SmartFloodConfig.fields
        .where((f) => f.group == group)
        .toList(growable: false);
    final ruleHint = SmartFloodConfig.groupConstraintHint(
      group,
      isVi: l10n.isVi,
    );

    return TbSectionCard(
      title: SmartFloodConfig.groupTitle(group, isVi: l10n.isVi),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ruleHint != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: DesignTokens.spacing8,
                vertical: DesignTokens.spacing4,
              ),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.55),
                borderRadius: DesignTokens.borderRadiusSmall,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.trending_up_rounded,
                    size: 16,
                    color: cs.onSecondaryContainer,
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Expanded(
                    child: Text(
                      ruleHint,
                      style: textTheme.labelSmall?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DesignTokens.spacing12),
          ],
          for (var i = 0; i < groupFields.length; i++) ...[
            if (i > 0) const SizedBox(height: DesignTokens.spacing12),
            _buildFieldInput(
              context,
              spec: groupFields[i],
              clientAttrs: clientAttrs,
              l10n: l10n,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFieldInput(
    BuildContext context, {
    required SmartFloodFieldSpec spec,
    required List<TbAttributeEntry> clientAttrs,
    required TbStrings l10n,
  }) {
    final activeVal = SmartFloodConfig.activeValueFor(spec, clientAttrs);
    final activeSuffix = activeVal != null
        ? ' • ${l10n.tr('Đang chạy', 'Active')}: $activeVal${spec.unit.isEmpty ? '' : ' ${spec.unit}'}'
        : '';
    final helper =
        '${spec.key}${spec.rangeHint.isEmpty ? '' : ' (${spec.rangeHint})'}$activeSuffix';
    final baseStyle =
        Theme.of(context).textTheme.bodyLarge ?? TbTextStyles.bodyLarge;

    return TextField(
      key: Key('smartflood-field-${spec.key}'),
      controller: _controllers[spec.key],
      keyboardType: spec.isNumeric
          ? TextInputType.numberWithOptions(decimal: !spec.isInteger)
          : TextInputType.text,
      style: spec.isNumeric ? TbTextStyles.tabular(baseStyle) : baseStyle,
      onChanged: (_) => _onFieldEdited(spec.key, isVi: l10n.isVi),
      decoration: InputDecoration(
        labelText: spec.label(isVi: l10n.isVi),
        helperText: helper,
        helperMaxLines: 2,
        errorText: _fieldErrors[spec.key],
        errorMaxLines: 2,
        suffixText: spec.unit.isEmpty ? null : spec.unit,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignTokens.spacing8,
        vertical: DesignTokens.spacing4,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: DesignTokens.borderRadiusSmall,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          Text(
            value,
            style: TbTextStyles.tabular(
              textTheme.labelMedium ?? TbTextStyles.labelMedium,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Shows an M3 modal bottom sheet to edit Device Info (`doc_v1.md` §4):
/// `Name`, `Device profile` (`SmartFlood`), `Label`, and `Assigned firmware`.
Future<bool?> showEditDeviceDetailsSheet({
  required BuildContext context,
  required TbDeviceInfo device,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _EditDeviceDetailsSheet(device: device),
  );
}

class _EditDeviceDetailsSheet extends ConsumerStatefulWidget {
  const _EditDeviceDetailsSheet({required this.device});

  final TbDeviceInfo device;

  @override
  ConsumerState<_EditDeviceDetailsSheet> createState() =>
      _EditDeviceDetailsSheetState();
}

class _EditDeviceDetailsSheetState
    extends ConsumerState<_EditDeviceDetailsSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _labelController;
  late String _selectedProfileName;
  String? _selectedProfileId;
  String? _selectedFirmwareId;
  String? _nameError;
  String? _submitError;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.device.name);
    _labelController = TextEditingController(text: widget.device.label);
    final initialProfile = widget.device.deviceProfileName.trim();
    _selectedProfileName = initialProfile.isEmpty
        ? SmartFloodConfig.profileName
        : initialProfile;
    _selectedProfileId = widget.device.deviceProfileId;
    _selectedFirmwareId =
        (widget.device.firmwareId != null &&
            widget.device.firmwareId!.isNotEmpty)
        ? widget.device.firmwareId
        : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _submit(TbStrings l10n, {String? resolvedProfileId}) async {
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _nameError = l10n.tr(
          'Tên thiết bị không được để trống',
          'Device name is required',
        );
      });
      return;
    }

    setState(() {
      _nameError = null;
      _submitError = null;
      _isSubmitting = true;
    });

    try {
      await ref
          .read(deviceRepositoryProvider)
          .updateDeviceDetails(
            widget.device.id,
            name: trimmedName,
            label: _labelController.text.trim(),
            deviceProfileId: _selectedProfileId ?? resolvedProfileId,
            deviceProfileName: _selectedProfileName,
            firmwareId: _selectedFirmwareId,
            updateFirmware: true,
          );
      ref.invalidate(deviceDetailsProvider(widget.device.id));
      ref.invalidate(devicesListProvider);
      ref.invalidate(deviceProfilesListProvider);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on TbFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = l10n.tr(
          'Không thể cập nhật thông tin thiết bị',
          'Could not update device details',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final profilesAsync = ref.watch(deviceProfilesListProvider);
    final otaAsync = ref.watch(
      otaPackagesListProvider(
        const TbOtaPackageQuery(type: OtaPackageType.firmware),
      ),
    );

    final profileOptions = <({String? id, String name})>[];
    final seenNames = <String>{};

    void addProfileOption(String? id, String name) {
      final clean = name.trim();
      if (clean.isEmpty || seenNames.contains(clean)) return;
      seenNames.add(clean);
      profileOptions.add((id: id, name: clean));
    }

    addProfileOption(
      _selectedProfileName == SmartFloodConfig.profileName
          ? _selectedProfileId
          : null,
      SmartFloodConfig.profileName,
    );
    addProfileOption(widget.device.deviceProfileId, _selectedProfileName);
    for (final p in profilesAsync.valueOrNull?.items ?? const []) {
      if (seenNames.contains(p.name)) {
        final idx = profileOptions.indexWhere((o) => o.name == p.name);
        if (idx >= 0 && profileOptions[idx].id == null) {
          profileOptions[idx] = (id: p.id, name: p.name);
        }
      } else {
        addProfileOption(p.id, p.name);
      }
    }

    final effectiveProfileId =
        _selectedProfileId ??
        profileOptions
            .where((o) => o.name == _selectedProfileName)
            .firstOrNull
            ?.id;

    final allFirmware =
        otaAsync.valueOrNull?.items ?? const <TbOtaPackageInfo>[];
    final compatibleFirmware = allFirmware
        .where(
          (pkg) =>
              pkg.type == OtaPackageType.firmware &&
              (effectiveProfileId == null ||
                  effectiveProfileId.isEmpty ||
                  pkg.deviceProfileId == null ||
                  pkg.deviceProfileId!.isEmpty ||
                  pkg.deviceProfileId == effectiveProfileId ||
                  pkg.id == _selectedFirmwareId),
        )
        .toList(growable: false);

    final hasSelectedFw =
        _selectedFirmwareId == null ||
        compatibleFirmware.any((p) => p.id == _selectedFirmwareId);
    final effectiveFwValue = hasSelectedFw ? _selectedFirmwareId : null;

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing20,
          DesignTokens.spacing4,
          DesignTokens.spacing20,
          DesignTokens.spacing20 + keyboardInset,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TbIcon(
                  TbIcons.kindForDeviceType(_selectedProfileName),
                  size: DesignTokens.iconMedium,
                  color: cs.primary,
                ),
                const SizedBox(width: DesignTokens.spacing12),
                Expanded(
                  child: Text(
                    l10n.editDeviceInfo,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DesignTokens.spacing16),
            if (_submitError != null) ...[
              Container(
                padding: const EdgeInsets.all(DesignTokens.spacing12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: DesignTokens.borderRadiusSmall,
                ),
                child: Text(
                  _submitError!,
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: DesignTokens.spacing12),
            ],
            TextField(
              key: const Key('edit-device-name-field'),
              controller: _nameController,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.tr('Tên thiết bị (Name)', 'Device Name'),
                errorText: _nameError,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: DesignTokens.spacing12),
            DropdownButtonFormField<String>(
              key: const Key('edit-device-profile-dropdown'),
              initialValue: _selectedProfileName,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.tr(
                  'Hồ sơ thiết bị (Device profile)',
                  'Device Profile',
                ),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final opt in profileOptions)
                  DropdownMenuItem<String>(
                    value: opt.name,
                    child: Text(opt.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (nextName) {
                if (nextName == null) return;
                final matched = profileOptions.firstWhere(
                  (o) => o.name == nextName,
                  orElse: () => (id: null, name: nextName),
                );
                setState(() {
                  _selectedProfileName = nextName;
                  _selectedProfileId = matched.id;
                });
              },
            ),
            const SizedBox(height: DesignTokens.spacing12),
            TextField(
              key: const Key('edit-device-label-field'),
              controller: _labelController,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: l10n.tr('Nhãn (Label)', 'Label'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: DesignTokens.spacing12),
            KeyedSubtree(
              key: const Key('edit-device-firmware-dropdown'),
              child: DropdownButtonFormField<String?>(
                // Key by effectiveFwValue so async-loaded firmware options update FormFieldState.
                key: ValueKey<String?>(effectiveFwValue),
                initialValue: effectiveFwValue,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.tr(
                    'Firmware gán cho thiết bị (Assigned firmware)',
                    'Assigned Firmware',
                  ),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(l10n.tr('Chưa gán firmware', 'Unassigned')),
                  ),
                  for (final pkg in compatibleFirmware)
                    DropdownMenuItem<String?>(
                      value: pkg.id,
                      child: Text(
                        '${pkg.title} v${pkg.version}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (nextFw) {
                  setState(() {
                    _selectedFirmwareId = nextFw;
                  });
                },
              ),
            ),
            const SizedBox(height: DesignTokens.spacing20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(
                      DesignTokens.minTouchTarget,
                      DesignTokens.minTouchTarget,
                    ),
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: Text(l10n.cancel),
                ),
                const SizedBox(width: DesignTokens.spacing8),
                FilledButton.icon(
                  key: const Key('save-device-details-btn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      DesignTokens.minTouchTarget,
                      DesignTokens.minTouchTarget,
                    ),
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () => _submit(
                          l10n,
                          resolvedProfileId: effectiveProfileId,
                        ),
                  icon: _isSubmitting
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cs.onPrimary,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(l10n.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
