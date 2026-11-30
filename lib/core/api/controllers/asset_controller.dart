import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/auth_controller.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/paged_list_notifier.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/api/repositories/asset_repository.dart';
import 'package:thingsboard_democloud_app/core/mock/mock_data.dart';
import 'package:thingsboard_democloud_app/core/models/asset_models.dart';
import 'package:thingsboard_democloud_app/core/models/auth_models.dart';
import 'package:thingsboard_democloud_app/core/models/entity_id.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';

final assetRepositoryProvider = Provider<AssetRepository>((ref) {
  final sessionScope = ref.watch(
    serverConfigProvider.select((s) => (s.mode, s.sessionGeneration)),
  );
  if (sessionScope.$1 == SessionMode.demo) {
    return DemoAssetRepository(ref.read(assetsProvider));
  }
  return RestAssetRepository(
    client: ref.watch(tbApiClientProvider),
    userScopeProvider: () {
      final authState = ref.read(authProvider).valueOrNull;
      final session = authState is AuthAuthenticated ? authState.session : null;
      return (authority: session?.authority, customerId: session?.customerId);
    },
  );
});

/// Paginated assets list controller with `_requestSeq` + `CancelToken` race guard.
class AssetsNotifier extends PagedListNotifier<TbAssetInfo, TbAssetQuery> {
  @override
  String get queryName => 'asset';

  @override
  Future<PageData<TbAssetInfo>> fetchPage(
    int page,
    TbAssetQuery arg,
    CancelToken cancelToken,
  ) => ref
      .read(assetRepositoryProvider)
      .getAssets(
        PageQuery(page: page, pageSize: 20, textSearch: arg.textSearch),
        arg,
        cancelToken: cancelToken,
      );
}

final assetsListProvider = AsyncNotifierProvider.autoDispose
    .family<AssetsNotifier, PagedListState<TbAssetInfo>, TbAssetQuery>(
      AssetsNotifier.new,
    );

final assetDetailsProvider = FutureProvider.autoDispose
    .family<TbAssetInfo, String>((ref, id) {
      return ref.watch(assetRepositoryProvider).getAssetInfo(id);
    });

final assetProfilesProvider =
    FutureProvider.autoDispose<List<TbAssetProfileInfo>>((ref) async {
      final page = await ref
          .watch(assetRepositoryProvider)
          .getAssetProfiles(const PageQuery(pageSize: 50));
      return page.data;
    });

final entityRelationsProvider = FutureProvider.autoDispose
    .family<List<TbEntityRelationInfo>, ({EntityId entity, bool outgoing})>((
      ref,
      params,
    ) {
      return ref
          .watch(assetRepositoryProvider)
          .getRelations(params.entity, outgoing: params.outgoing);
    });
