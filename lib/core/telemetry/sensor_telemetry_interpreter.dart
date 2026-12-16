import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/widgets/icons/tb_icons.dart';

/// Semantic operational tone for sensor readings & map pins (paired with icons + labels).
enum SensorReadingTone { normal, watch, critical, offline }

/// Geographic coordinate + human-readable street/site subtitle for a sensor.
@immutable
class SensorGeoPoint {
  const SensorGeoPoint({
    required this.latitude,
    required this.longitude,
    this.address,
    this.ward,
  });

  final double latitude;
  final double longitude;
  final String? address;
  final String? ward;

  String get formattedCoordinates =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}

/// Simplified water/flood level + rate-of-rise model for the visual cylinder gauge.
@immutable
class WaterLevelSummary {
  const WaterLevelSummary({
    required this.key,
    required this.levelValue,
    required this.unit,
    required this.watchThreshold,
    required this.dangerThreshold,
    required this.tone,
    this.rateOfRisePerHour,
    this.rateUnit,
  });

  final String key;
  final double levelValue;
  final String unit;
  final double watchThreshold;
  final double dangerThreshold;
  final SensorReadingTone tone;
  final double? rateOfRisePerHour;
  final String? rateUnit;

  String get formattedLevel =>
      '${_formatCleanNumber(levelValue, maxDecimals: unit == 'm' ? 2 : 0)} $unit'
          .trim();

  String? get formattedRisingRate {
    final rate = rateOfRisePerHour;
    if (rate == null) return null;
    final resolvedRateUnit = rateUnit ?? '$unit/1h';
    final isPerMinute =
        resolvedRateUnit.contains('min') || resolvedRateUnit.contains('phút');
    final rounded = _formatCleanNumber(
      rate.abs(),
      maxDecimals: unit == 'm' ? 2 : (isPerMinute ? 1 : 0),
    );
    final sign = rate > 0.05
        ? '+'
        : rate < -0.05
        ? '-'
        : '';
    return '$sign$rounded $resolvedRateUnit';
  }
}

/// Battery percentage + normalized `0..100%` historical usage points.
@immutable
class BatterySummary {
  const BatterySummary({
    required this.key,
    required this.percent,
    this.rawVoltage,
    this.rawMillivolts,
    this.usageSeries = const <TbTsPoint>[],
  });

  final String key;
  final int percent;
  final double? rawVoltage;
  final int? rawMillivolts;
  final List<TbTsPoint> usageSeries;

  String get formattedPercent => '$percent%';

  String? get formattedVoltageSubtitle {
    if (rawMillivolts != null) return '$rawMillivolts mV';
    if (rawVoltage != null) return '${rawVoltage!.toStringAsFixed(2)} V';
    return null;
  }

  SensorReadingTone get tone {
    if (percent <= 15) return SensorReadingTone.critical;
    if (percent <= 30) return SensorReadingTone.watch;
    return SensorReadingTone.normal;
  }
}

/// Simplified wireless signal quality (`Good` / `Fair` / `Weak` / `Offline`).
@immutable
class SignalSummary {
  const SignalSummary({
    required this.key,
    required this.qualityLabel,
    required this.tone,
    this.rawDbm,
    this.unit = 'dBm',
  });

  final String key;
  final String qualityLabel;
  final SensorReadingTone tone;
  final int? rawDbm;
  final String unit;
}

/// Concise firmware version + OTA state summary (never rendered as a chart).
@immutable
class FirmwareSummary {
  const FirmwareSummary({
    required this.version,
    this.title,
    this.state,
    this.error,
  });

  final String version;
  final String? title;
  final String? state;
  final String? error;

  String get displayVersion =>
      version.startsWith('v') || version.startsWith('V')
      ? version
      : 'v$version';

  String get normalizedState {
    final raw = (state ?? '').trim().toUpperCase();
    if (raw.isEmpty) return 'ACTIVE';
    return raw;
  }

  SensorReadingTone get tone {
    final s = normalizedState;
    if (s == 'FAILED' || (error != null && error!.trim().isNotEmpty)) {
      return SensorReadingTone.critical;
    }
    if (s == 'DOWNLOADING' ||
        s == 'DOWNLOADED' ||
        s == 'VERIFIED' ||
        s == 'UPDATING') {
      return SensorReadingTone.watch;
    }
    return SensorReadingTone.normal;
  }
}

/// Single simplified, human-readable KPI card item.
@immutable
class SimplifiedKpiItem {
  const SimplifiedKpiItem({
    required this.key,
    required this.label,
    required this.value,
    required this.iconKind,
    this.tone = SensorReadingTone.normal,
    this.subtitle,
  });

  final String key;
  final String label;
  final String value;
  final TbIconKind iconKind;
  final SensorReadingTone tone;
  final String? subtitle;
}

/// Curated time-series curve with clean title & unit for readable charting.
@immutable
class CuratedTrendSeries {
  const CuratedTrendSeries({
    required this.key,
    required this.title,
    required this.unit,
    required this.points,
    this.watchThreshold,
    this.dangerThreshold,
  });

  final String key;
  final String title;
  final String unit;
  final List<TbTsPoint> points;
  final double? watchThreshold;
  final double? dangerThreshold;
}

/// Complete simplified telemetry interpretation for a sensor or dashboard.
@immutable
class SimplifiedTelemetrySnapshot {
  const SimplifiedTelemetrySnapshot({
    this.geoPoint,
    this.waterLevel,
    this.battery,
    this.signal,
    this.firmware,
    this.kpiItems = const <SimplifiedKpiItem>[],
    this.primaryTrends = const <CuratedTrendSeries>[],
    this.batteryUsageTrend,
    this.primaryHeadlineBadge,
    this.overallTone = SensorReadingTone.normal,
  });

  final SensorGeoPoint? geoPoint;
  final WaterLevelSummary? waterLevel;
  final BatterySummary? battery;
  final SignalSummary? signal;
  final FirmwareSummary? firmware;
  final List<SimplifiedKpiItem> kpiItems;
  final List<CuratedTrendSeries> primaryTrends;
  final CuratedTrendSeries? batteryUsageTrend;
  final String? primaryHeadlineBadge;
  final SensorReadingTone overallTone;
}

String _formatCleanNumber(double value, {int maxDecimals = 1}) {
  if (maxDecimals <= 0) {
    return value.round().toString();
  }
  final fixed = value.toStringAsFixed(maxDecimals);
  final trimmed = fixed.replaceFirst(RegExp(r'\.?0+$'), '');
  return trimmed == '-0' ? '0' : trimmed;
}

/// Domain interpreter converting noisy ThingsBoard telemetry/attributes into
/// simplified, human-readable gauges, KPIs, battery %, firmware state, and curated trends.
abstract final class SensorTelemetryInterpreter {
  static const Set<String> _latKeys = {'latitude', 'lat', 'ypos', 'y_pos'};
  static const Set<String> _lonKeys = {
    'longitude',
    'lon',
    'lng',
    'xpos',
    'x_pos',
  };
  static const Set<String> _addressKeys = {
    'address',
    'street',
    'location',
    'site',
    'intersection',
  };

  /// Extracts sensor coordinates from attributes (preferred) or telemetry.
  static SensorGeoPoint? extractGeoPoint({
    Map<String, Object?> attributes = const {},
    Map<String, TbTsPoint> latestTelemetry = const {},
    String? fallbackLabel,
  }) {
    double? findCoord(Set<String> candidates) {
      for (final entry in attributes.entries) {
        if (candidates.contains(entry.key.toLowerCase())) {
          final parsed = _parseDouble(entry.value);
          if (parsed != null) return parsed;
        }
      }
      for (final entry in latestTelemetry.entries) {
        if (candidates.contains(entry.key.toLowerCase())) {
          final parsed =
              entry.value.numericValue ?? _parseDouble(entry.value.rawValue);
          if (parsed != null) return parsed;
        }
      }
      return null;
    }

    final lat = findCoord(_latKeys);
    final lon = findCoord(_lonKeys);
    if (lat == null || lon == null) return null;
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
    if (lat == 0 && lon == 0) return null;

    String? address;
    for (final entry in attributes.entries) {
      if (_addressKeys.contains(entry.key.toLowerCase())) {
        final str = entry.value?.toString().trim();
        if (str != null && str.isNotEmpty) {
          address = str;
          break;
        }
      }
    }
    if ((address == null || address.isEmpty) &&
        fallbackLabel != null &&
        fallbackLabel.trim().isNotEmpty) {
      address = fallbackLabel.trim();
    }

    String? ward;
    for (final entry in attributes.entries) {
      if (entry.key.toLowerCase() == 'ward') {
        final str = entry.value?.toString().trim();
        if (str != null && str.isNotEmpty) {
          ward = str;
          break;
        }
      }
    }

    return SensorGeoPoint(
      latitude: lat,
      longitude: lon,
      address: address,
      ward: ward,
    );
  }

  /// Interprets latest telemetry, historical series, and attributes into a clean UI model.
  static SimplifiedTelemetrySnapshot interpret({
    required Map<String, TbTsPoint> latest,
    Map<String, List<TbTsPoint>> history = const {},
    Map<String, Object?> attributes = const {},
    String? fallbackLabel,
    String? assignedFirmwareVersion,
    String? assignedFirmwareTitle,
    bool isVi = false,
  }) {
    final geoPoint = extractGeoPoint(
      attributes: attributes,
      latestTelemetry: latest,
      fallbackLabel: fallbackLabel,
    );

    final firmware = _extractFirmware(
      latest: latest,
      attributes: attributes,
      assignedVersion: assignedFirmwareVersion,
      assignedTitle: assignedFirmwareTitle,
    );

    final waterLevel = _extractWaterLevel(
      latest: latest,
      history: history,
      attributes: attributes,
      isVi: isVi,
    );

    final battery = _extractBattery(latest: latest, history: history);
    final signal = _extractSignal(latest: latest, isVi: isVi);

    final kpis = <SimplifiedKpiItem>[];

    for (final entry in latest.entries) {
      final rawKey = entry.key;
      final normKey = _normalizeKey(rawKey);

      // Skip coordinates, firmware/software metadata, and primary water level (shown in gauge).
      if (_isCoordinateKey(normKey) || _isFirmwareKey(normKey)) {
        continue;
      }
      if (waterLevel != null && rawKey == waterLevel.key) {
        continue;
      }
      // If waterLevel gauge already displays Rising Rate, skip duplicate KPI tile.
      if (waterLevel != null &&
          waterLevel.rateOfRisePerHour != null &&
          _isRisingRateKey(normKey)) {
        continue;
      }
      // Battery and Signal are added via their normalized summaries below so multiple
      // raw keys (`battery_mv` + `battery_pct` or `vbat` + `batteryLevel`) don't duplicate.
      if (_isBatteryKey(normKey, entry.value) || _isSignalKey(normKey)) {
        continue;
      }

      final formatted = _formatProcessKpi(
        rawKey,
        normKey,
        entry.value,
        attributes: attributes,
        isVi: isVi,
      );
      if (formatted != null) {
        kpis.add(formatted);
      }
    }

    if (battery != null) {
      kpis.add(
        SimplifiedKpiItem(
          key: battery.key,
          label: isVi ? 'Pin' : 'Battery',
          value: battery.formattedPercent,
          iconKind: TbIconKind.battery,
          tone: battery.tone,
          subtitle: battery.formattedVoltageSubtitle,
        ),
      );
    }

    if (signal != null) {
      kpis.add(
        SimplifiedKpiItem(
          key: signal.key,
          label: isVi ? 'Tín hiệu' : 'Signal',
          value: signal.qualityLabel,
          iconKind: TbIconKind.signalRssi,
          tone: signal.tone,
          subtitle: signal.rawDbm != null
              ? '${signal.rawDbm} ${signal.unit}'
              : null,
        ),
      );
    }

    // Build curated primary trend series (excluding fw_*, coordinates, signal, battery, counters/enums).
    final primaryTrends = <CuratedTrendSeries>[];
    final candidateKeys = <String>{...history.keys, ...latest.keys};

    for (final key in candidateKeys) {
      final norm = _normalizeKey(key);
      if (_isCoordinateKey(norm) ||
          _isFirmwareKey(norm) ||
          _isSignalKey(norm) ||
          _isRisingRateKey(norm) ||
          _isNonTrendDiagnosticKey(norm)) {
        continue;
      }
      final latestPt = latest[key];
      if (_isBatteryKey(norm, latestPt)) {
        continue;
      }

      final rawPts = history[key] ?? const <TbTsPoint>[];
      final numericPts = rawPts
          .where((p) => p.numericValue != null)
          .toList(growable: false);
      if (numericPts.length < 2) continue;

      final meta = _seriesLabelAndUnit(key, norm, latestPt, isVi: isVi);
      final isWaterKey = waterLevel != null && key == waterLevel.key;
      primaryTrends.add(
        CuratedTrendSeries(
          key: key,
          title: meta.label,
          unit: meta.unit,
          points: numericPts,
          watchThreshold: isWaterKey ? waterLevel.watchThreshold : null,
          dangerThreshold: isWaterKey ? waterLevel.dangerThreshold : null,
        ),
      );
    }

    primaryTrends.sort(
      (a, b) => _trendPriority(
        _normalizeKey(a.key),
      ).compareTo(_trendPriority(_normalizeKey(b.key))),
    );

    final batteryTrend = (battery != null && battery.usageSeries.length >= 2)
        ? CuratedTrendSeries(
            key: battery.key,
            title: isVi ? 'Mức pin theo thời gian' : 'Battery Usage',
            unit: '%',
            points: battery.usageSeries,
            watchThreshold: 30,
            dangerThreshold: 15,
          )
        : null;

    final explicitModeTone = _extractExplicitModeTone(
      latest: latest,
      attributes: attributes,
    );

    final headlineBadge = _pickHeadlineBadge(
      waterLevel: waterLevel,
      kpis: kpis,
      battery: battery,
    );

    final overallTone = _maxTone([
      if (explicitModeTone != null) explicitModeTone,
      if (waterLevel != null) waterLevel.tone,
      for (final item in kpis) item.tone,
      if (battery != null) battery.tone,
    ]);

    return SimplifiedTelemetrySnapshot(
      geoPoint: geoPoint,
      waterLevel: waterLevel,
      battery: battery,
      signal: signal,
      firmware: firmware,
      kpiItems: kpis,
      primaryTrends: primaryTrends,
      batteryUsageTrend: batteryTrend,
      primaryHeadlineBadge: headlineBadge,
      overallTone: overallTone,
    );
  }

  /// Converts a telemetry value to battery percentage (`0..100`).
  static int normalizeBatteryPercent(
    String key,
    double numericValue, {
    String? rawText,
  }) {
    final norm = _normalizeKey(key);
    final text = (rawText ?? '').toLowerCase();

    // Millivolt-based battery reading (`battery_mv`, e.g. 3000mV..4200mV).
    if (norm.endsWith('mv') ||
        norm.contains('millivolt') ||
        text.contains('mv')) {
      final volts = numericValue / 1000.0;
      if (volts < 1.8) return 0;
      if (volts <= 4.5) {
        final pct = ((volts - 3.0) / 1.2) * 100.0;
        return pct.round().clamp(0, 100);
      }
    }

    // Voltage-based battery reading (`vbat`, `battery_voltage`, e.g. 3.0V..4.2V or 10.8V..12.8V).
    if (norm.contains('volt') ||
        norm.contains('vbat') ||
        (text.contains('v') && !text.contains('%') && numericValue <= 16.0)) {
      if (numericValue < 1.8) return 0;
      if (numericValue <= 4.5) {
        final pct = ((numericValue - 3.0) / 1.2) * 100.0;
        return pct.round().clamp(0, 100);
      }
      if (numericValue > 9.0 && numericValue <= 15.5) {
        final pct = ((numericValue - 10.8) / 2.0) * 100.0;
        return pct.round().clamp(0, 100);
      }
    }

    // Fractional SoC (`0.0 .. 1.0` without `%` suffix when strictly < 1.0 or decimal).
    if (!text.contains('%') &&
        numericValue > 0.0 &&
        numericValue <= 1.0 &&
        (text.contains('.') || norm.contains('fraction'))) {
      return (numericValue * 100.0).round().clamp(0, 100);
    }

    return numericValue.round().clamp(0, 100);
  }

  static WaterLevelSummary? _extractWaterLevel({
    required Map<String, TbTsPoint> latest,
    required Map<String, List<TbTsPoint>> history,
    required Map<String, Object?> attributes,
    required bool isVi,
  }) {
    String? levelKey;
    TbTsPoint? levelPt;

    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (_isWaterLevelKey(norm)) {
        final val =
            entry.value.numericValue ?? _parseDouble(entry.value.rawValue);
        if (val != null) {
          levelKey = entry.key;
          levelPt = entry.value;
          break;
        }
      }
    }
    if (levelKey == null || levelPt == null) return null;

    final val = levelPt.numericValue ?? _parseDouble(levelPt.rawValue)!;
    final rawStr = levelPt.displayValue;
    final unit = _extractUnit(rawStr, fallback: 'cm');
    final unitLower = unit.toLowerCase();
    // SmartFlood `install_height_cm` is always in cm; scale into the reading's unit.
    final cmToUnit = switch (unitLower) {
      'm' => 0.01,
      'mm' => 10.0,
      _ => 1.0,
    };

    final explicitWatch = _findAttrDouble(attributes, const {
      'watchthreshold',
      'watchlevel',
      'warninglevel',
    });
    final explicitDanger = _findAttrDouble(attributes, const {
      'dangerthreshold',
      'dangerlevel',
      'criticallevel',
    });

    // SmartFlood dynamic threshold derivation (`install_height_cm` * `threshold_pct` / 100).
    final installHeight = _findAttrDouble(attributes, const {
      'installheightcm',
      'activeinstallheightcm',
    });
    final thresholdPct = _findAttrDouble(attributes, const {
      'thresholdpct',
      'activethresholdpct',
    });
    final watchEnterPctOfThreshold = _findAttrDouble(attributes, const {
      'watchenterpctofthreshold',
      'activewatchenterpctofthreshold',
    });

    double? smartFloodDanger;
    double? smartFloodWatch;
    if (installHeight != null &&
        installHeight > 0 &&
        thresholdPct != null &&
        thresholdPct > 0) {
      smartFloodDanger = installHeight * (thresholdPct / 100.0) * cmToUnit;
      final ratio =
          (watchEnterPctOfThreshold != null &&
              watchEnterPctOfThreshold > 0 &&
              watchEnterPctOfThreshold <= 100)
          ? (watchEnterPctOfThreshold / 100.0)
          : 0.75;
      smartFloodWatch = smartFloodDanger * ratio;
    }

    final defaultWatch = unitLower == 'm' ? 0.2 : 20.0;
    final defaultDanger = unitLower == 'm' ? 0.4 : 40.0;

    final danger = explicitDanger ?? smartFloodDanger ?? defaultDanger;
    final watch = explicitWatch ?? smartFloodWatch ?? defaultWatch;

    double? risingRate;
    String? rateUnit;
    var isPerMinRate = false;
    var rateLengthUnit = unitLower;
    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (_isRisingRateKey(norm)) {
        risingRate =
            entry.value.numericValue ?? _parseDouble(entry.value.rawValue);
        final rawRateLower = entry.value.displayValue.toLowerCase();
        isPerMinRate =
            norm.contains('permin') ||
            rawRateLower.contains('/min') ||
            rawRateLower.contains('phút');
        if (norm.contains('cm') || rawRateLower.contains('cm')) {
          rateLengthUnit = 'cm';
        } else if (rawRateLower.contains('mm')) {
          rateLengthUnit = 'mm';
        } else if (rawRateLower.contains('m/') || rawRateLower.contains(' m')) {
          rateLengthUnit = 'm';
        }
        if (isPerMinRate) {
          rateUnit = isVi ? '$rateLengthUnit/phút' : '$rateLengthUnit/min';
        }
        break;
      }
    }

    if (risingRate == null) {
      final pts = (history[levelKey] ?? const <TbTsPoint>[])
          .where((p) => p.numericValue != null)
          .toList(growable: false);
      if (pts.length >= 2) {
        // ThingsBoard timeseries defaults to orderBy=DESC; find true earliest/latest by ts.
        var earliest = pts.first;
        var latestPt = pts.first;
        for (final p in pts) {
          if (p.ts < earliest.ts) earliest = p;
          if (p.ts > latestPt.ts) latestPt = p;
        }
        final elapsedHours = (latestPt.ts - earliest.ts) / 3600000.0;
        if (elapsedHours >= 0.05) {
          risingRate =
              (latestPt.numericValue! - earliest.numericValue!) / elapsedHours;
        }
      }
    }

    final explicitModeTone = _extractExplicitModeTone(
      latest: latest,
      attributes: attributes,
    );

    // If watch == danger (e.g. SmartFlood `watch_enter_pct_of_threshold == 100`)
    // and firmware explicitly reports `watch` (not `event`), honor WATCH mode!
    var tone = val >= danger
        ? ((watch >= danger && explicitModeTone == SensorReadingTone.watch)
              ? SensorReadingTone.watch
              : SensorReadingTone.critical)
        : val >= watch
        ? SensorReadingTone.watch
        : SensorReadingTone.normal;

    if (risingRate != null) {
      final thresholdRatePerMin = _findAttrDouble(attributes, const {
        'thresholdrate',
        'activethresholdrate',
      });
      final watchRisePct = _findAttrDouble(attributes, const {
        'watchriseenterpct',
        'activewatchriseenterpct',
        'watchenterpctthresholdrate',
        'activewatchenterpctthresholdrate',
      });

      // Normalize observed rise rate into cm/min to match SmartFlood `threshold_rate`.
      final rateToCm = switch (rateLengthUnit) {
        'm' => 100.0,
        'mm' => 0.1,
        _ => 1.0,
      };
      final rateCmPerMin =
          (isPerMinRate ? risingRate : (risingRate / 60.0)) * rateToCm;
      const defaultDangerRiseCmPerMin = 2.0;
      const defaultWatchRiseCmPerMin = 0.5;
      final dangerRiseCmPerMin =
          (thresholdRatePerMin != null && thresholdRatePerMin > 0)
          ? thresholdRatePerMin
          : defaultDangerRiseCmPerMin;
      final watchRatio =
          (watchRisePct != null && watchRisePct > 0 && watchRisePct <= 100)
          ? (watchRisePct / 100.0)
          : 0.75;
      final watchRiseCmPerMin =
          (thresholdRatePerMin != null && thresholdRatePerMin > 0)
          ? (dangerRiseCmPerMin * watchRatio)
          : defaultWatchRiseCmPerMin;

      if (rateCmPerMin >= dangerRiseCmPerMin) {
        final riseTone =
            (watchRiseCmPerMin >= dangerRiseCmPerMin &&
                explicitModeTone == SensorReadingTone.watch)
            ? SensorReadingTone.watch
            : SensorReadingTone.critical;
        tone = _maxTone([tone, riseTone]);
      } else if (rateCmPerMin >= watchRiseCmPerMin) {
        tone = _maxTone([tone, SensorReadingTone.watch]);
      }
    }

    if (explicitModeTone != null) {
      tone = _maxTone([tone, explicitModeTone]);
    }

    return WaterLevelSummary(
      key: levelKey,
      levelValue: val,
      unit: unit,
      watchThreshold: watch,
      dangerThreshold: danger,
      tone: tone,
      rateOfRisePerHour: risingRate,
      rateUnit: rateUnit,
    );
  }

  static const Set<String> _explicitModeKeys = {
    'reporttype',
    'mode',
    'state',
    'sensorstate',
    'operatingmode',
    'floodstate',
  };

  static const Set<String> _watchFlagKeys = {
    'watchmode',
    'inwatchmode',
    'iswatch',
  };

  static SensorReadingTone? _extractExplicitModeTone({
    required Map<String, TbTsPoint> latest,
    required Map<String, Object?> attributes,
  }) {
    SensorReadingTone? result;

    void inspectKeyVal(String norm, String rawVal) {
      final val = rawVal.trim().toLowerCase();
      if (val.isEmpty) return;

      if (_explicitModeKeys.contains(norm)) {
        if (val == 'event' ||
            val == 'emergency' ||
            val == 'alarm' ||
            val == 'critical' ||
            val == 'danger') {
          result = SensorReadingTone.critical;
        } else if (val == 'watch' || val == 'watching' || val == 'warning') {
          result = result == SensorReadingTone.critical
              ? SensorReadingTone.critical
              : SensorReadingTone.watch;
        }
      } else if (_watchFlagKeys.contains(norm)) {
        if (val == 'true' || val == '1' || val == 'yes' || val == 'on') {
          result = result == SensorReadingTone.critical
              ? SensorReadingTone.critical
              : SensorReadingTone.watch;
        }
      }
    }

    // Live telemetry overrides static attributes so stale report_type/state
    // attributes cannot permanently pin tone to critical.
    var hasLiveMode = false;
    var hasLiveWatchFlag = false;
    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (_explicitModeKeys.contains(norm)) {
        hasLiveMode = true;
        inspectKeyVal(norm, entry.value.displayValue);
      } else if (_watchFlagKeys.contains(norm)) {
        hasLiveWatchFlag = true;
        inspectKeyVal(norm, entry.value.displayValue);
      }
    }

    for (final entry in attributes.entries) {
      if (entry.value == null) continue;
      final norm = _normalizeKey(entry.key);
      if (_explicitModeKeys.contains(norm) && !hasLiveMode) {
        inspectKeyVal(norm, entry.value.toString());
      } else if (_watchFlagKeys.contains(norm) && !hasLiveWatchFlag) {
        inspectKeyVal(norm, entry.value.toString());
      }
    }
    return result;
  }

  static BatterySummary? _extractBattery({
    required Map<String, TbTsPoint> latest,
    required Map<String, List<TbTsPoint>> history,
  }) {
    String? battKey;
    TbTsPoint? battPt;
    int? companionMv;
    double? companionVolts;

    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (!_isBatteryKey(norm, entry.value)) continue;
      final v = entry.value.numericValue ?? _parseDouble(entry.value.rawValue);
      if (v == null) continue;
      if (norm.endsWith('mv') || norm.contains('millivolt')) {
        companionMv ??= v.round();
      } else if (_isBatteryVoltageKey(norm)) {
        companionVolts ??= v;
      }
    }

    // Prefer direct percentage keys (`battery_pct`, `batteryLevel`, `soc`) over `battery_mv` / `vbat`.
    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (_isBatteryKey(norm, entry.value) && !_isBatteryVoltageKey(norm)) {
        battKey = entry.key;
        battPt = entry.value;
        break;
      }
    }
    if (battKey == null) {
      for (final entry in latest.entries) {
        final norm = _normalizeKey(entry.key);
        if (_isBatteryKey(norm, entry.value)) {
          battKey = entry.key;
          battPt = entry.value;
          break;
        }
      }
    }

    if (battKey == null || battPt == null) return null;
    final numVal = battPt.numericValue ?? _parseDouble(battPt.rawValue);
    if (numVal == null) return null;

    final rawStr = battPt.displayValue;
    final pct = normalizeBatteryPercent(battKey, numVal, rawText: rawStr);

    final rawHistory = history[battKey] ?? const <TbTsPoint>[];
    final usagePts = <TbTsPoint>[
      for (final pt in rawHistory)
        if (pt.numericValue != null)
          TbTsPoint(
            ts: pt.ts,
            rawValue: normalizeBatteryPercent(
              battKey,
              pt.numericValue!,
              rawText: pt.displayValue,
            ),
            numericValue: normalizeBatteryPercent(
              battKey,
              pt.numericValue!,
              rawText: pt.displayValue,
            ).toDouble(),
          ),
    ];

    return BatterySummary(
      key: battKey,
      percent: pct,
      rawVoltage: companionVolts,
      rawMillivolts: companionMv,
      usageSeries: usagePts,
    );
  }

  static SignalSummary? _extractSignal({
    required Map<String, TbTsPoint> latest,
    required bool isVi,
  }) {
    String labelGood() => isVi ? 'Tốt' : 'Good';
    String labelFair() => isVi ? 'TB' : 'Fair';
    String labelWeak() => isVi ? 'Yếu' : 'Weak';
    String labelOffline() => isVi ? 'Mất sóng' : 'Offline';

    for (final entry in latest.entries) {
      final norm = _normalizeKey(entry.key);
      if (!_isSignalKey(norm)) continue;

      final rawText = entry.value.displayValue.trim();
      if (rawText.toLowerCase() == 'offline' ||
          rawText.toLowerCase() == 'disconnected') {
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelOffline(),
          tone: SensorReadingTone.offline,
        );
      }

      final val =
          entry.value.numericValue ?? _parseDouble(entry.value.rawValue);
      if (val == null) {
        return SignalSummary(
          key: entry.key,
          qualityLabel: rawText,
          tone: SensorReadingTone.normal,
        );
      }

      // LoRa SNR (dB): higher/positive is better; displays dB, not dBm.
      if (norm == 'snr') {
        final snrDb = val.round();
        if (val >= 5) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelGood(),
            tone: SensorReadingTone.normal,
            rawDbm: snrDb,
            unit: 'dB',
          );
        }
        if (val >= 0) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelFair(),
            tone: SensorReadingTone.watch,
            rawDbm: snrDb,
            unit: 'dB',
          );
        }
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelWeak(),
          tone: SensorReadingTone.critical,
          rawDbm: snrDb,
          unit: 'dB',
        );
      }

      // 3GPP CSQ (0..31); 99 means unknown / not detectable.
      if (norm == 'csq') {
        final csq = val.round();
        if (csq == 99 || csq < 0 || csq > 31) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelOffline(),
            tone: SensorReadingTone.offline,
          );
        }
        final pct = (csq / 31.0) * 100.0;
        if (pct >= 70) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelGood(),
            tone: SensorReadingTone.normal,
          );
        }
        if (pct >= 40) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelFair(),
            tone: SensorReadingTone.watch,
          );
        }
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelWeak(),
          tone: SensorReadingTone.critical,
        );
      }

      if (val < 0) {
        final dbm = val.round();
        if (dbm >= -67) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelGood(),
            tone: SensorReadingTone.normal,
            rawDbm: dbm,
          );
        }
        if (dbm >= -82) {
          return SignalSummary(
            key: entry.key,
            qualityLabel: labelFair(),
            tone: SensorReadingTone.watch,
            rawDbm: dbm,
          );
        }
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelWeak(),
          tone: SensorReadingTone.critical,
          rawDbm: dbm,
        );
      }

      // 0..100 signal quality or CSQ 0..31
      final pct = val <= 31 && norm == 'csq' ? (val / 31.0) * 100.0 : val;
      if (pct >= 70) {
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelGood(),
          tone: SensorReadingTone.normal,
        );
      }
      if (pct >= 40) {
        return SignalSummary(
          key: entry.key,
          qualityLabel: labelFair(),
          tone: SensorReadingTone.watch,
        );
      }
      return SignalSummary(
        key: entry.key,
        qualityLabel: labelWeak(),
        tone: SensorReadingTone.critical,
      );
    }
    return null;
  }

  static FirmwareSummary? _extractFirmware({
    required Map<String, TbTsPoint> latest,
    required Map<String, Object?> attributes,
    String? assignedVersion,
    String? assignedTitle,
  }) {
    String? lookup(List<String> keys) {
      for (final candidate in keys) {
        for (final e in latest.entries) {
          if (_normalizeKey(e.key) == candidate) {
            final v = e.value.displayValue.trim();
            if (v.isNotEmpty && v != '—' && v != 'null') return v;
          }
        }
        for (final e in attributes.entries) {
          if (_normalizeKey(e.key) == candidate) {
            final v = e.value?.toString().trim();
            if (v != null && v.isNotEmpty && v != 'null') return v;
          }
        }
      }
      return null;
    }

    final version =
        lookup(const [
          'currentfwversion',
          'fwversion',
          'firmwareversion',
          'fw',
          'firmware',
        ]) ??
        assignedVersion;
    final state = lookup(const ['fwstate', 'firmwarestate', 'otastate']);
    final title =
        lookup(const ['currentfwtitle', 'fwtitle', 'firmwaretitle']) ??
        assignedTitle;
    final error = lookup(const ['fwerror', 'firmwareerror']);

    if ((version == null || version.trim().isEmpty) &&
        (state == null || state.trim().isEmpty)) {
      return null;
    }

    return FirmwareSummary(
      version: (version == null || version.trim().isEmpty) ? '—' : version,
      title: title,
      state: state ?? 'UPDATED',
      error: error,
    );
  }

  static SimplifiedKpiItem? _formatProcessKpi(
    String rawKey,
    String normKey,
    TbTsPoint pt, {
    Map<String, Object?> attributes = const {},
    required bool isVi,
  }) {
    final rawStr = pt.displayValue.trim();
    if (rawStr.isEmpty) return null;

    if (_explicitModeKeys.contains(normKey)) {
      final mode = rawStr.toLowerCase();
      final (display, tone) = switch (mode) {
        'event' || 'emergency' || 'alarm' || 'critical' || 'danger' => (
          isVi ? 'Khẩn cấp' : 'Emergency',
          SensorReadingTone.critical,
        ),
        'watch' ||
        'watching' ||
        'warning' => (isVi ? 'Theo dõi' : 'Watch', SensorReadingTone.watch),
        'periodic' ||
        'normal' => (isVi ? 'Bình thường' : 'Normal', SensorReadingTone.normal),
        _ => (rawStr, SensorReadingTone.normal),
      };
      return SimplifiedKpiItem(
        key: rawKey,
        label: isVi ? 'Chế độ đo' : 'Report Mode',
        value: display,
        iconKind: TbIconKind.livePulse,
        tone: tone,
      );
    }

    if (_watchFlagKeys.contains(normKey)) {
      final lower = rawStr.toLowerCase();
      final isWatch =
          lower == 'true' || lower == '1' || lower == 'yes' || lower == 'on';
      return SimplifiedKpiItem(
        key: rawKey,
        label: isVi ? 'Chế độ đo' : 'Report Mode',
        value: isWatch
            ? (isVi ? 'Theo dõi' : 'Watch')
            : (isVi ? 'Bình thường' : 'Normal'),
        iconKind: TbIconKind.livePulse,
        tone: isWatch ? SensorReadingTone.watch : SensorReadingTone.normal,
      );
    }

    final numVal = pt.numericValue ?? _parseDouble(pt.rawValue);
    final meta = _seriesLabelAndUnit(rawKey, normKey, pt, isVi: isVi);

    if (numVal == null) {
      return SimplifiedKpiItem(
        key: rawKey,
        label: meta.label,
        value: rawStr,
        iconKind: TbIcons.kindForTelemetryKey(rawKey),
      );
    }

    // Rising rate standalone formatting
    if (_isRisingRateKey(normKey)) {
      final sign = numVal > 0.05 ? '+' : '';
      final defaultUnit = normKey.contains('permin')
          ? (isVi ? 'cm/phút' : 'cm/min')
          : (isVi ? 'cm/giờ' : 'cm/h');
      final unit = meta.unit.isEmpty ? defaultUnit : meta.unit;
      final isPerMin = normKey.contains('permin');
      final thresholdRatePerMin = _findAttrDouble(attributes, const {
        'thresholdrate',
        'activethresholdrate',
      });
      final watchRisePct = _findAttrDouble(attributes, const {
        'watchriseenterpct',
        'activewatchriseenterpct',
        'watchenterpctthresholdrate',
        'activewatchenterpctthresholdrate',
      });
      final ratePerMin = isPerMin ? numVal : (numVal / 60.0);
      final dangerPerMin =
          (thresholdRatePerMin != null && thresholdRatePerMin > 0)
          ? thresholdRatePerMin
          : (isPerMin ? 2.0 : 15.0 / 60.0);
      final watchRatio =
          (watchRisePct != null && watchRisePct > 0 && watchRisePct <= 100)
          ? (watchRisePct / 100.0)
          : 0.75;
      final watchPerMin =
          (thresholdRatePerMin != null && thresholdRatePerMin > 0)
          ? (dangerPerMin * watchRatio)
          : (isPerMin ? 0.5 : 5.0 / 60.0);
      return SimplifiedKpiItem(
        key: rawKey,
        label: isVi ? 'Tốc độ dâng' : 'Rising Rate',
        value: '$sign${_formatCleanNumber(numVal, maxDecimals: 1)} $unit',
        iconKind: TbIconKind.waterSensor,
        tone: ratePerMin >= dangerPerMin
            ? SensorReadingTone.critical
            : ratePerMin >= watchPerMin
            ? SensorReadingTone.watch
            : SensorReadingTone.normal,
      );
    }

    final decimals = switch (normKey) {
      _
          when normKey.contains('co2') ||
              normKey.contains('humid') ||
              normKey.contains('rain') ||
              normKey.contains('speed') ||
              normKey.contains('count') ||
              normKey.contains('outlier') ||
              normKey == 'waterlevelpct' ||
              normKey == 'waterdistancecm' =>
        0,
      _ => 1,
    };
    final formattedNum = _formatCleanNumber(numVal, maxDecimals: decimals);
    final formattedValue = meta.unit.isEmpty
        ? formattedNum
        : meta.unit == '%'
        ? '$formattedNum%'
        : '$formattedNum ${meta.unit}';

    var tone = SensorReadingTone.normal;
    if (normKey.contains('temp')) {
      final unitLower = meta.unit.toLowerCase();
      final isFahrenheit =
          unitLower.contains('f') ||
          normKey == 'temperaturef' ||
          normKey == 'tempf' ||
          normKey.endsWith('fahrenheit');
      final tempC = isFahrenheit ? (numVal - 32.0) * 5.0 / 9.0 : numVal;
      if (tempC >= 45) {
        tone = SensorReadingTone.critical;
      } else if (normKey != 'temperaturec' && tempC >= 35) {
        tone = SensorReadingTone.critical;
      } else if (normKey != 'temperaturec' && tempC >= 30) {
        tone = SensorReadingTone.watch;
      }
    } else if ((normKey.startsWith('error') || normKey == 'hasoutlier') &&
        numVal > 0) {
      tone = SensorReadingTone.watch;
    } else if (normKey == 'waterlevelpct' && numVal >= 90) {
      tone = SensorReadingTone.critical;
    } else if (normKey == 'waterlevelpct' && numVal >= 70) {
      tone = SensorReadingTone.watch;
    }

    return SimplifiedKpiItem(
      key: rawKey,
      label: meta.label,
      value: formattedValue,
      iconKind: TbIcons.kindForTelemetryKey(rawKey),
      tone: tone,
    );
  }

  static ({String label, String unit}) _seriesLabelAndUnit(
    String rawKey,
    String normKey,
    TbTsPoint? pt, {
    required bool isVi,
  }) {
    final rawText = pt?.displayValue ?? '';
    if (_isWaterLevelKey(normKey)) {
      return (
        label: isVi ? 'Mực nước' : 'Water Level',
        unit: _extractUnit(rawText, fallback: 'cm'),
      );
    }
    if (normKey == 'waterlevelpct') {
      return (label: isVi ? 'Mực nước (%)' : 'Water Level (%)', unit: '%');
    }
    if (normKey == 'waterdistancecm') {
      return (
        label: isVi ? 'Khoảng cách nước' : 'Water Distance',
        unit: _extractUnit(rawText, fallback: 'cm'),
      );
    }
    if (_isRisingRateKey(normKey)) {
      final fallbackUnit = normKey.contains('permin')
          ? (isVi ? 'cm/phút' : 'cm/min')
          : 'cm/h';
      return (
        label: isVi ? 'Tốc độ dâng' : 'Rising Rate',
        unit: _extractUnit(rawText, fallback: fallbackUnit),
      );
    }
    if (normKey == 'temperaturec') {
      return (
        label: isVi ? 'Nhiệt độ mạch' : 'Board Temp',
        unit: _extractUnit(rawText, fallback: '°C'),
      );
    }
    if (normKey == 'validcount') {
      return (label: isVi ? 'Mẫu hợp lệ' : 'Valid Samples', unit: '');
    }
    if (normKey == 'hasoutlier') {
      return (label: isVi ? 'Mẫu nhiễu' : 'Outliers', unit: '');
    }
    final errMatch = RegExp(r'^error(\d+)count$').firstMatch(normKey);
    if (errMatch != null) {
      final code = errMatch.group(1)!;
      return (label: isVi ? 'Lỗi CB #$code' : 'Sensor Err #$code', unit: '');
    }
    if (normKey.contains('flow')) {
      return (
        label: isVi ? 'Lưu lượng' : 'Flow Rate',
        unit: _extractUnit(rawText, fallback: 'm/s'),
      );
    }
    if (normKey.contains('rain') || normKey.contains('precip')) {
      return (
        label: isVi ? 'Lượng mưa' : 'Rainfall',
        unit: _extractUnit(rawText, fallback: 'mm'),
      );
    }
    if (normKey == 'targettemp' || normKey == 'setpoint') {
      return (
        label: isVi ? 'Nhiệt độ đặt' : 'Target Temp',
        unit: _extractUnit(rawText, fallback: '°C'),
      );
    }
    if (normKey.contains('temp')) {
      return (
        label: isVi ? 'Nhiệt độ' : 'Temperature',
        unit: _extractUnit(rawText, fallback: '°C'),
      );
    }
    if (normKey.contains('humid')) {
      return (label: isVi ? 'Độ ẩm' : 'Humidity', unit: '%');
    }
    if (normKey.contains('co2')) {
      return (label: 'CO₂', unit: _extractUnit(rawText, fallback: 'ppm'));
    }
    if (normKey.contains('press')) {
      return (
        label: isVi ? 'Áp suất' : 'Pressure',
        unit: _extractUnit(rawText, fallback: 'bar'),
      );
    }
    if (normKey.contains('power') || normKey.contains('pvgen')) {
      return (
        label: isVi ? 'Công suất' : 'Power',
        unit: _extractUnit(rawText, fallback: 'kW'),
      );
    }
    if (normKey.contains('volt')) {
      return (
        label: isVi ? 'Điện áp' : 'Voltage',
        unit: _extractUnit(rawText, fallback: 'V'),
      );
    }
    if (normKey.contains('current')) {
      return (
        label: isVi ? 'Dòng điện' : 'Current',
        unit: _extractUnit(rawText, fallback: 'A'),
      );
    }
    if (normKey.contains('energy')) {
      return (
        label: isVi ? 'Điện năng' : 'Energy',
        unit: _extractUnit(rawText, fallback: 'kWh'),
      );
    }
    if (normKey == 'ph' || normKey == 'waterph') {
      return (label: isVi ? 'Độ pH' : 'Water pH', unit: '');
    }
    if (normKey.contains('turbid')) {
      return (
        label: isVi ? 'Độ đục' : 'Turbidity',
        unit: _extractUnit(rawText, fallback: 'NTU'),
      );
    }
    if (normKey.contains('speed')) {
      return (
        label: isVi ? 'Tốc độ' : 'Speed',
        unit: _extractUnit(rawText, fallback: 'km/h'),
      );
    }
    if (normKey.contains('fuel')) {
      return (label: isVi ? 'Nhiên liệu' : 'Fuel', unit: '%');
    }

    return (label: _humanizeKey(rawKey), unit: _extractUnit(rawText));
  }

  static String? _pickHeadlineBadge({
    required WaterLevelSummary? waterLevel,
    required List<SimplifiedKpiItem> kpis,
    required BatterySummary? battery,
  }) {
    if (waterLevel != null) return waterLevel.formattedLevel;
    for (final kpi in kpis) {
      final norm = _normalizeKey(kpi.key);
      if (norm.contains('temp') && norm != 'targettemp') return kpi.value;
    }
    for (final kpi in kpis) {
      final norm = _normalizeKey(kpi.key);
      if (norm.contains('flow') ||
          norm.contains('power') ||
          norm.contains('speed')) {
        return kpi.value;
      }
    }
    if (kpis.isNotEmpty) return kpis.first.value;
    if (battery != null) return battery.formattedPercent;
    return null;
  }

  static int _trendPriority(String normKey) {
    if (_isWaterLevelKey(normKey)) return 0;
    if (normKey == 'waterlevelpct') return 1;
    if (normKey == 'waterdistancecm') return 2;
    if (normKey.contains('temp') && normKey != 'targettemp') return 3;
    if (normKey.contains('flow')) return 4;
    if (normKey.contains('power')) return 5;
    if (normKey.contains('rain')) return 6;
    if (normKey.contains('humid')) return 7;
    if (normKey.contains('press')) return 8;
    if (normKey.contains('volt')) return 9;
    if (normKey.contains('speed')) return 10;
    return 20;
  }

  static SensorReadingTone _maxTone(List<SensorReadingTone> tones) {
    if (tones.contains(SensorReadingTone.critical)) {
      return SensorReadingTone.critical;
    }
    if (tones.contains(SensorReadingTone.watch)) {
      return SensorReadingTone.watch;
    }
    return SensorReadingTone.normal;
  }

  static String _normalizeKey(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');

  static bool _isCoordinateKey(String normKey) =>
      normKey == 'latitude' ||
      normKey == 'longitude' ||
      normKey == 'lat' ||
      normKey == 'lon' ||
      normKey == 'lng' ||
      normKey == 'xpos' ||
      normKey == 'ypos';

  static bool _isFirmwareKey(String normKey) =>
      normKey.startsWith('fw') ||
      normKey.startsWith('sw') ||
      normKey.startsWith('currentfw') ||
      normKey.startsWith('currentsw') ||
      normKey.startsWith('targetfw') ||
      normKey.startsWith('targetsw') ||
      normKey.contains('firmware') ||
      normKey.contains('softwareversion') ||
      normKey == 'otastate';

  static bool _isWaterLevelKey(String normKey) =>
      normKey == 'waterlevel' ||
      normKey == 'waterlevelcm' ||
      normKey == 'floodlevel' ||
      normKey == 'level' ||
      normKey == 'waterdepth' ||
      normKey == 'depth';

  static bool _isRisingRateKey(String normKey) =>
      normKey == 'risingrate' ||
      normKey == 'rateofrise' ||
      normKey == 'rateofrisecmpermin' ||
      normKey == 'rateofrisecmh' ||
      normKey == 'levelrate' ||
      normKey == 'waterrisingrate';

  static bool _isNonTrendDiagnosticKey(String normKey) =>
      normKey == 'reporttype' ||
      normKey == 'validcount' ||
      normKey == 'hasoutlier' ||
      RegExp(r'^error\d+count$').hasMatch(normKey);

  static bool _isBatteryVoltageKey(String normKey) =>
      normKey.contains('volt') ||
      normKey == 'vbat' ||
      normKey.endsWith('mv') ||
      normKey.contains('millivolt');

  static bool _isBatteryKey(String normKey, TbTsPoint? pt) {
    if (normKey.contains('batt') ||
        normKey == 'vbat' ||
        normKey == 'soc' ||
        normKey == 'batterysoc') {
      return true;
    }
    if (normKey == 'voltage' && pt != null) {
      final v = pt.numericValue ?? _parseDouble(pt.rawValue);
      if (v != null && v >= 1.8 && v <= 4.5) {
        return true;
      }
    }
    return false;
  }

  static bool _isSignalKey(String normKey) =>
      normKey == 'rssi' ||
      normKey == 'rssidbm' ||
      normKey == 'signal' ||
      normKey == 'signalstrength' ||
      normKey == 'wifirssi' ||
      normKey == 'csq' ||
      normKey == 'snr';

  static String _extractUnit(String rawText, {String fallback = ''}) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return fallback;
    final match = RegExp(
      r'^-?\d+(?:\.\d+)?\s*([^\d.\s+-].*)$',
    ).firstMatch(trimmed);
    if (match != null) {
      final suffix = match.group(1)!.trim();
      if (suffix.isNotEmpty) return suffix;
    }
    return fallback;
  }

  static String _humanizeKey(String raw) {
    if (raw.contains(' ')) return raw.trim();
    final spaced = raw
        .replaceAll('_', ' ')
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (m) => '${m.group(1)} ${m.group(2)}',
        )
        .trim();
    if (spaced.isEmpty) return raw;
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  static double? _parseDouble(Object? value) {
    return switch (value) {
      num n => n.toDouble(),
      String s => () {
        final direct = double.tryParse(s.trim());
        if (direct != null) return direct;
        final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(s);
        return m != null ? double.tryParse(m.group(0)!) : null;
      }(),
      _ => null,
    };
  }

  static double? _findAttrDouble(
    Map<String, Object?> attributes,
    Set<String> normalizedCandidates,
  ) {
    for (final entry in attributes.entries) {
      if (normalizedCandidates.contains(_normalizeKey(entry.key))) {
        final parsed = _parseDouble(entry.value);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }
}
