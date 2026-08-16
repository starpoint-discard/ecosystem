import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';

/// Paged list of the customer's pickups.
///
/// Holds the accumulated pages rather than refetching everything, so scrolling
/// costs one request per page instead of one growing request per scroll. The
/// screen's search filters what is already loaded; a server side search would
/// be the right move once a customer can plausibly have more pickups than a few
/// pages, and the shape here does not have to change for that.
class ManagePickupsController extends StateNotifier<PagedState<Pickup>> {
  ManagePickupsController(this._repository, this._activeOnly)
    : super(const PagedState()) {
    loadFirst();
  }

  final PickupRepository _repository;
  final bool _activeOnly;

  Future<void> loadFirst() async {
    state = const PagedState(isLoadingFirst: true);
    final result = await _repository.loadMyPickups(activeOnly: _activeOnly);
    if (!mounted) return;

    state = switch (result) {
      Ok(:final value) => PagedState(
        items: value.items,
        isLoadingFirst: false,
        hasMore: value.hasMore,
      ),
      Err(:final failure) => PagedState(
        isLoadingFirst: false,
        hasMore: false,
        error: failure.message,
      ),
    };
  }

  /// Fetches the next page.
  ///
  /// The guards matter more than the fetch: a fast scroll fires the trigger
  /// repeatedly, and without them the same page is requested several times and
  /// appended several times.
  Future<void> loadMore() async {
    if (state.isLoadingMore || state.isLoadingFirst || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true, clearError: true);

    final result = await _repository.loadMyPickups(
      activeOnly: _activeOnly,
      offset: state.items.length,
    );
    if (!mounted) return;

    state = switch (result) {
      Ok(:final value) => state.copyWith(
        items: [...state.items, ...value.items],
        isLoadingMore: false,
        hasMore: value.hasMore,
      ),
      // A failed page must not clear the pages already showing, and must leave
      // hasMore true so the customer can scroll again to retry.
      Err(:final failure) => state.copyWith(
        isLoadingMore: false,
        error: failure.message,
      ),
    };
  }
}

final managePickupsProvider = StateNotifierProvider.autoDispose
    .family<ManagePickupsController, PagedState<Pickup>, bool>(
      (ref, activeOnly) => ManagePickupsController(
        ref.watch(pickupRepositoryProvider),
        activeOnly,
      ),
    );
