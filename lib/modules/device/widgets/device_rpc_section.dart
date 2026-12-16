part of '../device_details_page.dart';

// ---------------------------------------------------------------------------
// 4) RPC SECTION
// ---------------------------------------------------------------------------
class _RpcSection extends ConsumerStatefulWidget {
  const _RpcSection({required this.deviceId});

  final String deviceId;

  @override
  ConsumerState<_RpcSection> createState() => _RpcSectionState();
}

class _RpcSectionState extends ConsumerState<_RpcSection> {
  final TextEditingController _methodController = TextEditingController(
    text: 'setState',
  );
  final TextEditingController _paramsController = TextEditingController(
    text: '{"enabled": true}',
  );
  bool _twoWay = true;
  bool _persistent = false;
  String? _validationError;

  @override
  void dispose() {
    _methodController.dispose();
    _paramsController.dispose();
    super.dispose();
  }

  Future<void> _sendRpc() async {
    final l10n = context.l10n;
    final method = _methodController.text.trim();
    if (method.isEmpty) {
      setState(
        () => _validationError = l10n.tr(
          'Cần nhập tên phương thức',
          'Method name required',
        ),
      );
      return;
    }

    Map<String, dynamic> params = const {};
    final rawParams = _paramsController.text.trim();
    if (rawParams.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawParams);
        if (decoded is! Map<String, dynamic>) {
          setState(
            () => _validationError = l10n.tr(
              'Tham số phải là đối tượng JSON',
              'Params must be a JSON object',
            ),
          );
          return;
        }
        params = decoded;
      } catch (_) {
        setState(
          () => _validationError = l10n.tr(
            'JSON tham số không hợp lệ',
            'Invalid JSON params',
          ),
        );
        return;
      }
    }

    setState(() => _validationError = null);
    await ref
        .read(rpcControllerProvider(widget.deviceId).notifier)
        .execute(
          request: TbRpcRequest(
            method: method,
            params: params,
            persistent: _persistent,
          ),
          twoWay: _twoWay,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final rpcAsync = ref.watch(rpcControllerProvider(widget.deviceId));
    final persistentAsync = ref.watch(persistentRpcsProvider(widget.deviceId));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        0,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      itemCount: 3,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: DesignTokens.spacing12),
            child: Material(
              color: scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: DesignTokens.borderRadiusLarge,
                side: BorderSide(color: scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: DesignTokens.cardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: DesignTokens.spacing12,
                  children: [
                    SegmentedButton<bool>(
                      key: const Key('rpc-mode-segmented'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(l10n.tr('Hai chiều', 'Two-way')),
                        ),
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(l10n.tr('Một chiều', 'One-way')),
                        ),
                      ],
                      selected: {_twoWay},
                      onSelectionChanged: (sel) =>
                          setState(() => _twoWay = sel.first),
                    ),
                    TextField(
                      key: const Key('rpc-method-input'),
                      controller: _methodController,
                      decoration: InputDecoration(
                        labelText: l10n.tr('Phương thức', 'Method'),
                        isDense: true,
                      ),
                    ),
                    TextField(
                      key: const Key('rpc-params-input'),
                      controller: _paramsController,
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        labelText: l10n.tr('Tham số (JSON)', 'Params (JSON)'),
                        errorText: _validationError,
                        isDense: true,
                      ),
                    ),
                    SwitchListTile(
                      key: const Key('rpc-persistent-switch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l10n.tr('Lưu hàng đợi (Persistent)', 'Persistent'),
                      ),
                      value: _persistent,
                      onChanged: (v) => setState(() => _persistent = v),
                    ),
                    FilledButton.icon(
                      key: const Key('rpc-send-button'),
                      onPressed: rpcAsync.isLoading ? null : _sendRpc,
                      icon: TbIcon(
                        TbIconKind.rpcCommand,
                        size: DesignTokens.iconSmall,
                        color: scheme.onPrimary,
                      ),
                      label: Text(l10n.tr('Gửi RPC', 'Send RPC')),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (index == 1) {
          return rpcAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.only(bottom: DesignTokens.spacing12),
              child: TbShimmerList(itemCount: 1),
            ),
            error: (err, _) => Container(
              key: const Key('rpc-error-banner'),
              margin: const EdgeInsets.only(bottom: DesignTokens.spacing12),
              padding: DesignTokens.paddingSmall,
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: DesignTokens.borderRadiusMedium,
              ),
              child: Text(
                err is TbFailure ? err.message : err.toString(),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            data: (response) {
              if (response == null) return const SizedBox.shrink();
              final pretty = const JsonEncoder.withIndent(
                '  ',
              ).convert(response);
              return Container(
                key: const Key('rpc-response-card'),
                margin: const EdgeInsets.only(bottom: DesignTokens.spacing12),
                padding: DesignTokens.cardPadding,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: DesignTokens.borderRadiusMedium,
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: DesignTokens.spacing4,
                  children: [
                    Text(
                      l10n.tr('Phản hồi', 'Response'),
                      style: textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SelectableText(
                      pretty,
                      style: TbTextStyles.tabular(
                        textTheme.bodySmall ?? TbTextStyles.bodySmall,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: DesignTokens.spacing8,
          children: [
            Text(
              l10n.tr('RPC lưu hàng đợi', 'Persistent RPCs'),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            persistentAsync.when(
              loading: () => const TbShimmerList(itemCount: 2),
              error: (err, _) => TbEmptyState(
                icon: TbIconKind.severityCritical,
                title: l10n.tr('Không tải được hàng đợi', 'Queue unavailable'),
                subtitle: err is TbFailure ? err.message : err.toString(),
                isError: true,
                actionLabel: l10n.retry,
                onAction: () =>
                    ref.invalidate(persistentRpcsProvider(widget.deviceId)),
              ),
              data: (paged) {
                if (paged.items.isEmpty) {
                  return TbEmptyState(
                    icon: TbIconKind.rpcCommand,
                    title: l10n.tr(
                      'Không có RPC chờ xử lý',
                      'No persistent RPCs',
                    ),
                  );
                }
                return Column(
                  spacing: DesignTokens.spacing8,
                  children: [
                    for (final rpc in paged.items)
                      Container(
                        key: Key('persistent-rpc-${rpc.id}'),
                        padding: const EdgeInsets.fromLTRB(
                          DesignTokens.spacing16,
                          DesignTokens.spacing8,
                          DesignTokens.spacing4,
                          DesignTokens.spacing8,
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
                                spacing: DesignTokens.spacing4,
                                children: [
                                  Text(
                                    '${rpc.request['method'] ?? 'RPC'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  TbStatusBadge(
                                    label: rpc.status.wireValue,
                                    icon: TbIconKind.rpcCommand,
                                    tone: rpc.status == RpcStatus.successful
                                        ? TbStatusTone.online
                                        : rpc.status == RpcStatus.failed ||
                                              rpc.status == RpcStatus.timeout
                                        ? TbStatusTone.critical
                                        : TbStatusTone.warning,
                                    compact: true,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: Key('cancel-rpc-${rpc.id}'),
                              tooltip: l10n.tr(
                                'Xóa RPC hàng đợi',
                                'Delete persistent RPC',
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
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (dialogCtx) => AlertDialog(
                                    title: Text(
                                      l10n.tr(
                                        'Xóa RPC hàng đợi?',
                                        'Delete persistent RPC?',
                                      ),
                                    ),
                                    content: Text(
                                      l10n.tr(
                                        'Xóa lệnh RPC "${rpc.request['method'] ?? 'RPC'}" khỏi hàng đợi?',
                                        'Delete queued RPC "${rpc.request['method'] ?? 'RPC'}"?',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(dialogCtx).pop(false),
                                        child: Text(l10n.cancel),
                                      ),
                                      FilledButton(
                                        key: const Key(
                                          'confirm-delete-rpc-btn',
                                        ),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: scheme.error,
                                          foregroundColor: scheme.onError,
                                        ),
                                        onPressed: () =>
                                            Navigator.of(dialogCtx).pop(true),
                                        child: Text(l10n.delete),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true || !mounted) return;
                                await ref
                                    .read(
                                      persistentRpcsProvider(
                                        widget.deviceId,
                                      ).notifier,
                                    )
                                    .deleteRpc(rpc.id);
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}
