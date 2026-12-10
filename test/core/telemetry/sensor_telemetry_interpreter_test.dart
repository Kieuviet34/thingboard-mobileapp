import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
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
