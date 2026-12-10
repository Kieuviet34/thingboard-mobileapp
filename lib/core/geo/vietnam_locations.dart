import 'dart:math' as math;

import 'package:flutter/foundation.dart';

const String _viUpperWithDiacritics =
    'ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴĐ';
const String _viLowerWithDiacritics =
    'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ';
const String _viLowerPlain =
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

/// Normalizes text for accent-insensitive, case-insensitive, whitespace-collapsed
/// Vietnamese and English search matching (`đ`/`Đ` -> `d`, combining marks stripped).
String normalizeVietnameseForSearch(String input) {
  if (input.isEmpty) return '';
  final buffer = StringBuffer();
  var prevSpace = true;

  for (final rune in input.trim().runes) {
    final ch = String.fromCharCode(rune);
    // Skip Unicode combining diacritical marks (e.g. NFD decomposed Vietnamese).
    if (rune >= 0x0300 && rune <= 0x036F) continue;

    final upperIdx = _viUpperWithDiacritics.indexOf(ch);
    final lowerIdx = upperIdx >= 0
        ? upperIdx
        : _viLowerWithDiacritics.indexOf(ch);
    final normalizedChar = lowerIdx >= 0
        ? _viLowerPlain[lowerIdx]
        : ch.toLowerCase();

    if (normalizedChar == ' ' ||
        normalizedChar == '\t' ||
        normalizedChar == '\n' ||
        normalizedChar == '-' ||
        normalizedChar == '_' ||
        normalizedChar == '/' ||
        normalizedChar == ',' ||
        normalizedChar == '.') {
      if (!prevSpace) {
        buffer.write(' ');
        prevSpace = true;
      }
      continue;
    }

    buffer.write(normalizedChar);
    prevSpace = false;
  }

  return buffer.toString().trim();
}

/// Returns true when every whitespace-separated token in [query] matches at least
/// one field in [fields] using accent-insensitive normalization.
bool matchesSearchTokens(String query, Iterable<String?> fields) {
  final normalizedQuery = normalizeVietnameseForSearch(query);
  if (normalizedQuery.isEmpty) return true;

  final tokens = normalizedQuery
      .split(' ')
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (tokens.isEmpty) return true;

  final normalizedFields = <String>[
    for (final f in fields)
      if (f != null && f.trim().isNotEmpty) normalizeVietnameseForSearch(f),
  ];
  if (normalizedFields.isEmpty) return false;

  return tokens.every(
    (token) => normalizedFields.any((field) => field.contains(token)),
  );
}

/// Three geographic macro-regions of Vietnam (`Miền Bắc`, `Miền Trung`, `Miền Nam`).
enum VietnamMacroRegion {
  north(
    code: 'NORTH',
    nameVi: 'Miền Bắc',
    nameEn: 'Northern Vietnam',
    shortEn: 'North',
  ),
  central(
    code: 'CENTRAL',
    nameVi: 'Miền Trung',
    nameEn: 'Central Vietnam',
    shortEn: 'Central',
  ),
  south(
    code: 'SOUTH',
    nameVi: 'Miền Nam',
    nameEn: 'Southern Vietnam',
    shortEn: 'South',
  );

  const VietnamMacroRegion({
    required this.code,
    required this.nameVi,
    required this.nameEn,
    required this.shortEn,
  });

  final String code;
  final String nameVi;
  final String nameEn;
  final String shortEn;

  String localizedName({required bool isVi}) => isVi ? nameVi : nameEn;
  String shortLabel({required bool isVi}) => isVi ? nameVi : shortEn;

  static VietnamMacroRegion? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final norm = normalizeVietnameseForSearch(raw);
    return switch (norm) {
      'north' ||
      'northern' ||
      'northern vietnam' ||
      'mien bac' ||
      'bac bo' => VietnamMacroRegion.north,
      'central' ||
      'central vietnam' ||
      'mien trung' ||
      'trung bo' ||
      'tay nguyen' => VietnamMacroRegion.central,
      'south' ||
      'southern' ||
      'southern vietnam' ||
      'mien nam' ||
      'nam bo' => VietnamMacroRegion.south,
      _ => null,
    };
  }
}

/// Official Vietnam provincial-level administrative unit effective July 1, 2025
/// under National Assembly Resolution 202/2025/QH15 (34 units: 6 municipalities
/// and 28 provinces).
@immutable
class VietnamAdminUnit {
  const VietnamAdminUnit({
    required this.code,
    required this.nameVi,
    required this.nameEn,
    required this.macroRegion,
    required this.latitude,
    required this.longitude,
    this.defaultZoom = 11.2,
    this.isMunicipality = false,
    this.mergedFromVi = const <String>[],
    this.searchAliases = const <String>[],
  });

  final String code;
  final String nameVi;
  final String nameEn;
  final VietnamMacroRegion macroRegion;
  final double latitude;
  final double longitude;
  final double defaultZoom;
  final bool isMunicipality;
  final List<String> mergedFromVi;
  final List<String> searchAliases;

  String localizedName({required bool isVi}) => isVi ? nameVi : nameEn;

  String? localizedMergedNote({required bool isVi}) {
    if (mergedFromVi.isEmpty) return null;
    final joined = mergedFromVi.join(', ');
    return isVi ? 'Gồm $joined trước đây' : 'Includes former $joined';
  }

  Iterable<String> get searchableTerms => <String>[
    code,
    nameVi,
    nameEn,
    macroRegion.nameVi,
    macroRegion.nameEn,
    macroRegion.shortEn,
    ...mergedFromVi,
    ...searchAliases,
  ];
}

/// Complete list of all 34 current Vietnam municipalities and provinces
/// (Resolution 202/2025/QH15).
const List<VietnamAdminUnit> vietnamAdminUnits = <VietnamAdminUnit>[
  // --- 6 Centrally-Governed Cities (Thanh pho truc thuoc Trung uong) ---
  VietnamAdminUnit(
    code: 'HN',
    nameVi: 'TP. Hà Nội',
    nameEn: 'Hanoi City',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.0278,
    longitude: 105.8342,
    defaultZoom: 11.6,
    isMunicipality: true,
    searchAliases: ['Ha Noi', 'Hanoi', 'Thu do', 'Cau Giay', 'Hoan Kiem'],
  ),
  VietnamAdminUnit(
    code: 'HCM',
    nameVi: 'TP. Hồ Chí Minh',
    nameEn: 'Ho Chi Minh City',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.8231,
    longitude: 106.6297,
    defaultZoom: 11.2,
    isMunicipality: true,
    mergedFromVi: ['TP. Hồ Chí Minh', 'Bà Rịa - Vũng Tàu', 'Bình Dương'],
    searchAliases: [
      'Ho Chi Minh',
      'Saigon',
      'Sai Gon',
      'TPHCM',
      'HCM',
      'HCMC',
      'Vung Tau',
      'Ba Ria',
      'Thu Dau Mot',
      'Di An',
      'Thu Duc',
    ],
  ),
  VietnamAdminUnit(
    code: 'HP',
    nameVi: 'TP. Hải Phòng',
    nameEn: 'Hai Phong City',
    macroRegion: VietnamMacroRegion.north,
    latitude: 20.8449,
    longitude: 106.6881,
    defaultZoom: 11.2,
    isMunicipality: true,
    mergedFromVi: ['TP. Hải Phòng', 'Hải Dương'],
    searchAliases: ['Hai Phong', 'Haiphong', 'Hai Duong', 'Cat Ba'],
  ),
  VietnamAdminUnit(
    code: 'DN',
    nameVi: 'TP. Đà Nẵng',
    nameEn: 'Da Nang City',
    macroRegion: VietnamMacroRegion.central,
    latitude: 16.0544,
    longitude: 108.2022,
    defaultZoom: 11.2,
    isMunicipality: true,
    mergedFromVi: ['TP. Đà Nẵng', 'Quảng Nam'],
    searchAliases: ['Da Nang', 'Danang', 'Quang Nam', 'Tam Ky', 'Hoi An'],
  ),
  VietnamAdminUnit(
    code: 'HUE',
    nameVi: 'TP. Huế',
    nameEn: 'Hue City',
    macroRegion: VietnamMacroRegion.central,
    latitude: 16.4637,
    longitude: 107.5909,
    defaultZoom: 11.4,
    isMunicipality: true,
    searchAliases: ['Hue', 'Thua Thien Hue', 'Thừa Thiên Huế'],
  ),
  VietnamAdminUnit(
    code: 'CT',
    nameVi: 'TP. Cần Thơ',
    nameEn: 'Can Tho City',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.0452,
    longitude: 105.7469,
    defaultZoom: 11.0,
    isMunicipality: true,
    mergedFromVi: ['TP. Cần Thơ', 'Sóc Trăng', 'Hậu Giang'],
    searchAliases: ['Can Tho', 'Soc Trang', 'Hau Giang', 'Vi Thanh'],
  ),

  // --- 19 Merged Provinces ---
  VietnamAdminUnit(
    code: 'TQ',
    nameVi: 'Tuyên Quang',
    nameEn: 'Tuyen Quang',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.8236,
    longitude: 105.2140,
    mergedFromVi: ['Tuyên Quang', 'Hà Giang'],
    searchAliases: ['Ha Giang', 'Dong Van'],
  ),
  VietnamAdminUnit(
    code: 'LC',
    nameVi: 'Lào Cai',
    nameEn: 'Lao Cai',
    macroRegion: VietnamMacroRegion.north,
    latitude: 22.4809,
    longitude: 103.9755,
    mergedFromVi: ['Lào Cai', 'Yên Bái'],
    searchAliases: ['Yen Bai', 'Sa Pa', 'Sapa'],
  ),
  VietnamAdminUnit(
    code: 'TN',
    nameVi: 'Thái Nguyên',
    nameEn: 'Thai Nguyen',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.5942,
    longitude: 105.8482,
    mergedFromVi: ['Thái Nguyên', 'Bắc Kạn'],
    searchAliases: ['Bac Kan', 'Ba Be'],
  ),
  VietnamAdminUnit(
    code: 'PT',
    nameVi: 'Phú Thọ',
    nameEn: 'Phu Tho',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.3227,
    longitude: 105.4020,
    mergedFromVi: ['Phú Thọ', 'Vĩnh Phúc', 'Hòa Bình'],
    searchAliases: ['Viet Tri', 'Vinh Phuc', 'Vinh Yen', 'Hoa Binh'],
  ),
  VietnamAdminUnit(
    code: 'BN',
    nameVi: 'Bắc Ninh',
    nameEn: 'Bac Ninh',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.1861,
    longitude: 106.0763,
    mergedFromVi: ['Bắc Ninh', 'Bắc Giang'],
    searchAliases: ['Bac Giang', 'Tu Son'],
  ),
  VietnamAdminUnit(
    code: 'HY',
    nameVi: 'Hưng Yên',
    nameEn: 'Hung Yen',
    macroRegion: VietnamMacroRegion.north,
    latitude: 20.6464,
    longitude: 106.0511,
    mergedFromVi: ['Hưng Yên', 'Thái Bình'],
    searchAliases: ['Thai Binh', 'Pho Hien'],
  ),
  VietnamAdminUnit(
    code: 'NB',
    nameVi: 'Ninh Bình',
    nameEn: 'Ninh Binh',
    macroRegion: VietnamMacroRegion.north,
    latitude: 20.2506,
    longitude: 105.9745,
    mergedFromVi: ['Ninh Bình', 'Hà Nam', 'Nam Định'],
    searchAliases: ['Ha Nam', 'Phu Ly', 'Nam Dinh', 'Hoa Lu', 'Tam Diep'],
  ),
  VietnamAdminUnit(
    code: 'QT',
    nameVi: 'Quảng Trị',
    nameEn: 'Quang Tri',
    macroRegion: VietnamMacroRegion.central,
    latitude: 16.8163,
    longitude: 107.1003,
    mergedFromVi: ['Quảng Trị', 'Quảng Bình'],
    searchAliases: ['Quang Binh', 'Dong Hoi', 'Dong Ha', 'Phong Nha'],
  ),
  VietnamAdminUnit(
    code: 'QNG',
    nameVi: 'Quảng Ngãi',
    nameEn: 'Quang Ngai',
    macroRegion: VietnamMacroRegion.central,
    latitude: 15.1214,
    longitude: 108.8044,
    mergedFromVi: ['Quảng Ngãi', 'Kon Tum'],
    searchAliases: ['Kon Tum', 'Ly Son', 'Dung Quat'],
  ),
  VietnamAdminUnit(
    code: 'GL',
    nameVi: 'Gia Lai',
    nameEn: 'Gia Lai',
    macroRegion: VietnamMacroRegion.central,
    latitude: 13.9830,
    longitude: 108.0005,
    mergedFromVi: ['Gia Lai', 'Bình Định'],
    searchAliases: ['Pleiku', 'Binh Dinh', 'Quy Nhon'],
  ),
  VietnamAdminUnit(
    code: 'KH',
    nameVi: 'Khánh Hòa',
    nameEn: 'Khanh Hoa',
    macroRegion: VietnamMacroRegion.central,
    latitude: 12.2388,
    longitude: 109.1967,
    mergedFromVi: ['Khánh Hòa', 'Ninh Thuận'],
    searchAliases: ['Nha Trang', 'Cam Ranh', 'Ninh Thuan', 'Phan Rang'],
  ),
  VietnamAdminUnit(
    code: 'LD',
    nameVi: 'Lâm Đồng',
    nameEn: 'Lam Dong',
    macroRegion: VietnamMacroRegion.central,
    latitude: 11.9404,
    longitude: 108.4583,
    mergedFromVi: ['Lâm Đồng', 'Đắk Nông', 'Bình Thuận'],
    searchAliases: [
      'Da Lat',
      'Dalat',
      'Bao Loc',
      'Dak Nong',
      'Gia Nghia',
      'Binh Thuan',
      'Phan Thiet',
      'Mui Ne',
    ],
  ),
  VietnamAdminUnit(
    code: 'DL',
    nameVi: 'Đắk Lắk',
    nameEn: 'Dak Lak',
    macroRegion: VietnamMacroRegion.central,
    latitude: 12.6662,
    longitude: 108.0378,
    mergedFromVi: ['Đắk Lắk', 'Phú Yên'],
    searchAliases: ['Buon Ma Thuot', 'Daklak', 'Phu Yen', 'Tuy Hoa'],
  ),
  VietnamAdminUnit(
    code: 'DNA',
    nameVi: 'Đồng Nai',
    nameEn: 'Dong Nai',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.9574,
    longitude: 106.8427,
    mergedFromVi: ['Đồng Nai', 'Bình Phước'],
    searchAliases: ['Bien Hoa', 'Long Thanh', 'Binh Phuoc', 'Dong Xoai'],
  ),
  VietnamAdminUnit(
    code: 'TNI',
    nameVi: 'Tây Ninh',
    nameEn: 'Tay Ninh',
    macroRegion: VietnamMacroRegion.south,
    latitude: 11.3352,
    longitude: 106.1099,
    mergedFromVi: ['Tây Ninh', 'Long An'],
    searchAliases: ['Long An', 'Tan An', 'Nui Ba Den'],
  ),
  VietnamAdminUnit(
    code: 'VL',
    nameVi: 'Vĩnh Long',
    nameEn: 'Vinh Long',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.2537,
    longitude: 105.9722,
    mergedFromVi: ['Vĩnh Long', 'Bến Tre', 'Trà Vinh'],
    searchAliases: ['Ben Tre', 'Tra Vinh'],
  ),
  VietnamAdminUnit(
    code: 'DT',
    nameVi: 'Đồng Tháp',
    nameEn: 'Dong Thap',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.4938,
    longitude: 105.6882,
    mergedFromVi: ['Đồng Tháp', 'Tiền Giang'],
    searchAliases: ['Cao Lanh', 'Sa Dec', 'Tien Giang', 'My Tho'],
  ),
  VietnamAdminUnit(
    code: 'CM',
    nameVi: 'Cà Mau',
    nameEn: 'Ca Mau',
    macroRegion: VietnamMacroRegion.south,
    latitude: 9.1769,
    longitude: 105.1524,
    mergedFromVi: ['Cà Mau', 'Bạc Liêu'],
    searchAliases: ['Bac Lieu', 'Dat Mui'],
  ),
  VietnamAdminUnit(
    code: 'AG',
    nameVi: 'An Giang',
    nameEn: 'An Giang',
    macroRegion: VietnamMacroRegion.south,
    latitude: 10.5216,
    longitude: 105.1259,
    mergedFromVi: ['An Giang', 'Kiên Giang'],
    searchAliases: [
      'Long Xuyen',
      'Chau Doc',
      'Kien Giang',
      'Rach Gia',
      'Phu Quoc',
    ],
  ),

  // --- 9 Unchanged Provinces ---
  VietnamAdminUnit(
    code: 'CB',
    nameVi: 'Cao Bằng',
    nameEn: 'Cao Bang',
    macroRegion: VietnamMacroRegion.north,
    latitude: 22.6667,
    longitude: 106.2500,
    searchAliases: ['Ban Gioc'],
  ),
  VietnamAdminUnit(
    code: 'LCH',
    nameVi: 'Lai Châu',
    nameEn: 'Lai Chau',
    macroRegion: VietnamMacroRegion.north,
    latitude: 22.3864,
    longitude: 103.4703,
  ),
  VietnamAdminUnit(
    code: 'DB',
    nameVi: 'Điện Biên',
    nameEn: 'Dien Bien',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.3860,
    longitude: 103.0230,
    searchAliases: ['Dien Bien Phu'],
  ),
  VietnamAdminUnit(
    code: 'LS',
    nameVi: 'Lạng Sơn',
    nameEn: 'Lang Son',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.8537,
    longitude: 106.7615,
    searchAliases: ['Mau Son', 'Dong Dang'],
  ),
  VietnamAdminUnit(
    code: 'SL',
    nameVi: 'Sơn La',
    nameEn: 'Son La',
    macroRegion: VietnamMacroRegion.north,
    latitude: 21.3256,
    longitude: 103.9188,
    searchAliases: ['Moc Chau'],
  ),
  VietnamAdminUnit(
    code: 'QN',
    nameVi: 'Quảng Ninh',
    nameEn: 'Quang Ninh',
    macroRegion: VietnamMacroRegion.north,
    latitude: 20.9712,
    longitude: 107.0448,
    searchAliases: ['Ha Long', 'Halong', 'Cam Pha', 'Mong Cai', 'Uong Bi'],
  ),
  VietnamAdminUnit(
    code: 'TH',
    nameVi: 'Thanh Hóa',
    nameEn: 'Thanh Hoa',
    macroRegion: VietnamMacroRegion.central,
    latitude: 19.8067,
    longitude: 105.7852,
    searchAliases: ['Sam Son', 'Nghi Son'],
  ),
  VietnamAdminUnit(
    code: 'NA',
    nameVi: 'Nghệ An',
    nameEn: 'Nghe An',
    macroRegion: VietnamMacroRegion.central,
    latitude: 18.6796,
    longitude: 105.6813,
    searchAliases: ['Vinh', 'Cua Lo'],
  ),
  VietnamAdminUnit(
    code: 'HT',
    nameVi: 'Hà Tĩnh',
    nameEn: 'Ha Tinh',
    macroRegion: VietnamMacroRegion.central,
    latitude: 18.3560,
    longitude: 105.8877,
    searchAliases: ['Ky Anh', 'Vung Ang'],
  ),
];

/// Returns matching current Vietnam municipalities/provinces using accent-insensitive
/// token matching within any current name, former merged province name, code, or hub alias.
List<VietnamAdminUnit> searchVietnamAdminUnits(String query) {
  final normalized = normalizeVietnameseForSearch(query);
  if (normalized.isEmpty) return vietnamAdminUnits;

  return vietnamAdminUnits
      .where(
        (unit) => unit.searchableTerms.any(
          (term) => matchesSearchTokens(normalized, <String>[term]),
        ),
      )
      .toList(growable: false);
}

/// Looks up a single matching [VietnamAdminUnit] by name, code, or alias.
VietnamAdminUnit? findVietnamAdminUnit(String? query) {
  if (query == null || query.trim().isEmpty) return null;
  final matches = searchVietnamAdminUnits(query);
  if (matches.isEmpty) return null;
  final norm = normalizeVietnameseForSearch(query);
  for (final u in matches) {
    if (u.searchableTerms.any(
      (term) => normalizeVietnameseForSearch(term) == norm,
    )) {
      return u;
    }
  }
  return matches.first;
}

/// Returns the nearest [VietnamAdminUnit] within ~250 km of [latitude]/[longitude],
/// or `null` if coordinates are outside Vietnam's geographic region.
VietnamAdminUnit? nearestVietnamAdminUnit(double latitude, double longitude) {
  // Quick bounding box around Vietnam territory + offshore islands (Phu Quoc, Ly Son, etc.).
  if (latitude < 7.5 ||
      latitude > 24.0 ||
      longitude < 101.5 ||
      longitude > 111.0) {
    return null;
  }

  VietnamAdminUnit? best;
  var bestDistanceKm = double.infinity;
  for (final unit in vietnamAdminUnits) {
    final km = _haversineKm(latitude, longitude, unit.latitude, unit.longitude);
    if (km < bestDistanceKm) {
      bestDistanceKm = km;
      best = unit;
    }
  }
  return bestDistanceKm <= 250.0 ? best : null;
}

/// Resolved geographic region metadata for a device, supporting Vietnam's 34
/// administrative provinces/municipalities, 3 macro-regions (`Miền Bắc`,
/// `Miền Trung`, `Miền Nam`), explicit custom `region`/`zone` attributes, and
/// an `Unassigned` fallback.
@immutable
class DeviceRegionInfo {
  const DeviceRegionInfo({
    required this.key,
    this.provinceUnit,
    this.macroRegion,
    this.customLabel,
  });

  const DeviceRegionInfo.unassigned()
    : key = unassignedKey,
      provinceUnit = null,
      macroRegion = null,
      customLabel = null;

  factory DeviceRegionInfo.fromAdminUnit(VietnamAdminUnit unit) {
    return DeviceRegionInfo(
      key: 'VN-${unit.code}',
      provinceUnit: unit,
      macroRegion: unit.macroRegion,
    );
  }

  factory DeviceRegionInfo.fromMacroRegion(VietnamMacroRegion macro) {
    return DeviceRegionInfo(key: 'MACRO-${macro.code}', macroRegion: macro);
  }

  factory DeviceRegionInfo.custom(String label) {
    final trimmed = label.trim();
    final slug = normalizeVietnameseForSearch(trimmed).replaceAll(' ', '-');
    return DeviceRegionInfo(
      key: 'CUSTOM-${slug.isEmpty ? trimmed : slug}',
      customLabel: trimmed,
    );
  }

  static const String unassignedKey = 'UNASSIGNED';

  final String key;
  final VietnamAdminUnit? provinceUnit;
  final VietnamMacroRegion? macroRegion;
  final String? customLabel;

  bool get isUnassigned => key == unassignedKey;
  bool get isAssigned => !isUnassigned;

  /// Sort order: Northern -> Central -> Southern -> Custom -> Unassigned.
  int get sortRank {
    if (isUnassigned) return 99;
    if (macroRegion != null) return macroRegion!.index;
    return 10;
  }

  /// Compact badge label (e.g. `TP. Hà Nội` / `Hanoi City` / `East Wing`).
  String shortLabel({required bool isVi}) {
    if (provinceUnit != null) {
      return provinceUnit!.localizedName(isVi: isVi);
    }
    if (macroRegion != null) {
      return macroRegion!.shortLabel(isVi: isVi);
    }
    if (customLabel != null && customLabel!.isNotEmpty) {
      return customLabel!;
    }
    return isVi ? 'Chưa phân vùng' : 'Unassigned';
  }

  /// Full group header label including macro-region when a Vietnam province is known
  /// (e.g. `TP. Hà Nội · Miền Bắc` / `Hanoi City · North`).
  String groupLabel({required bool isVi}) {
    if (provinceUnit != null) {
      return '${provinceUnit!.localizedName(isVi: isVi)} · ${provinceUnit!.macroRegion.shortLabel(isVi: isVi)}';
    }
    return shortLabel(isVi: isVi);
  }

  /// Searchable terms for region filtering and accent-insensitive device search.
  Iterable<String> get searchableTerms => <String>[
    key,
    if (provinceUnit != null) ...provinceUnit!.searchableTerms,
    if (macroRegion != null) ...<String>[
      macroRegion!.nameVi,
      macroRegion!.nameEn,
      macroRegion!.shortEn,
    ],
    if (customLabel != null) customLabel!,
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is DeviceRegionInfo && other.key == key);

  @override
  int get hashCode => key.hashCode;
}

/// Resolves a [DeviceRegionInfo] from explicit region attributes, GPS coordinates,
/// address, device label, or device name.
DeviceRegionInfo resolveDeviceRegion({
  String? explicitRegion,
  double? latitude,
  double? longitude,
  String? address,
  String? label,
  String? name,
}) {
  final coordUnit = (latitude != null && longitude != null)
      ? nearestVietnamAdminUnit(latitude, longitude)
      : null;

  final trimmedExplicit = explicitRegion?.trim();
  if (trimmedExplicit != null && trimmedExplicit.isNotEmpty) {
    final macro = VietnamMacroRegion.tryParse(trimmedExplicit);
    if (macro != null) {
      if (coordUnit != null && coordUnit.macroRegion == macro) {
        return DeviceRegionInfo.fromAdminUnit(coordUnit);
      }
      return DeviceRegionInfo.fromMacroRegion(macro);
    }
    final exactUnit = findVietnamAdminUnit(trimmedExplicit);
    if (exactUnit != null) {
      return DeviceRegionInfo.fromAdminUnit(exactUnit);
    }
    return DeviceRegionInfo.custom(trimmedExplicit);
  }

  if (coordUnit != null) {
    return DeviceRegionInfo.fromAdminUnit(coordUnit);
  }

  for (final hint in <String?>[address, label, name]) {
    final unit = _extractVietnamUnitFromFreeText(hint);
    if (unit != null) {
      return DeviceRegionInfo.fromAdminUnit(unit);
    }
    final macro = _extractMacroRegionFromFreeText(hint);
    if (macro != null) {
      return DeviceRegionInfo.fromMacroRegion(macro);
    }
  }

  return const DeviceRegionInfo.unassigned();
}

VietnamAdminUnit? _extractVietnamUnitFromFreeText(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final normText = ' ${normalizeVietnameseForSearch(raw)} ';
  if (normText.trim().isEmpty) return null;

  VietnamAdminUnit? bestUnit;
  var bestLength = 0;

  for (final unit in vietnamAdminUnits) {
    final candidateNames = <String>[
      unit.nameVi,
      unit.nameEn,
      ...unit.mergedFromVi,
      ...unit.searchAliases,
    ];
    for (final candidate in candidateNames) {
      var normCandidate = normalizeVietnameseForSearch(candidate);
      if (normCandidate.startsWith('tp ')) {
        normCandidate = normCandidate.substring(3).trim();
      }
      if (normCandidate.endsWith(' city')) {
        normCandidate = normCandidate
            .substring(0, normCandidate.length - 5)
            .trim();
      }
      // Require >= 4 characters (or explicit 'hue' whole word) so 2-3 letter
      // codes never false-match unrelated English words.
      if (normCandidate.length < 4 && normCandidate != 'hue') continue;
      if (normText.contains(' $normCandidate ') &&
          normCandidate.length > bestLength) {
        bestLength = normCandidate.length;
        bestUnit = unit;
      }
    }
  }
  return bestUnit;
}

VietnamMacroRegion? _extractMacroRegionFromFreeText(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final normText = ' ${normalizeVietnameseForSearch(raw)} ';
  if (normText.contains(' mien bac ')) return VietnamMacroRegion.north;
  if (normText.contains(' mien trung ')) return VietnamMacroRegion.central;
  if (normText.contains(' mien nam ')) return VietnamMacroRegion.south;
  return null;
}

double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const rKm = 6371.0;
  final dLat = _degToRad(lat2 - lat1);
  final dLon = _degToRad(lon2 - lon1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_degToRad(lat1)) *
          math.cos(_degToRad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return rKm * c;
}

double _degToRad(double deg) => deg * (math.pi / 180.0);
