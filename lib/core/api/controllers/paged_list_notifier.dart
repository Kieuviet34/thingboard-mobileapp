import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/api/controllers/server_config_controller.dart';
import 'package:thingsboard_democloud_app/core/models/pagination.dart';
import 'package:thingsboard_democloud_app/core/models/tb_failure.dart';

/// Shared paging for list controllers: page-0 build and refresh, next page with
/// its own error state, and discard of responses superseded by a newer query.
///
/// Subclasses supply [queryName], [fetchPage] and any mutations.
abstract class PagedListNotifier<T, A>
    extends AutoDisposeFamilyAsyncNotifier<PagedListState<T>, A> {
  int _requestSeq = 0;
  CancelToken? _activeCancelToken;
  bool _disposed = false;

  /// Noun used in messages, e.g. 'asset' gives "Superseded by newer asset query".
  String get queryName;

  /// One page from the repository. [arg] is the family argument.
  Future<PageData<T>> fetchPage(int page, A arg, CancelToken cancelToken);

  @override
  Future<PagedListState<T>> build(A arg) {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _activeCancelToken?.cancel('Disposed');
    });
    return _fetch(page: 0, existing: <T>[]);
  }

  Future<void> refresh() async {
    state = AsyncLoading<PagedListState<T>>();
    // _fetch takes the next sequence number synchronously, before its first await.
    final seq = _requestSeq + 1;
    final next = await AsyncValue.guard(() => _fetch(page: 0, existing: <T>[]));
    // A newer request superseded this one and owns the state. Otherwise even a
    // cancel (session reset) must surface instead of spinning forever.
    if (_disposed || _requestSeq != seq) return;
    state = next;
  }

  Future<void> loadNextPage() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasNext || current.isLoadingMore) return;

    state = AsyncData(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );
    final seq = _requestSeq + 1;
    try {
      final nextState = await _fetch(
        page: current.page + 1,
        existing: current.items,
      );
      if (_disposed) return;
      state = AsyncData(nextState);
    } on TbFailure catch (e) {
      // A newer request owns the state. Otherwise a cancel (session reset) must
      // still stop the load-more spinner.
      if (_disposed || _requestSeq != seq) return;
      state = AsyncData(
        e.isCancelled
            ? current.copyWith(isLoadingMore: false)
            : current.copyWith(isLoadingMore: false, loadMoreError: e),
      );
    }
  }

  Future<PagedListState<T>> _fetch({
    required int page,
    required List<T> existing,
  }) async {
    final seq = ++_requestSeq;
    _activeCancelToken?.cancel('Superseded by newer $queryName query');
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;

    final client = ref.read(tbApiClientProvider);
    final gen = client.sessionGeneration;

    final result = await fetchPage(page, arg, cancelToken);

    if (seq != _requestSeq || gen != client.sessionGeneration) {
      throw TbFailure(
        type: TbFailureType.cancelled,
        message: 'Stale $queryName response discarded',
      );
    }

    return PagedListState<T>(
      items: page == 0 ? result.data : [...existing, ...result.data],
      page: page,
      hasNext: result.hasNext,
      totalElements: result.totalElements,
    );
  }
}
