import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/dashboard_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/telemetry_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/dashboard_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/telemetry_repository.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/dashboard_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';
import 'package:thingsboard_democloud_app/core/telemetry/sensor_telemetry_interpreter.dart';

class _DemoServerConfigController extends ServerConfigController {
  @override
  ServerConfigState build() => const ServerConfigState(
    baseUrl: 'https://thingsboard.democloud.xyz',
    mode: SessionMode.demo,
  );
}

void main() {
  group('SensorTelemetryInterpreter', () {
    test(
      'extracts geo point from attributes or telemetry and validates range',
      () {
        final fromAttrs = SensorTelemetryInterpreter.extractGeoPoint(
          attributes: const {
            'latitude': 21.0069,
            'longitude': 105.7924,
            'address': 'Tran Duy Hung - Pham Hung',
          },
        );
        expect(fromAttrs, isNotNull);
        expect(fromAttrs!.latitude, closeTo(21.0069, 0.0001));
        expect(fromAttrs.longitude, closeTo(105.7924, 0.0001));
        expect(fromAttrs.address, 'Tran Duy Hung - Pham Hung');

        final invalid = SensorTelemetryInterpreter.extractGeoPoint(
          attributes: const {'latitude': 0, 'longitude': 0},
        );
        expect(invalid, isNull);
      },
    );

    test(
      'simplifies water level, rising rate, battery %, signal quality, and strips firmware from charts',
      () {
        final now = 1731840000000;
        final latest = <String, TbTsPoint>{
          'waterLevel': TbTsPoint(
            ts: now,
            rawValue: '74 cm',
            numericValue: 74.0,
          ),
          'risingRate': TbTsPoint(
            ts: now,
            rawValue: '18 cm/h',
            numericValue: 18.0,
          ),
          'flowRate': TbTsPoint(
            ts: now,
            rawValue: '1.24 m/s',
            numericValue: 1.24,
          ),
          'rainfall': TbTsPoint(ts: now, rawValue: '42 mm', numericValue: 42.0),
          'vbat': TbTsPoint(ts: now, rawValue: 3.96, numericValue: 3.96),
          'rssi': TbTsPoint(ts: now, rawValue: '-62 dBm', numericValue: -62),
          'current_fw_version': TbTsPoint(
            ts: now,
            rawValue: '1.9',
            numericValue: 1.9,
          ),
          'fw_state': TbTsPoint(ts: now, rawValue: 'UPDATED'),
        };

        final history = <String, List<TbTsPoint>>{
          'waterLevel': [
            TbTsPoint(ts: now - 3600000, rawValue: 56, numericValue: 56),
            TbTsPoint(ts: now, rawValue: 74, numericValue: 74),
          ],
          'vbat': [
            TbTsPoint(ts: now - 3600000, rawValue: 4.08, numericValue: 4.08),
            TbTsPoint(ts: now, rawValue: 3.96, numericValue: 3.96),
          ],
          'current_fw_version': [
            TbTsPoint(ts: now - 3600000, rawValue: 1.8, numericValue: 1.8),
            TbTsPoint(ts: now, rawValue: 1.9, numericValue: 1.9),
          ],
          'rssi': [
            TbTsPoint(ts: now - 3600000, rawValue: -65, numericValue: -65),
            TbTsPoint(ts: now, rawValue: -62, numericValue: -62),
          ],
        };

        final snapshot = SensorTelemetryInterpreter.interpret(
          latest: latest,
          history: history,
          attributes: const {'watchThreshold': 20, 'dangerThreshold': 40},
        );

        // Water level gauge + companion rate-of-rise
        expect(snapshot.waterLevel, isNotNull);
        expect(snapshot.waterLevel!.formattedLevel, '74 cm');
        expect(snapshot.waterLevel!.formattedRisingRate, '+18 cm/1h');
        expect(snapshot.waterLevel!.tone, SensorReadingTone.critical);

        // Battery normalized from 3.96V Li-ion to 80% + usage series in %
        expect(snapshot.battery, isNotNull);
        expect(snapshot.battery!.percent, 80);
        expect(snapshot.battery!.formattedPercent, '80%');
        expect(snapshot.batteryUsageTrend, isNotNull);
        expect(snapshot.batteryUsageTrend!.unit, '%');
        expect(snapshot.batteryUsageTrend!.points.first.numericValue, 90);
        expect(snapshot.batteryUsageTrend!.points.last.numericValue, 80);

        // Signal simplified to "Good"
        expect(snapshot.signal, isNotNull);
        expect(snapshot.signal!.qualityLabel, 'Good');

        // Firmware extracted concisely as v1.9 + UPDATED, NEVER in primaryTrends or KPIs
        expect(snapshot.firmware, isNotNull);
        expect(snapshot.firmware!.displayVersion, 'v1.9');
        expect(snapshot.firmware!.normalizedState, 'UPDATED');
        expect(
          snapshot.primaryTrends.any((s) => s.key.contains('fw')),
          isFalse,
        );
        expect(snapshot.kpiItems.any((k) => k.key.contains('fw')), isFalse);

        // Signal is also excluded from trend charts
        expect(snapshot.primaryTrends.any((s) => s.key == 'rssi'), isFalse);

        // Readable KPI items present
        final labels = snapshot.kpiItems.map((k) => '${k.label}: ${k.value}');
        expect(
          labels,
          containsAll([
            'Flow Rate: 1.2 m/s',
            'Rainfall: 42 mm',
            'Battery: 80%',
            'Signal: Good',
          ]),
        );
      },
    );

    test(
      'applies clean default units when ThingsBoard returns bare numeric values without unit strings',
      () {
        final snapshot = SensorTelemetryInterpreter.interpret(
          latest: const {
            'waterLevel': TbTsPoint(ts: 1, rawValue: 74, numericValue: 74),
            'risingRate': TbTsPoint(ts: 1, rawValue: 18, numericValue: 18),
            'temperature': TbTsPoint(ts: 1, rawValue: 7.4, numericValue: 7.4),
            'flowRate': TbTsPoint(ts: 1, rawValue: 120.5, numericValue: 120.5),
            'rssi': TbTsPoint(ts: 1, rawValue: -65, numericValue: -65),
          },
        );
        expect(snapshot.waterLevel?.formattedLevel, '74 cm');
        expect(snapshot.waterLevel?.formattedRisingRate, '+18 cm/1h');
        expect(
          snapshot.kpiItems.map((k) => '${k.label}: ${k.value}'),
          containsAll([
            'Temperature: 7.4 °C',
            'Flow Rate: 120.5 m/s',
            'Signal: Good',
          ]),
        );
      },
    );

    test(
      'keeps mains 230V voltage as electrical KPI rather than battery %',
      () {
        final snapshot = SensorTelemetryInterpreter.interpret(
          latest: const {
            'voltage': TbTsPoint(
              ts: 1,
              rawValue: '230.8 V',
              numericValue: 230.8,
            ),
            'power': TbTsPoint(ts: 1, rawValue: '3.81 kW', numericValue: 3.81),
          },
        );
        expect(snapshot.battery, isNull);
        expect(
          snapshot.kpiItems.map((k) => '${k.label}: ${k.value}'),
          containsAll(['Voltage: 230.8 V', 'Power: 3.8 kW']),
        );
      },
    );

    test(
      'interprets SmartFlood doc_v1.md telemetry, dynamic thresholds, and Vietnamese labels',
      () {
        const now = 1731840000000;
        const latest = <String, TbTsPoint>{
          'water_level_cm': TbTsPoint(
            ts: now,
            rawValue: 152,
            numericValue: 152,
          ),
          'water_level_pct': TbTsPoint(ts: now, rawValue: 76, numericValue: 76),
          'water_distance_cm': TbTsPoint(
            ts: now,
            rawValue: 48,
            numericValue: 48,
          ),
          'rate_of_rise_cm_per_min': TbTsPoint(
            ts: now,
            rawValue: 1.8,
            numericValue: 1.8,
          ),
          'battery_pct': TbTsPoint(ts: now, rawValue: 84, numericValue: 84),
          'battery_mv': TbTsPoint(ts: now, rawValue: 3980, numericValue: 3980),
          'rssi_dbm': TbTsPoint(ts: now, rawValue: -64, numericValue: -64),
          'report_type': TbTsPoint(ts: now, rawValue: 'event'),
          'temperature_c': TbTsPoint(
            ts: now,
            rawValue: 29.4,
            numericValue: 29.4,
          ),
          'current_fw_title': TbTsPoint(ts: now, rawValue: 'SmartFlood'),
          'current_fw_version': TbTsPoint(ts: now, rawValue: '1.11.4'),
        };

        const history = <String, List<TbTsPoint>>{
          'water_level_cm': [
            TbTsPoint(ts: now - 300000, rawValue: 140, numericValue: 140),
            TbTsPoint(ts: now, rawValue: 152, numericValue: 152),
          ],
          'error_1_count': [
            TbTsPoint(ts: now - 300000, rawValue: 0, numericValue: 0),
            TbTsPoint(ts: now, rawValue: 1, numericValue: 1),
          ],
        };

        final snapshot = SensorTelemetryInterpreter.interpret(
          latest: latest,
          history: history,
          attributes: const {
            'install_height_cm': 200,
            'threshold_pct': 90,
            'watch_enter_pct_of_threshold': 80,
          },
          isVi: true,
        );

        // Dynamic thresholds: danger = 200 * 90% = 180 cm; watch = 180 * 80% = 144 cm.
        // report_type == 'event' escalates tone to critical.
        expect(snapshot.waterLevel, isNotNull);
        expect(snapshot.waterLevel!.formattedLevel, '152 cm');
        expect(snapshot.waterLevel!.dangerThreshold, closeTo(180.0, 0.01));
        expect(snapshot.waterLevel!.watchThreshold, closeTo(144.0, 0.01));
        expect(snapshot.waterLevel!.formattedRisingRate, '+1.8 cm/phút');
        expect(snapshot.waterLevel!.tone, SensorReadingTone.critical);

        // Battery uses direct battery_pct + companion battery_mv subtitle
        expect(snapshot.battery, isNotNull);
        expect(snapshot.battery!.percent, 84);
        expect(snapshot.battery!.formattedPercent, '84%');
        expect(snapshot.battery!.formattedVoltageSubtitle, '3980 mV');

        // Signal localized in Vietnamese
        expect(snapshot.signal, isNotNull);
        expect(snapshot.signal!.qualityLabel, 'Tốt');
        expect(snapshot.signal!.rawDbm, -64);

        // Firmware extracted from current_fw_title / current_fw_version
        expect(snapshot.firmware, isNotNull);
        expect(snapshot.firmware!.title, 'SmartFlood');
        expect(snapshot.firmware!.displayVersion, 'v1.11.4');

        // Vietnamese KPI labels present, and diagnostic error_1_count excluded from primaryTrends
        final labels = snapshot.kpiItems.map((k) => '${k.label}: ${k.value}');
        expect(labels, containsAll(['Pin: 84%', 'Tín hiệu: Tốt']));
        expect(
          snapshot.primaryTrends.any((s) => s.key == 'water_level_cm'),
          isTrue,
        );
        expect(
          snapshot.primaryTrends.any((s) => s.key == 'error_1_count'),
          isFalse,
        );
      },
    );
    test(
      'detects watch mode from report_type watch (even when watch_enter_pct_of_threshold == 100), rise-rate watch threshold, and watch_mode flags',
      () {
        final now = DateTime.utc(2026, 11, 20, 10).millisecondsSinceEpoch;

        // Case 1: Firmware default watch_enter_pct_of_threshold == 100 + report_type == 'watch'
        final fwWatch = SensorTelemetryInterpreter.interpret(
          latest: {
            'water_level_cm': TbTsPoint(
              ts: now,
              rawValue: 148,
              numericValue: 148,
            ),
            'rate_of_rise_cm_per_min': TbTsPoint(
              ts: now,
              rawValue: 0.8,
              numericValue: 0.8,
            ),
            'report_type': TbTsPoint(ts: now, rawValue: 'watch'),
          },
          attributes: const {
            'install_height_cm': 200,
            'threshold_pct': 90,
            'watch_enter_pct_of_threshold': 100,
          },
          isVi: false,
        );
        expect(fwWatch.waterLevel, isNotNull);
        expect(fwWatch.waterLevel!.tone, SensorReadingTone.watch);
        expect(fwWatch.overallTone, SensorReadingTone.watch);

        // Case 2: Dynamic rise-rate watch threshold (threshold_rate: 2.0, watch_rise_enter_pct: 60 -> 1.2 cm/min)
        final riseWatch = SensorTelemetryInterpreter.interpret(
          latest: {
            'water_level_cm': TbTsPoint(
              ts: now,
              rawValue: 90,
              numericValue: 90,
            ),
            'rate_of_rise_cm_per_min': TbTsPoint(
              ts: now,
              rawValue: 1.4,
              numericValue: 1.4,
            ),
          },
          attributes: const {
            'install_height_cm': 200,
            'threshold_pct': 90,
            'watch_enter_pct_of_threshold': 80,
            'threshold_rate': 2.0,
            'watch_rise_enter_pct': 60,
          },
          isVi: false,
        );
        expect(riseWatch.waterLevel!.tone, SensorReadingTone.watch);
        expect(riseWatch.overallTone, SensorReadingTone.watch);

        // Case 3: Non-water sensor entering explicit watch_mode: true
        final flagWatch = SensorTelemetryInterpreter.interpret(
          latest: {
            'temperature': TbTsPoint(
              ts: now,
              rawValue: 26.5,
              numericValue: 26.5,
            ),
            'watch_mode': TbTsPoint(ts: now, rawValue: true),
          },
          isVi: false,
        );
        expect(flagWatch.overallTone, SensorReadingTone.watch);
      },
    );

    test(
      'normalizes meter readings against install_height_cm and threshold_rate without 100x mismatch',
      () {
        const now = 1731840000000;
        // 200 cm * 80% = 160 cm (1.6 m) danger; 1.6 * 75% = 1.2 m watch.
        final criticalMeter = SensorTelemetryInterpreter.interpret(
          latest: const {
            'waterLevel': TbTsPoint(
              ts: now,
              rawValue: '1.8 m',
              numericValue: 1.8,
            ),
          },
          attributes: const {'install_height_cm': 200, 'threshold_pct': 80},
        );
        expect(criticalMeter.waterLevel, isNotNull);
        expect(criticalMeter.waterLevel!.unit, 'm');
        expect(criticalMeter.waterLevel!.dangerThreshold, closeTo(1.6, 0.001));
        expect(criticalMeter.waterLevel!.watchThreshold, closeTo(1.2, 0.001));
        expect(criticalMeter.waterLevel!.tone, SensorReadingTone.critical);

        // Meter rise rate (1.2 m/h == 2.0 cm/min) against threshold_rate 1.5 cm/min.
        final riseMeter = SensorTelemetryInterpreter.interpret(
          latest: const {
            'waterLevel': TbTsPoint(
              ts: now,
              rawValue: '0.5 m',
              numericValue: 0.5,
            ),
            'risingRate': TbTsPoint(
              ts: now,
              rawValue: '1.2 m/h',
              numericValue: 1.2,
            ),
          },
          attributes: const {
            'install_height_cm': 200,
            'threshold_pct': 80,
            'threshold_rate': 1.5,
          },
        );
        expect(riseMeter.waterLevel!.tone, SensorReadingTone.critical);
      },
    );

    test(
      'computes identical positive and negative history rise rates for ASC and DESC timestamps',
      () {
        const t0 = 1731840000000;
        const t1 = t0 + 3600000;

        final ascRising = SensorTelemetryInterpreter.interpret(
          latest: const {
            'water_level_cm': TbTsPoint(ts: t1, rawValue: 60, numericValue: 60),
          },
          history: const {
            'water_level_cm': [
              TbTsPoint(ts: t0, rawValue: 40, numericValue: 40),
              TbTsPoint(ts: t1, rawValue: 60, numericValue: 60),
            ],
          },
        );
        final descRising = SensorTelemetryInterpreter.interpret(
          latest: const {
            'water_level_cm': TbTsPoint(ts: t1, rawValue: 60, numericValue: 60),
          },
          history: const {
            'water_level_cm': [
              TbTsPoint(ts: t1, rawValue: 60, numericValue: 60),
              TbTsPoint(ts: t0, rawValue: 40, numericValue: 40),
            ],
          },
        );
        expect(ascRising.waterLevel!.rateOfRisePerHour, closeTo(20.0, 0.001));
        expect(
          descRising.waterLevel!.rateOfRisePerHour,
          closeTo(ascRising.waterLevel!.rateOfRisePerHour!, 0.001),
        );

        final descFalling = SensorTelemetryInterpreter.interpret(
          latest: const {
            'water_level_cm': TbTsPoint(ts: t1, rawValue: 40, numericValue: 40),
          },
          history: const {
            'water_level_cm': [
              TbTsPoint(ts: t1, rawValue: 40, numericValue: 40),
              TbTsPoint(ts: t0, rawValue: 60, numericValue: 60),
            ],
          },
        );
        expect(
          descFalling.waterLevel!.rateOfRisePerHour,
          closeTo(-20.0, 0.001),
        );
      },
    );

    test(
      'applies unified default rise-rate thresholds regardless of permin key naming',
      () {
        const now = 1731840000000;
        const baseAttrs = {'install_height_cm': 200, 'threshold_pct': 90};

        SensorReadingTone toneFor({
          required String rateKey,
          required double rateVal,
        }) {
          final snap = SensorTelemetryInterpreter.interpret(
            latest: {
              'water_level_cm': const TbTsPoint(
                ts: now,
                rawValue: 10,
                numericValue: 10,
              ),
              rateKey: TbTsPoint(
                ts: now,
                rawValue: rateVal,
                numericValue: rateVal,
              ),
            },
            attributes: baseAttrs,
          );
          return snap.waterLevel!.tone;
        }

        // Equivalent physical rates: 0.3 cm/min == 18 cm/h -> normal
        expect(
          toneFor(rateKey: 'rate_of_rise_cm_per_min', rateVal: 0.3),
          SensorReadingTone.normal,
        );
        expect(
          toneFor(rateKey: 'risingRate', rateVal: 18.0),
          SensorReadingTone.normal,
        );

        // Equivalent physical rates: 1.0 cm/min == 60 cm/h -> watch
        expect(
          toneFor(rateKey: 'rate_of_rise_cm_per_min', rateVal: 1.0),
          SensorReadingTone.watch,
        );
        expect(
          toneFor(rateKey: 'risingRate', rateVal: 60.0),
          SensorReadingTone.watch,
        );

        // Equivalent physical rates: 2.0 cm/min == 120 cm/h -> critical
        expect(
          toneFor(rateKey: 'rate_of_rise_cm_per_min', rateVal: 2.0),
          SensorReadingTone.critical,
        );
        expect(
          toneFor(rateKey: 'risingRate', rateVal: 120.0),
          SensorReadingTone.critical,
        );
      },
    );

    test(
      'reports dead battery (< 1800 mV) as 0% critical, csq 99 as offline, and grades LoRa SNR in dB',
      () {
        const now = 1731840000000;

        // Dead battery 1500 mV -> 0% / critical (not clamped to 100%)
        final deadBatt = SensorTelemetryInterpreter.interpret(
          latest: const {
            'battery_mv': TbTsPoint(
              ts: now,
              rawValue: 1500,
              numericValue: 1500,
            ),
          },
        );
        expect(deadBatt.battery, isNotNull);
        expect(deadBatt.battery!.percent, 0);
        expect(deadBatt.battery!.tone, SensorReadingTone.critical);

        // 3GPP csq == 99 -> unknown/offline (not Good)
        final csq99 = SensorTelemetryInterpreter.interpret(
          latest: const {
            'csq': TbTsPoint(ts: now, rawValue: 99, numericValue: 99),
          },
        );
        expect(csq99.signal, isNotNull);
        expect(csq99.signal!.tone, SensorReadingTone.offline);
        expect(csq99.signal!.qualityLabel, 'Offline');

        // LoRa SNR: +10 dB grades Good, -5 dB grades Weak, both display dB (not dBm)
        final goodSnr = SensorTelemetryInterpreter.interpret(
          latest: const {
            'snr': TbTsPoint(ts: now, rawValue: 10, numericValue: 10),
          },
        );
        final poorSnr = SensorTelemetryInterpreter.interpret(
          latest: const {
            'snr': TbTsPoint(ts: now, rawValue: -5, numericValue: -5),
          },
        );
        expect(goodSnr.signal!.tone, SensorReadingTone.normal);
        expect(goodSnr.signal!.unit, 'dB');
        expect(
          goodSnr.kpiItems.firstWhere((k) => k.key == 'snr').subtitle,
          '10 dB',
        );
        expect(poorSnr.signal!.tone, SensorReadingTone.critical);
        expect(poorSnr.signal!.unit, 'dB');
        expect(
          poorSnr.kpiItems.firstWhere((k) => k.key == 'snr').subtitle,
          '-5 dB',
        );
      },
    );

    test(
      'preserves small decimal precision (0.04 m / 1.04 m), converts Fahrenheit before thresholds, and overrides stale mode attributes with live telemetry',
      () {
        const now = 1731840000000;

        final smallMeter = SensorTelemetryInterpreter.interpret(
          latest: const {
            'waterLevel': TbTsPoint(
              ts: now,
              rawValue: '0.04 m',
              numericValue: 0.04,
            ),
          },
        );
        expect(smallMeter.waterLevel!.formattedLevel, '0.04 m');

        final meterOneZeroFour = SensorTelemetryInterpreter.interpret(
          latest: const {
            'waterLevel': TbTsPoint(
              ts: now,
              rawValue: '1.04 m',
              numericValue: 1.04,
            ),
          },
        );
        expect(meterOneZeroFour.waterLevel!.formattedLevel, '1.04 m');

        // 72 °F (~22.2 °C) must be normal, not critical
        final roomF = SensorTelemetryInterpreter.interpret(
          latest: const {
            'temperature': TbTsPoint(
              ts: now,
              rawValue: '72 °F',
              numericValue: 72,
            ),
          },
        );
        expect(
          roomF.kpiItems.firstWhere((k) => k.key == 'temperature').tone,
          SensorReadingTone.normal,
        );

        // Stale attribute report_type='event' is overridden by live report_type='periodic'
        final clearedMode = SensorTelemetryInterpreter.interpret(
          latest: const {
            'water_level_cm': TbTsPoint(
              ts: now,
              rawValue: 10,
              numericValue: 10,
            ),
            'report_type': TbTsPoint(ts: now, rawValue: 'periodic'),
          },
          attributes: const {
            'install_height_cm': 200,
            'threshold_pct': 90,
            'report_type': 'event',
            'state': 'critical',
          },
        );
        expect(clearedMode.waterLevel!.tone, SensorReadingTone.normal);
        expect(clearedMode.overallTone, SensorReadingTone.normal);
      },
    );

    test(
      'dashboardMapPinsProvider maps ypos->latitude and xpos->longitude matching SensorTelemetryInterpreter',
      () async {
        final dashboard = TbDashboard(
          info: const TbDashboardInfo(
            id: 'dash-map-1',
            title: 'Flood Map',
            createdTime: 1000,
          ),
          configuration: const {
            'widgets': {
              'w1': {
                'typeFullFqn': 'system.maps.openstreet_map',
                'config': {
                  'datasources': [
                    {'entityAliasId': 'alias-1'},
                  ],
                },
              },
            },
            'entityAliases': {
              'alias-1': {
                'filter': {
                  'type': 'singleEntity',
                  'singleEntity': {'entityType': 'DEVICE', 'id': 'dev-xy'},
                },
              },
            },
          },
        );

        final container = ProviderContainer(
          overrides: [
            serverConfigProvider.overrideWith(_DemoServerConfigController.new),
            dashboardRepositoryProvider.overrideWithValue(
              _StubDashboardRepo(dashboard),
            ),
            telemetryRepositoryProvider.overrideWithValue(
              _StubTelemetryRepo(
                latest: const {
                  'xpos': TbTsPoint(
                    ts: 2000,
                    rawValue: 105.85,
                    numericValue: 105.85,
                  ),
                  'ypos': TbTsPoint(
                    ts: 2000,
                    rawValue: 21.03,
                    numericValue: 21.03,
                  ),
                },
                serverAttrs: const [
                  TbAttributeEntry(
                    key: 'xpos',
                    value: 100.0,
                    lastUpdateTs: 1000,
                    scope: TbAttributeScope.serverScope,
                  ),
                  TbAttributeEntry(
                    key: 'ypos',
                    value: 10.0,
                    lastUpdateTs: 1000,
                    scope: TbAttributeScope.serverScope,
                  ),
                ],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final pins = await container.read(
          dashboardMapPinsProvider('dash-map-1').future,
        );
        expect(pins, hasLength(1));
        expect(pins.single.geoPoint.latitude, closeTo(21.03, 0.0001));
        expect(pins.single.geoPoint.longitude, closeTo(105.85, 0.0001));
      },
    );
  });

  group('SensorMapController (Demo mode)', () {
    test(
      'aggregates mapped sensors, watch & alarm counters, regions, and saves coordinates',
      () async {
        final container = ProviderContainer(
          overrides: [
            serverConfigProvider.overrideWith(_DemoServerConfigController.new),
          ],
        );
        addTearDown(container.dispose);
        final sub = container.listen(sensorMapControllerProvider, (_, __) {});
        addTearDown(sub.close);

        final snapshot = await container.read(
          sensorMapControllerProvider.future,
        );
        expect(snapshot.nodes.length, greaterThanOrEqualTo(7));
        expect(snapshot.mappedNodes, isNotEmpty);
        expect(snapshot.alarmCount, greaterThanOrEqualTo(1));
        expect(snapshot.watchCount, greaterThanOrEqualTo(1));
        expect(snapshot.offlineCount, greaterThanOrEqualTo(1));
        expect(snapshot.actionRequiredNodes, isNotEmpty);

        final watchNode = snapshot.nodes.firstWhere(
          (n) => n.device.id == 'dev-8',
        );
        expect(watchNode.status, SensorNodeStatus.watch);
        expect(watchNode.regionInfo.key, 'VN-HN');

        // Save coordinates for previously unmapped dev-3
        await container
            .read(sensorMapControllerProvider.notifier)
            .saveSensorCoordinates(
              deviceId: 'dev-3',
              latitude: 21.0211,
              longitude: 105.8155,
              address: 'East Wing Storage',
            );

        final updated = await container.read(
          sensorMapControllerProvider.future,
        );
        final dev3 = updated.nodes.firstWhere((n) => n.device.id == 'dev-3');
        expect(dev3.hasCoordinates, isTrue);
        expect(dev3.subtitle, 'East Wing Storage');
      },
    );
  });
}

class _StubDashboardRepo extends Fake implements DashboardRepository {
  _StubDashboardRepo(this._dashboard);

  final TbDashboard _dashboard;

  @override
  Future<TbDashboard> getDashboardById(String dashboardId) async => _dashboard;
}

class _StubTelemetryRepo extends Fake implements TelemetryRepository {
  _StubTelemetryRepo({required this.latest, this.serverAttrs = const []});

  final Map<String, TbTsPoint> latest;
  final List<TbAttributeEntry> serverAttrs;

  @override
  Future<Map<String, TbTsPoint>> getLatestTimeseries(
    EntityId entityId, {
    List<String>? keys,
  }) async => latest;

  @override
  Future<List<TbAttributeEntry>> getAttributes(
    EntityId entityId,
    TbAttributeScope scope, {
    List<String>? keys,
  }) async => scope == TbAttributeScope.serverScope ? serverAttrs : const [];
}
