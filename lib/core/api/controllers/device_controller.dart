import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/device_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

final deviceRepositoryProvider = Provider<DeviceRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoDeviceRepository(ref.read(devicesProvider));
  }
  return RestDeviceRepository(
    client: ref.watch(tbApiClientProvider),
    preferences: ref.watch(tbAppPreferencesProvider),
    userScopeProvider: () {
      final authState = ref.read(authProvider).valueOrNull;
      final session = authState is AuthAuthenticated ? authState.session : null;
      return (authority: session?.authority, customerId: session?.customerId);
    },
  );
});

/// Paginated device profiles with active/inactive counts.
class DeviceProfilesNotifier
    extends AutoDisposeAsyncNotifier<PagedListState<TbDeviceProfileSummary>> {
  int _requestSeq = 0;
  CancelToken? _activeCancelToken;

  @override
  Future<PagedListState<TbDeviceProfileSummary>> build() async {
    ref.onDispose(() => _activeCancelToken?.cancel('Disposed'));
    return _fetchPage(page: 0, existing: const []);
  }

  Future<void> refresh() async {
    state = const AsyncLoading<PagedListState<TbDeviceProfileSummary>>();
    ref.invalidate(deviceProfileCountsProvider);
    state = await AsyncValue.guard(
      () => _fetchPage(page: 0, existing: const []),
    );
  }

  Future<PagedListState<TbDeviceProfileSummary>> _fetchPage({
    required int page,
    required List<TbDeviceProfileSummary> existing,
  }) async {
    final seq = ++_requestSeq;
    _activeCancelToken?.cancel('Superseded by newer profile query');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;

    final result = await ref
        .read(deviceRepositoryProvider)
        .getDeviceProfiles(
          PageQuery(
            page: page,
            pageSize: 20,
            sortProperty: 'name',
            sortOrder: SortOrder.asc,
          ),
          cancelToken: cancelToken,
          withCounts: false,
        );

    if (seq != _requestSeq || gen != client.sessionGeneration) {
      throw const TbFailure(
        type: TbFailureType.cancelled,
        message: 'Stale device profile response discarded',
      );
    }

    return PagedListState<TbDeviceProfileSummary>(
      items: page == 0 ? result.data : [...existing, ...result.data],
      page: page,
      hasNext: result.hasNext,
      totalElements: result.totalElements,
    );
  }
}

/// Per-profile device counts from REST. Watched only while the live snapshot
/// is missing, incomplete or failed, so a healthy live session skips the scan.
final deviceProfileCountsProvider =
    FutureProvider.autoDispose<Map<String, ({int active, int inactive})>>((
      ref,
    ) {
      // Stop the scan when the live snapshot takes over or the provider is replaced.
      final cancel = CancelToken();
      ref.onDispose(() => cancel.cancel('Disposed'));
      return ref
          .watch(deviceRepositoryProvider)
          .countDevicesByProfileName(cancelToken: cancel);
    });

final deviceProfilesListProvider =
    AsyncNotifierProvider.autoDispose<
      DeviceProfilesNotifier,
      PagedListState<TbDeviceProfileSummary>
    >(DeviceProfilesNotifier.new);

/// Paginated devices list controller with `_requestSeq` + `CancelToken` race guard.
class DevicesNotifier extends PagedListNotifier<TbDeviceInfo, TbDeviceQuery> {
  @override
  String get queryName => 'device';

  @override
  Future<PageData<TbDeviceInfo>> fetchPage(
    int page,
    TbDeviceQuery arg,
    CancelToken cancelToken,
  ) async => ref
      .read(deviceRepositoryProvider)
      .getDevices(
        PageQuery(page: page, pageSize: 20, textSearch: arg.textSearch),
        arg,
        cancelToken: cancelToken,
      );
}

final devicesListProvider = AsyncNotifierProvider.autoDispose
    .family<DevicesNotifier, PagedListState<TbDeviceInfo>, TbDeviceQuery>(
      DevicesNotifier.new,
    );

final deviceDetailsProvider = FutureProvider.autoDispose
    .family<TbDeviceInfo, String>((ref, id) {
      return ref.watch(deviceRepositoryProvider).getDeviceInfo(id);
    });

final deviceCredentialsProvider = FutureProvider.autoDispose
    .family<TbDeviceCredentials, String>((ref, id) {
      return ref.watch(deviceRepositoryProvider).getDeviceCredentials(id);
    });
