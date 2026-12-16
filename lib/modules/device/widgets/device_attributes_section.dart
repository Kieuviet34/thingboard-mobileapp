part of '../device_details_page.dart';

// ---------------------------------------------------------------------------
// 2) ATTRIBUTES SECTION
// ---------------------------------------------------------------------------
class _AttributesSection extends ConsumerWidget {
  const _AttributesSection({
    required this.entityId,
    required this.scope,
    required this.onScopeChanged,
  });

  final EntityId entityId;
  final TbAttributeScope scope;
  final ValueChanged<TbAttributeScope> onScopeChanged;

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    TbAttributeEntry? existing,
  }) async {
    final l10n = context.l10n;
    final saved = await showModalBottomSheet<({String key, Object value})>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetCtx) =>
          _AttributeEditorSheet(scope: scope, existing: existing),
    );

    if (saved == null || !context.mounted) return;
    try {
      await ref
          .read(entityAttributesProvider((id: entityId, scope: scope)).notifier)
          .saveAttributes(<String, dynamic>{saved.key: saved.value});
      if (!context.mounted) return;
      _showDeviceSnackBar(
        context,
        l10n.tr('Đã lưu ${saved.key}', 'Saved ${saved.key}'),
      );
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    }
  }

  Future<void> _deleteAttribute(
    BuildContext context,
    WidgetRef ref,
    String key,
  ) async {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.tr('Xóa thuộc tính?', 'Delete attribute?')),
        content: Text(
          l10n.tr('Xóa thuộc tính "$key"?', 'Delete attribute "$key"?'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirm-delete-attribute-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(entityAttributesProvider((id: entityId, scope: scope)).notifier)
          .deleteAttributes([key]);
      if (!context.mounted) return;
      _showDeviceSnackBar(context, l10n.tr('Đã xóa $key', 'Deleted $key'));
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is TbFailure ? e.message : e.toString();
      _showDeviceSnackBar(context, msg);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final labels = ref.watch(keyLabelsProvider).valueOrNull ?? const {};
    final provider = entityAttributesProvider((id: entityId, scope: scope));
    final attrsAsync = ref.watch(provider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Future<void> refreshAttributes() async {
      ref.invalidate(provider);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DesignTokens.spacing16,
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: DesignTokens.spacing8,
                    children: [
                      for (final s in TbAttributeScope.values)
                        ChoiceChip(
                          key: Key('attr-scope-${s.wireValue}'),
                          label: Text(_localizedScopeLabel(s, l10n)),
                          selected: scope == s,
                          onSelected: (_) => onScopeChanged(s),
                        ),
                    ],
                  ),
                ),
              ),
              if (scope.isWritableViaRest) ...[
                const SizedBox(width: DesignTokens.spacing8),
                FilledButton.tonalIcon(
                  key: const Key('attr-add-button'),
                  style: FilledButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size(DesignTokens.minTouchTarget, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignTokens.spacing12,
                    ),
                  ),
                  onPressed: () => _openEditor(context, ref),
                  icon: const Icon(Icons.add, size: DesignTokens.iconSmall),
                  label: Text(l10n.tr('Thêm', 'Add')),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing4),
        Expanded(
          child: attrsAsync.when(
            loading: () => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                0,
                DesignTokens.spacing16,
                DesignTokens.bottomScrollPadding(context),
              ),
              child: const TbShimmerList(itemCount: 3),
            ),
            error: (err, _) => _BottomSafeStatePane(
              onRefresh: refreshAttributes,
              child: TbEmptyState(
                icon: TbIconKind.severityCritical,
                title: l10n.tr(
                  'Không tải được thuộc tính',
                  'Attributes unavailable',
                ),
                subtitle: err is TbFailure ? err.message : err.toString(),
                isError: true,
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(provider),
              ),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                final scopeText = _localizedScopeLabel(
                  scope,
                  l10n,
                ).toLowerCase();
                return _BottomSafeStatePane(
                  onRefresh: refreshAttributes,
                  child: TbEmptyState(
                    icon: TbIconKind.attributesTag,
                    title: l10n.tr(
                      'Chưa có thuộc tính $scopeText',
                      'No ${scope.label.toLowerCase()} attributes',
                    ),
                    actionLabel: scope.isWritableViaRest
                        ? l10n.tr('Thêm thuộc tính', 'Add attribute')
                        : null,
                    onAction: scope.isWritableViaRest
                        ? () => _openEditor(context, ref)
                        : null,
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: refreshAttributes,
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.spacing16,
                    0,
                    DesignTokens.spacing16,
                    DesignTokens.bottomScrollPadding(context),
                  ),
                  itemCount: entries.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: DesignTokens.spacing8),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return Container(
                      padding: EdgeInsets.fromLTRB(
                        DesignTokens.spacing16,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing12,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing16,
                        scope.isWritableViaRest
                            ? DesignTokens.spacing4
                            : DesignTokens.spacing12,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: DesignTokens.borderRadiusMedium,
                        border: Border.all(color: scheme.outlineVariant),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: DesignTokens.spacing2,
                              children: [
                                Text(
                                  keyLabelFor(labels, entry.key),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  entry.displayValue,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TbTextStyles.tabular(
                                    textTheme.bodyMedium ??
                                        TbTextStyles.bodyMedium,
                                  ).copyWith(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          if (scope.isWritableViaRest) ...[
                            IconButton(
                              key: Key('attr-edit-${entry.key}'),
                              tooltip: l10n.tr(
                                'Sửa ${entry.key}',
                                'Edit ${entry.key}',
                              ),
                              constraints: const BoxConstraints(
                                minWidth: DesignTokens.minTouchTarget,
                                minHeight: DesignTokens.minTouchTarget,
                              ),
                              padding: DesignTokens.paddingZero,
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () =>
                                  _openEditor(context, ref, existing: entry),
                            ),
                            IconButton(
                              key: Key('attr-delete-${entry.key}'),
                              tooltip: l10n.tr(
                                'Xóa ${entry.key}',
                                'Delete ${entry.key}',
                              ),
                              constraints: const BoxConstraints(
                                minWidth: DesignTokens.minTouchTarget,
                                minHeight: DesignTokens.minTouchTarget,
                              ),
                              padding: DesignTokens.paddingZero,
                              icon: Icon(
                                Icons.delete_outline,
                                color: scheme.error,
                              ),
                              onPressed: () =>
                                  _deleteAttribute(context, ref, entry.key),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AttributeEditorSheet extends StatefulWidget {
  const _AttributeEditorSheet({required this.scope, this.existing});

  final TbAttributeScope scope;
  final TbAttributeEntry? existing;

  @override
  State<_AttributeEditorSheet> createState() => _AttributeEditorSheetState();
}

class _AttributeEditorSheetState extends State<_AttributeEditorSheet> {
  late final TextEditingController _keyController;
  late final TextEditingController _valueController;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: widget.existing?.key ?? '');
    _valueController = TextEditingController(
      text: widget.existing?.displayValue ?? '',
    );
  }

  @override
  void dispose() {
    _keyController.dispose();
    _valueController.dispose();
    super.dispose();
  }

  Object _parseAttrValue(String raw) {
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    final asNum = num.tryParse(raw);
    if (asNum != null) return asNum;
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final scopeText = _localizedScopeLabel(widget.scope, l10n);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        DesignTokens.spacing16,
        viewInsetsBottom + safeBottom + DesignTokens.spacing16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Text(
            widget.existing == null
                ? l10n.tr(
                    'Thêm thuộc tính $scopeText',
                    'Add ${widget.scope.label} attribute',
                  )
                : l10n.tr(
                    'Sửa ${widget.existing!.key}',
                    'Edit ${widget.existing!.key}',
                  ),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          TextField(
            key: const Key('attr-key-input'),
            controller: _keyController,
            readOnly: widget.existing != null,
            decoration: InputDecoration(labelText: l10n.tr('Khóa', 'Key')),
          ),
          TextField(
            key: const Key('attr-value-input'),
            controller: _valueController,
            decoration: InputDecoration(labelText: l10n.tr('Giá trị', 'Value')),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: DesignTokens.spacing8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const Key('attr-save-button'),
                onPressed: () {
                  final k = _keyController.text.trim();
                  final raw = _valueController.text.trim();
                  if (k.isEmpty) return;
                  final Object parsed = _parseAttrValue(raw);
                  Navigator.of(context).pop((key: k, value: parsed));
                },
                child: Text(l10n.save),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
