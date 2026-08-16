import 'dart:async';

import 'package:flutter/widgets.dart';

/// A page of results plus whether more exist.
class Page<T> {
  const Page({required this.items, required this.hasMore, this.total});

  final List<T> items;
  final bool hasMore;
  final int? total;

  static const int defaultSize = 20;
}

/// State of a list that loads a page at a time.
class PagedState<T> {
  const PagedState({
    this.items = const [],
    this.isLoadingFirst = true,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.error,
  });

  final List<T> items;
  final bool isLoadingFirst;
  final bool isLoadingMore;
  final bool hasMore;
  final String? error;

  bool get isEmpty => items.isEmpty && !isLoadingFirst;

  PagedState<T> copyWith({
    List<T>? items,
    bool? isLoadingFirst,
    bool? isLoadingMore,
    bool? hasMore,
    String? error,
    bool clearError = false,
  }) => PagedState<T>(
    items: items ?? this.items,
    isLoadingFirst: isLoadingFirst ?? this.isLoadingFirst,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    hasMore: hasMore ?? this.hasMore,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Fires [onLoadMore] as the list nears its end.
///
/// Threshold is in pixels rather than an item index, because rows here vary in
/// height and an index based trigger fires at the wrong moment on a list of
/// mixed cards. Loading is guarded by the caller's `isLoadingMore`, so a fast
/// scroll cannot queue several page requests for the same page.
class InfiniteScroll extends StatefulWidget {
  const InfiniteScroll({
    super.key,
    required this.child,
    required this.onLoadMore,
    this.threshold = 400,
  });

  final Widget child;
  final VoidCallback onLoadMore;
  final double threshold;

  @override
  State<InfiniteScroll> createState() => _InfiniteScrollState();
}

class _InfiniteScrollState extends State<InfiniteScroll> {
  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        if (metrics.axis != Axis.vertical) return false;
        if (metrics.maxScrollExtent - metrics.pixels <= widget.threshold) {
          widget.onLoadMore();
        }
        // False so the notification keeps bubbling: swallowing it would break
        // any scrollbar or refresh indicator above this widget.
        return false;
      },
      child: widget.child,
    );
  }
}

/// Collapses a burst of calls into one, after the caller stops calling.
///
/// Used for search boxes, where firing per keystroke means a request per
/// character and results that arrive out of order. Cancelling on dispose is the
/// part that matters: a pending timer that fires into a disposed widget is a
/// crash rather than a wasted request.
class Debouncer {
  Debouncer({this.delay = const Duration(milliseconds: 350)});

  final Duration delay;
  Timer? _timer;

  void run(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  /// Runs now and drops anything pending, for an explicit submit.
  void flush(VoidCallback action) {
    _timer?.cancel();
    action();
  }

  bool get isPending => _timer?.isActive ?? false;

  void dispose() => _timer?.cancel();
}
