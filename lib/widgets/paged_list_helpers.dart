import 'package:flutter/widgets.dart';

/// True when [pos] is within [threshold] px of the end, so the next page of a
/// list should load.
bool isNearBottom(ScrollPosition pos, {double threshold = 240}) =>
    pos.pixels >= pos.maxScrollExtent - threshold;

/// Trims a search box value. Blank means "no search", so this returns null.
String? normalizeSearchQuery(String query) {
  final trimmed = query.trim();
  return trimmed.isEmpty ? null : trimmed;
}
