import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/config/l10n/tb_localizations.dart';
import 'package:thingsboard_democloud_app/config/themes/design_tokens.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';

/// Opens a keyboard-safe M3 modal sheet to view or edit `SERVER_SCOPE`
/// `latitude`, `longitude`, `address`, and `province` attributes for a sensor.
Future<bool?> showTbSensorLocationSheet(
  BuildContext context, {
  required String deviceId,
  required String deviceName,
  SensorGeoPoint? currentGeoPoint,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _TbSensorLocationSheet(
      deviceId: deviceId,
      deviceName: deviceName,
      currentGeoPoint: currentGeoPoint,
    ),
  );
}

class _TbSensorLocationSheet extends ConsumerStatefulWidget {
  const _TbSensorLocationSheet({
    required this.deviceId,
    required this.deviceName,
    this.currentGeoPoint,
  });

  final String deviceId;
  final String deviceName;
  final SensorGeoPoint? currentGeoPoint;

  @override
  ConsumerState<_TbSensorLocationSheet> createState() =>
      _TbSensorLocationSheetState();
}

class _TbSensorLocationSheetState
    extends ConsumerState<_TbSensorLocationSheet> {
  late final TextEditingController _latController;
  late final TextEditingController _lonController;
  late final TextEditingController _addressController;
  VietnamAdminUnit? _selectedProvince;
  String? _validationError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final geo = widget.currentGeoPoint;
    _latController = TextEditingController(
      text: geo != null ? geo.latitude.toStringAsFixed(6) : '',
    );
    _lonController = TextEditingController(
      text: geo != null ? geo.longitude.toStringAsFixed(6) : '',
    );
    _addressController = TextEditingController(text: geo?.address ?? '');
    if (geo != null) {
      _selectedProvince =
          findVietnamAdminUnit(geo.address) ??
          nearestVietnamAdminUnit(geo.latitude, geo.longitude);
    }
  }

  @override
  void dispose() {
    _latController.dispose();
    _lonController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final lat = double.tryParse(_latController.text.trim());
    final lon = double.tryParse(_lonController.text.trim());

    if (lat == null || lat < -90 || lat > 90) {
      setState(
        () => _validationError = l10n.tr(
          'Vĩ độ phải nằm trong khoảng -90 đến 90',
          'Latitude must be between -90 and 90',
        ),
      );
      return;
    }
    if (lon == null || lon < -180 || lon > 180) {
      setState(
        () => _validationError = l10n.tr(
          'Kinh độ phải nằm trong khoảng -180 đến 180',
          'Longitude must be between -180 and 180',
        ),
      );
      return;
    }

    setState(() {
      _validationError = null;
      _saving = true;
    });

    try {
      await ref
          .read(sensorMapControllerProvider.notifier)
          .saveSensorCoordinates(
            deviceId: widget.deviceId,
            latitude: lat,
            longitude: lon,
            address: _addressController.text.trim(),
            province: _selectedProvince?.nameVi,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _validationError = l10n.tr(
          'Không thể lưu tọa độ cảm biến',
          'Could not save sensor location attributes',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          DesignTokens.spacing16,
          DesignTokens.spacing8,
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.tr('Vị trí cảm biến', 'Sensor Location'),
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.deviceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacing16),
              DropdownButtonFormField<VietnamAdminUnit>(
                key: const Key('sensor-province-dropdown'),
                initialValue: _selectedProvince,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.tr(
                    'Tỉnh / Thành phố (34 đơn vị)',
                    'Vietnam City / Province (34)',
                  ),
                ),
                items: [
                  for (final unit in vietnamAdminUnits)
                    DropdownMenuItem<VietnamAdminUnit>(
                      value: unit,
                      child: Text(
                        unit.localizedName(isVi: l10n.isVi),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (unit) {
                  setState(() {
                    _selectedProvince = unit;
                    if (unit != null) {
                      _latController.text = unit.latitude.toStringAsFixed(6);
                      _lonController.text = unit.longitude.toStringAsFixed(6);
                      if (_addressController.text.trim().isEmpty) {
                        _addressController.text = unit.localizedName(
                          isVi: l10n.isVi,
                        );
                      }
                    }
                  });
                },
              ),
              const SizedBox(height: DesignTokens.spacing12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('sensor-lat-input'),
                      controller: _latController,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.tr('Vĩ độ', 'Latitude'),
                        hintText: '21.0069',
                      ),
                    ),
                  ),
                  const SizedBox(width: DesignTokens.spacing12),
                  Expanded(
                    child: TextField(
                      key: const Key('sensor-lon-input'),
                      controller: _lonController,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.tr('Kinh độ', 'Longitude'),
                        hintText: '105.7924',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignTokens.spacing12),
              TextField(
                key: const Key('sensor-address-input'),
                controller: _addressController,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: l10n.tr(
                    'Địa điểm / Tuyến đường',
                    'Location / Street',
                  ),
                  hintText: 'Tran Duy Hung - Pham Hung',
                ),
              ),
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
                  key: const Key('sensor-location-save-btn'),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.place_outlined),
                  label: Text(
                    _saving
                        ? l10n.tr('Đang lưu...', 'Saving...')
                        : l10n.tr('Lưu tọa độ máy chủ', 'Save Server Location'),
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
