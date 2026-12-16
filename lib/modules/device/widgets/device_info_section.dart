part of '../device_details_page.dart';

// ---------------------------------------------------------------------------
// 6) INFO SECTION (Profile, Owner, Credentials w/ 403 safe notice, Relations)
// ---------------------------------------------------------------------------
class _DeviceInfoSection extends ConsumerWidget {
  const _DeviceInfoSection({
    required this.device,
    required this.entityId,
    required this.showCredentials,
    required this.onToggleCredentials,
    required this.showTechnical,
    required this.onToggleTechnical,
    required this.onEditDeviceInfo,
    required this.onDeleteDevice,
  });

  final TbDeviceInfo device;
  final EntityId entityId;
  final bool showCredentials;
  final VoidCallback onToggleCredentials;
  final bool showTechnical;
  final VoidCallback onToggleTechnical;
  final VoidCallback onEditDeviceInfo;
  final VoidCallback onDeleteDevice;

  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm');

  TbIconKind _iconForEntity(EntityType type) => switch (type) {
    EntityType.asset => TbIconKind.assetBuilding,
    EntityType.customer => TbIconKind.customerOrg,
    EntityType.dashboard => TbIconKind.dashboardTile,
    _ => TbIconKind.sensorNode,
  };

  void _navigateToEntity(
    BuildContext context,
    EntityId target, {
    required bool canAccessDebugDashboards,
  }) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    switch (target.entityType) {
      case EntityType.device:
        router.push(AppRoutes.deviceDetailsPath(target.id));
      case EntityType.asset:
        router.push(AppRoutes.assetDetailsPath(target.id));
      case EntityType.customer:
        router.push(AppRoutes.customerDetailsPath(target.id));
      case EntityType.dashboard:
        if (canAccessDebugDashboards) {
          router.push(AppRoutes.dashboardDetailsPath(target.id));
        }
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final canAccessDebugDashboards = ref.watch(
      canAccessAdminDebugDashboardsProvider,
    );
    final region = _resolveDeviceDetailsRegion(ref, device, entityId);
    final outgoingAsync = ref.watch(
      entityRelationsProvider((entity: entityId, outgoing: true)),
    );
    final incomingAsync = ref.watch(
      entityRelationsProvider((entity: entityId, outgoing: false)),
    );
    final credsAsync = showCredentials
        ? ref.watch(deviceCredentialsProvider(device.id))
        : null;

    final createdStr = device.createdTime > 0
        ? _dateFormat.format(
            DateTime.fromMillisecondsSinceEpoch(device.createdTime),
          )
        : '—';

    final combinedRelations = <({TbEntityRelationInfo rel, bool outgoing})>[
      if (outgoingAsync.valueOrNull != null)
        for (final r in outgoingAsync.valueOrNull!) (rel: r, outgoing: true),
      if (incomingAsync.valueOrNull != null)
        for (final r in incomingAsync.valueOrNull!) (rel: r, outgoing: false),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing16,
        0,
        DesignTokens.spacing16,
        DesignTokens.bottomScrollPadding(context),
      ),
      children: [
        TbSectionCard(
          title: l10n.tr('Tổng quan', 'Overview'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('info-edit-device-button'),
                tooltip: l10n.editDeviceInfo,
                constraints: const BoxConstraints(
                  minWidth: DesignTokens.minTouchTarget,
                  minHeight: DesignTokens.minTouchTarget,
                ),
                padding: DesignTokens.paddingZero,
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: onEditDeviceInfo,
              ),
              TbStatusBadge.online(
                device.active,
                key: const Key('info-status-badge'),
                compact: true,
              ),
            ],
          ),
          child: Column(
            children: [
              TbKvRow(
                label: l10n.tr('Tên thiết bị', 'Name'),
                value: device.name,
                valueKey: const Key('info-name-value'),
              ),
              TbKvRow(
                label: l10n.tr('Hồ sơ', 'Profile'),
                value: device.deviceProfileName,
                valueKey: const Key('info-profile-value'),
              ),
              TbKvRow(
                label: l10n.tr('Nhãn', 'Label'),
                value: device.label,
                valueKey: const Key('info-label-value'),
              ),
              TbKvRow(
                label: l10n.tr('Vùng / Khu vực', 'Region'),
                value: region.groupLabel(isVi: l10n.isVi),
                valueKey: const Key('info-region-value'),
              ),
              if (device.additionalInfo['gateway'] case true || 'true')
                TbKvRow(
                  label: 'Gateway',
                  value: l10n.tr('Có', 'Yes'),
                  valueKey: const Key('info-gateway-value'),
                ),
              TbKvRow(
                label: l10n.tr('Chủ sở hữu', 'Owner'),
                value: device.ownerName,
                valueKey: const Key('info-owner-value'),
              ),
              TbKvRow(
                label: l10n.tr('Ngày tạo', 'Created'),
                value: createdStr,
                valueKey: const Key('info-created-value'),
              ),
            ],
          ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        TbSectionCard(
          title: l10n.tr('Kỹ thuật', 'Technical'),
          trailing: TextButton(
            key: const Key('info-technical-toggle'),
            onPressed: onToggleTechnical,
            child: Text(
              showTechnical ? l10n.tr('Ẩn', 'Hide') : l10n.tr('Hiện', 'Show'),
            ),
          ),
          child: showTechnical
              ? Column(
                  children: [
                    TbKvRow(
                      label: l10n.tr('Mã thiết bị', 'Device ID'),
                      value: device.id,
                      valueKey: const Key('info-id-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Mã khách hàng', 'Customer ID'),
                      value: device.customerId ?? '—',
                      valueKey: const Key('info-customer-id-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Mã thuê bao', 'Tenant ID'),
                      value: device.tenantId ?? '—',
                      valueKey: const Key('info-tenant-id-value'),
                    ),
                    TbKvRow(
                      label: 'Firmware',
                      value: device.firmwareId ?? '—',
                      valueKey: const Key('info-firmware-value'),
                    ),
                    TbKvRow(
                      label: l10n.tr('Phần mềm', 'Software'),
                      value: device.softwareId ?? '—',
                      valueKey: const Key('info-software-value'),
                    ),
                  ],
                )
              : Text(
                  l10n.tr(
                    'Mã thiết bị, khách hàng, firmware và phần mềm',
                    'Device ID, customer, firmware and software',
                  ),
                  style: textTheme.bodySmall,
                ),
        ),
        TbSectionCard(
          title: l10n.tr('Thông tin xác thực', 'Credentials'),
          trailing: TextButton(
            key: const Key('toggle-credentials-button'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                DesignTokens.minTouchTarget,
                DesignTokens.minTouchTarget,
              ),
            ),
            onPressed: onToggleCredentials,
            child: Text(
              showCredentials ? l10n.tr('Ẩn', 'Hide') : l10n.tr('Hiện', 'Show'),
            ),
          ),
          child: credsAsync == null
              ? const SizedBox.shrink()
              : credsAsync.when(
                  loading: () => const TbShimmer(height: 24),
                  error: (err, _) =>
                      _credentialsError(l10n, scheme, textTheme, err),
                  data: (creds) =>
                      _credentialsRow(context, l10n, textTheme, scheme, creds),
                ),
        ),
        const SizedBox(height: DesignTokens.spacing12),
        TbSectionCard(
          title: l10n.tr('Quan hệ liên kết', 'Relations'),
          child: outgoingAsync.isLoading && incomingAsync.isLoading
              ? const TbShimmerList(itemCount: 2)
              : combinedRelations.isEmpty
              ? Text(
                  l10n.tr('Không có thực thể liên kết', 'No linked entities'),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      for (final item in combinedRelations)
                        _relationTile(
                          context,
                          scheme,
                          item,
                          canAccessDebugDashboards: canAccessDebugDashboards,
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _credentialsError(
    TbStrings l10n,
    ColorScheme scheme,
    TextTheme textTheme,
    Object err,
  ) {
    final isForbidden =
        err is TbFailure && err.type == TbFailureType.permissionDenied;
    return Container(
      key: const Key('credentials-error-notice'),
      padding: DesignTokens.paddingSmall,
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: DesignTokens.borderRadiusMedium,
      ),
      child: Text(
        isForbidden
            ? l10n.tr(
                'Bị hạn chế — không đủ quyền truy cập',
                'Restricted — insufficient permissions',
              )
            : (err is TbFailure ? err.message : err.toString()),
        style: textTheme.bodySmall?.copyWith(color: scheme.onErrorContainer),
      ),
    );
  }

  Widget _credentialsRow(
    BuildContext context,
    TbStrings l10n,
    TextTheme textTheme,
    ColorScheme scheme,
    TbDeviceCredentials creds,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                creds.credentialsType,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                creds.credentialsId,
                key: const Key('credentials-id-text'),
                style: TbTextStyles.tabular(
                  textTheme.bodyMedium ?? TbTextStyles.bodyMedium,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: l10n.tr('Sao chép thông tin xác thực', 'Copy credentials'),
          constraints: const BoxConstraints(
            minWidth: DesignTokens.minTouchTarget,
            minHeight: DesignTokens.minTouchTarget,
          ),
          padding: DesignTokens.paddingZero,
          icon: const Icon(Icons.copy_outlined),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: creds.credentialsId));
            if (!context.mounted) return;
            _showDeviceSnackBar(
              context,
              l10n.tr('Đã sao chép thông tin xác thực', 'Credentials copied'),
            );
          },
        ),
        const SizedBox(height: DesignTokens.spacing16),
        OutlinedButton.icon(
          key: const Key('info-delete-device-button'),
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.error,
            side: BorderSide(color: scheme.error),
          ),
          onPressed: onDeleteDevice,
          icon: const Icon(Icons.delete_outline),
          label: Text(l10n.tr('Xóa thiết bị', 'Delete Device')),
        ),
      ],
    );
  }

  Widget _relationTile(
    BuildContext context,
    ColorScheme scheme,
    ({TbEntityRelationInfo rel, bool outgoing}) item, {
    required bool canAccessDebugDashboards,
  }) {
    final rel = item.rel;
    final target = item.outgoing ? rel.to : rel.from;
    final name = item.outgoing ? rel.toName : rel.fromName;
    final canOpen = switch (target.entityType) {
      EntityType.device || EntityType.asset || EntityType.customer => true,
      EntityType.dashboard => canAccessDebugDashboards,
      _ => false,
    };
    return ListTile(
      key: Key('relation-${target.id}'),
      contentPadding: EdgeInsets.zero,
      minTileHeight: DesignTokens.minTouchTarget,
      leading: TbIcon(_iconForEntity(target.entityType), color: scheme.primary),
      title: Text(
        name.isNotEmpty ? name : target.id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${item.outgoing ? '→' : '←'} ${rel.type}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: canOpen ? const Icon(Icons.chevron_right) : null,
      onTap: canOpen
          ? () => _navigateToEntity(
              context,
              target,
              canAccessDebugDashboards: canAccessDebugDashboards,
            )
          : null,
    );
  }
}
