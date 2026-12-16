import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/routes/router.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/auth/login/provider/auth_provider.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_sensor_location_sheet.dart';

/// Parsed device action from a scanned QR code.
@immutable
sealed class QrDeviceAction {
  const QrDeviceAction();
}

/// Hardware device import QR containing an `ACCESS_TOKEN` (e.g. `9310A0EF99EEE02E`).
@immutable
final class QrImportByToken extends QrDeviceAction {
  const QrImportByToken({
    required this.accessToken,
    required this.suggestedName,
    this.label,
  });

  final String accessToken;
  final String suggestedName;
  final String? label;
}

/// Legacy customer device-claim QR (`claim:<name>:<secret>` or JSON `deviceName`).
@immutable
final class QrClaimDevice extends QrDeviceAction {
  const QrClaimDevice({required this.deviceName, this.secretKey});

  final String deviceName;
  final String? secretKey;
}

final RegExp _hexAccessTokenPattern = RegExp(r'^[0-9a-fA-F]{16,32}$');

/// Parses hardware SmartFlood QR stickers (`9310A0EF99EEE02E`), JSON import/claim
/// payloads, and `claim:<name>:<secret>` codes. Returns `null` for non-device codes
/// (such as ThingsBoard QR login secrets).
QrDeviceAction? parseDeviceImportQr(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  if (_hexAccessTokenPattern.hasMatch(trimmed)) {
    final token = trimmed.toUpperCase();
    return QrImportByToken(accessToken: token, suggestedName: 'FLD-$token');
  }

  if (trimmed.startsWith('claim:')) {
    final parts = trimmed.substring('claim:'.length).split(':');
    final name = parts.first.trim();
    final secret = parts.length > 1 ? parts[1].trim() : null;
    if (name.isNotEmpty) {
      return QrClaimDevice(deviceName: name, secretKey: secret);
    }
  }

  if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final token =
            (decoded['accessToken'] as String?)?.trim() ??
            (decoded['token'] as String?)?.trim();
        final name =
            (decoded['deviceName'] as String?)?.trim() ??
            (decoded['name'] as String?)?.trim();
        final label = (decoded['label'] as String?)?.trim();
        if (token != null && token.isNotEmpty) {
          return QrImportByToken(
            accessToken: token,
            suggestedName: (name != null && name.isNotEmpty)
                ? name
                : 'FLD-${token.toUpperCase()}',
            label: label,
          );
        }
        final secret = (decoded['secretKey'] as String?)?.trim();
        if (name != null && name.isNotEmpty) {
          return QrClaimDevice(deviceName: name, secretKey: secret);
        }
      }
    } catch (_) {
      // Not JSON; fall through to QR login handling.
    }
  }

  return null;
}

/// Live QR code scanner for hardware device import (`POST /api/device?accessToken=...`),
/// customer device claiming (`POST /api/customer/device/{name}/claim`), and
/// ThingsBoard PE QR login (`GET /api/noauth/qr/{secret}`).
class QrCodeScannerPage extends ConsumerStatefulWidget {
  const QrCodeScannerPage({
    super.key,
    this.enableCamera = true,
    this.onCodeScanned,
  });

  final bool enableCamera;
  final Future<void> Function(String rawCode)? onCodeScanned;

  @override
  ConsumerState<QrCodeScannerPage> createState() => _QrCodeScannerPageState();
}

class _QrCodeScannerPageState extends ConsumerState<QrCodeScannerPage>
    with SingleTickerProviderStateMixin {
  MobileScannerController? _scannerController;
  late final AnimationController _laserController;
  late final Animation<Offset> _laserSlide;
  bool _processing = false;
  bool _torchOn = false;
  String? _statusMessage;
  bool _isError = false;
  TbDeviceInfo? _importedDevice;
  String? _importedToken;
  bool _importedAlreadyExisted = false;

  @override
  void initState() {
    super.initState();
    if (widget.enableCamera) {
      _scannerController = MobileScannerController();
    }
    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _laserSlide = _laserController.drive(
      Tween<Offset>(
        begin: const Offset(0, -0.42),
        end: const Offset(0, 0.42),
      ).chain(CurveTween(curve: Curves.easeInOut)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _laserController.stop();
    } else if (!_laserController.isAnimating) {
      _laserController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _laserController.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> handleScannedPayload(String rawCode) async {
    final trimmed = rawCode.trim();
    if (_processing || trimmed.isEmpty) return;
    final l10n = context.l10n;
    final isSignedIn =
        ref.read(authSessionProvider).valueOrNull is AuthAuthenticated;

    setState(() {
      _processing = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      if (widget.onCodeScanned != null) {
        await widget.onCodeScanned!(trimmed);
        return;
      }

      final action = parseDeviceImportQr(trimmed);
      if (action is QrImportByToken) {
        if (!isSignedIn) {
          setState(() {
            _statusMessage = l10n.tr(
              'Vui lòng đăng nhập để nhập thiết bị từ mã QR',
              'Please sign in before importing a device from QR',
            );
            _isError = true;
          });
          return;
        }
        final repo = ref.read(deviceRepositoryProvider);
        final existing = await repo.findDeviceByAccessToken(action.accessToken);
        if (!mounted) return;
        if (existing != null) {
          setState(() {
            _importedDevice = existing;
            _importedToken = action.accessToken;
            _importedAlreadyExisted = true;
            _statusMessage = l10n.tr(
              'Thiết bị đã tồn tại: ${existing.name} (giữ nguyên tên và dữ liệu)',
              'Device already exists: ${existing.name} (name & telemetry preserved)',
            );
            _isError = false;
          });
          return;
        }

        final created = await repo.importDeviceByAccessToken(
          accessToken: action.accessToken,
          name: action.suggestedName,
          label: action.label,
        );
        if (!mounted) return;
        ref.invalidate(devicesListProvider);
        ref.invalidate(deviceProfilesListProvider);
        ref.invalidate(deviceProfileCountsProvider);
        ref.invalidate(sensorMapControllerProvider);
        setState(() {
          _importedDevice = created;
          _importedToken = action.accessToken;
          _importedAlreadyExisted = false;
          _statusMessage = l10n.tr(
            'Đã nhập thiết bị ${created.name}. Hãy lấy vị trí để tự động đặt tên.',
            'Imported device ${created.name}. Set location to auto-rename.',
          );
          _isError = false;
        });
        return;
      }

      if (action is QrClaimDevice) {
        final result = await ref
            .read(deviceRepositoryProvider)
            .claimDevice(action.deviceName, secretKey: action.secretKey);
        if (!mounted) return;
        setState(() {
          _importedDevice = result.device;
          _importedToken = null;
          _statusMessage = l10n.tr(
            'Đã nhận thiết bị (${result.response})',
            'Device claimed (${result.response})',
          );
          _isError = false;
        });
        return;
      }

      if (isSignedIn) {
        setState(() {
          _statusMessage = l10n.tr(
            'Mã QR không phải mã nhận thiết bị hợp lệ',
            'QR code is not a valid device claim code',
          );
          _isError = true;
        });
        return;
      }

      await ref.read(authSessionProvider.notifier).loginWithQrSecret(trimmed);
      if (!mounted) return;
      final authAfter = ref.read(authSessionProvider);
      if (authAfter.hasError) {
        final error = authAfter.error;
        setState(() {
          _statusMessage = error is TbFailure
              ? error.message
              : error.toString();
          _isError = true;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e is TbFailure ? e.message : e.toString();
        _isError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _processing = false;
        });
      }
    }
  }

  Future<void> _openLocationSetup() async {
    final device = _importedDevice;
    if (device == null) return;
    final saved = await showTbSensorLocationSheet(
      context,
      deviceId: device.id,
      deviceName: device.name,
      autoRenameByDefault: !_importedAlreadyExisted,
    );
    if (!mounted || saved != true) return;

    final l10n = context.l10n;
    try {
      final updated = await ref
          .read(deviceRepositoryProvider)
          .getDeviceInfo(device.id);
      if (!mounted) return;
      setState(() {
        _importedDevice = updated;
        _statusMessage = l10n.tr(
          'Đã cập nhật vị trí và tên thiết bị: ${updated.name}',
          'Updated device location & name: ${updated.name}',
        );
        _isError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = l10n.tr(
          'Đã lưu vị trí thiết bị',
          'Device location saved',
        );
        _isError = false;
      });
    }
  }

  void _resetForNextScan() {
    setState(() {
      _importedDevice = null;
      _importedToken = null;
      _importedAlreadyExisted = false;
      _statusMessage = null;
      _isError = false;
    });
  }

  Future<void> _toggleTorch() async {
    final controller = _scannerController;
    if (controller == null) return;
    try {
      await controller.toggleTorch();
      if (mounted) {
        setState(() {
          _torchOn = !_torchOn;
        });
      }
    } catch (_) {
      // Torch unavailable on simulator/device.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isSignedIn =
        ref.watch(authSessionProvider).valueOrNull is AuthAuthenticated;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.tr('Đóng trình quét', 'Close scanner'),
          constraints: const BoxConstraints(
            minWidth: DesignTokens.minTouchTarget,
            minHeight: DesignTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.close),
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            if (router != null && router.canPop()) {
              router.pop();
            } else if (router != null) {
              router.go(isSignedIn ? AppRoutes.devices : AppRoutes.login);
            }
          },
        ),
        title: Text(
          isSignedIn
              ? l10n.tr('Quét QR nhập thiết bị', 'Scan QR to Import Device')
              : l10n.tr('Quét mã QR', 'Scan QR code'),
        ),
        actions: [
          IconButton(
            tooltip: _torchOn
                ? l10n.tr('Tắt đèn flash', 'Turn off torch')
                : l10n.tr('Bật đèn flash', 'Turn on torch'),
            constraints: const BoxConstraints(
              minWidth: DesignTokens.minTouchTarget,
              minHeight: DesignTokens.minTouchTarget,
            ),
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            if (widget.enableCamera && _scannerController != null)
              Positioned.fill(
                child: MobileScanner(
                  controller: _scannerController,
                  onDetect: (capture) {
                    if (_importedDevice != null || _processing) return;
                    for (final barcode in capture.barcodes) {
                      final raw = barcode.rawValue;
                      if (raw != null && raw.isNotEmpty) {
                        handleScannedPayload(raw);
                        break;
                      }
                    }
                  },
                  errorBuilder: (context, error) {
                    return ColoredBox(color: scheme.surfaceContainerLowest);
                  },
                ),
              ),
            Center(
              child: SingleChildScrollView(
                padding: DesignTokens.paddingLarge,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 220,
                      height: 220,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: scheme.primary,
                                width: 2.5,
                              ),
                              borderRadius: DesignTokens.borderRadiusXl,
                            ),
                            child: Center(
                              child: TbIcon(
                                TbIconKind.qrFrame,
                                size: 64,
                                color: scheme.primary,
                                semanticLabel: l10n.tr('Khung QR', 'QR frame'),
                              ),
                            ),
                          ),
                          if (!disableAnimations && _importedDevice == null)
                            SlideTransition(
                              position: _laserSlide,
                              child: Container(
                                width: 184,
                                height: 2.5,
                                decoration: BoxDecoration(
                                  color: scheme.tertiary,
                                  borderRadius: DesignTokens.borderRadiusRound,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DesignTokens.spacing16),
                    Text(
                      isSignedIn
                          ? l10n.tr(
                              'Quét mã QR trên tem thiết bị để nhập vào hệ thống',
                              'Scan the device sticker QR code to import it',
                            )
                          : l10n.tr(
                              'Căn chỉnh mã QR để đăng nhập hoặc nhận thiết bị',
                              'Align QR code to sign in or claim device',
                            ),
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: DesignTokens.spacing12),
                      Container(
                        key: const Key('qr-status-banner'),
                        padding: DesignTokens.paddingSmall,
                        decoration: BoxDecoration(
                          color: _isError
                              ? scheme.errorContainer
                              : scheme.secondaryContainer,
                          borderRadius: DesignTokens.borderRadiusMedium,
                        ),
                        child: Text(
                          _statusMessage!,
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: _isError
                                ? scheme.onErrorContainer
                                : scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                    if (_importedDevice != null) ...[
                      const SizedBox(height: DesignTokens.spacing16),
                      Card(
                        key: const Key('qr-imported-device-card'),
                        child: Padding(
                          padding: DesignTokens.cardPadding,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _importedDevice!.name,
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (_importedToken != null) ...[
                                const SizedBox(height: DesignTokens.spacing4),
                                Text(
                                  'Token: $_importedToken',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: DesignTokens.spacing12),
                              FilledButton.icon(
                                key: const Key('qr-set-location-button'),
                                onPressed: _openLocationSetup,
                                icon: const Icon(Icons.my_location),
                                label: Text(
                                  l10n.tr(
                                    'Lấy vị trí & Đặt tên tự động',
                                    'Set Location & Auto-Rename',
                                  ),
                                ),
                              ),
                              const SizedBox(height: DesignTokens.spacing8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      key: const Key('qr-open-device-button'),
                                      onPressed:
                                          _importedDevice!.id.trim().isEmpty
                                          ? null
                                          : () {
                                              final id = _importedDevice!.id
                                                  .trim();
                                              GoRouter.maybeOf(context)?.go(
                                                AppRoutes.deviceDetailsPath(id),
                                              );
                                            },
                                      child: Text(
                                        l10n.tr('Mở thiết bị', 'Open Device'),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: DesignTokens.spacing8),
                                  Expanded(
                                    child: OutlinedButton(
                                      key: const Key('qr-scan-another-button'),
                                      onPressed: _resetForNextScan,
                                      child: Text(
                                        l10n.tr('Quét tiếp', 'Scan Another'),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: DesignTokens.spacing20),
                    Wrap(
                      spacing: DesignTokens.spacing8,
                      runSpacing: DesignTokens.spacing8,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('qr-paste-code-button'),
                          onPressed: _processing
                              ? null
                              : () async {
                                  final clip = await Clipboard.getData(
                                    Clipboard.kTextPlain,
                                  );
                                  if (!mounted) return;
                                  final text = clip?.text?.trim() ?? '';
                                  if (text.isNotEmpty) {
                                    handleScannedPayload(text);
                                  } else {
                                    setState(() {
                                      _statusMessage = l10n.tr(
                                        'Bộ nhớ tạm trống',
                                        'Clipboard is empty',
                                      );
                                      _isError = true;
                                    });
                                  }
                                },
                          icon: const Icon(Icons.paste_rounded, size: 16),
                          label: Text(
                            l10n.tr('Dán mã / token', 'Paste token / code'),
                          ),
                        ),
                        if (!kReleaseMode) ...[
                          FilledButton.tonalIcon(
                            key: const Key('qr-simulate-login-button'),
                            onPressed: _processing
                                ? null
                                : () => handleScannedPayload(
                                    'demo-qr-login-secret',
                                  ),
                            icon: TbIcon(
                              TbIconKind.qrFrame,
                              size: DesignTokens.iconSmall,
                              color: scheme.onSecondaryContainer,
                            ),
                            label: Text(
                              l10n.tr(
                                'Mô phỏng đăng nhập QR',
                                'Simulate QR login',
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('qr-simulate-claim-button'),
                            onPressed: _processing
                                ? null
                                : () => handleScannedPayload(
                                    'claim:SN-001:secret-key',
                                  ),
                            icon: TbIcon(
                              TbIconKind.sensorNode,
                              size: DesignTokens.iconSmall,
                              color: scheme.primary,
                            ),
                            label: Text(
                              l10n.tr('Nhận thiết bị mẫu', 'Claim demo device'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
