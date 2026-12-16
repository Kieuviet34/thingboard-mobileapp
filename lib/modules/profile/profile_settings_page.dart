import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_status_colors.dart';
import 'package:thingsboard_democloud_app/config/themes/tb_theme_utils.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/notification_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/user_profile_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/notification_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/core/models/user_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_map_config_sheet.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_motion.dart';
import 'package:thingsboard_democloud_app/widgets/tb_network_inspector_dialog.dart';
import 'package:thingsboard_democloud_app/widgets/tb_section_card.dart';
import 'package:thingsboard_democloud_app/widgets/tb_shimmer.dart';
import 'package:thingsboard_democloud_app/widgets/tb_status_badge.dart';

/// Profile & Settings hub managing user profile, password rotation, theme,
/// language, host endpoint / session mode switching, and notification preferences.
class ProfileSettingsPage extends ConsumerWidget {
  const ProfileSettingsPage({super.key});

  static String _localizedAuthorityLabel(Authority authority, TbStrings l10n) {
    if (!l10n.isVi) return authority.displayLabel;
    return switch (authority) {
      Authority.sysAdmin => 'Quản trị hệ thống',
      Authority.tenantAdmin => 'Quản trị Tenant',
      Authority.customerUser => 'Người dùng khách hàng',
      Authority.billingAdmin => 'Quản trị thanh toán',
      Authority.billingService => 'Dịch vụ thanh toán',
      Authority.refreshToken => 'Token làm mới',
      Authority.preVerificationToken => 'Chờ xác thực 2FA',
      Authority.mfaConfigurationToken => 'Thiết lập 2FA',
      Authority.unknown => 'Người dùng',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profileAsync = ref.watch(userProfileControllerProvider);
    final serverConfig = ref.watch(serverConfigProvider);
    final mapConfig = ref.watch(mapConfigProvider);
    final themeMode = ref.watch(themeModeProvider);
    final appLanguage = ref.watch(appLanguageProvider);
    final notifSettingsAsync = ref.watch(notificationSettingsProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scrollPadding = EdgeInsets.fromLTRB(
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.spacing16,
      DesignTokens.bottomScrollPadding(context),
    );

    return Scaffold(
      appBar: TbAppBar(canGoBack: true, title: Text(l10n.profileAndSettings)),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DesignTokens.maxReadableWidth,
            ),
            child: profileAsync.when(
              error: (error, _) => TbEmptyState(
                icon: TbIconKind.customerOrg,
                title: l10n.failedToLoadProfile,
                subtitle: error.toString(),
                actionLabel: l10n.retry,
                onAction: () => ref.invalidate(userProfileControllerProvider),
                isError: true,
              ),
              loading: () => SingleChildScrollView(
                padding: scrollPadding,
                child: const Column(
                  children: [
                    TbShimmer(height: 120),
                    SizedBox(height: DesignTokens.spacing16),
                    TbShimmerList(itemCount: 4),
                  ],
                ),
              ),
              data: (user) => SingleChildScrollView(
                padding: scrollPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TbStaggeredEntry(
                      index: 0,
                      child: _ProfileHeader(
                        user: user,
                        mode: serverConfig.mode,
                        onEditProfile: () =>
                            _openEditProfileSheet(context, ref, user),
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Security & Account
                    TbStaggeredEntry(
                      index: 1,
                      child: _SettingsGroup(
                        title: l10n.securityAndAccount,
                        children: [
                          _SettingsTile(
                            icon: Icons.lock_outline_rounded,
                            title: l10n.changePassword,
                            subtitle: l10n.changePasswordSubtitle,
                            onTap: () => _openChangePasswordDialog(
                              context,
                              ref,
                              serverConfig.passwordPolicy,
                            ),
                          ),
                          _SettingsTile(
                            icon: Icons.badge_outlined,
                            tone: _TileTone.tertiary,
                            title: l10n.userAuthority,
                            subtitle: _localizedAuthorityLabel(
                              user.authority,
                              l10n,
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: DesignTokens.spacing8,
                                vertical: DesignTokens.spacing2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.tertiaryContainer,
                                borderRadius: DesignTokens.borderRadiusRound,
                              ),
                              child: Text(
                                user.authority.wireValue,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onTertiaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Appearance
                    TbStaggeredEntry(
                      index: 2,
                      child: TbSectionCard(
                        title: l10n.themeModeTitle,
                        child: SegmentedButton<ThemeMode>(
                          key: const Key('theme_mode_segments'),
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.standard,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(
                                horizontal: DesignTokens.spacing4,
                              ),
                            ),
                          ),
                          segments: [
                            for (final (mode, label, icon) in [
                              (
                                ThemeMode.system,
                                l10n.themeSystem,
                                Icons.brightness_auto_rounded,
                              ),
                              (
                                ThemeMode.light,
                                l10n.themeLight,
                                Icons.light_mode_outlined,
                              ),
                              (
                                ThemeMode.dark,
                                l10n.themeDark,
                                Icons.dark_mode_outlined,
                              ),
                            ])
                              ButtonSegment(
                                value: mode,
                                // Icons drop out at large text scales so the
                                // short labels never truncate.
                                icon:
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        18
                                    ? null
                                    : Icon(icon, size: DesignTokens.iconSmall),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(label, maxLines: 1),
                                ),
                              ),
                          ],
                          selected: {themeMode},
                          onSelectionChanged: (selected) async {
                            final newMode = selected.first;
                            ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(newMode);
                            await ref
                                .read(tbAppPreferencesProvider)
                                .setThemeMode(newMode);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Language
                    TbStaggeredEntry(
                      index: 3,
                      child: TbSectionCard(
                        title: l10n.languageTitle,
                        child: SegmentedButton<AppLanguage>(
                          key: const Key('app_language_segments'),
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.standard,
                            padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(
                                horizontal: DesignTokens.spacing4,
                              ),
                            ),
                          ),
                          segments: [
                            for (final lang in AppLanguage.values)
                              ButtonSegment<AppLanguage>(
                                value: lang,
                                icon:
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        18
                                    ? null
                                    : const Icon(
                                        Icons.translate_rounded,
                                        size: DesignTokens.iconSmall,
                                      ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(lang.displayLabel, maxLines: 1),
                                ),
                              ),
                          ],
                          selected: {appLanguage},
                          onSelectionChanged: (selected) async {
                            final newLang = selected.first;
                            ref
                                .read(appLanguageProvider.notifier)
                                .setLanguage(newLang);
                            await ref
                                .read(tbAppPreferencesProvider)
                                .setAppLanguage(newLang.code);
                            try {
                              await ref
                                  .read(userProfileControllerProvider.notifier)
                                  .updateProfile(
                                    user.copyWith(language: newLang.tbWireLang),
                                  );
                            } catch (_) {
                              // Keep local language active if server sync fails.
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    TbStaggeredEntry(
                      index: 4,
                      child: _SettingsGroup(
                        title: l10n.displayTitle,
                        children: [
                          _SettingsTile(
                            icon: Icons.label_outline,
                            tone: _TileTone.primary,
                            title: l10n.displayNames,
                            subtitle: l10n.displayNamesSubtitle,
                            onTap: () => context.push(AppRoutes.displayNames),
                          ),
                          _SettingsTile(
                            icon: Icons.layers_outlined,
                            tone: _TileTone.secondary,
                            title: l10n.mapProviderAndApi,
                            subtitle: mapConfig.summarySubtitle,
                            onTap: () => showTbMapConfigSheet(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Server & Session Mode
                    TbStaggeredEntry(
                      index: 5,
                      child: _SettingsGroup(
                        title: l10n.serverAndConnectivity,
                        children: [
                          _SettingsTile(
                            icon: Icons.dns_outlined,
                            tone: _TileTone.secondary,
                            title: l10n.thingsboardServer,
                            subtitle: serverConfig.baseUrl,
                            onTap: () => _openServerDialog(
                              context,
                              ref,
                              serverConfig.baseUrl,
                            ),
                          ),
                          _SettingsTile(
                            tone: serverConfig.mode == SessionMode.demo
                                ? _TileTone.demo
                                : _TileTone.online,
                            icon: serverConfig.mode == SessionMode.demo
                                ? Icons.science_outlined
                                : Icons.cloud_done_outlined,
                            title: l10n.sessionModeTitle,
                            subtitle: serverConfig.mode == SessionMode.demo
                                ? l10n.demoModeSubtitle
                                : l10n.liveModeSubtitle,
                            trailing: Switch(
                              value: serverConfig.mode == SessionMode.demo,
                              onChanged: (_) => _toggleSessionMode(
                                context,
                                ref,
                                serverConfig.mode,
                              ),
                            ),
                          ),
                          _SettingsTile(
                            icon: Icons.data_usage_rounded,
                            tone: _TileTone.tertiary,
                            title: l10n.networkInspectorTitle,
                            subtitle: l10n.networkInspectorSubtitle,
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => TbNetworkInspectorDialog.show(context),
                          ),
                          if (user.authority.isAdmin)
                            _SettingsTile(
                              icon: Icons.developer_mode_rounded,
                              tone: _TileTone.tertiary,
                              title: l10n.tr(
                                'Debug Admin (/dashboard)',
                                'Admin Debug (/dashboard)',
                              ),
                              subtitle: l10n.tr(
                                'Bật đường dẫn bảng điều khiển chẩn đoán thiết bị',
                                'Enable diagnostic /dashboard routes for devices',
                              ),
                              trailing: Switch(
                                key: const Key(
                                  'profile-admin-debug-mode-switch',
                                ),
                                value: ref.watch(adminDebugModeProvider),
                                onChanged: (enabled) => ref
                                    .read(adminDebugModeProvider.notifier)
                                    .setEnabled(enabled),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Notification Delivery Settings
                    TbStaggeredEntry(
                      index: 6,
                      child: notifSettingsAsync.when(
                        data: (settings) => _NotificationDeliveryCard(
                          settings: settings,
                          onSave: (updated) => ref
                              .read(notificationSettingsProvider.notifier)
                              .save(updated),
                        ),
                        loading: () => const TbShimmer(height: 120),
                        error: (_, _) => const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),

                    // Logout Button
                    TbStaggeredEntry(
                      index: 7,
                      child: Semantics(
                        button: true,
                        label: l10n.logOut,
                        child: OutlinedButton.icon(
                          key: const Key('profile_logout_button'),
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
      ),
    );
  }

  void _openEditProfileSheet(
    BuildContext context,
    WidgetRef ref,
    TbUserProfile user,
  ) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _EditProfileSheet(user: user),
    );
  }

  void _openChangePasswordDialog(
    BuildContext context,
    WidgetRef ref,
    UserPasswordPolicy? policy,
  ) {
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => _ChangePasswordDialog(policy: policy),
    );
  }

  Future<void> _openServerDialog(
    BuildContext context,
    WidgetRef ref,
    String currentUrl,
  ) async {
    final nextUrl = await showDialog<String>(
      context: context,
      builder: (_) => _ServerUrlDialog(initialUrl: currentUrl),
    );
    if (nextUrl != null && nextUrl.isNotEmpty && context.mounted) {
      await ref.read(serverConfigProvider.notifier).switchServerUrl(nextUrl);
    }
  }

  Future<void> _toggleSessionMode(
    BuildContext context,
    WidgetRef ref,
    SessionMode currentMode,
  ) async {
    final l10n = context.l10n;
    final targetMode = currentMode == SessionMode.live
        ? SessionMode.demo
        : SessionMode.live;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text(
            targetMode == SessionMode.demo
                ? l10n.enterDemoModeQuestion
                : l10n.exitDemoModeQuestion,
          ),
          content: Text(
            targetMode == SessionMode.demo
                ? l10n.enterDemoModeDesc
                : l10n.exitDemoModeDesc,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: Text(l10n.confirm),
            ),
          ],
        );
      },
    );

    if (confirmed == true && context.mounted) {
      await ref.read(serverConfigProvider.notifier).setSessionMode(targetMode);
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
    if (confirmed == true && context.mounted) {
      await ref.read(authProvider.notifier).logout();
    }
  }
}

class _ServerUrlDialog extends StatefulWidget {
  const _ServerUrlDialog({required this.initialUrl});

  final String initialUrl;

  @override
  State<_ServerUrlDialog> createState() => _ServerUrlDialogState();
}

class _ServerUrlDialogState extends State<_ServerUrlDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.switchServerUrl),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.switchServerDesc),
          const SizedBox(height: DesignTokens.spacing16),
          TextField(
            controller: _controller,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            decoration: InputDecoration(
              labelText: l10n.serverBaseUrlLabel,
              hintText: 'https://thingsboard.cloud',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final raw = _controller.text.trim();
            if (ServerConfigController.normalizeServerUrl(raw) == null) {
              setState(() {
                _errorText = l10n.tr(
                  'Địa chỉ máy chủ phải dùng https://',
                  'Server URL must use https://',
                );
              });
              return;
            }
            Navigator.of(context).pop(raw);
          },
          child: Text(l10n.switchLabel),
        ),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.user,
    required this.mode,
    required this.onEditProfile,
  });

  final TbUserProfile user;
  final SessionMode mode;
  final VoidCallback onEditProfile;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return TbSectionCard(
      title: l10n.accountTitle,
      trailing: IconButton(
        tooltip: l10n.editProfileTooltip,
        constraints: const BoxConstraints(
          minWidth: DesignTokens.minTouchTarget,
          minHeight: DesignTokens.minTouchTarget,
        ),
        padding: DesignTokens.paddingZero,
        icon: const Icon(Icons.edit_outlined),
        onPressed: onEditProfile,
      ),
      child: Row(
        children: [
          Container(
            key: const Key('profile_avatar'),
            width: 56,
            height: 56,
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
              user.initials,
              style: textTheme.titleMedium?.copyWith(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: DesignTokens.spacing16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                // Same rule as More: skip the email when it is already the name.
                if (user.email.isNotEmpty && user.email != user.displayName)
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: DesignTokens.spacing8),
                Wrap(
                  spacing: DesignTokens.spacing8,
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
                    if (user.phone.isNotEmpty)
                      Text(
                        user.phone,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return TbSectionCard(
      title: title,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 44 + DesignTokens.spacing12,
                  color: scheme.outlineVariant,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _TileTone { primary, secondary, tertiary, online, demo }

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.tone = _TileTone.primary,
  });

  final _TileTone tone;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final status = TbStatusColors.of(context);
    final (tileBg, tileFg) = switch (tone) {
      _TileTone.primary => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _TileTone.secondary => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      _TileTone.tertiary => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      _TileTone.online => (status.onlineContainer, status.onOnlineContainer),
      _TileTone.demo => (status.demoContainer, status.onDemoContainer),
    };

    return Semantics(
      button: onTap != null,
      label: title,
      child: InkWell(
        borderRadius: DesignTokens.borderRadiusMedium,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: DesignTokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: DesignTokens.spacing4,
            ),
            child: Row(
              children: [
                Container(
                  key: const Key('settings_tonal_tile'),
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tileBg,
                    borderRadius: BorderRadius.circular(
                      DesignTokens.radiusLarge,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: DesignTokens.iconMedium,
                    color: tileFg,
                  ),
                ),
                const SizedBox(width: DesignTokens.spacing12),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: DesignTokens.spacing8),
                  Flexible(child: trailing!),
                ] else if (onTap != null) ...[
                  const SizedBox(width: DesignTokens.spacing8),
                  Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationDeliveryCard extends StatelessWidget {
  const _NotificationDeliveryCard({
    required this.settings,
    required this.onSave,
  });

  final TbUserNotificationSettings settings;
  final ValueChanged<TbUserNotificationSettings> onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final alarmPrefs =
        settings.prefs['ALARM'] as Map<String, dynamic>? ?? const {};

    final isWebEnabled = alarmPrefs['WEB'] as bool? ?? true;
    final isMobileEnabled = alarmPrefs['MOBILE_APP'] as bool? ?? true;
    final isEmailEnabled = alarmPrefs['EMAIL'] as bool? ?? false;

    void update(String channel, bool enabled) {
      final updatedPrefs = Map<String, dynamic>.from(settings.prefs);
      final updatedAlarm = Map<String, dynamic>.from(alarmPrefs);
      updatedAlarm[channel] = enabled;
      updatedPrefs['ALARM'] = updatedAlarm;
      onSave(TbUserNotificationSettings(prefs: updatedPrefs));
    }

    return TbSectionCard(
      title: l10n.alarmNotificationChannels,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.inAppWebAlerts),
              value: isWebEnabled,
              onChanged: (val) => update('WEB', val),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.mobilePushNotifications),
              value: isMobileEnabled,
              onChanged: (val) => update('MOBILE_APP', val),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.emailAlerts),
              value: isEmailEnabled,
              onChanged: (val) => update('EMAIL', val),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProfileSheet extends ConsumerStatefulWidget {
  const _EditProfileSheet({required this.user});

  final TbUserProfile user;

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  late final TextEditingController _firstCtrl;
  late final TextEditingController _lastCtrl;
  late final TextEditingController _phoneCtrl;
  bool _saving = false;

  /// Shown inside the sheet: a snackbar would be painted on the root Scaffold,
  /// i.e. underneath this root-navigator sheet.
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _firstCtrl = TextEditingController(text: widget.user.firstName);
    _lastCtrl = TextEditingController(text: widget.user.lastName);
    _phoneCtrl = TextEditingController(text: widget.user.phone);
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    setState(() {
      _errorText = null;
      _saving = true;
    });
    try {
      final updated = widget.user.copyWith(
        firstName: _firstCtrl.text.trim(),
        lastName: _lastCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
      );
      await ref
          .read(userProfileControllerProvider.notifier)
          .updateProfile(updated);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        final msg = e is TbFailure ? e.message : '$e';
        setState(
          () => _errorText = l10n.tr(
            'Cập nhật thất bại: $msg',
            'Failed to update: $msg',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.only(
        left: DesignTokens.spacing16,
        right: DesignTokens.spacing16,
        top: DesignTokens.spacing16,
        bottom:
            MediaQuery.of(context).viewInsets.bottom + DesignTokens.spacing20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.editProfile,
            style: textTheme.titleMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: DesignTokens.spacing16),
          TextField(
            controller: _firstCtrl,
            decoration: InputDecoration(
              labelText: l10n.firstName,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
          TextField(
            controller: _lastCtrl,
            decoration: InputDecoration(
              labelText: l10n.lastName,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: DesignTokens.spacing12),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: l10n.phone,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: DesignTokens.spacing12),
            Container(
              padding: DesignTokens.cardPadding,
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: DesignTokens.borderRadiusMedium,
              ),
              child: Text(
                _errorText!,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          ],
          const SizedBox(height: DesignTokens.spacing20),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(
                double.infinity,
                DesignTokens.minTouchTarget,
              ),
            ),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.saveProfile),
          ),
        ],
      ),
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog({this.policy});

  final UserPasswordPolicy? policy;

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _errorKey = GlobalKey();
  String? _errorText;
  bool _saving = false;

  /// Shows [message] and scrolls it into view (it may be above the viewport).
  void _showError(String message) {
    setState(() => _errorText = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _errorKey.currentContext;
      if (mounted && ctx != null) {
        Scrollable.ensureVisible(ctx, duration: Duration.zero);
      }
    });
  }

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  String? _validatePassword(String password, TbStrings l10n) {
    final policy = widget.policy;
    if (policy != null) {
      if (password.length < policy.minimumLength) {
        return l10n.tr(
          'Mật khẩu phải có ít nhất ${policy.minimumLength} ký tự',
          'Password must be at least ${policy.minimumLength} characters',
        );
      }
      if (policy.minimumUppercaseLetters != null &&
          policy.minimumUppercaseLetters! > 0 &&
          !RegExp(r'[A-Z]').hasMatch(password)) {
        return l10n.tr(
          'Phải chứa chữ cái viết hoa',
          'Must contain uppercase letters',
        );
      }
      if (policy.minimumDigits != null &&
          policy.minimumDigits! > 0 &&
          !RegExp(r'[0-9]').hasMatch(password)) {
        return l10n.tr('Phải chứa chữ số', 'Must contain numeric digits');
      }
      if (policy.minimumSpecialCharacters != null &&
          policy.minimumSpecialCharacters! > 0 &&
          !RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) {
        return l10n.tr(
          'Phải chứa ký tự đặc biệt',
          'Must contain special characters',
        );
      }
    } else if (password.length < 6) {
      return l10n.tr(
        'Mật khẩu phải có ít nhất 6 ký tự',
        'Password must be at least 6 characters',
      );
    }
    return null;
  }

  Future<void> _submit() async {
    if (_saving) return;
    final l10n = context.l10n;
    final current = _currentCtrl.text;
    final newPass = _newCtrl.text;
    final confirm = _confirmCtrl.text;

    if (current.isEmpty) {
      _showError(
        l10n.tr(
          'Vui lòng nhập mật khẩu hiện tại',
          'Current password is required',
        ),
      );
      return;
    }

    final validationError = _validatePassword(newPass, l10n);
    if (validationError != null) {
      _showError(validationError);
      return;
    }

    if (newPass != confirm) {
      _showError(
        l10n.tr('Mật khẩu mới không khớp', 'New passwords do not match'),
      );
      return;
    }

    setState(() {
      _errorText = null;
      _saving = true;
    });

    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(userProfileControllerProvider.notifier)
          .changePassword(currentPassword: current, newPassword: newPass);
      if (mounted && (route?.isCurrent ?? false)) navigator.pop();
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.tr(
                'Đổi mật khẩu thành công',
                'Password changed successfully',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) _showError(e is TbFailure ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Dialog already insets itself by the keyboard, so title, error and
    // fields scroll; only the actions are pinned and always reachable.
    return Dialog(
      insetPadding: const EdgeInsets.all(DesignTokens.spacing16),
      shape: RoundedRectangleBorder(
        borderRadius: DesignTokens.borderRadiusLarge,
      ),
      child: Padding(
        padding: const EdgeInsets.all(DesignTokens.spacing16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.changePassword,
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing12),
                    if (_errorText != null) ...[
                      Container(
                        key: _errorKey,
                        padding: DesignTokens.cardPadding,
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: DesignTokens.borderRadiusMedium,
                        ),
                        child: Text(
                          _errorText!,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: DesignTokens.spacing12),
                    ],
                    for (final f in [
                      (
                        _currentCtrl,
                        l10n.isVi ? 'Mật khẩu hiện tại' : 'Current Password',
                      ),
                      (_newCtrl, l10n.isVi ? 'Mật khẩu mới' : 'New Password'),
                      (
                        _confirmCtrl,
                        l10n.isVi
                            ? 'Xác nhận mật khẩu mới'
                            : 'Confirm New Password',
                      ),
                    ]) ...[
                      TextField(
                        controller: f.$1,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: f.$2,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      if (f.$1 != _confirmCtrl)
                        const SizedBox(height: DesignTokens.spacing12),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: DesignTokens.spacing16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: DesignTokens.spacing8,
              overflowSpacing: DesignTokens.spacing8,
              overflowAlignment: OverflowBarAlignment.end,
              overflowDirection: VerticalDirection.up,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, DesignTokens.minTouchTarget),
                  ),
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, DesignTokens.minTouchTarget),
                  ),
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          l10n.isVi ? 'Cập nhật mật khẩu' : 'Update Password',
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
