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

/// Official Vietnam provincial-level administrative unit effective July 1, 2025
/// under National Assembly Resolution 202/2025/QH15 (34 units: 6 municipalities
/// and 28 provinces).
@immutable
class VietnamAdminUnit {
  const VietnamAdminUnit({
    required this.code,
    required this.nameVi,
    required this.nameEn,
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
    latitude: 21.8236,
    longitude: 105.2140,
    mergedFromVi: ['Tuyên Quang', 'Hà Giang'],
    searchAliases: ['Ha Giang', 'Dong Van'],
  ),
  VietnamAdminUnit(
    code: 'LC',
    nameVi: 'Lào Cai',
    nameEn: 'Lao Cai',
    latitude: 22.4809,
    longitude: 103.9755,
    mergedFromVi: ['Lào Cai', 'Yên Bái'],
    searchAliases: ['Yen Bai', 'Sa Pa', 'Sapa'],
  ),
  VietnamAdminUnit(
    code: 'TN',
    nameVi: 'Thái Nguyên',
    nameEn: 'Thai Nguyen',
    latitude: 21.5942,
    longitude: 105.8482,
    mergedFromVi: ['Thái Nguyên', 'Bắc Kạn'],
    searchAliases: ['Bac Kan', 'Ba Be'],
  ),
  VietnamAdminUnit(
    code: 'PT',
    nameVi: 'Phú Thọ',
    nameEn: 'Phu Tho',
    latitude: 21.3227,
    longitude: 105.4020,
    mergedFromVi: ['Phú Thọ', 'Vĩnh Phúc', 'Hòa Bình'],
    searchAliases: ['Viet Tri', 'Vinh Phuc', 'Vinh Yen', 'Hoa Binh'],
  ),
  VietnamAdminUnit(
    code: 'BN',
    nameVi: 'Bắc Ninh',
    nameEn: 'Bac Ninh',
    latitude: 21.1861,
    longitude: 106.0763,
    mergedFromVi: ['Bắc Ninh', 'Bắc Giang'],
    searchAliases: ['Bac Giang', 'Tu Son'],
  ),
  VietnamAdminUnit(
    code: 'HY',
    nameVi: 'Hưng Yên',
    nameEn: 'Hung Yen',
    latitude: 20.6464,
    longitude: 106.0511,
    mergedFromVi: ['Hưng Yên', 'Thái Bình'],
    searchAliases: ['Thai Binh', 'Pho Hien'],
  ),
  VietnamAdminUnit(
    code: 'NB',
    nameVi: 'Ninh Bình',
    nameEn: 'Ninh Binh',
    latitude: 20.2506,
    longitude: 105.9745,
    mergedFromVi: ['Ninh Bình', 'Hà Nam', 'Nam Định'],
    searchAliases: ['Ha Nam', 'Phu Ly', 'Nam Dinh', 'Hoa Lu', 'Tam Diep'],
  ),
  VietnamAdminUnit(
    code: 'QT',
    nameVi: 'Quảng Trị',
    nameEn: 'Quang Tri',
    latitude: 16.8163,
    longitude: 107.1003,
    mergedFromVi: ['Quảng Trị', 'Quảng Bình'],
    searchAliases: ['Quang Binh', 'Dong Hoi', 'Dong Ha', 'Phong Nha'],
  ),
  VietnamAdminUnit(
    code: 'QNG',
    nameVi: 'Quảng Ngãi',
    nameEn: 'Quang Ngai',
    latitude: 15.1214,
    longitude: 108.8044,
    mergedFromVi: ['Quảng Ngãi', 'Kon Tum'],
    searchAliases: ['Kon Tum', 'Ly Son', 'Dung Quat'],
  ),
  VietnamAdminUnit(
    code: 'GL',
    nameVi: 'Gia Lai',
    nameEn: 'Gia Lai',
    latitude: 13.9830,
    longitude: 108.0005,
    mergedFromVi: ['Gia Lai', 'Bình Định'],
    searchAliases: ['Pleiku', 'Binh Dinh', 'Quy Nhon'],
  ),
  VietnamAdminUnit(
    code: 'KH',
    nameVi: 'Khánh Hòa',
    nameEn: 'Khanh Hoa',
    latitude: 12.2388,
    longitude: 109.1967,
    mergedFromVi: ['Khánh Hòa', 'Ninh Thuận'],
    searchAliases: ['Nha Trang', 'Cam Ranh', 'Ninh Thuan', 'Phan Rang'],
  ),
  VietnamAdminUnit(
    code: 'LD',
    nameVi: 'Lâm Đồng',
    nameEn: 'Lam Dong',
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
    latitude: 12.6662,
    longitude: 108.0378,
    mergedFromVi: ['Đắk Lắk', 'Phú Yên'],
    searchAliases: ['Buon Ma Thuot', 'Daklak', 'Phu Yen', 'Tuy Hoa'],
  ),
  VietnamAdminUnit(
    code: 'DNA',
    nameVi: 'Đồng Nai',
    nameEn: 'Dong Nai',
    latitude: 10.9574,
    longitude: 106.8427,
    mergedFromVi: ['Đồng Nai', 'Bình Phước'],
    searchAliases: ['Bien Hoa', 'Long Thanh', 'Binh Phuoc', 'Dong Xoai'],
  ),
  VietnamAdminUnit(
    code: 'TNI',
    nameVi: 'Tây Ninh',
    nameEn: 'Tay Ninh',
    latitude: 11.3352,
    longitude: 106.1099,
    mergedFromVi: ['Tây Ninh', 'Long An'],
    searchAliases: ['Long An', 'Tan An', 'Nui Ba Den'],
  ),
  VietnamAdminUnit(
    code: 'VL',
    nameVi: 'Vĩnh Long',
    nameEn: 'Vinh Long',
    latitude: 10.2537,
    longitude: 105.9722,
    mergedFromVi: ['Vĩnh Long', 'Bến Tre', 'Trà Vinh'],
    searchAliases: ['Ben Tre', 'Tra Vinh'],
  ),
  VietnamAdminUnit(
    code: 'DT',
    nameVi: 'Đồng Tháp',
    nameEn: 'Dong Thap',
    latitude: 10.4938,
    longitude: 105.6882,
    mergedFromVi: ['Đồng Tháp', 'Tiền Giang'],
    searchAliases: ['Cao Lanh', 'Sa Dec', 'Tien Giang', 'My Tho'],
  ),
  VietnamAdminUnit(
    code: 'CM',
    nameVi: 'Cà Mau',
    nameEn: 'Ca Mau',
    latitude: 9.1769,
    longitude: 105.1524,
    mergedFromVi: ['Cà Mau', 'Bạc Liêu'],
    searchAliases: ['Bac Lieu', 'Dat Mui'],
  ),
  VietnamAdminUnit(
    code: 'AG',
    nameVi: 'An Giang',
    nameEn: 'An Giang',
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
    latitude: 22.6667,
    longitude: 106.2500,
    searchAliases: ['Ban Gioc'],
  ),
  VietnamAdminUnit(
    code: 'LCH',
    nameVi: 'Lai Châu',
    nameEn: 'Lai Chau',
    latitude: 22.3864,
    longitude: 103.4703,
  ),
  VietnamAdminUnit(
    code: 'DB',
    nameVi: 'Điện Biên',
    nameEn: 'Dien Bien',
    latitude: 21.3860,
    longitude: 103.0230,
    searchAliases: ['Dien Bien Phu'],
  ),
  VietnamAdminUnit(
    code: 'LS',
    nameVi: 'Lạng Sơn',
    nameEn: 'Lang Son',
    latitude: 21.8537,
    longitude: 106.7615,
    searchAliases: ['Mau Son', 'Dong Dang'],
  ),
  VietnamAdminUnit(
    code: 'SL',
    nameVi: 'Sơn La',
    nameEn: 'Son La',
    latitude: 21.3256,
    longitude: 103.9188,
    searchAliases: ['Moc Chau'],
  ),
  VietnamAdminUnit(
    code: 'QN',
    nameVi: 'Quảng Ninh',
    nameEn: 'Quang Ninh',
    latitude: 20.9712,
    longitude: 107.0448,
    searchAliases: ['Ha Long', 'Halong', 'Cam Pha', 'Mong Cai', 'Uong Bi'],
  ),
  VietnamAdminUnit(
    code: 'TH',
    nameVi: 'Thanh Hóa',
    nameEn: 'Thanh Hoa',
    latitude: 19.8067,
    longitude: 105.7852,
    searchAliases: ['Sam Son', 'Nghi Son'],
  ),
  VietnamAdminUnit(
    code: 'NA',
    nameVi: 'Nghệ An',
    nameEn: 'Nghe An',
    latitude: 18.6796,
    longitude: 105.6813,
    searchAliases: ['Vinh', 'Cua Lo'],
  ),
  VietnamAdminUnit(
    code: 'HT',
    nameVi: 'Hà Tĩnh',
    nameEn: 'Ha Tinh',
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
