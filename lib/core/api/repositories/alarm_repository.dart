import 'package:dio/dio.dart';
import 'package:thingsboard_democloud_app/core/api/client/tb_api_client.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/alarm_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

/// Alarms v2 listing, ack/clear/assign mutations, assignee lookup, and comments boundary.
abstract interface class AlarmRepository {
  Future<PageData<TbAlarmInfo>> getAlarms(
    PageQuery query,
    TbAlarmFilter filter, {
    CancelToken? cancelToken,
  });

  Future<TbAlarmInfo> getAlarmInfo(String alarmId);
  Future<TbAlarmInfo> ackAlarm(String alarmId);
  Future<TbAlarmInfo> clearAlarm(String alarmId);
  Future<TbAlarmInfo> assignAlarm(String alarmId, String assigneeId);
  Future<TbAlarmInfo> unassignAlarm(String alarmId);

  Future<PageData<TbUserEmailInfo>> getAssignees(
    String alarmId,
    PageQuery query,
  );

  Future<PageData<TbAlarmComment>> getComments(String alarmId, PageQuery query);

  Future<TbAlarmComment> addComment(String alarmId, String text);
}

final class RestAlarmRepository implements AlarmRepository {
  RestAlarmRepository({required TbApiClient client}) : _client = client;

  final TbApiClient _client;
  bool _v2AlarmsUnsupported = false;

  @override
  Future<PageData<TbAlarmInfo>> getAlarms(
    PageQuery query,
    TbAlarmFilter filter, {
    CancelToken? cancelToken,
  }) async {
    final originator = filter.originatorId;
    final path = originator != null
        ? '/api/v2/alarm/${originator.entityType.wireValue}/${originator.id}'
        : '/api/v2/alarms';

    final params = <String, dynamic>{
      ...query.toQueryParameters(),
      if (filter.textSearch != null && filter.textSearch!.trim().isNotEmpty)
        'textSearch': filter.textSearch!.trim(),
      if (filter.statusList.isNotEmpty)
        'statusList': filter.statusList.map((s) => s.wireValue).join(','),
      if (filter.severityList.isNotEmpty)
        'severityList': filter.severityList.map((s) => s.wireValue).join(','),
      if (filter.typeList.isNotEmpty) 'typeList': filter.typeList.join(','),
      if (filter.assigneeId != null) 'assigneeId': filter.assigneeId,
      if (filter.startTime != null) 'startTime': filter.startTime,
      if (filter.endTime != null) 'endTime': filter.endTime,
    };

    if (!_v2AlarmsUnsupported) {
      try {
        final response = await _client.get<Map<String, dynamic>>(
          path,
          queryParameters: params,
          cancelToken: cancelToken,
        );
        return PageData<TbAlarmInfo>.fromJson(
          response.data ?? const <String, dynamic>{},
          TbAlarmInfo.fromJson,
        );
      } on TbFailure catch (e) {
        if (e.type != TbFailureType.notFound) rethrow;
        _v2AlarmsUnsupported = true;
      }
    }

    final v1Path = originator != null
        ? '/api/alarm/${originator.entityType.wireValue}/${originator.id}'
        : '/api/alarms';
    final needsClientFilter =
        filter.severityList.isNotEmpty ||
        filter.statusList.length > 1 ||
        filter.typeList.isNotEmpty;

    List<TbAlarmInfo> applyClientFilter(List<TbAlarmInfo> items) => items
        .where((a) {
          if (filter.severityList.isNotEmpty &&
              !filter.severityList.contains(a.severity)) {
            return false;
          }
          if (filter.typeList.isNotEmpty && !filter.typeList.contains(a.type)) {
            return false;
          }
          if (!filter.matchesStatus(a)) return false;
          return true;
        })
        .toList(growable: false);

    // Bounded scan when client-side filters empty a v1 page so callers never
    // receive an empty page with misleading `hasNext: true` / `totalElements`.
    const maxV1ScanPages = 5;
    var currentPage = query.page;
    PageData<TbAlarmInfo>? lastRawPage;
    var filteredData = const <TbAlarmInfo>[];

    for (var scanned = 0; scanned < maxV1ScanPages; scanned++) {
      if (cancelToken?.isCancelled ?? false) break;
      final v1Params = <String, dynamic>{
        ...PageQuery(
          page: currentPage,
          pageSize: query.pageSize,
          sortProperty: query.sortProperty,
          sortOrder: query.sortOrder,
          textSearch: query.textSearch,
        ).toQueryParameters(),
        'fetchOriginator': true,
        if (filter.textSearch != null && filter.textSearch!.trim().isNotEmpty)
          'textSearch': filter.textSearch!.trim(),
        if (filter.statusList.length == 1)
          'searchStatus': filter.statusList.first.wireValue,
        if (filter.assigneeId != null) 'assigneeId': filter.assigneeId,
        if (filter.startTime != null) 'startTime': filter.startTime,
        if (filter.endTime != null) 'endTime': filter.endTime,
      };

      final fallbackResp = await _client.get<Map<String, dynamic>>(
        v1Path,
        queryParameters: v1Params,
        cancelToken: cancelToken,
      );
      final rawPage = PageData<TbAlarmInfo>.fromJson(
        fallbackResp.data ?? const <String, dynamic>{},
        TbAlarmInfo.fromJson,
      );
      if (!needsClientFilter) {
        return rawPage;
      }
      lastRawPage = rawPage;
      filteredData = applyClientFilter(rawPage.data);
      if (filteredData.isNotEmpty || !rawPage.hasNext) break;
      currentPage++;
    }

    final rawHasNext = lastRawPage?.hasNext ?? false;
    final hasMore = filteredData.isNotEmpty && rawHasNext;
    return PageData<TbAlarmInfo>(
      data: filteredData,
      totalPages: filteredData.isEmpty
          ? 0
          : (hasMore
                ? (lastRawPage?.totalPages ?? currentPage + 1)
                : currentPage + 1),
      totalElements: filteredData.isEmpty
          ? 0
          : (hasMore
                ? (lastRawPage?.totalElements ?? filteredData.length)
                : filteredData.length),
      hasNext: hasMore,
    );
  }

  @override
  Future<TbAlarmInfo> getAlarmInfo(String alarmId) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/alarm/info/$alarmId',
      );
      return TbAlarmInfo.fromJson(response.data ?? const <String, dynamic>{});
    } on TbFailure catch (e) {
      if (e.type != TbFailureType.notFound) rethrow;
      final fallback = await _client.get<Map<String, dynamic>>(
        '/api/alarm/$alarmId',
      );
      return TbAlarmInfo.fromJson(fallback.data ?? const <String, dynamic>{});
    }
  }

  Future<TbAlarmInfo> _parseMutationResponse(
    String alarmId,
    Object? rawData, {
    bool? forceAcknowledged,
    bool? forceCleared,
    bool clearAssignee = false,
  }) async {
    TbAlarmInfo parsed;
    if (rawData is Map<String, dynamic> && rawData.isNotEmpty) {
      parsed = TbAlarmInfo.fromJson(rawData);
    } else {
      // ThingsBoard 3.x `/ack` and `/clear` return `200 OK` with an empty body.
      try {
        parsed = await getAlarmInfo(alarmId);
      } catch (_) {
        parsed = TbAlarmInfo(
          id: alarmId,
          type: '',
          severity: AlarmSeverity.indeterminate,
          acknowledged: forceAcknowledged ?? false,
          cleared: forceCleared ?? false,
          createdTime: 0,
        );
      }
    }
    if (parsed.id.isEmpty) {
      parsed = TbAlarmInfo(
        id: alarmId,
        type: parsed.type,
        severity: parsed.severity,
        acknowledged: forceAcknowledged ?? parsed.acknowledged,
        cleared: forceCleared ?? parsed.cleared,
        createdTime: parsed.createdTime,
        originator: parsed.originator,
        originatorName: parsed.originatorName,
        originatorDisplayName: parsed.originatorDisplayName,
        status: parsed.status,
        assigneeId: parsed.assigneeId,
        assigneeName: parsed.assigneeName,
        assigneeEmail: parsed.assigneeEmail,
        startTs: parsed.startTs,
        endTs: parsed.endTs,
        ackTs: parsed.ackTs,
        clearTs: parsed.clearTs,
        details: parsed.details,
        dashboardId: parsed.dashboardId,
      );
    }
    return parsed.copyWith(
      acknowledged: forceAcknowledged ?? parsed.acknowledged,
      cleared: forceCleared ?? parsed.cleared,
      clearAssignee: clearAssignee,
    );
  }

  @override
  Future<TbAlarmInfo> ackAlarm(String alarmId) async {
    final response = await _client.post<dynamic>('/api/alarm/$alarmId/ack');
    return _parseMutationResponse(
      alarmId,
      response.data,
      forceAcknowledged: true,
    );
  }

  @override
  Future<TbAlarmInfo> clearAlarm(String alarmId) async {
    final response = await _client.post<dynamic>('/api/alarm/$alarmId/clear');
    return _parseMutationResponse(alarmId, response.data, forceCleared: true);
  }

  @override
  Future<TbAlarmInfo> assignAlarm(String alarmId, String assigneeId) async {
    final response = await _client.post<dynamic>(
      '/api/alarm/$alarmId/assign/$assigneeId',
    );
    return _parseMutationResponse(alarmId, response.data);
  }

  @override
  Future<TbAlarmInfo> unassignAlarm(String alarmId) async {
    final response = await _client.delete<dynamic>(
      '/api/alarm/$alarmId/assign',
    );
    return _parseMutationResponse(alarmId, response.data, clearAssignee: true);
  }

  @override
  Future<PageData<TbUserEmailInfo>> getAssignees(
    String alarmId,
    PageQuery query,
  ) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/users/assign/$alarmId',
        queryParameters: query.toQueryParameters(),
      );
      return PageData<TbUserEmailInfo>.fromJson(
        response.data ?? const <String, dynamic>{},
        TbUserEmailInfo.fromJson,
      );
    } on TbFailure catch (e) {
      if (e.type == TbFailureType.notFound) {
        return const PageData<TbUserEmailInfo>(
          data: [],
          totalPages: 0,
          totalElements: 0,
          hasNext: false,
        );
      }
      rethrow;
    }
  }

  static bool _isUnsupportedCommentsRoute(TbFailure e) {
    if (e.type == TbFailureType.notFound) return true;
    final msg = e.message.toLowerCase();
    return (e.statusCode == 400 || e.type == TbFailureType.validation) &&
        msg.contains('entitytype');
  }

  @override
  Future<PageData<TbAlarmComment>> getComments(
    String alarmId,
    PageQuery query,
  ) async {
    if (alarmId.isEmpty || alarmId.startsWith('water-threshold:')) {
      return const PageData<TbAlarmComment>(
        data: [],
        totalPages: 0,
        totalElements: 0,
        hasNext: false,
      );
    }
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/api/alarm/$alarmId/comment',
        queryParameters: query.toQueryParameters(),
      );
      return PageData<TbAlarmComment>.fromJson(
        response.data ?? const <String, dynamic>{},
        TbAlarmComment.fromJson,
      );
    } on TbFailure catch (e) {
      if (_isUnsupportedCommentsRoute(e)) {
        return const PageData<TbAlarmComment>(
          data: [],
          totalPages: 0,
          totalElements: 0,
          hasNext: false,
        );
      }
      rethrow;
    }
  }

  @override
  Future<TbAlarmComment> addComment(String alarmId, String text) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/api/alarm/$alarmId/comment',
      data: <String, dynamic>{
        'comment': <String, dynamic>{'text': text},
      },
    );
    return TbAlarmComment.fromJson(response.data ?? const <String, dynamic>{});
  }
}

final class DemoAlarmRepository implements AlarmRepository {
  DemoAlarmRepository(List<MockAlarm> seed)
    : _alarms = [
        for (final a in seed)
          TbAlarmInfo(
            id: a.id,
            type: a.type,
            severity: switch (a.severity) {
              AlarmSeverityType.critical => AlarmSeverity.critical,
              AlarmSeverityType.major => AlarmSeverity.major,
              AlarmSeverityType.minor => AlarmSeverity.minor,
              AlarmSeverityType.warning => AlarmSeverity.warning,
              AlarmSeverityType.indeterminate => AlarmSeverity.indeterminate,
            },
            acknowledged: a.isAcknowledged,
            cleared: !a.isActive,
            createdTime: a.createdTime.millisecondsSinceEpoch,
            originator: EntityId(entityType: EntityType.device, id: 'dev-2'),
            originatorName: a.originatorName,
            assigneeName: a.assigneeName,
            dashboardId: a.dashboardId,
          ),
      ],
      _comments = {
        for (final a in seed)
          a.id: [
            for (final c in a.comments)
              TbAlarmComment(
                id: c.id,
                alarmId: a.id,
                type: c.isSystem
                    ? AlarmCommentType.system
                    : AlarmCommentType.other,
                text: c.text,
                firstName: c.authorName,
                createdTime: c.createdTime.millisecondsSinceEpoch,
              ),
          ],
      };

  final List<TbAlarmInfo> _alarms;
  final Map<String, List<TbAlarmComment>> _comments;

  @override
  Future<PageData<TbAlarmInfo>> getAlarms(
    PageQuery query,
    TbAlarmFilter filter, {
    CancelToken? cancelToken,
  }) async {
    final search = (filter.textSearch ?? query.textSearch ?? '')
        .trim()
        .toLowerCase();
    final filtered = _alarms
        .where((a) {
          if (search.isNotEmpty &&
              !a.type.toLowerCase().contains(search) &&
              !a.originatorName.toLowerCase().contains(search)) {
            return false;
          }
          if (filter.severityList.isNotEmpty &&
              !filter.severityList.contains(a.severity)) {
            return false;
          }
          if (!filter.matchesStatus(a)) return false;
          return true;
        })
        .toList(growable: false);

    final start = query.page * query.pageSize;
    if (start >= filtered.length) {
      return PageData<TbAlarmInfo>(
        data: const [],
        totalPages: (filtered.length / query.pageSize).ceil(),
        totalElements: filtered.length,
        hasNext: false,
      );
    }
    final end = (start + query.pageSize).clamp(0, filtered.length);
    return PageData<TbAlarmInfo>(
      data: filtered.sublist(start, end),
      totalPages: (filtered.length / query.pageSize).ceil(),
      totalElements: filtered.length,
      hasNext: end < filtered.length,
    );
  }

  @override
  Future<TbAlarmInfo> getAlarmInfo(String alarmId) async {
    return _alarms.firstWhere(
      (a) => a.id == alarmId,
      orElse: () => throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Alarm not found',
      ),
    );
  }

  @override
  Future<TbAlarmInfo> ackAlarm(String alarmId) async {
    final idx = _alarms.indexWhere((a) => a.id == alarmId);
    if (idx == -1) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Alarm not found',
      );
    }
    final updated = _alarms[idx].copyWith(
      acknowledged: true,
      ackTs: DateTime.now().millisecondsSinceEpoch,
    );
    _alarms[idx] = updated;
    _appendSystemComment(alarmId, 'Alarm was acknowledged by John Doe');
    return updated;
  }

  @override
  Future<TbAlarmInfo> clearAlarm(String alarmId) async {
    final idx = _alarms.indexWhere((a) => a.id == alarmId);
    if (idx == -1) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Alarm not found',
      );
    }
    final updated = _alarms[idx].copyWith(
      cleared: true,
      clearTs: DateTime.now().millisecondsSinceEpoch,
    );
    _alarms[idx] = updated;
    _appendSystemComment(alarmId, 'Alarm was cleared by John Doe');
    return updated;
  }

  @override
  Future<TbAlarmInfo> assignAlarm(String alarmId, String assigneeId) async {
    final idx = _alarms.indexWhere((a) => a.id == alarmId);
    if (idx == -1) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Alarm not found',
      );
    }
    final candidate = demoAssignees.firstWhere(
      (u) => u.id == assigneeId,
      orElse: () => demoAssignees.first,
    );
    final updated = _alarms[idx].copyWith(
      assigneeId: candidate.id,
      assigneeName: candidate.displayName,
      assigneeEmail: candidate.email,
    );
    _alarms[idx] = updated;
    _appendSystemComment(
      alarmId,
      'Alarm was assigned to ${candidate.displayName}',
    );
    return updated;
  }

  @override
  Future<TbAlarmInfo> unassignAlarm(String alarmId) async {
    final idx = _alarms.indexWhere((a) => a.id == alarmId);
    if (idx == -1) {
      throw const TbFailure(
        type: TbFailureType.notFound,
        message: 'Alarm not found',
      );
    }
    final updated = _alarms[idx].copyWith(clearAssignee: true);
    _alarms[idx] = updated;
    _appendSystemComment(alarmId, 'Alarm was unassigned');
    return updated;
  }

  @override
  Future<PageData<TbUserEmailInfo>> getAssignees(
    String alarmId,
    PageQuery query,
  ) async {
    final search = query.textSearch?.trim().toLowerCase() ?? '';
    final filtered = demoAssignees
        .where(
          (u) =>
              search.isEmpty ||
              u.displayName.toLowerCase().contains(search) ||
              u.email.toLowerCase().contains(search),
        )
        .toList(growable: false);
    return PageData<TbUserEmailInfo>(
      data: filtered,
      totalPages: 1,
      totalElements: filtered.length,
      hasNext: false,
    );
  }

  @override
  Future<PageData<TbAlarmComment>> getComments(
    String alarmId,
    PageQuery query,
  ) async {
    final list = _comments[alarmId] ?? const <TbAlarmComment>[];
    return PageData<TbAlarmComment>(
      data: List<TbAlarmComment>.unmodifiable(list),
      totalPages: 1,
      totalElements: list.length,
      hasNext: false,
    );
  }

  @override
  Future<TbAlarmComment> addComment(String alarmId, String text) async {
    final created = TbAlarmComment(
      id: 'c-${DateTime.now().millisecondsSinceEpoch}',
      alarmId: alarmId,
      userId: 'user-1',
      type: AlarmCommentType.other,
      text: text.trim(),
      firstName: 'John',
      lastName: 'Doe',
      email: 'tenant@thingsboard.org',
      createdTime: DateTime.now().millisecondsSinceEpoch,
    );
    _comments.putIfAbsent(alarmId, () => <TbAlarmComment>[]).add(created);
    return created;
  }

  void _appendSystemComment(String alarmId, String text) {
    _comments
        .putIfAbsent(alarmId, () => <TbAlarmComment>[])
        .add(
          TbAlarmComment(
            id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
            alarmId: alarmId,
            type: AlarmCommentType.system,
            text: text,
            firstName: 'System',
            createdTime: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }
}
