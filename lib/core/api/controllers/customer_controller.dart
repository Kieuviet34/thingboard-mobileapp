import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/customer_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/customer_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoCustomerRepository(ref.read(customersProvider));
  }
  return RestCustomerRepository(client: ref.watch(tbApiClientProvider));
});

/// Paginated customers list controller with `_requestSeq` + `CancelToken` race guard.
class CustomersNotifier extends PagedListNotifier<TbCustomerInfo, String?> {
  @override
  String get queryName => 'customer';

  @override
  Future<PageData<TbCustomerInfo>> fetchPage(
    int page,
    String? arg,
    CancelToken cancelToken,
  ) => ref
      .read(customerRepositoryProvider)
      .getCustomers(
        PageQuery(page: page, pageSize: 20, textSearch: arg),
        cancelToken: cancelToken,
      );
}

final customersListProvider = AsyncNotifierProvider.autoDispose
    .family<CustomersNotifier, PagedListState<TbCustomerInfo>, String?>(
      CustomersNotifier.new,
    );

final customerDetailsProvider = FutureProvider.autoDispose
    .family<TbCustomerInfo, String>((ref, id) {
      return ref.watch(customerRepositoryProvider).getCustomerInfo(id);
    });
