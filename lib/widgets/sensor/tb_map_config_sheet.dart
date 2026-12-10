import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/map_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/map_config_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';

/// Opens a Material 3 modal bottom sheet (`useRootNavigator: true`) to configure
/// the active map tile provider, optional secure API key, and custom tile URLs.
Future<bool?> showTbMapConfigSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => const _TbMapConfigSheet(),
  );
}

class _TbMapConfigSheet extends ConsumerStatefulWidget {
  const _TbMapConfigSheet();

  @override
  ConsumerState<_TbMapConfigSheet> createState() => _TbMapConfigSheetState();
}

class _TbMapConfigSheetState extends ConsumerState<_TbMapConfigSheet> {
  late MapTileProviderType _selectedProvider;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _customLightController;
  late final TextEditingController _customDarkController;
  bool _obscureApiKey = true;
  bool _saving = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final current = ref.read(mapConfigProvider);
    _selectedProvider = current.provider;
    _apiKeyController = TextEditingController(text: current.apiKey);
    _customLightController = TextEditingController(
      text: current.customLightUrl,
    );
    _customDarkController = TextEditingController(text: current.customDarkUrl);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _customLightController.dispose();
    _customDarkController.dispose();
    super.dispose();
  }

  Future<void> _pasteApiKey() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _apiKeyController.text = text;
      _validationError = null;
    });
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final keyText = _apiKeyController.text.trim();
    final lightText = _customLightController.text.trim();
    final darkText = _customDarkController.text.trim();

    if (_selectedProvider.requiresApiKey && keyText.isEmpty) {
      setState(() {
        _validationError = l10n.tr(
          '${_selectedProvider.displayLabel} yêu cầu khóa API',
          '${_selectedProvider.displayLabel} requires an API key',
        );
      });
      return;
    }

    if (_selectedProvider == MapTileProviderType.custom) {
      if (!MapConfigState.isValidTileTemplate(lightText)) {
        setState(() {
          _validationError = l10n.tr(
            'URL bản đồ phải bắt đầu bằng https:// và chứa {z}, {x}, {y}',
            'Tile URL must start with https:// and include {z}, {x}, and {y}',
          );
        });
        return;
      }
      if (darkText.isNotEmpty &&
          !MapConfigState.isValidTileTemplate(darkText)) {
        setState(() {
          _validationError = l10n.tr(
            'URL bản đồ tối phải bắt đầu bằng https:// và chứa {z}, {x}, {y}',
            'Dark tile URL must start with https:// and include {z}, {x}, and {y}',
          );
        });
        return;
      }
      if ((lightText.contains('{apiKey}') || darkText.contains('{apiKey}')) &&
          keyText.isEmpty) {
        setState(() {
          _validationError = l10n.tr(
            'Vui lòng nhập khóa API cho biến {apiKey}',
            'Enter an API key for the {apiKey} placeholder',
          );
        });
        return;
      }
    }

    setState(() {
      _validationError = null;
      _saving = true;
    });

    try {
      await ref
          .read(mapConfigProvider.notifier)
          .saveConfig(
            provider: _selectedProvider,
            apiKey: keyText,
            customLightUrl: lightText,
            customDarkUrl: darkText,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _validationError = l10n.tr(
          'Không thể lưu cấu hình bản đồ',
          'Could not save map configuration',
        );
      });
    }
  }

  String _providerLabel(MapTileProviderType p, TbStrings l10n) => switch (p) {
    MapTileProviderType.custom => l10n.tr('URL tùy chỉnh', p.displayLabel),
    _ => p.displayLabel,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing4,
          DesignTokens.spacing16,
          MediaQuery.viewInsetsOf(context).bottom + DesignTokens.spacing24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TbIcon(
                    TbIconKind.gpsTracker,
                    size: DesignTokens.iconMedium,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: Text(
                      l10n.mapProviderAndApi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacing12),
              Wrap(
                spacing: DesignTokens.spacing8,
                runSpacing: DesignTokens.spacing8,
                children: [
                  for (final p in MapTileProviderType.values)
                    ChoiceChip(
                      key: Key('map-provider-chip-${p.storageId}'),
                      label: Text(_providerLabel(p, l10n)),
                      selected: _selectedProvider == p,
                      onSelected: (_) {
                        setState(() {
                          _selectedProvider = p;
                          _validationError = null;
                        });
                      },
                    ),
                ],
              ),
              if (_selectedProvider.supportsApiKey) ...[
                const SizedBox(height: DesignTokens.spacing16),
                TextField(
                  key: const Key('map-api-key-input'),
                  controller: _apiKeyController,
                  obscureText: _obscureApiKey,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: _selectedProvider.requiresApiKey
                        ? l10n.tr(
                            'Khóa API / Token bản đồ',
                            'Map API Key / Token',
                          )
                        : l10n.tr(
                            'Khóa API bản đồ (tùy chọn)',
                            'Map API Key (optional)',
                          ),
                    hintText: _selectedProvider == MapTileProviderType.mapbox
                        ? 'pk.eyJ1Ijoi...'
                        : l10n.tr('Nhập khóa API', 'Enter provider API key'),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: _obscureApiKey
                              ? l10n.tr('Hiện khóa', 'Show key')
                              : l10n.tr('Ẩn khóa', 'Hide key'),
                          constraints: const BoxConstraints(
                            minWidth: DesignTokens.minTouchTarget,
                            minHeight: DesignTokens.minTouchTarget,
                          ),
                          icon: Icon(
                            _obscureApiKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() => _obscureApiKey = !_obscureApiKey);
                          },
                        ),
                        IconButton(
                          tooltip: l10n.tr('Dán khóa', 'Paste key'),
                          constraints: const BoxConstraints(
                            minWidth: DesignTokens.minTouchTarget,
                            minHeight: DesignTokens.minTouchTarget,
                          ),
                          icon: const Icon(Icons.content_paste_rounded),
                          onPressed: _pasteApiKey,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_selectedProvider == MapTileProviderType.custom) ...[
                const SizedBox(height: DesignTokens.spacing12),
                TextField(
                  key: const Key('map-custom-light-url-input'),
                  controller: _customLightController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.tr('Mẫu URL bản đồ', 'Tile URL Template'),
                    hintText:
                        'https://tiles.example.com/{z}/{x}/{y}.png?key={apiKey}',
                  ),
                ),
                const SizedBox(height: DesignTokens.spacing12),
                TextField(
                  key: const Key('map-custom-dark-url-input'),
                  controller: _customDarkController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.tr(
                      'URL bản đồ tối (tùy chọn)',
                      'Dark Tile URL (optional)',
                    ),
                    hintText:
                        'https://tiles.example.com/dark/{z}/{x}/{y}.png?key={apiKey}',
                  ),
                ),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: DesignTokens.spacing8),
                Text(
                  _validationError!,
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: DesignTokens.spacing16),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: DesignTokens.minTouchTarget,
                ),
                child: FilledButton.icon(
                  key: const Key('map-config-save-btn'),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    _saving
                        ? l10n.tr('Đang lưu...', 'Saving...')
                        : l10n.tr('Lưu cấu hình bản đồ', 'Save Map API'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
