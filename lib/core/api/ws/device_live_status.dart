import 'package:flutter/foundation.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';

/// One device's state as last reported over the WebSocket. Null fields mean
/// "not reported yet". [activeTs] is the server timestamp of [active], so an
/// older `active` point never overwrites a newer one.
@immutable
class LiveDevice {
  const LiveDevice({this.type, this.active, this.activeTs});

  final String? type;
  final bool? active;
  final int? activeTs;
}

/// Live `active` state and profile name of every device the socket reports.
@immutable
class DeviceLiveSnapshot {
  const DeviceLiveSnapshot([this.devices = const {}, this.complete = false]);

  final Map<String, LiveDevice> devices;

  /// True once the subscription's first page reported `hasNext: false`, i.e.
  /// [devices] covers every device, so the counts are safe to show.
  final bool complete;

  bool get isEmpty => devices.isEmpty;

  /// Active/inactive counts grouped by device type (profile name).
  Map<String, ({int active, int inactive})> countsByType() {
    final counts = <String, ({int active, int inactive})>{};
    for (final d in devices.values) {
      final type = d.type;
      if (type == null) continue;
      final c = counts[type] ?? (active: 0, inactive: 0);
      counts[type] = d.active == true
          ? (active: c.active + 1, inactive: c.inactive)
          : (active: c.active, inactive: c.inactive + 1);
    }
    return counts;
  }

  /// [device] with its `active` replaced by the live value when one is known.
  TbDeviceInfo withStatus(TbDeviceInfo device) {
    final live = devices[device.id]?.active;
    if (live == null || live == device.active) return device;
    return device.copyWith(active: live);
  }
}

/// Folds one entity-data frame into [current].
///
/// A `data` page is the full first page of the subscription, so it replaces the
/// map (a reconnect drops devices that were deleted meanwhile). An `update`
/// row only changes the fields it carries, and only when its timestamp is not
/// older than the stored one.
DeviceLiveSnapshot applyDeviceLiveFrame(
  DeviceLiveSnapshot current,
  Map<String, dynamic> frame,
) {
  final data = frame['data'] as Map<String, dynamic>?;
  final updates = (frame['update'] as List<dynamic>?) ?? const [];
  final hasNext = data?['hasNext'];
  final complete = hasNext is bool ? !hasNext : current.complete;
  if (data == null && updates.isEmpty && complete == current.complete) {
    return current;
  }

  final next = data == null
      ? Map<String, LiveDevice>.of(current.devices)
      : <String, LiveDevice>{};
  final rows = <dynamic>[
    ...((data?['data'] as List<dynamic>?) ?? const []),
    ...updates,
  ];
  for (final row in rows) {
    if (row is! Map<String, dynamic>) continue;
    final id = (row['entityId'] as Map<String, dynamic>?)?['id'] as String?;
    if (id == null || id.isEmpty) continue;
    final latest = row['latest'] as Map<String, dynamic>? ?? const {};
    final typePoint = _point(latest, 'ENTITY_FIELD', 'type');
    final activePoint = _point(latest, 'SERVER_ATTRIBUTE', 'active');
    final previous = next[id] ?? const LiveDevice();

    final ts = (activePoint?['ts'] as num?)?.toInt();
    final parsedBool = _tryParseBool(activePoint?['value']);
    final prevTs = previous.activeTs;
    final takeActive =
        parsedBool != null &&
        (prevTs == null ||
            prevTs == 0 ||
            (ts != null && ts > 0 && ts >= prevTs));
    next[id] = LiveDevice(
      type: typePoint?['value']?.toString() ?? previous.type,
      active: takeActive ? parsedBool : previous.active,
      activeTs: takeActive ? ts : previous.activeTs,
    );
  }
  return DeviceLiveSnapshot(next, complete);
}

Map<String, dynamic>? _point(
  Map<String, dynamic> latest,
  String scope,
  String key,
) {
  final scoped = latest[scope];
  if (scoped is! Map<String, dynamic>) return null;
  final point = scoped[key];
  return point is Map<String, dynamic> ? point : null;
}

/// Parses wire boolean values while ignoring empty placeholder `""` strings
/// returned by ThingsBoard `ENTITY_DATA` when an attribute is unset (`ts: 0`).
bool? _tryParseBool(Object? value) {
  if (value is bool) return value;
  if (value is String) {
    final normalized = value.trim().toLowerCase();
    if (normalized == 'true') return true;
    if (normalized == 'false') return false;
  }
  return null;
}

/// Ids of loaded rows whose live `active` contradicts the stored one, sorted.
/// A filtered Online or Offline list was fetched before the change, so these
/// rows need a refetch. Only rows already loaded are checked: a device that
/// becomes Online while the filter is on is picked up on the next refresh.
List<String> mismatchedDeviceIds(
  DeviceLiveSnapshot live,
  Iterable<TbDeviceInfo> rows,
) {
  final ids = [
    for (final d in rows)
      if (live.devices[d.id]?.active case final known? when known != d.active)
        d.id,
  ]..sort();
  return ids;
}

/// Why a filtered Online or Offline list needs a refetch, as a key that changes
/// only when the answer changes; null when the list is current. Loaded rows that
/// disagree with live state, or a live count that differs from the server total,
/// both count. The caller refetches once per key.
///
/// The live count covers every device, so it only compares when [totalElements]
/// is given: pass null for a list narrowed by type or search.
String? filteredListRefetchKey(
  DeviceLiveSnapshot live, {
  required Iterable<TbDeviceInfo> rows,
  required int? totalElements,
  required bool? activeFilter,
}) {
  if (activeFilter == null) return null;
  final mismatched = mismatchedDeviceIds(live, rows);
  if (mismatched.isNotEmpty) {
    return '$activeFilter|rows:${mismatched.join(',')}';
  }
  if (live.complete && totalElements != null) {
    final matching = live.devices.values
        .where((d) => d.active == activeFilter)
        .length;
    if (matching != totalElements) return '$activeFilter|count:$matching';
  }
  return null;
}
