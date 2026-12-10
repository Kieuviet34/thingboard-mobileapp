import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_text_styles.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/tenant_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_list_row.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// More hub screen with user header, RBAC-aware entity shortcuts, unread badge, and logout.
class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final authAsync = ref.watch(authProvider);
    final serverConfig = ref.watch(serverConfigProvider);
    final unreadAsync = ref.watch(unreadNotificationsCountProvider);

    final authenticated = authAsync.valueOrNull is AuthAuthenticated
        ? authAsync.valueOrNull! as AuthAuthenticated
        : null;
    final user = authenticated?.user;
    final mode = authenticated?.mode ?? serverConfig.mode;
    final authority = user?.authority ?? Authority.unknown;
    final showTenant = canAccessTenantWorkspace(authority);
    final showCustomers = authority != Authority.customerUser;
    final unreadCount = unreadAsync.valueOrNull ?? 0;
    final status = TbStatusColors.of(context);
    final primaryTone = _RowTone(
      scheme.primaryContainer,
      scheme.onPrimaryContainer,
    );
    final tertiaryTone = _RowTone(
      scheme.tertiaryContainer,
      scheme.onTertiaryContainer,
    );
    final secondaryTone = _RowTone(
      scheme.secondaryContainer,
      scheme.onSecondaryContainer,
    );
    final auditTone = _RowTone(
      status.warningContainer,
      status.onWarningContainer,
    );
    final notifyTone = _RowTone(
      status.criticalContainer,
      status.onCriticalContainer,
    );

    return Scaffold(
      appBar: TbAppBar(canGoBack: false, title: Text(l10n.navMore)),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DesignTokens.maxReadableWidth,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.spacing16,
                DesignTokens.spacing16,
                DesignTokens.spacing16,
                DesignTokens.bottomScrollPadding(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TbStaggeredEntry(
                    index: 0,
                    child: _UserHeaderCard(
                      initials: user?.initials ?? 'TB',
                      displayName:
                          user?.displayName ??
                          l10n.tr('Người dùng ThingsBoard', 'ThingsBoard User'),
                      email: user?.email ?? '',
                      roleLabel: _shortRoleLabel(authority, l10n),
                      mode: mode,
                      hostLabel: _hostFromUrl(serverConfig.baseUrl),
                      onTap: () => _navigate(context, AppRoutes.profile),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing16),
                  TbStaggeredEntry(
                    index: 1,
                    child: TbSectionCard(
                      title: l10n.entitiesTitle,
                      child: Column(
                        children: [
                          if (showTenant)
                            _MoreRow(
                              tone: primaryTone,
                              icon: TbIconKind.gateway,
                              title: authority == Authority.sysAdmin
                                  ? l10n.tenantsTitle
                                  : l10n.tenantTitle,
                              meta: authority == Authority.sysAdmin
                                  ? l10n.tenantsMeta
                                  : l10n.tenantMeta,
                              onTap: () => _navigate(context, AppRoutes.tenant),
                            ),
                          if (showCustomers)
                            _MoreRow(
                              tone: tertiaryTone,
                              icon: TbIconKind.customerOrg,
                              title: l10n.customersTitle,
                              meta: l10n.customersMeta,
                              onTap: () =>
                                  _navigate(context, AppRoutes.customers),
                            ),
                          _MoreRow(
                            tone: secondaryTone,
                            icon: TbIconKind.assetBuilding,
                            title: l10n.assetsTitle,
                            meta: l10n.assetsMeta,
                            onTap: () => _navigate(context, AppRoutes.assets),
                          ),
                          _MoreRow(
                            tone: auditTone,
                            icon: TbIconKind.auditLog,
                            title: l10n.auditLogsTitle,
                            meta: l10n.auditLogsMeta,
                            onTap: () =>
                                _navigate(context, AppRoutes.auditLogs),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing16),
                  TbStaggeredEntry(
                    index: 2,
                    child: TbSectionCard(
                      title: l10n.accountTitle,
                      child: Column(
                        children: [
                          _MoreRow(
                            tone: notifyTone,
                            icon: TbIconKind.notificationInbox,
                            title: l10n.notificationsTitle,
                            meta: unreadCount > 0
                                ? l10n.unreadCountMeta(unreadCount)
                                : l10n.notificationsMeta,
                            badge: unreadCount > 0
                                ? _UnreadCountPill(count: unreadCount)
                                : null,
                            onTap: () =>
                                _navigate(context, AppRoutes.notifications),
                          ),
                          _MoreRow(
                            tone: primaryTone,
                            materialIcon: Icons.tune_rounded,
                            title: l10n.profileAndSettings,
                            meta: l10n.profileSettingsMeta,
                            onTap: () => _navigate(context, AppRoutes.profile),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.spacing16),
                  TbStaggeredEntry(
                    index: 3,
                    child: Semantics(
                      button: true,
                      label: l10n.logOut,
                      child: OutlinedButton.icon(
                        key: const Key('more_logout_button'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            double.infinity,
                            DesignTokens.minTouchTarget,
                          ),
                          foregroundColor: scheme.error,
                          side: BorderSide(color: scheme.error),
                        ),
                        icon: const Icon(Icons.logout_rounded),
                        label: Text(l10n.logOut),
                        onPressed: () => _confirmLogout(context, ref),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _navigate(BuildContext context, String route) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      context.push(route);
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.logOutQuestion),
          content: Text(l10n.endActiveSession),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.logOut),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await ref.read(authProvider.notifier).logout();
    }
  }

  static String _shortRoleLabel(Authority authority, TbStrings l10n) =>
      switch (authority) {
        Authority.sysAdmin => l10n.tr('Quản trị HT', 'Sys Admin'),
        Authority.tenantAdmin => l10n.tr('Quản trị', 'Tenant Admin'),
        Authority.customerUser => l10n.tr('Khách hàng', 'Customer'),
        Authority.billingAdmin => l10n.tr('Thanh toán', 'Billing Admin'),
        _ => l10n.tr('Người dùng', 'User'),
      };

  static String _hostFromUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed != null && parsed.host.isNotEmpty) {
      return parsed.host;
    }
    return url;
  }
}

class _UserHeaderCard extends StatelessWidget {
  const _UserHeaderCard({
    required this.initials,
    required this.displayName,
    required this.email,
    required this.roleLabel,
    required this.mode,
    required this.hostLabel,
    required this.onTap,
  });

  final String initials;
  final String displayName;
  final String email;
  final String roleLabel;
  final SessionMode mode;
  final String hostLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: l10n.tr('Hồ sơ $displayName', 'Profile $displayName'),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: DesignTokens.borderRadiusLarge,
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          key: const Key('more_header_gradient'),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [scheme.primaryContainer, scheme.surfaceContainerLow],
            ),
          ),
          child: TbPressScale(
            borderRadius: DesignTokens.borderRadiusLarge,
            onTap: onTap,
            child: Padding(
              padding: DesignTokens.cardPadding,
              child: Row(
                children: [
                  Container(
                    key: const Key('more_avatar'),
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [scheme.primary, scheme.tertiary],
                      ),
                    ),
                    child: Text(
                      initials,
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (email.isNotEmpty && email != displayName) ...[
                          const SizedBox(height: DesignTokens.spacing2),
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                        const SizedBox(height: DesignTokens.spacing8),
                        Wrap(
                          spacing: DesignTokens.spacing8,
                          runSpacing: DesignTokens.spacing4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (mode == SessionMode.demo)
                              TbStatusBadge.demo(compact: true)
                            else
                              TbStatusBadge(
                                label: l10n.tr('TRỰC TUYẾN', 'LIVE'),
                                icon: TbIconKind.livePulse,
                                tone: TbStatusTone.online,
                                compact: true,
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: DesignTokens.spacing8,
                                vertical: DesignTokens.spacing2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.tertiaryContainer,
                                borderRadius: DesignTokens.borderRadiusRound,
                              ),
                              child: Text(
                                roleLabel,
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onTertiaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (mode == SessionMode.live &&
                                hostLabel.isNotEmpty)
                              Text(
                                hostLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing8),
                  Icon(Icons.chevron_right, color: scheme.onPrimaryContainer),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tonal background/foreground pair for a row's leading tile.
class _RowTone {
  const _RowTone(this.container, this.on);

  final Color container;
  final Color on;
}

/// Navigation row inside a [TbSectionCard]: icon, title, one meta line, chevron.
class _MoreRow extends StatelessWidget {
  const _MoreRow({
    this.icon,
    this.materialIcon,
    required this.title,
    required this.meta,
    required this.onTap,
    this.badge,
    required this.tone,
  });

  final _RowTone tone;
  final TbIconKind? icon;
  final IconData? materialIcon;
  final String title;
  final String meta;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return TbListRow(
      leading: Container(
        key: const Key('more_row_tile'),
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(DesignTokens.radiusLarge),
        ),
        alignment: Alignment.center,
        child: icon != null
            ? TbIcon(icon!, color: tone.on)
            : Icon(materialIcon, size: DesignTokens.iconMedium, color: tone.on),
      ),
      title: title,
      meta: meta,
      contentPadding: const EdgeInsets.symmetric(
        vertical: DesignTokens.spacing4,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (badge != null) ...[
            badge!,
            const SizedBox(width: DesignTokens.spacing4),
          ],
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _UnreadCountPill extends StatelessWidget {
  const _UnreadCountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final label = count > 99 ? '99+' : '$count';

    return Semantics(
      label: l10n.tr(
        '$count thông báo chưa đọc',
        '$count unread notifications',
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DesignTokens.spacing8,
          vertical: DesignTokens.spacing2,
        ),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: DesignTokens.borderRadiusRound,
        ),
        child: Text(
          label,
          style:
              TbTextStyles.tabular(
                textTheme.labelSmall ?? TbTextStyles.labelSmall,
              ).copyWith(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}
