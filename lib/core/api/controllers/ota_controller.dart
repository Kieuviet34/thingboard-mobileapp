import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/device_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/device_repository.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/ota_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/ota_models.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

final otaRepositoryProvider = Provider<OtaRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    final devRepo = ref.watch(deviceRepositoryProvider);
    return DemoOtaRepository(
      demoOtaPackages,
      assignedPackageIdsProvider: devRepo is DemoDeviceRepository
          ? devRepo.assignedPackageIds
          : null,
    );
  }
  return RestOtaRepository(client: ref.watch(tbApiClientProvider));
});

/// Paginated OTA packages list controller with `_requestSeq` + `CancelToken` race guard.
class OtaPackagesNotifier
    extends
        AutoDisposeFamilyAsyncNotifier<
          PagedListState<TbOtaPackageInfo>,
          TbOtaPackageQuery
        > {
  static const int _pageSize = 20;
  static const int _maxFilterScanPages = 10;

  int _requestSeq = 0;
  CancelToken? _activeCancelToken;

  @override
  Future<PagedListState<TbOtaPackageInfo>> build(TbOtaPackageQuery arg) async {
    ref.onDispose(() => _activeCancelToken?.cancel('Disposed'));
    return _fetchPage(page: 0, filter: arg, existing: const []);
  }

  Future<void> refresh() async {
    state = const AsyncLoading<PagedListState<TbOtaPackageInfo>>();
    state = await AsyncValue.guard(
      () => _fetchPage(page: 0, filter: arg, existing: const []),
    );
  }

  Future<void> loadNextPage() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasNext || current.isLoadingMore) return;

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final next = await _fetchPage(
        page: current.page + 1,
        filter: arg,
        existing: current.items,
      );
      state = AsyncData(next);
    } on TbFailure catch (e) {
      if (e.type == TbFailureType.cancelled) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    } catch (_) {
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  Future<void> deletePackage(String otaPackageId) async {
    await ref.read(otaRepositoryProvider).deleteOtaPackage(otaPackageId);
    final current = state.valueOrNull;
    if (current != null) {
      final nextItems = current.items
          .where((p) => p.id != otaPackageId)
          .toList(growable: false);
      state = AsyncData(
        current.copyWith(
          items: nextItems,
          totalElements: current.totalElements > 0
              ? current.totalElements - 1
              : nextItems.length,
        ),
      );
    }
  }

  Future<PagedListState<TbOtaPackageInfo>> _fetchPage({
    required int page,
    required TbOtaPackageQuery filter,
    required List<TbOtaPackageInfo> existing,
  }) async {
    final seq = ++_requestSeq;
    _activeCancelToken?.cancel('Superseded by newer OTA query');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;
    final repo = ref.read(otaRepositoryProvider);

    var currentPage = page;
    var hasNext = false;
    var totalElements = 0;
    final accumulated = <TbOtaPackageInfo>[if (page > 0) ...existing];

    var scannedPages = 0;
    while (true) {
      final result = await repo.getOtaPackages(
        PageQuery(
          page: currentPage,
          pageSize: _pageSize,
          sortProperty: 'createdTime',
          sortOrder: SortOrder.desc,
          textSearch: filter.textSearch,
        ),
        cancelToken: cancelToken,
      );

      if (seq != _requestSeq || gen != client.sessionGeneration) {
        throw const TbFailure(
          type: TbFailureType.cancelled,
          message: 'Stale OTA packages response discarded',
        );
      }

      final pageItems = filter.type == null
          ? result.data
          : result.data
                .where((pkg) => pkg.type == filter.type)
                .toList(growable: false);
      accumulated.addAll(pageItems);
      hasNext = result.hasNext;
      totalElements = filter.type == null
          ? result.totalElements
          : accumulated.length;
      scannedPages++;

      if (filter.type == null ||
          accumulated.length > existing.length ||
          !hasNext ||
          scannedPages >= _maxFilterScanPages) {
        break;
      }
      currentPage++;
    }

    return PagedListState<TbOtaPackageInfo>(
      items: accumulated,
      page: currentPage,
      hasNext: hasNext,
      totalElements: totalElements,
    );
  }
}

final otaPackagesListProvider = AsyncNotifierProvider.autoDispose
    .family<
      OtaPackagesNotifier,
      PagedListState<TbOtaPackageInfo>,
      TbOtaPackageQuery
    >(OtaPackagesNotifier.new);

/// Single OTA package metadata lookup (`GET /api/otaPackage/info/{id}`).
final otaPackageInfoProvider = FutureProvider.autoDispose
    .family<TbOtaPackageInfo, String>((ref, otaPackageId) async {
      final cancelToken = CancelToken();
      ref.onDispose(() => cancelToken.cancel('Disposed'));
      return ref
          .watch(otaRepositoryProvider)
          .getOtaPackageInfo(otaPackageId, cancelToken: cancelToken);
    });

/// Uploaded OTA packages compatible with a specific `(deviceProfileId, type)`.
final compatibleOtaPackagesProvider = FutureProvider.autoDispose
    .family<
      List<TbOtaPackageInfo>,
      ({String deviceProfileId, OtaPackageType type})
    >((ref, key) async {
      final cancelToken = CancelToken();
      ref.onDispose(() => cancelToken.cancel('Disposed'));
      return ref
          .watch(otaRepositoryProvider)
          .getCompatibleOtaPackages(
            deviceProfileId: key.deviceProfileId,
            type: key.type,
            cancelToken: cancelToken,
          );
    });
