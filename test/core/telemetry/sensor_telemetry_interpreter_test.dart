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
  });

  group('SensorMapController (Demo mode)', () {
    test(
      'aggregates mapped sensors, status counters, and saves coordinates',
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
        expect(snapshot.nodes.length, greaterThanOrEqualTo(6));
        expect(snapshot.mappedNodes, isNotEmpty);
        expect(snapshot.alarmCount, greaterThanOrEqualTo(1));
        expect(snapshot.offlineCount, greaterThanOrEqualTo(1));
        expect(snapshot.actionRequiredNodes, isNotEmpty);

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
