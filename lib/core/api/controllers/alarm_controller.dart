import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/audit_log_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/sensor_map_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/alarm_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/audit_log_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

final alarmRepositoryProvider = Provider<AlarmRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoAlarmRepository(ref.read(alarmsProvider));
  }
  return RestAlarmRepository(client: ref.watch(tbApiClientProvider));
});

/// Active filter state for the main Alarms view.
///
/// Defaults to [TbAlarmFilter.defaultActiveUnack] (`ACTIVE` + `UNACK`) so
/// acknowledging or clearing an alarm immediately removes it from the queue.
final alarmFilterProvider = StateProvider.autoDispose<TbAlarmFilter>(
  (ref) => TbAlarmFilter.defaultActiveUnack,
);

/// Session-scoped overlay of optimistic & confirmed alarm mutations (`ack`,
/// `clear`, `assign`) so every active [AlarmsNotifier], banner, badge, and map
/// reflects mutations immediately without self-invalidation flicker or stale
/// server indexing lag.
class AlarmMutationOverlayNotifier extends Notifier<Map<String, TbAlarmInfo>> {
  @override
  Map<String, TbAlarmInfo> build() {
    ref.watch(
      serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
    );
    return const <String, TbAlarmInfo>{};
  }

  void put(TbAlarmInfo alarm) {
    if (alarm.id.isEmpty) return;
    state = <String, TbAlarmInfo>{...state, alarm.id: alarm};
  }

  void remove(String alarmId) {
    if (!state.containsKey(alarmId)) return;
    final next = Map<String, TbAlarmInfo>.of(state)..remove(alarmId);
    state = next;
  }

  void clearAll() {
    if (state.isEmpty) return;
    state = const <String, TbAlarmInfo>{};
  }
}

final alarmMutationOverlayProvider =
    NotifierProvider<AlarmMutationOverlayNotifier, Map<String, TbAlarmInfo>>(
      AlarmMutationOverlayNotifier.new,
    );

bool _hasAssignee(TbAlarmInfo alarm) =>
    alarm.assigneeId != null ||
    alarm.assigneeName != null ||
    alarm.assigneeEmail != null;

TbAlarmInfo _applyOverlayItem(TbAlarmInfo base, TbAlarmInfo mutated) {
  final clearAssignee = !_hasAssignee(mutated) && _hasAssignee(base);
  return base.copyWith(
    acknowledged: base.acknowledged || mutated.acknowledged,
    cleared: base.cleared || mutated.cleared,
    assigneeId: clearAssignee ? null : (mutated.assigneeId ?? base.assigneeId),
    assigneeName: clearAssignee
        ? null
        : (mutated.assigneeName ?? base.assigneeName),
    assigneeEmail: clearAssignee
        ? null
        : (mutated.assigneeEmail ?? base.assigneeEmail),
    clearAssignee: clearAssignee,
    ackTs: mutated.ackTs > base.ackTs ? mutated.ackTs : base.ackTs,
    clearTs: mutated.clearTs > base.clearTs ? mutated.clearTs : base.clearTs,
  );
}

TbAlarmInfo _mergeConfirmedAlarm(TbAlarmInfo? existing, TbAlarmInfo confirmed) {
  if (existing == null || confirmed.type.isNotEmpty) {
    return confirmed;
  }
  final clearAssignee = !_hasAssignee(confirmed) && _hasAssignee(existing);
  return existing.copyWith(
    acknowledged: confirmed.acknowledged,
    cleared: confirmed.cleared,
    status: confirmed.status,
    assigneeId: confirmed.assigneeId,
    assigneeName: confirmed.assigneeName,
    assigneeEmail: confirmed.assigneeEmail,
    clearAssignee: clearAssignee,
    ackTs: confirmed.ackTs > 0 ? confirmed.ackTs : existing.ackTs,
    clearTs: confirmed.clearTs > 0 ? confirmed.clearTs : existing.clearTs,
  );
}

/// Paginated alarms list controller with optimistic ack/clear/assign. A failed
/// mutation invalidates the whole family so every list re-reads server truth.
/// The family key is the filter (originator included), so only the Alarms page
/// is affected by the status chips.
class AlarmsNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          PagedListState<TbAlarmInfo>,
          TbAlarmFilter
        > {
  int _requestSeq = 0;
  CancelToken? _activeCancelToken;
  bool _disposed = false;

  @override
  Future<PagedListState<TbAlarmInfo>> build(TbAlarmFilter arg) async {
    _disposed = false;
    ref.watch(
      serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
    );
    ref.onDispose(() {
      _disposed = true;
      _activeCancelToken?.cancel('Disposed');
    });
    ref.listen<Map<String, TbAlarmInfo>>(alarmMutationOverlayProvider, (
      _,
      overlay,
    ) {
      _applyOverlayToCurrentState(overlay);
    });
    return _fetchPage(page: 0, filter: arg, existing: const []);
  }

  void _applyOverlayToCurrentState(Map<String, TbAlarmInfo> overlay) {
    if (state.isLoading || !state.hasValue) return;
    final current = state.valueOrNull;
    if (current == null || overlay.isEmpty) return;

    var changed = false;
    var removedCount = 0;
    final nextItems = <TbAlarmInfo>[];
    for (final item in current.items) {
      final mutated = overlay[item.id];
      if (mutated == null) {
        nextItems.add(item);
        continue;
      }
      final effective = _applyOverlayItem(item, mutated);
      if (arg.matchesStatus(effective)) {
        if (effective != item) changed = true;
        nextItems.add(effective);
      } else {
        changed = true;
        removedCount++;
      }
    }
    if (!changed) return;

    state = AsyncData(
      current.copyWith(
        items: nextItems,
        totalElements: (current.totalElements - removedCount).clamp(
          nextItems.length,
          1 << 30,
        ),
      ),
    );
  }

  Future<void> refresh() async {
    ref.read(alarmMutationOverlayProvider.notifier).clearAll();
    state = const AsyncLoading<PagedListState<TbAlarmInfo>>();
    state = await AsyncValue.guard(
      () => _fetchPage(page: 0, filter: arg, existing: const []),
    );
  }

  Future<void> loadNextPage() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasNext || current.isLoadingMore) return;

    state = AsyncData(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );
    try {
      final nextState = await _fetchPage(
        page: current.page + 1,
        filter: arg,
        existing: current.items,
      );
      state = AsyncData(nextState);
    } on TbFailure catch (e) {
      if (e.isCancelled) return;
      state = AsyncData(
        current.copyWith(isLoadingMore: false, loadMoreError: e),
      );
    }
  }

  Future<void> acknowledge(String alarmId) => _mutateAlarm(
    alarmId,
    optimisticTransform: (a) => a.copyWith(acknowledged: true),
    remoteCall: () => ref.read(alarmRepositoryProvider).ackAlarm(alarmId),
  );

  Future<void> clear(String alarmId) => _mutateAlarm(
    alarmId,
    optimisticTransform: (a) => a.copyWith(cleared: true),
    remoteCall: () => ref.read(alarmRepositoryProvider).clearAlarm(alarmId),
  );

  Future<void> assign(String alarmId, TbUserEmailInfo? assignee) =>
      _mutateAlarm(
        alarmId,
        optimisticTransform: (a) => assignee == null
            ? a.copyWith(clearAssignee: true)
            : a.copyWith(
                assigneeId: assignee.id,
                assigneeName: assignee.displayName,
                assigneeEmail: assignee.email,
              ),
        remoteCall: () => assignee == null
            ? ref.read(alarmRepositoryProvider).unassignAlarm(alarmId)
            : ref
                  .read(alarmRepositoryProvider)
                  .assignAlarm(alarmId, assignee.id),
      );

  Future<void> _mutateAlarm(
    String alarmId, {
    required TbAlarmInfo Function(TbAlarmInfo) optimisticTransform,
    required Future<TbAlarmInfo> Function() remoteCall,
  }) async {
    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;
    final overlayNotifier = ref.read(alarmMutationOverlayProvider.notifier);

    final previous = state.valueOrNull;
    TbAlarmInfo? existingItem;
    if (previous != null) {
      for (final item in previous.items) {
        if (item.id == alarmId) {
          existingItem = item;
          break;
        }
      }
    }
    existingItem ??= ref.read(alarmMutationOverlayProvider)[alarmId];

    if (existingItem != null) {
      final optimisticItem = optimisticTransform(existingItem);
      overlayNotifier.put(optimisticItem);
      if (ref.exists(sensorMapControllerProvider)) {
        ref
            .read(sensorMapControllerProvider.notifier)
            .applyAlarmMutation(optimisticItem);
      }
    }

    try {
      final rawConfirmed = await remoteCall();
      if (gen != client.sessionGeneration) return;
      final confirmed = _mergeConfirmedAlarm(existingItem, rawConfirmed);
      overlayNotifier.put(confirmed);
      if (_disposed) return;
      if (ref.exists(sensorMapControllerProvider)) {
        ref
            .read(sensorMapControllerProvider.notifier)
            .applyAlarmMutation(confirmed);
      }
      ref.invalidate(alarmDetailsProvider(alarmId));
    } catch (_) {
      if (gen != client.sessionGeneration) rethrow;
      overlayNotifier.remove(alarmId);
      if (_disposed) rethrow;
      ref.invalidate(alarmsListProvider);
      rethrow;
    }
  }

  Future<PagedListState<TbAlarmInfo>> _fetchPage({
    required int page,
    required TbAlarmFilter filter,
    required List<TbAlarmInfo> existing,
  }) async {
    final seq = ++_requestSeq;
    _activeCancelToken?.cancel('Superseded by newer alarm query');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;

    final result = await ref
        .read(alarmRepositoryProvider)
        .getAlarms(
          PageQuery(page: page, pageSize: 20),
          filter,
          cancelToken: cancelToken,
        );

    if (seq != _requestSeq || gen != client.sessionGeneration) {
      throw const TbFailure(
        type: TbFailureType.cancelled,
        message: 'Stale alarm response discarded',
      );
    }

    final overlay = ref.read(alarmMutationOverlayProvider);
    final mergedPageItems = <TbAlarmInfo>[];
    var skippedByOverlay = 0;
    for (final raw in result.data) {
      final mutated = overlay[raw.id];
      final effective = mutated != null ? _applyOverlayItem(raw, mutated) : raw;
      if (filter.matchesStatus(effective)) {
        mergedPageItems.add(effective);
      } else {
        skippedByOverlay++;
      }
    }

    final combined = page == 0
        ? mergedPageItems
        : [...existing, ...mergedPageItems];
    return PagedListState<TbAlarmInfo>(
      items: combined,
      page: page,
      hasNext: result.hasNext,
      totalElements: (result.totalElements - skippedByOverlay).clamp(
        combined.length,
        1 << 30,
      ),
    );
  }
}

final alarmsListProvider = AsyncNotifierProvider.autoDispose
    .family<AlarmsNotifier, PagedListState<TbAlarmInfo>, TbAlarmFilter>(
      AlarmsNotifier.new,
    );

/// Detail state for a single alarm supporting optimistic ack/clear/assign.
class AlarmDetailsNotifier
    extends AutoDisposeFamilyAsyncNotifier<TbAlarmInfo, String> {
  bool _disposed = false;

  @override
  Future<TbAlarmInfo> build(String arg) async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.listen<TbAlarmInfo?>(
      alarmMutationOverlayProvider.select((m) => m[arg]),
      (_, mutated) {
        if (mutated == null || state.isLoading || !state.hasValue) return;
        final current = state.valueOrNull;
        if (current == null) return;
        final next = _applyOverlayItem(current, mutated);
        if (next != current) {
          state = AsyncData(next);
        }
      },
    );

    final fetched = await ref.watch(alarmRepositoryProvider).getAlarmInfo(arg);
    final mutated = ref.read(alarmMutationOverlayProvider)[arg];
    if (mutated == null) return fetched;
    return _applyOverlayItem(fetched, mutated);
  }

  Future<void> acknowledge() => _mutate(
    (a) => a.copyWith(acknowledged: true),
    () => ref.read(alarmRepositoryProvider).ackAlarm(arg),
  );

  Future<void> clear() => _mutate(
    (a) => a.copyWith(cleared: true),
    () => ref.read(alarmRepositoryProvider).clearAlarm(arg),
  );

  Future<void> assign(TbUserEmailInfo? assignee) => _mutate(
    (a) => assignee == null
        ? a.copyWith(clearAssignee: true)
        : a.copyWith(
            assigneeId: assignee.id,
            assigneeName: assignee.displayName,
            assigneeEmail: assignee.assigneeEmailSafe,
          ),
    () => assignee == null
        ? ref.read(alarmRepositoryProvider).unassignAlarm(arg)
        : ref.read(alarmRepositoryProvider).assignAlarm(arg, assignee.id),
  );

  Future<void> _mutate(
    TbAlarmInfo Function(TbAlarmInfo) optimistic,
    Future<TbAlarmInfo> Function() remote,
  ) async {
    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;
    final overlayNotifier = ref.read(alarmMutationOverlayProvider.notifier);
    final prev = state.valueOrNull;
    if (prev != null) {
      final opt = optimistic(prev);
      if (!state.isLoading && state.hasValue) {
        state = AsyncData(opt);
      }
      overlayNotifier.put(opt);
      if (ref.exists(sensorMapControllerProvider)) {
        ref.read(sensorMapControllerProvider.notifier).applyAlarmMutation(opt);
      }
    }
    try {
      final rawConfirmed = await remote();
      if (gen != client.sessionGeneration) return;
      final confirmed = _mergeConfirmedAlarm(prev, rawConfirmed);
      overlayNotifier.put(confirmed);
      if (_disposed) return;
      if (!state.isLoading && state.hasValue) {
        state = AsyncData(confirmed);
      }
      if (ref.exists(sensorMapControllerProvider)) {
        ref
            .read(sensorMapControllerProvider.notifier)
            .applyAlarmMutation(confirmed);
      }
      ref.invalidate(alarmCommentsProvider(arg));
    } catch (_) {
      if (gen != client.sessionGeneration) rethrow;
      overlayNotifier.remove(arg);
      if (_disposed) rethrow;
      ref.invalidateSelf();
      ref.invalidate(alarmsListProvider);
      rethrow;
    }
  }
}

extension on TbUserEmailInfo {
  String get assigneeEmailSafe => email;
}

final alarmDetailsProvider = AsyncNotifierProvider.autoDispose
    .family<AlarmDetailsNotifier, TbAlarmInfo, String>(
      AlarmDetailsNotifier.new,
    );

/// Alarm comments controller supporting pagination and comment creation.
class AlarmCommentsNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<PagedListState<TbAlarmComment>, String> {
  static const int _activityWindowMs = 60 * 60 * 1000; // ±1h around alarm

  @override
  Future<PagedListState<TbAlarmComment>> build(String arg) async {
    final page = await ref
        .watch(alarmRepositoryProvider)
        .getComments(arg, const PageQuery(pageSize: 50));
    if (page.data.isNotEmpty) {
      return PagedListState<TbAlarmComment>(
        items: page.data,
        hasNext: page.hasNext,
        totalElements: page.totalElements,
      );
    }

    // When alarm comments are empty/unsupported (e.g. TB 3.x), fall back to
    // the originator entity's audit logs around the moment the alarm happened.
    final alarm = ref.watch(alarmDetailsProvider(arg)).valueOrNull;
    final originator = alarm?.originator;
    if (originator != null && originator.id.isNotEmpty) {
      final startRef = alarm!.startTs > 0 ? alarm.startTs : alarm.createdTime;
      final endRef = alarm.endTs > startRef ? alarm.endTs : startRef;
      final startTime = startRef > _activityWindowMs
          ? startRef - _activityWindowMs
          : null;
      final endTime = endRef > 0 ? endRef + _activityWindowMs : null;
      try {
        final logs = await ref
            .read(auditLogRepositoryProvider)
            .getAuditLogs(
              const PageQuery(pageSize: 50),
              TbAuditLogQuery(
                scope: AuditLogScope.entity,
                entityType: originator.entityType,
                targetId: originator.id,
                startTime: startTime,
                endTime: endTime,
              ),
            );
        if (logs.data.isNotEmpty) {
          final mapped = [
            for (final log in logs.data)
              TbAlarmComment(
                id: log.id,
                alarmId: arg,
                userId: log.userId,
                type: AlarmCommentType.system,
                text: [
                  log.actionType,
                  if (log.entityName.isNotEmpty) log.entityName,
                  if (log.userName.isNotEmpty) log.userName,
                ].join(' · '),
                firstName: log.userName.isNotEmpty ? log.userName : null,
                createdTime: log.createdTime,
              ),
          ];
          return PagedListState<TbAlarmComment>(
            items: mapped,
            hasNext: logs.hasNext,
            totalElements: logs.totalElements,
          );
        }
      } catch (_) {
        // Non-admin roles may lack audit-log permission; degrade to empty cleanly.
      }
    }

    return PagedListState<TbAlarmComment>(
      items: page.data,
      hasNext: page.hasNext,
      totalElements: page.totalElements,
    );
  }

  Future<void> addComment(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final created = await ref
        .read(alarmRepositoryProvider)
        .addComment(arg, trimmed);
    final current = state.valueOrNull;
    if (current != null && !state.isLoading && state.hasValue) {
      state = AsyncData(
        current.copyWith(
          items: [...current.items, created],
          totalElements: current.totalElements + 1,
        ),
      );
    }
  }
}

final alarmCommentsProvider = AsyncNotifierProvider.autoDispose
    .family<AlarmCommentsNotifier, PagedListState<TbAlarmComment>, String>(
      AlarmCommentsNotifier.new,
    );

final alarmAssigneesProvider = FutureProvider.autoDispose
    .family<List<TbUserEmailInfo>, ({String alarmId, String search})>((
      ref,
      params,
    ) async {
      final page = await ref
          .watch(alarmRepositoryProvider)
          .getAssignees(
            params.alarmId,
            PageQuery(pageSize: 30, textSearch: params.search),
          );
      return page.data;
    });
