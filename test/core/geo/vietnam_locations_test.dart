import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_democloud_app/core/geo/vietnam_locations.dart';

void main() {
  group('Vietnamese search normalization & token matching', () {
    test(
      'normalizes precomposed and NFD Vietnamese characters including đ/Đ',
      () {
        expect(
          normalizeVietnameseForSearch('TP. Hồ Chí Minh'),
          'tp ho chi minh',
        );
        expect(normalizeVietnameseForSearch('Đắk Lắk'), 'dak lak');
        expect(normalizeVietnameseForSearch('Đà Nẵng'), 'da nang');
        // NFD decomposed form: 'Đa\u0300 Na\u0306\u0303ng' / 'Ho\u0302\u0300'
        expect(
          normalizeVietnameseForSearch('Ho\u0302\u0300 Chi\u0301 Minh'),
          'ho chi minh',
        );
        expect(
          normalizeVietnameseForSearch('  Trần  Duy  Hưng / HN '),
          'tran duy hung hn',
        );
      },
    );

    test(
      'matchesSearchTokens requires all tokens across fields accent-insensitively',
      () {
        const fields = ['Trạm Cầu Giấy', 'Hà Nội', 'ALARM'];
        expect(matchesSearchTokens('cau giay', fields), isTrue);
        expect(matchesSearchTokens('ha noi alarm', fields), isTrue);
        expect(matchesSearchTokens('cầu giấy báo động', fields), isFalse);
        expect(matchesSearchTokens('', fields), isTrue);
      },
    );
  });

  group('Vietnam 34 municipalities & provinces (Resolution 202/2025/QH15)', () {
    test(
      'contains exact 34 official units (6 municipalities + 28 provinces)',
      () {
        expect(vietnamAdminUnits.length, 34);
        final municipalities = vietnamAdminUnits
            .where((u) => u.isMunicipality)
            .toList();
        final provinces = vietnamAdminUnits
            .where((u) => !u.isMunicipality)
            .toList();
        expect(municipalities.length, 6);
        expect(provinces.length, 28);

        final codes = vietnamAdminUnits.map((u) => u.code).toSet();
        expect(codes.length, 34);

        for (final unit in vietnamAdminUnits) {
          expect(unit.latitude, inInclusiveRange(7.5, 24.0));
          expect(unit.longitude, inInclusiveRange(101.5, 111.0));
        }
      },
    );

    test('searches current names accent-insensitively', () {
      expect(searchVietnamAdminUnits('ha noi').first.code, 'HN');
      expect(searchVietnamAdminUnits('TP Ho Chi Minh').first.code, 'HCM');
      expect(searchVietnamAdminUnits('can tho').first.code, 'CT');
      expect(searchVietnamAdminUnits('hue').first.code, 'HUE');
      expect(searchVietnamAdminUnits('dak lak').first.code, 'DL');
    });

    test(
      'resolves merged former provinces to their 2025 consolidated unit',
      () {
        expect(findVietnamAdminUnit('Bình Dương')?.code, 'HCM');
        expect(findVietnamAdminUnit('Bà Rịa - Vũng Tàu')?.code, 'HCM');
        expect(findVietnamAdminUnit('Hải Dương')?.code, 'HP');
        expect(findVietnamAdminUnit('Quảng Nam')?.code, 'DN');
        expect(findVietnamAdminUnit('Bắc Giang')?.code, 'BN');
        expect(findVietnamAdminUnit('Thái Bình')?.code, 'HY');
        expect(findVietnamAdminUnit('Nam Định')?.code, 'NB');
        expect(findVietnamAdminUnit('Bình Định')?.code, 'GL');
        expect(findVietnamAdminUnit('Phú Yên')?.code, 'DL');
        expect(findVietnamAdminUnit('Long An')?.code, 'TNI');
        expect(findVietnamAdminUnit('Kiên Giang')?.code, 'AG');
        expect(findVietnamAdminUnit('Bạc Liêu')?.code, 'CM');
      },
    );

    test(
      'nearestVietnamAdminUnit matches nearby coordinates and rejects outside Vietnam',
      () {
        expect(nearestVietnamAdminUnit(21.0285, 105.8542)?.code, 'HN');
        expect(nearestVietnamAdminUnit(10.77, 106.70)?.code, 'HCM');
        expect(nearestVietnamAdminUnit(16.05, 108.20)?.code, 'DN');
        expect(nearestVietnamAdminUnit(51.5074, -0.1278), isNull);
      },
    );

    test(
      'assigns macroRegion across all 34 units and resolves device regions cleanly',
      () {
        final northCount = vietnamAdminUnits
            .where((u) => u.macroRegion == VietnamMacroRegion.north)
            .length;
        final centralCount = vietnamAdminUnits
            .where((u) => u.macroRegion == VietnamMacroRegion.central)
            .length;
        final southCount = vietnamAdminUnits
            .where((u) => u.macroRegion == VietnamMacroRegion.south)
            .length;
        expect(northCount + centralCount + southCount, 34);
        expect(northCount, greaterThan(0));
        expect(centralCount, greaterThan(0));
        expect(southCount, greaterThan(0));

        // 1. Explicit Vietnam province attribute
        final explicitHcm = resolveDeviceRegion(
          explicitRegion: 'TP. Hồ Chí Minh',
        );
        expect(explicitHcm.key, 'VN-HCM');
        expect(explicitHcm.macroRegion, VietnamMacroRegion.south);
        expect(
          explicitHcm.groupLabel(isVi: true),
          'TP. Hồ Chí Minh · Miền Nam',
        );

        // 2. GPS coordinates
        final byCoords = resolveDeviceRegion(
          latitude: 16.0611,
          longitude: 108.2275,
        );
        expect(byCoords.key, 'VN-DN');
        expect(byCoords.macroRegion, VietnamMacroRegion.central);

        // 3. Free-text address / label without coordinates
        final byAddress = resolveDeviceRegion(
          address: 'Trạm Cầu Rồng, Đà Nẵng',
        );
        expect(byAddress.key, 'VN-DN');

        // 4. Generic English device labels never false-match 2-3 letter province codes
        final genericDevice = resolveDeviceRegion(
          name: 'Thermostat-Floor-1',
          label: 'Pressure Transmitter Room 101',
        );
        expect(genericDevice.isUnassigned, isTrue);
      },
    );
  });
}
