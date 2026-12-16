import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

/// Logical grouping of `SmartFlood` (`SHARED_SCOPE`) configuration parameters.
enum SmartFloodFieldGroup {
  installation,
  measurementIntervals,
  bufferUploadIntervals,
  thresholdsAndWatch,
  networkBackoff,
}

/// Specification for a single `SmartFlood` (`SHARED_SCOPE`) parameter.
@immutable
class SmartFloodFieldSpec {
  const SmartFloodFieldSpec({
    required this.key,
    required this.group,
    required this.labelVi,
    required this.labelEn,
    required this.sampleValue,
    required this.activeKeys,
    this.unit = '',
    this.rangeHint = '',
    this.isNumeric = true,
    this.isInteger = false,
    this.isOptional = false,
    this.min,
    this.max,
    this.minExclusive = false,
  });

  final String key;
  final SmartFloodFieldGroup group;
  final String labelVi;
  final String labelEn;
  final String sampleValue;
  final List<String> activeKeys;
  final String unit;
  final String rangeHint;
  final bool isNumeric;
  final bool isInteger;
  final bool isOptional;
  final num? min;
  final num? max;
  final bool minExclusive;

  String label({required bool isVi}) => isVi ? labelVi : labelEn;

  /// Validates [rawText] against this field's type and value bounds.
  /// Returns `null` when valid, or a localized concise error message.
  String? validateValue(String rawText, {required bool isVi}) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      if (isOptional) return null;
      return isVi ? 'Bắt buộc nhập' : 'Required';
    }
    if (!isNumeric) {
      return null;
    }

    if (isInteger) {
      final parsedInt = int.tryParse(trimmed);
      if (parsedInt == null) {
        return isVi ? 'Phải là số nguyên' : 'Must be an integer';
      }
      return _checkBounds(parsedInt, isVi: isVi);
    }

    final parsedNum = num.tryParse(trimmed);
    if (parsedNum == null || parsedNum.isNaN || parsedNum.isInfinite) {
      return isVi ? 'Phải là số hợp lệ' : 'Must be a valid number';
    }
    return _checkBounds(parsedNum, isVi: isVi);
  }

  String? _checkBounds(num value, {required bool isVi}) {
    if (min != null) {
      if (minExclusive && value <= min!) {
        return isVi
            ? 'Phải > ${_fmtNum(min!)} (tối đa ${_fmtNum(max ?? value)})'
            : 'Must be > ${_fmtNum(min!)}${max != null ? ' and <= ${_fmtNum(max!)}' : ''}';
      }
      if (!minExclusive && value < min!) {
        return isVi ? 'Cho phép: $rangeHint' : 'Allowed range: $rangeHint';
      }
    }
    if (max != null && value > max!) {
      if (min != null && minExclusive) {
        return isVi
            ? 'Phải > ${_fmtNum(min!)} và <= ${_fmtNum(max!)}'
            : 'Must be > ${_fmtNum(min!)} and <= ${_fmtNum(max!)}';
      }
      return isVi ? 'Cho phép: $rangeHint' : 'Allowed range: $rangeHint';
    }
    return null;
  }

  /// Parses [rawText] into a JSON-serializable scalar (`int`, `double`, or `String`),
  /// or returns `null` for empty optional fields.
  Object? parseWireValue(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;
    if (!isNumeric) return trimmed;
    if (isInteger) return int.parse(trimmed);
    final asInt = int.tryParse(trimmed);
    if (asInt != null) return asInt;
    return double.parse(trimmed);
  }

  static String _fmtNum(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();
}

/// Validation result for a full `SmartFlood` form submission.
@immutable
class SmartFloodValidationResult {
  const SmartFloodValidationResult({
    this.fieldErrors = const {},
    this.orderingErrors = const [],
  });

  final Map<String, String> fieldErrors;
  final List<String> orderingErrors;

  bool get isValid => fieldErrors.isEmpty && orderingErrors.isEmpty;
}

/// Domain model, metadata, validation, and payload builder for `SmartFlood` devices.
@immutable
class SmartFloodConfig {
  const SmartFloodConfig._();

  static const String profileName = 'SmartFlood';
  static const String cfgVerKey = 'cfg_ver';
  static const String activeCfgVerKey = 'active_cfg_ver';
  static const String rebootReqIdKey = 'reboot_req_id';

  static const int defaultCfgVer = 71;
  static const int defaultRebootReqId = 8;

  /// All 21 editable `SHARED_SCOPE` parameters defined in `doc_v1.md` §1.
  static const List<SmartFloodFieldSpec> fields = [
    // 1. Installation & Preset
    SmartFloodFieldSpec(
      key: 'type_name',
      group: SmartFloodFieldGroup.installation,
      labelVi: 'Bộ cấu hình (type_name)',
      labelEn: 'Preset Name (type_name)',
      sampleValue: 'lu_quet',
      activeKeys: ['active_type'],
      isNumeric: false,
      rangeHint: 'lu_quet',
    ),
    SmartFloodFieldSpec(
      key: 'install_height_cm',
      group: SmartFloodFieldGroup.installation,
      labelVi: 'Chiều cao lắp đặt',
      labelEn: 'Install Height',
      sampleValue: '200',
      activeKeys: ['active_install_height_cm'],
      unit: 'cm',
      rangeHint: '0 – 600 cm',
      min: 0,
      max: 600,
    ),
    SmartFloodFieldSpec(
      key: 'sample_count',
      group: SmartFloodFieldGroup.installation,
      labelVi: 'Số lần đo mỗi chu kì',
      labelEn: 'Samples per Cycle',
      sampleValue: '5',
      activeKeys: ['active_sample_count'],
      isInteger: true,
      rangeHint: '1 – 10',
      min: 1,
      max: 10,
    ),

    // 2. Measurement Intervals
    SmartFloodFieldSpec(
      key: 'interval_emergency_s',
      group: SmartFloodFieldGroup.measurementIntervals,
      labelVi: 'Chu kì đo KHẨN CẤP',
      labelEn: 'EMERGENCY Measure Interval',
      sampleValue: '60',
      activeKeys: ['active_interval_emergency_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '30 – 86400 s',
      min: 30,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'watch_measure_interval_s',
      group: SmartFloodFieldGroup.measurementIntervals,
      labelVi: 'Chu kì đo THEO DÕI (WATCH)',
      labelEn: 'WATCH Measure Interval',
      sampleValue: '120',
      activeKeys: ['active_watch_measure_interval_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '30 – 86400 s',
      min: 30,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'interval_normal_s',
      group: SmartFloodFieldGroup.measurementIntervals,
      labelVi: 'Chu kì đo BÌNH THƯỜNG',
      labelEn: 'NORMAL Measure Interval',
      sampleValue: '180',
      activeKeys: ['active_interval_normal_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),

    // 3. Buffer & Upload Intervals
    SmartFloodFieldSpec(
      key: 'log_interval_watch_s',
      group: SmartFloodFieldGroup.bufferUploadIntervals,
      labelVi: 'Chu kì lưu đệm WATCH',
      labelEn: 'WATCH Buffer Interval',
      sampleValue: '60',
      activeKeys: ['active_log_interval_watch_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'log_interval_s',
      group: SmartFloodFieldGroup.bufferUploadIntervals,
      labelVi: 'Chu kì lưu đệm NORMAL',
      labelEn: 'NORMAL Buffer Interval',
      sampleValue: '90',
      activeKeys: ['active_log_interval_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'upload_interval_s',
      group: SmartFloodFieldGroup.bufferUploadIntervals,
      labelVi: 'Chu kì gửi dữ liệu lên server',
      labelEn: 'Upload Interval',
      sampleValue: '900',
      activeKeys: ['active_upload_interval_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),

    // 4. Emergency & Watch Thresholds
    SmartFloodFieldSpec(
      key: 'threshold_pct',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: 'Ngưỡng mực nước khẩn cấp',
      labelEn: 'Emergency Water Level (%)',
      sampleValue: '90',
      activeKeys: ['active_threshold_pct'],
      unit: '%',
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'threshold_rate',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: 'Ngưỡng tốc độ dâng khẩn cấp',
      labelEn: 'Emergency Rise Rate',
      sampleValue: '2',
      activeKeys: ['active_threshold_rate'],
      unit: 'cm/min',
      rangeHint: '> 0 – 30 cm/min',
      min: 0,
      max: 30,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_calm_count',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: 'Số chu kì ổn định thoát WATCH',
      labelEn: 'Calm Cycles to Exit WATCH',
      sampleValue: '1',
      activeKeys: ['active_watch_calm_count'],
      isInteger: true,
      rangeHint: '1 – 5',
      min: 1,
      max: 5,
    ),
    SmartFloodFieldSpec(
      key: 'watch_enter_pct_of_threshold',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: '% ngưỡng mực nước vào WATCH',
      labelEn: '% of Level Threshold to Enter WATCH',
      sampleValue: '100',
      activeKeys: ['active_watch_enter_pct_of_threshold'],
      unit: '%',
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_exit_pct_of_threshold',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: '% ngưỡng mực nước thoát WATCH',
      labelEn: '% of Level Threshold to Exit WATCH',
      sampleValue: '100',
      activeKeys: ['active_watch_exit_pct_of_threshold'],
      unit: '%',
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_enter_pct_threshold_rate',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: '% tốc độ dâng vào WATCH (tuỳ chọn)',
      labelEn: '% of Rise Threshold to Enter WATCH (optional)',
      sampleValue: '',
      activeKeys: ['active_watch_enter_pct_threshold_rate'],
      unit: '%',
      isOptional: true,
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_exit_pct_threshold_rate',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: '% tốc độ dâng thoát WATCH (tuỳ chọn)',
      labelEn: '% of Rise Threshold to Exit WATCH (optional)',
      sampleValue: '',
      activeKeys: [
        'active_watch_stay_pct_threshold_rate',
        'active_watch_exit_pct_threshold_rate',
      ],
      unit: '%',
      isOptional: true,
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_rise_enter_pct',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: 'Tốc độ dâng (%) vào WATCH',
      labelEn: 'Rise Rate (%) to Enter WATCH',
      sampleValue: '100',
      activeKeys: ['active_watch_rise_enter_pct'],
      unit: '%',
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),
    SmartFloodFieldSpec(
      key: 'watch_rise_stay_pct',
      group: SmartFloodFieldGroup.thresholdsAndWatch,
      labelVi: 'Tốc độ dâng (%) thoát WATCH',
      labelEn: 'Rise Rate (%) to Exit WATCH',
      sampleValue: '5',
      activeKeys: ['active_watch_rise_stay_pct'],
      unit: '%',
      rangeHint: '> 0 – 100 %',
      min: 0,
      max: 100,
      minExclusive: true,
    ),

    // 5. Network Retry Backoff
    SmartFloodFieldSpec(
      key: 'net_backoff_1_s',
      group: SmartFloodFieldGroup.networkBackoff,
      labelVi: 'Chờ gửi lại lần 1 thất bại',
      labelEn: 'Retry Backoff #1',
      sampleValue: '900',
      activeKeys: ['active_net_backoff_1_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'net_backoff_2_s',
      group: SmartFloodFieldGroup.networkBackoff,
      labelVi: 'Chờ gửi lại lần 2 liên tiếp',
      labelEn: 'Retry Backoff #2',
      sampleValue: '3600',
      activeKeys: ['active_net_backoff_2_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),
    SmartFloodFieldSpec(
      key: 'net_backoff_max_s',
      group: SmartFloodFieldGroup.networkBackoff,
      labelVi: 'Chờ gửi lại tối đa (lần 3+)',
      labelEn: 'Max Retry Backoff (3+)',
      sampleValue: '10800',
      activeKeys: ['active_net_backoff_max_s'],
      unit: 's',
      isInteger: true,
      rangeHint: '60 – 86400 s',
      min: 60,
      max: 86400,
    ),
  ];

  static String groupTitle(SmartFloodFieldGroup group, {required bool isVi}) =>
      switch (group) {
        SmartFloodFieldGroup.installation =>
          isVi ? 'Lắp đặt & Chu kì mẫu' : 'Installation & Sampling',
        SmartFloodFieldGroup.measurementIntervals =>
          isVi ? 'Chu kì đo mực nước' : 'Measurement Intervals',
        SmartFloodFieldGroup.bufferUploadIntervals =>
          isVi ? 'Chu kì lưu đệm & Gửi dữ liệu' : 'Buffer & Upload Intervals',
        SmartFloodFieldGroup.thresholdsAndWatch =>
          isVi ? 'Ngưỡng khẩn cấp & Theo dõi' : 'Emergency & Watch Thresholds',
        SmartFloodFieldGroup.networkBackoff =>
          isVi ? 'Chờ thử lại khi lỗi mạng' : 'Network Retry Backoff',
      };

  static String? groupConstraintHint(
    SmartFloodFieldGroup group, {
    required bool isVi,
  }) => switch (group) {
    SmartFloodFieldGroup.measurementIntervals =>
      isVi
          ? 'Yêu cầu: Khẩn cấp < Theo dõi (WATCH) < Bình thường'
          : 'Rule: Emergency < WATCH < Normal',
    SmartFloodFieldGroup.bufferUploadIntervals =>
      isVi
          ? 'Yêu cầu: Lưu đệm WATCH < Lưu đệm NORMAL < Gửi server'
          : 'Rule: WATCH buffer < NORMAL buffer < Upload',
    SmartFloodFieldGroup.networkBackoff =>
      isVi
          ? 'Yêu cầu: Lần 1 < Lần 2 < Tối đa (lần 3+)'
          : 'Rule: Backoff #1 < Backoff #2 < Max (3+)',
    _ => null,
  };

  /// Extracts initial form text values from `SHARED_SCOPE` attributes,
  /// falling back to `CLIENT_SCOPE` active values or `doc_v1.md` samples when absent.
  static Map<String, String> initialFormValues({
    required List<TbAttributeEntry> sharedAttributes,
    List<TbAttributeEntry> clientAttributes = const [],
  }) {
    final sharedMap = {
      for (final attr in sharedAttributes) attr.key: _scalarString(attr.value),
    };
    final clientMap = {
      for (final attr in clientAttributes) attr.key: _scalarString(attr.value),
    };

    final hasAnySharedConfig = fields.any((f) => sharedMap.containsKey(f.key));
    final result = <String, String>{};

    for (final spec in fields) {
      final sharedVal = sharedMap[spec.key];
      if (sharedVal != null && sharedVal.isNotEmpty) {
        result[spec.key] = sharedVal;
        continue;
      }
      String? activeVal;
      for (final ak in spec.activeKeys) {
        final candidate = clientMap[ak];
        if (candidate != null && candidate.isNotEmpty) {
          activeVal = candidate;
          break;
        }
      }
      if (activeVal != null) {
        result[spec.key] = activeVal;
      } else if (!hasAnySharedConfig) {
        result[spec.key] = spec.sampleValue;
      } else {
        result[spec.key] = spec.isOptional ? '' : spec.sampleValue;
      }
    }
    return result;
  }

  /// Resolves the device-reported `CLIENT_SCOPE` `active_*` value for [spec].
  static String? activeValueFor(
    SmartFloodFieldSpec spec,
    List<TbAttributeEntry> clientAttributes,
  ) {
    for (final key in spec.activeKeys) {
      for (final attr in clientAttributes) {
        if (attr.key == key && attr.value != null) {
          final text = _scalarString(attr.value);
          if (text.isNotEmpty) return text;
        }
      }
    }
    return null;
  }

  /// Reads current integer attribute value (such as `cfg_ver`, `active_cfg_ver`, `reboot_req_id`).
  static int? readIntAttribute(List<TbAttributeEntry> attributes, String key) {
    for (final attr in attributes) {
      if (attr.key == key) {
        final v = attr.value;
        if (v is int) return v;
        if (v is num) return v.toInt();
        if (v != null) return int.tryParse(v.toString().trim());
      }
    }
    return null;
  }

  /// Validates all field bounds plus the 3 ordering constraints from `doc_v1.md` §2.
  static SmartFloodValidationResult validate(
    Map<String, String> values, {
    required bool isVi,
  }) {
    final fieldErrors = <String, String>{};
    for (final spec in fields) {
      final raw = values[spec.key] ?? '';
      final err = spec.validateValue(raw, isVi: isVi);
      if (err != null) {
        fieldErrors[spec.key] = err;
      }
    }

    final orderingErrors = <String>[];

    void checkChain(
      String k1,
      String k2,
      String k3, {
      required String messageVi,
      required String messageEn,
    }) {
      if (fieldErrors.containsKey(k1) ||
          fieldErrors.containsKey(k2) ||
          fieldErrors.containsKey(k3)) {
        return;
      }
      final v1 = num.tryParse((values[k1] ?? '').trim());
      final v2 = num.tryParse((values[k2] ?? '').trim());
      final v3 = num.tryParse((values[k3] ?? '').trim());
      if (v1 == null || v2 == null || v3 == null) return;

      if (!(v1 < v2 && v2 < v3)) {
        final msg = isVi ? messageVi : messageEn;
        orderingErrors.add(msg);
        if (!(v1 < v2)) {
          fieldErrors.putIfAbsent(k2, () => msg);
        }
        if (!(v2 < v3)) {
          fieldErrors.putIfAbsent(k3, () => msg);
        }
      }
    }

    // Rule 1: interval_emergency_s < watch_measure_interval_s < interval_normal_s
    checkChain(
      'interval_emergency_s',
      'watch_measure_interval_s',
      'interval_normal_s',
      messageVi:
          'Chu kì đo phải tăng dần: interval_emergency_s < watch_measure_interval_s < interval_normal_s',
      messageEn:
          'Measure intervals must satisfy: interval_emergency_s < watch_measure_interval_s < interval_normal_s',
    );

    // Rule 2: log_interval_watch_s < log_interval_s < upload_interval_s
    checkChain(
      'log_interval_watch_s',
      'log_interval_s',
      'upload_interval_s',
      messageVi:
          'Chu kì lưu & gửi phải tăng dần: log_interval_watch_s < log_interval_s < upload_interval_s',
      messageEn:
          'Buffer & upload intervals must satisfy: log_interval_watch_s < log_interval_s < upload_interval_s',
    );

    // Rule 3: net_backoff_1_s < net_backoff_2_s < net_backoff_max_s
    checkChain(
      'net_backoff_1_s',
      'net_backoff_2_s',
      'net_backoff_max_s',
      messageVi:
          'Thời gian chờ mạng phải tăng dần: net_backoff_1_s < net_backoff_2_s < net_backoff_max_s',
      messageEn:
          'Network backoffs must satisfy: net_backoff_1_s < net_backoff_2_s < net_backoff_max_s',
    );

    return SmartFloodValidationResult(
      fieldErrors: fieldErrors,
      orderingErrors: orderingErrors,
    );
  }

  /// Builds the `SHARED_SCOPE` payload with `cfg_ver` automatically incremented by 1.
  /// Throws [StateError] if [values] fails validation.
  static Map<String, dynamic> buildSavePayload({
    required Map<String, String> values,
    required int? currentCfgVer,
  }) {
    final check = validate(values, isVi: false);
    if (!check.isValid) {
      throw StateError('Cannot build SmartFlood payload from invalid form');
    }
    final nextCfgVer = (currentCfgVer ?? 0) + 1;
    final payload = <String, dynamic>{cfgVerKey: nextCfgVer};
    for (final spec in fields) {
      final parsed = spec.parseWireValue(values[spec.key] ?? '');
      if (parsed != null) {
        payload[spec.key] = parsed;
      }
    }
    return payload;
  }

  /// Optional `SHARED_SCOPE` keys that currently exist on the server but were
  /// cleared in [values] and must be deleted explicitly.
  static List<String> clearedOptionalKeys({
    required Map<String, String> values,
    required List<TbAttributeEntry> sharedAttributes,
  }) {
    final existingKeys = {for (final a in sharedAttributes) a.key};
    return [
      for (final spec in fields)
        if (spec.isOptional &&
            existingKeys.contains(spec.key) &&
            (values[spec.key] ?? '').trim().isEmpty)
          spec.key,
    ];
  }

  /// Builds the `SHARED_SCOPE` payload to request a device reboot by incrementing `reboot_req_id`.
  static Map<String, dynamic> buildRebootPayload({
    required int? currentRebootReqId,
  }) {
    final nextId = (currentRebootReqId ?? 0) + 1;
    return <String, dynamic>{rebootReqIdKey: nextId};
  }

  /// Human-friendly bilingual description for any `SmartFlood` telemetry or attribute key.
  static String? describeKey(String key, {required bool isVi}) {
    for (final spec in fields) {
      if (spec.key == key) return spec.label(isVi: isVi);
      if (spec.activeKeys.contains(key)) {
        final base = spec.label(isVi: isVi);
        return isVi ? '$base (đang chạy)' : '$base (active)';
      }
    }
    final pair = _extraKeyDescriptions[key];
    if (pair == null) return null;
    return isVi ? pair.vi : pair.en;
  }

  static const Map<String, ({String vi, String en})> _extraKeyDescriptions = {
    'cfg_ver': (vi: 'Phiên bản cấu hình', en: 'Config Version'),
    'active_cfg_ver': (
      vi: 'Phiên bản cấu hình đang chạy',
      en: 'Active Config Version',
    ),
    'reboot_req_id': (vi: 'Mã yêu cầu khởi động lại', en: 'Reboot Request ID'),
    'battery_mv': (vi: 'Điện áp pin (mV)', en: 'Battery Voltage (mV)'),
    'battery_pct': (vi: 'Phần trăm pin (%)', en: 'Battery (%)'),
    'current_fw_title': (vi: 'Tên firmware đang chạy', en: 'Running Firmware'),
    'current_fw_version': (
      vi: 'Phiên bản firmware đang chạy',
      en: 'Firmware Version',
    ),
    'error_1_count': (vi: 'Lỗi cảm biến mã 1', en: 'Sensor Error #1 Count'),
    'error_2_count': (vi: 'Lỗi cảm biến mã 2', en: 'Sensor Error #2 Count'),
    'error_3_count': (vi: 'Lỗi cảm biến mã 3', en: 'Sensor Error #3 Count'),
    'error_4_count': (vi: 'Lỗi cảm biến mã 4', en: 'Sensor Error #4 Count'),
    'has_outlier': (vi: 'Số mẫu nhiễu', en: 'Outlier Count'),
    'rate_of_rise_cm_per_min': (
      vi: 'Tốc độ nước dâng (cm/phút)',
      en: 'Rise Rate (cm/min)',
    ),
    'report_type': (vi: 'Chế độ báo cáo', en: 'Report Mode'),
    'rssi_dbm': (vi: 'Cường độ sóng (dBm)', en: 'Signal RSSI (dBm)'),
    'temperature_c': (vi: 'Nhiệt độ mạch (°C)', en: 'Board Temp (°C)'),
    'valid_count': (vi: 'Số lần đo hợp lệ', en: 'Valid Samples'),
    'water_distance_cm': (
      vi: 'Khoảng cách mặt nước (cm)',
      en: 'Water Distance (cm)',
    ),
    'water_level_cm': (vi: 'Mực nước (cm)', en: 'Water Level (cm)'),
    'water_level_pct': (vi: 'Mực nước (%)', en: 'Water Level (%)'),
  };

  static String _scalarString(Object? value) {
    if (value == null) return '';
    if (value is double && value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString().trim();
  }
}
