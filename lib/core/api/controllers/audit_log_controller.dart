import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/audit_log_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/audit_log_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

final auditLogRepositoryProvider = Provider<AuditLogRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoAuditLogRepository(ref.read(auditLogsProvider));
  }
  return RestAuditLogRepository(client: ref.watch(tbApiClientProvider));
});

/// Paginated audit logs controller with `_requestSeq` + `CancelToken` race guard.
class AuditLogsNotifier extends PagedListNotifier<TbAuditLog, TbAuditLogQuery> {
  @override
  String get queryName => 'audit log';

  @override
  Future<PageData<TbAuditLog>> fetchPage(
    int page,
    TbAuditLogQuery arg,
    CancelToken cancelToken,
  ) => ref
      .read(auditLogRepositoryProvider)
      .getAuditLogs(
        PageQuery(page: page, pageSize: 20),
        arg,
        cancelToken: cancelToken,
      );
}

final auditLogsListProvider = AsyncNotifierProvider.autoDispose
    .family<AuditLogsNotifier, PagedListState<TbAuditLog>, TbAuditLogQuery>(
      AuditLogsNotifier.new,
    );
