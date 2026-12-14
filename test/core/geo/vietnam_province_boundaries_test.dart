import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_province_boundaries.dart';
import 'package:thingsboard_democloud_app/widgets/sensor/tb_vietnam_choropleth_layer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Vietnam 34-province boundary asset & cluster aggregation', () {
    test(
      'bundled assets/geo/vietnam_provinces_34.json covers all 34 VietnamAdminUnit codes with valid polygon rings',
      () async {
        final raw = await rootBundle.loadString(
          kVietnamProvinceBoundariesAsset,
        );
        final geometries = parseVietnamProvinceBoundariesJson(raw);

        expect(geometries.length, 34);
        for (final unit in vietnamAdminUnits) {
          final geom = geometries[unit.code];
          expect(geom, isNotNull, reason: 'Missing geometry for ${unit.code}');
          expect(geom!.rings, isNotEmpty);
          for (final ring in geom.rings) {
            expect(ring.length, greaterThanOrEqualTo(3));
          }
          expect(geom.labelPoint.latitude, inInclusiveRange(7.0, 24.0));
          expect(geom.labelPoint.longitude, inInclusiveRange(101.5, 115.0));
        }
      },
    );

    test(
      'aggregateProvinceClusters groups sensors by province with alert and total counts',
      () async {
        final raw = await rootBundle.loadString(
          kVietnamProvinceBoundariesAsset,
        );
        final geometries = parseVietnamProvinceBoundariesJson(raw);

        final sample = <({String id, LatLng pt, String status})>[
          (id: 's1', pt: const LatLng(21.0285, 105.8542), status: 'alarm'),
          (id: 's2', pt: const LatLng(21.0245, 105.8412), status: 'watch'),
          (id: 's3', pt: const LatLng(21.0310, 105.7820), status: 'active'),
          (id: 's4', pt: const LatLng(10.7769, 106.7009), status: 'offline'),
        ];

        final clusters = aggregateProvinceClusters(
          items: sample,
          provinceOf: (s) =>
              nearestVietnamAdminUnit(s.pt.latitude, s.pt.longitude),
          pointOf: (s) => s.pt,
          isAlarm: (s) => s.status == 'alarm',
          isWatch: (s) => s.status == 'watch',
          isOffline: (s) => s.status == 'offline',
          geometries: geometries,
        );

        expect(clusters.keys, containsAll(['HN', 'HCM']));
        final hn = clusters['HN']!;
        expect(hn.totalCount, 3);
        expect(hn.alarmCount, 1);
        expect(hn.watchCount, 1);
        expect(hn.alertCount, 2);
        expect(hn.activeCount, 1);
        expect(hn.anchor, geometries['HN']!.labelPoint);

        final hcm = clusters['HCM']!;
        expect(hcm.totalCount, 1);
        expect(hcm.offlineCount, 1);
        expect(hcm.alertCount, 0);
      },
    );
  });
}
