import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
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

    test(
      'vietnamProvinceBoundariesProvider auto-disposes on transient failure, retries on next read, and keeps alive on success',
      () async {
        final realJson = await rootBundle.loadString(
          kVietnamProvinceBoundariesAsset,
        );
        var attempts = 0;

        final container = ProviderContainer(
          overrides: [
            vietnamProvinceBoundariesAssetLoaderProvider.overrideWithValue(
              () async {
                attempts += 1;
                if (attempts == 1) {
                  throw StateError('transient asset load error');
                }
                return realJson;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        // First read fails; closing listener auto-disposes the failed provider.
        final sub1 = container.listen(
          vietnamProvinceBoundariesProvider,
          (_, _) {},
        );
        await expectLater(
          container.read(vietnamProvinceBoundariesProvider.future),
          throwsA(isA<StateError>()),
        );
        expect(attempts, 1);
        sub1.close();
        await Future<void>.delayed(Duration.zero);

        // Next read automatically retries without manual invalidation and succeeds.
        final sub2 = container.listen(
          vietnamProvinceBoundariesProvider,
          (_, _) {},
        );
        final geometries = await container.read(
          vietnamProvinceBoundariesProvider.future,
        );
        expect(attempts, 2);
        expect(geometries.length, 34);

        // Closing listener after success keeps the parsed map cached via keepAlive().
        sub2.close();
        await Future<void>.delayed(Duration.zero);
        final cached = await container.read(
          vietnamProvinceBoundariesProvider.future,
        );
        expect(attempts, 2);
        expect(identical(geometries, cached), isTrue);
      },
    );

    test(
      'buildVietnamChoroplethPolygonLayer memoizes polygon list for unchanged inputs',
      () async {
        final raw = await rootBundle.loadString(
          kVietnamProvinceBoundariesAsset,
        );
        final geometries = parseVietnamProvinceBoundariesJson(raw);

        final layer1 = buildVietnamChoroplethPolygonLayer(
          geometries: geometries,
          clusters: const {},
          isOverviewMode: true,
          isDark: false,
          focusedProvinceCode: 'HN',
        );
        final layer2 = buildVietnamChoroplethPolygonLayer(
          geometries: geometries,
          clusters: const {},
          isOverviewMode: true,
          isDark: false,
          focusedProvinceCode: 'HN',
        );

        expect(identical(layer1.polygons, layer2.polygons), isTrue);
      },
    );
  });
}
