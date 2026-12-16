import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:reactive_forms/reactive_forms.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/constants/app_constants.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/auth/login/provider/auth_provider.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/footer/login_footer.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/full_screen_loader.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/header/login_header.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/o_auth_buttons.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/text_divider.dart';
import 'package:thingsboard_democloud_app/core/auth/login/widgets/text_field.dart';
import 'package:thingsboard_democloud_app/core/auth/oauth/oauth_callback_page.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/utils/ui/visibility_widget.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:url_launcher/url_launcher.dart';

class LoginWidget extends HookConsumerWidget {
  const LoginWidget({super.key, this.redirectUrl});

  final String? redirectUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final submitting = useState(false);
    final serverConfig = ref.watch(serverConfigProvider);
    final authAsync = ref.watch(authSessionProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final form = useMemoized(
      () => FormGroup({
        'email': FormControl<String>(
          validators: [Validators.required, Validators.email],
        ),
        'password': FormControl<String>(validators: [Validators.required]),
      }),
    );
    useEffect(() => form.dispose, [form]);

    final oauthClients = <OAuth2ClientInfo>[
      for (final c in serverConfig.oauthClients) OAuth2ClientInfo.fromModel(c),
      const OAuth2ClientInfo(name: 'qr', icon: 'qr-code-logo'),
    ];

    final hostLabel =
        Uri.tryParse(serverConfig.baseUrl)?.host.isNotEmpty == true
        ? Uri.parse(serverConfig.baseUrl).host
        : serverConfig.baseUrl;

    String? errorMessage;
    if (authAsync.hasError) {
      final err = authAsync.error;
      errorMessage = err is TbFailure ? err.message : err.toString();
    }

    return Stack(
      children: [
        ReactiveForm(
          formGroup: form,
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    vertical: DesignTokens.spacing16,
                    horizontal: DesignTokens.spacing20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: DesignTokens.spacing16,
                    children: [
                      LoginHeader(
                        trailing: Semantics(
                          button: true,
                          label: l10n.tr(
                            'Máy chủ $hostLabel',
                            'Server $hostLabel',
                          ),
                          child: ActionChip(
                            key: const Key('server-url-pill'),
                            avatar: TbIcon(
                              TbIconKind.gateway,
                              size: DesignTokens.iconXs,
                              color: scheme.primary,
                            ),
                            label: Text(
                              hostLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () => _showServerUrlSheet(
                              context,
                              ref,
                              serverConfig.baseUrl,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        l10n.tr(
                          'Đăng nhập vào tài khoản',
                          'Login to your account',
                        ),
                        textAlign: TextAlign.center,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (errorMessage != null && errorMessage.isNotEmpty)
                        Container(
                          key: const Key('login-error-banner'),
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
                                  errorMessage,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onErrorContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: DesignTokens.spacing12,
                          children: [
                            Text(
                              l10n.tr('Hoặc đăng nhập bằng', 'Or log in with'),
                              textAlign: TextAlign.center,
                              style: textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            OAuthButtons(
                              onButtonPressed: (client) =>
                                  onOauth2ButtonPressed(
                                    client,
                                    context,
                                    submitting,
                                    ref,
                                  ),
                              clients: oauthClients,
                            ),
                            TextDivider(text: l10n.tr('HOẶC', 'OR')),
                            TbTextField(
                              formControlName: 'email',
                              label: l10n.emailLabel,
                              hint: l10n.emailLabel,
                              type: TextInputType.emailAddress,
                              autoFillHints: const [AutofillHints.email],
                            ),
                            TbTextField(
                              formControlName: 'password',
                              label: l10n.passwordLabel,
                              hint: l10n.passwordLabel,
                              obscureText: true,
                              autoFillHints: const [AutofillHints.password],
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => onForgotPassword(context),
                                child: Text(
                                  l10n.tr('Quên mật khẩu?', 'Forgot Password?'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ReactiveFormConsumer(
                        builder: (context, formGroup, child) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: DesignTokens.spacing12,
                            children: [
                              FilledButton(
                                key: const Key('login-submit-button'),
                                onPressed:
                                    (formGroup.invalid && formGroup.touched) ||
                                        submitting.value
                                    ? null
                                    : () async {
                                        await onLoginPressed(
                                          context,
                                          form,
                                          ref,
                                          submitting,
                                        );
                                      },
                                child: Text(l10n.tr('Đăng nhập', 'Log In')),
                              ),
                              FilledButton.tonalIcon(
                                key: const Key('try-demo-mode-button'),
                                onPressed: submitting.value
                                    ? null
                                    : () async {
                                        submitting.value = true;
                                        try {
                                          await ref
                                              .read(
                                                authSessionProvider.notifier,
                                              )
                                              .loginDemo();
                                        } finally {
                                          if (context.mounted) {
                                            submitting.value = false;
                                          }
                                        }
                                      },
                                icon: TbIcon(
                                  TbIconKind.demoFlask,
                                  size: DesignTokens.iconSmall,
                                  color: scheme.onSecondaryContainer,
                                ),
                                label: Text(l10n.tryDemoMode),
                              ),
                              const LoginFooter(),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedVisibilityWidget(
          show: submitting.value,
          child: const FullScreenLoader(),
        ),
      ],
    );
  }

  Future<void> _showServerUrlSheet(
    BuildContext context,
    WidgetRef ref,
    String currentUrl,
  ) async {
    final nextUrl = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _ServerUrlSheet(initialUrl: currentUrl),
    );
    if (nextUrl == null || !context.mounted) return;
    await ref.read(serverConfigProvider.notifier).switchServerUrl(nextUrl);
  }
}

class _ServerUrlSheet extends StatefulWidget {
  const _ServerUrlSheet({required this.initialUrl});

  final String initialUrl;

  @override
  State<_ServerUrlSheet> createState() => _ServerUrlSheetState();
}

class _ServerUrlSheetState extends State<_ServerUrlSheet> {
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

  Future<void> _pasteClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = clip?.text?.trim() ?? '';
    if (text.isNotEmpty) {
      _controller.text = text;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.spacing20,
        DesignTokens.spacing20,
        DesignTokens.spacing20,
        bottomInset + DesignTokens.spacing20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacing12,
        children: [
          Text(
            l10n.thingsboardServer,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          TextField(
            key: const Key('server-url-input'),
            controller: _controller,
            keyboardType: TextInputType.url,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            decoration: InputDecoration(
              labelText: l10n.tr('Địa chỉ máy chủ', 'Server URL'),
              hintText: 'https://thingsboard.democloud.xyz/',
              errorText: _errorText,
              suffixIcon: IconButton(
                tooltip: l10n.tr('Dán từ bộ nhớ tạm', 'Paste from clipboard'),
                icon: const Icon(Icons.content_paste_rounded),
                onPressed: _pasteClipboard,
              ),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: DesignTokens.spacing8,
            runSpacing: DesignTokens.spacing8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.paste_rounded, size: 16),
                label: Text(l10n.tr('Dán liên kết', 'Paste link')),
                onPressed: _pasteClipboard,
              ),
              TextButton(
                onPressed: () {
                  _controller.text = ThingsboardAppConstants.defaultApiEndpoint;
                },
                child: Text(l10n.tr('Đặt lại mặc định', 'Reset default')),
              ),
              FilledButton(
                key: const Key('save-server-url-button'),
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
                child: Text(l10n.tr('Lưu máy chủ', 'Save server')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> onLoginPressed(
  BuildContext context,
  FormGroup form,
  WidgetRef ref,
  ValueNotifier<bool> loading,
) async {
  FocusScope.of(context).unfocus();
  form.markAllAsTouched();
  if (form.invalid) {
    return;
  }
  final String username = form.control('email').value.toString();
  final String password = form.control('password').value.toString();
  loading.value = true;
  try {
    await ref.read(authSessionProvider.notifier).login(username, password);
  } finally {
    if (context.mounted) {
      loading.value = false;
    }
  }
}

/// Resolves [rawUrl] against [baseUrl] and allows only `https:` URIs with a host.
Uri? resolveSafeOAuthUrl({required String baseUrl, required String rawUrl}) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;
  try {
    final base = Uri.tryParse(baseUrl.trim());
    final resolved = base?.resolve(trimmed) ?? Uri.tryParse(trimmed);
    if (resolved == null ||
        resolved.scheme != 'https' ||
        resolved.host.isEmpty) {
      return null;
    }
    return resolved;
  } on FormatException {
    return null;
  }
}

Future<void> onOauth2ButtonPressed(
  OAuth2ClientInfo client,
  BuildContext context,
  ValueNotifier<bool> loading,
  WidgetRef ref,
) async {
  FocusScope.of(context).unfocus();
  if (client.name == 'qr') {
    await context.push('/qrCodeScan');
    return;
  }
  final baseUrl = ref.read(serverConfigProvider).baseUrl;
  final resolved = resolveSafeOAuthUrl(
    baseUrl: baseUrl,
    rawUrl: client.url ?? '',
  );
  if (resolved != null) {
    final pendingOAuth = ref.read(pendingOAuthFlowProvider.notifier);
    pendingOAuth.start();
    final launched = await launchUrl(
      resolved,
      mode: LaunchMode.externalApplication,
    );
    if (launched) return;
    pendingOAuth.clear();
  }
  if (context.mounted) {
    final l10n = context.l10n;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            l10n.tr(
              'OAuth2 (${client.name}) không khả dụng',
              'OAuth2 (${client.name}) unavailable',
            ),
          ),
        ),
      );
  }
}

Future<void> onForgotPassword(BuildContext context) async {
  await context.push('/login/resetPasswordRequest');
}
