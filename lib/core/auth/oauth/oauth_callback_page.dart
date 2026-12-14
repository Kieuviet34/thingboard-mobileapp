import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/core/auth/login/provider/auth_provider.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/tb_app_bar.dart';
import 'package:thingsboard_democloud_app/widgets/tb_empty_state.dart';
import 'package:thingsboard_democloud_app/widgets/tb_progress_indicator.dart';

/// Tracks an in-app initiated OAuth2 login so unsolicited deep-link callbacks
/// (`org.thingsboard.pe.app.auth://callback?...`) cannot inject a session.
class PendingOAuthFlowNotifier extends Notifier<DateTime?> {
  static const Duration ttl = Duration(minutes: 10);

  @override
  DateTime? build() => null;

  bool get isPending {
    final startedAt = state;
    if (startedAt == null) return false;
    return DateTime.now().difference(startedAt) <= ttl;
  }

  void start() {
    state = DateTime.now();
  }

  /// Atomically validates and consumes the pending OAuth2 login attempt.
  bool consume() {
    final valid = isPending;
    state = null;
    return valid;
  }

  void clear() {
    state = null;
  }
}

final pendingOAuthFlowProvider =
    NotifierProvider<PendingOAuthFlowNotifier, DateTime?>(
      PendingOAuthFlowNotifier.new,
    );

/// Deep-link callback receiver for `org.thingsboard.pe.app.auth://...` or
/// `/oauth2/callback?accessToken=...&refreshToken=...`.
class OAuthCallbackPage extends ConsumerStatefulWidget {
  const OAuthCallbackPage({super.key, this.accessToken, this.refreshToken});

  final String? accessToken;
  final String? refreshToken;

  @override
  ConsumerState<OAuthCallbackPage> createState() => _OAuthCallbackPageState();
}

class _OAuthCallbackPageState extends ConsumerState<OAuthCallbackPage> {
  bool _started = false;
  bool _missingToken = false;
  bool _unsolicited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final token = widget.accessToken?.trim() ?? '';
    if (token.isEmpty) {
      _missingToken = true;
      return;
    }
    if (!ref.read(pendingOAuthFlowProvider.notifier).isPending) {
      _unsolicited = true;
      return;
    }
    Future<void>.microtask(() async {
      if (!ref.read(pendingOAuthFlowProvider.notifier).consume()) {
        if (mounted) setState(() => _unsolicited = true);
        return;
      }
      await ref
          .read(authSessionProvider.notifier)
          .completeOAuth2(
            accessToken: token,
            refreshToken: widget.refreshToken,
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final authAsync = ref.watch(authSessionProvider);
    final authError = authAsync.error;
    final errorMessage = _missingToken
        ? l10n.tr('Thiếu mã truy cập OAuth2', 'Missing OAuth2 access token')
        : _unsolicited
        ? l10n.tr(
            'Phiên đăng nhập OAuth2 không hợp lệ hoặc đã hết hạn',
            'Unsolicited or expired OAuth2 callback',
          )
        : (authAsync.hasError
              ? (authError is TbFailure
                    ? authError.message
                    : authError.toString())
              : null);

    if (errorMessage != null) {
      return Scaffold(
        appBar: TbAppBar(
          title: Text(l10n.tr('Đăng nhập OAuth2', 'OAuth2 Sign-In')),
          canGoBack: false,
        ),
        body: TbEmptyState(
          icon: TbIconKind.severityCritical,
          title: l10n.tr('Đăng nhập thất bại', 'Sign-in failed'),
          subtitle: errorMessage,
          isError: true,
          actionLabel: l10n.tr('Quay lại đăng nhập', 'Back to login'),
          onAction: () {
            ref.read(authSessionProvider.notifier).cancelMfa();
            context.go('/login');
          },
        ),
      );
    }

    return const Scaffold(body: Center(child: TbProgressIndicator(size: 56)));
  }
}
