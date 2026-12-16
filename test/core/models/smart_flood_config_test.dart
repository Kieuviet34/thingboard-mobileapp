import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/models/smart_flood_config.dart';
import 'package:thingsboard_democloud_app/core/models/telemetry_models.dart';

Map<String, String> _validSampleForm() => {
  for (final spec in SmartFloodConfig.fields) spec.key: spec.sampleValue,
};

void main() {
  group('SmartFloodConfig', () {
    test('defines all 21 editable SHARED_SCOPE parameters from doc_v1.md', () {
      expect(SmartFloodConfig.fields.length, 21);
      final keys = SmartFloodConfig.fields.map((f) => f.key).toSet();
      expect(keys.length, 21);
      expect(
        keys,
        containsAll([
          'type_name',
          'install_height_cm',
          'sample_count',
          'interval_emergency_s',
          'watch_measure_interval_s',
          'interval_normal_s',
          'log_interval_watch_s',
          'log_interval_s',
          'upload_interval_s',
          'threshold_pct',
          'threshold_rate',
          'watch_calm_count',
          'watch_enter_pct_of_threshold',
          'watch_exit_pct_of_threshold',
          'watch_enter_pct_threshold_rate',
          'watch_exit_pct_threshold_rate',
          'watch_rise_enter_pct',
          'watch_rise_stay_pct',
          'net_backoff_1_s',
          'net_backoff_2_s',
          'net_backoff_max_s',
        ]),
      );
    });

    test('validates default doc_v1.md sample values cleanly', () {
      final result = SmartFloodConfig.validate(_validSampleForm(), isVi: true);
      expect(result.isValid, isTrue);
      expect(result.fieldErrors, isEmpty);
      expect(result.orderingErrors, isEmpty);
    });

    test('enforces inclusive, exclusive, integer, and optional bounds rules', () {
      final values = _validSampleForm();
      // Required field empty
      values['type_name'] = '';
      // Inclusive upper bound violation (0..600)
      values['install_height_cm'] = '601';
      // Integer violation (1..10)
      values['sample_count'] = '5.5';
      // Exclusive lower bound violation (> 0..100)
      values['threshold_pct'] = '0';
      // Exclusive lower bound violation (> 0..30)
      values['threshold_rate'] = '31';
      // Inclusive lower bound violation (1..5)
      values['watch_calm_count'] = '0';
      // Optional field left blank is valid; invalid when populated out of bounds
      values['watch_enter_pct_threshold_rate'] = '';
      values['watch_exit_pct_threshold_rate'] = '0';

      final viResult = SmartFloodConfig.validate(values, isVi: true);
      expect(viResult.isValid, isFalse);
      expect(viResult.fieldErrors['type_name'], 'Bắt buộc nhập');
      expect(viResult.fieldErrors['install_height_cm'], contains('0 – 600'));
      expect(viResult.fieldErrors['sample_count'], 'Phải là số nguyên');
      expect(viResult.fieldErrors['threshold_pct'], contains('> 0'));
      expect(viResult.fieldErrors['threshold_rate'], contains('<= 30'));
      expect(viResult.fieldErrors['watch_calm_count'], contains('1 – 5'));
      expect(
        viResult.fieldErrors.containsKey('watch_enter_pct_threshold_rate'),
        isFalse,
      );
      expect(
        viResult.fieldErrors['watch_exit_pct_threshold_rate'],
        contains('> 0'),
      );

      final enResult = SmartFloodConfig.validate(values, isVi: false);
      expect(enResult.fieldErrors['type_name'], 'Required');
      expect(enResult.fieldErrors['sample_count'], 'Must be an integer');
    });

    test(
      'enforces ordering constraint 1: interval_emergency_s < watch_measure_interval_s < interval_normal_s',
      () {
        final equalCase = _validSampleForm()
          ..['interval_emergency_s'] = '120'
          ..['watch_measure_interval_s'] = '120'
          ..['interval_normal_s'] = '180';

        final res = SmartFloodConfig.validate(equalCase, isVi: true);
        expect(res.isValid, isFalse);
        expect(res.orderingErrors, hasLength(1));
        expect(
          res.orderingErrors.first,
          contains(
            'interval_emergency_s < watch_measure_interval_s < interval_normal_s',
          ),
        );
        expect(res.fieldErrors.containsKey('watch_measure_interval_s'), isTrue);
      },
    );

    test(
      'enforces ordering constraint 2: log_interval_watch_s < log_interval_s < upload_interval_s',
      () {
        final broken = _validSampleForm()
          ..['log_interval_watch_s'] = '60'
          ..['log_interval_s'] = '900'
          ..['upload_interval_s'] = '900';

        final res = SmartFloodConfig.validate(broken, isVi: false);
        expect(res.isValid, isFalse);
        expect(res.orderingErrors, hasLength(1));
        expect(
          res.orderingErrors.first,
          contains('log_interval_watch_s < log_interval_s < upload_interval_s'),
        );
        expect(res.fieldErrors.containsKey('upload_interval_s'), isTrue);
      },
    );

    test(
      'enforces ordering constraint 3: net_backoff_1_s < net_backoff_2_s < net_backoff_max_s',
      () {
        final broken = _validSampleForm()
          ..['net_backoff_1_s'] = '3600'
          ..['net_backoff_2_s'] = '1800'
          ..['net_backoff_max_s'] = '1200';

        final res = SmartFloodConfig.validate(broken, isVi: true);
        expect(res.isValid, isFalse);
        expect(res.orderingErrors, hasLength(1));
        expect(
          res.orderingErrors.first,
          contains('net_backoff_1_s < net_backoff_2_s < net_backoff_max_s'),
        );
        expect(res.fieldErrors.containsKey('net_backoff_2_s'), isTrue);
        expect(res.fieldErrors.containsKey('net_backoff_max_s'), isTrue);
      },
    );

    test(
      'buildSavePayload increments cfg_ver, omits empty optional keys and reboot_req_id',
      () {
        final values = _validSampleForm()
          ..['install_height_cm'] = '250.5'
          ..['watch_enter_pct_threshold_rate'] = ''
          ..['watch_exit_pct_threshold_rate'] = '50';

        final payload = SmartFloodConfig.buildSavePayload(
          values: values,
          currentCfgVer: 71,
        );

        expect(payload['cfg_ver'], 72);
        expect(payload['type_name'], 'lu_quet');
        expect(payload['install_height_cm'], 250.5);
        expect(payload['sample_count'], 5);
        expect(payload['watch_exit_pct_threshold_rate'], 50);
        expect(payload.containsKey('watch_enter_pct_threshold_rate'), isFalse);
        expect(payload.containsKey('reboot_req_id'), isFalse);

        // Null currentCfgVer starts at 1
        final firstSave = SmartFloodConfig.buildSavePayload(
          values: _validSampleForm(),
          currentCfgVer: null,
        );
        expect(firstSave['cfg_ver'], 1);
      },
    );

    test('buildSavePayload throws StateError for invalid form values', () {
      final invalid = _validSampleForm()..['threshold_pct'] = '0';
      expect(
        () => SmartFloodConfig.buildSavePayload(
          values: invalid,
          currentCfgVer: 1,
        ),
        throwsStateError,
      );
    });

    test('buildRebootPayload increments reboot_req_id safely', () {
      expect(SmartFloodConfig.buildRebootPayload(currentRebootReqId: 8), const {
        'reboot_req_id': 9,
      });
      expect(
        SmartFloodConfig.buildRebootPayload(currentRebootReqId: null),
        const {'reboot_req_id': 1},
      );
    });

    test(
      'clearedOptionalKeys returns only optional keys present on server and cleared in form',
      () {
        const shared = [
          TbAttributeEntry(
            key: 'watch_enter_pct_threshold_rate',
            value: 50,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          TbAttributeEntry(
            key: 'watch_exit_pct_threshold_rate',
            value: 40,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
        ];
        final values = _validSampleForm()
          ..['watch_enter_pct_threshold_rate'] = '   '
          ..['watch_exit_pct_threshold_rate'] = '40';

        expect(
          SmartFloodConfig.clearedOptionalKeys(
            values: values,
            sharedAttributes: shared,
          ),
          const ['watch_enter_pct_threshold_rate'],
        );
      },
    );

    test(
      'activeValueFor maps active_type, active_watch_stay_pct_threshold_rate, and standard active_* keys',
      () {
        const clientAttrs = [
          TbAttributeEntry(
            key: 'active_type',
            value: 'lu_quet',
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
          TbAttributeEntry(
            key: 'active_watch_stay_pct_threshold_rate',
            value: 55,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
          TbAttributeEntry(
            key: 'active_install_height_cm',
            value: 200.0,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
        ];

        final typeSpec = SmartFloodConfig.fields.firstWhere(
          (f) => f.key == 'type_name',
        );
        final exitRateSpec = SmartFloodConfig.fields.firstWhere(
          (f) => f.key == 'watch_exit_pct_threshold_rate',
        );
        final heightSpec = SmartFloodConfig.fields.firstWhere(
          (f) => f.key == 'install_height_cm',
        );

        expect(
          SmartFloodConfig.activeValueFor(typeSpec, clientAttrs),
          'lu_quet',
        );
        expect(
          SmartFloodConfig.activeValueFor(exitRateSpec, clientAttrs),
          '55',
        );
        expect(SmartFloodConfig.activeValueFor(heightSpec, clientAttrs), '200');
      },
    );

    test(
      'initialFormValues prefers SHARED_SCOPE, falls back to CLIENT_SCOPE active_*, then samples',
      () {
        const shared = [
          TbAttributeEntry(
            key: 'install_height_cm',
            value: 240,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
          TbAttributeEntry(
            key: 'type_name',
            value: 'custom_flood',
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.sharedScope,
          ),
        ];
        const client = [
          TbAttributeEntry(
            key: 'active_sample_count',
            value: 7,
            lastUpdateTs: 1700000000000,
            scope: TbAttributeScope.clientScope,
          ),
        ];

        final form = SmartFloodConfig.initialFormValues(
          sharedAttributes: shared,
          clientAttributes: client,
        );

        expect(form['install_height_cm'], '240');
        expect(form['type_name'], 'custom_flood');
        expect(form['sample_count'], '7');
        expect(form['interval_normal_s'], '180');
        expect(form['watch_enter_pct_threshold_rate'], '');
      },
    );

    test('describeKey returns localized labels for SmartFlood keys', () {
      expect(
        SmartFloodConfig.describeKey('water_level_cm', isVi: true),
        'Mực nước (cm)',
      );
      expect(
        SmartFloodConfig.describeKey('water_level_cm', isVi: false),
        'Water Level (cm)',
      );
      expect(
        SmartFloodConfig.describeKey('active_type', isVi: true),
        contains('đang chạy'),
      );
      expect(
        SmartFloodConfig.describeKey('active_type', isVi: false),
        contains('(active)'),
      );
    });
  });
}
