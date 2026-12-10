import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/core/auth/login/provider/auth_provider.dart';

class LoginFooter extends ConsumerWidget {
  const LoginFooter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selfRegistrationEnabled = ref.watch(
      serverConfigProvider.select(
        (s) => s.mobileInfo?.selfRegistrationEnabled ?? false,
      ),
    );
    if (!selfRegistrationEnabled) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          l10n.tr('Người dùng mới?', 'New User?'),
          style: textTheme.bodyMedium,
        ),
        TextButton(
          onPressed: () {},
          child: Text(
            l10n.tr('Tạo tài khoản', 'Create Account'),
            style: textTheme.labelLarge,
          ),
        ),
      ],
    );
  }
}
