import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The cache, paging and debounce primitives.
///
/// These decide what a customer sees on a slow connection and how many requests
/// the app makes, so their edge cases are worth pinning down: an expired entry
/// that still reads, a debounce that fires after dispose, or a paging trigger
/// that queues four requests for the same page are all real defects.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cache = LocalCache(await SharedPreferences.getInstance());
  });

  group('LocalCache', () {
    test('reads back what was written', () async {
      await cache.write('k', {'name': 'Household Waste', 'price': 25});
      final value = cache.read<Map<String, dynamic>>(
        'k',
        (json) => json as Map<String, dynamic>,
      );
      expect(value?['name'], 'Household Waste');
      expect(value?['price'], 25);
    });

    test('a missing key is a miss, not an error', () {
      expect(cache.read<Object>('absent', (json) => json), isNull);
    });

    test('an expired entry reads as a miss', () async {
      await cache.write('k', {'v': 1}, ttl: const Duration(milliseconds: 30));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        cache.read<Object>(
          'k',
          (json) => json,
          maxAge: const Duration(milliseconds: 30),
        ),
        isNull,
      );
    });

    test('a fresh entry inside its window still reads', () async {
      await cache.write('k', {'v': 1}, ttl: const Duration(hours: 1));
      expect(cache.read<Object>('k', (json) => json), isNotNull);
    });

    test('a decode failure is a miss rather than a crash', () async {
      // Shapes change across app updates; a stale entry must never take the
      // app down, it must simply be refetched.
      await cache.write('k', {'unexpected': true});
      final value = cache.read<int>(
        'k',
        (json) => (json as Map)['missing'] as int,
      );
      expect(value, isNull);
    });

    test('a corrupt entry is discarded so it cannot fail forever', () async {
      SharedPreferences.setMockInitialValues({
        'spd.cache.k': 'not json at all',
      });
      final dirty = LocalCache(await SharedPreferences.getInstance());
      expect(dirty.read<Object>('k', (json) => json), isNull);
      // Removed on the failed read, so the next write is not fighting it.
      expect(dirty.ageOf('k'), isNull);
    });

    test('ageOf reports how stale a value is', () async {
      await cache.write('k', {'v': 1});
      final age = cache.ageOf('k');
      expect(age, isNotNull);
      expect(age!.inSeconds, lessThan(5));
    });

    test(
      'clear removes cache entries and leaves other preferences alone',
      () async {
        SharedPreferences.setMockInitialValues({
          'unrelated.setting': 'keep me',
        });
        final prefs = await SharedPreferences.getInstance();
        final scoped = LocalCache(prefs);
        await scoped.write('a', {'v': 1});
        await scoped.write('b', {'v': 2});

        await scoped.clear();

        expect(scoped.read<Object>('a', (j) => j), isNull);
        expect(scoped.read<Object>('b', (j) => j), isNull);
        expect(prefs.getString('unrelated.setting'), 'keep me');
      },
    );

    test('cache keys are distinct per list variant', () {
      expect(LocalCache.pickups(true), isNot(LocalCache.pickups(false)));
    });
  });

  group('cachedFetch', () {
    test('returns fresh data and stores it', () async {
      final value = await cachedFetch<int>(
        cache: cache,
        key: 'n',
        fetch: () async => 42,
        encode: (v) => v,
        decode: (json) => json as int,
      );
      expect(value, 42);
      expect(cache.read<int>('n', (json) => json as int), 42);
    });

    test('falls back to cache when the fetch fails', () async {
      await cache.write('n', 7);
      final value = await cachedFetch<int>(
        cache: cache,
        key: 'n',
        fetch: () async => throw Exception('offline'),
        encode: (v) => v,
        decode: (json) => json as int,
      );
      // An offline customer keeps seeing what was true last time rather than
      // an error over data they can perfectly well read.
      expect(value, 7);
    });

    test('rethrows when the fetch fails and nothing is cached', () async {
      expect(
        () => cachedFetch<int>(
          cache: cache,
          key: 'cold',
          fetch: () async => throw Exception('offline'),
          encode: (v) => v,
          decode: (json) => json as int,
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('surfaces the cached value before the fetch resolves', () async {
      await cache.write('n', 3);
      int? seenEarly;
      await cachedFetch<int>(
        cache: cache,
        key: 'n',
        fetch: () async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 9;
        },
        encode: (v) => v,
        decode: (json) => json as int,
        onCachedValue: (v) => seenEarly = v,
      );
      expect(
        seenEarly,
        3,
        reason: 'the screen should paint before the network answers',
      );
    });
  });

  group('PagedState', () {
    test('starts loading and not empty, so no empty state flashes', () {
      const state = PagedState<int>();
      expect(state.isLoadingFirst, isTrue);
      expect(state.isEmpty, isFalse);
    });

    test('is empty only once loading has finished with no items', () {
      const state = PagedState<int>(isLoadingFirst: false);
      expect(state.isEmpty, isTrue);
    });

    test('copyWith can clear an error without touching the items', () {
      const state = PagedState<int>(items: [1, 2], error: 'boom');
      final next = state.copyWith(clearError: true);
      expect(next.error, isNull);
      expect(next.items, [1, 2]);
    });
  });

  group('Debouncer', () {
    test('runs once for a burst of calls', () async {
      var runs = 0;
      final debouncer = Debouncer(delay: const Duration(milliseconds: 40));
      for (var i = 0; i < 5; i++) {
        debouncer.run(() => runs++);
      }
      await Future<void>.delayed(const Duration(milliseconds: 90));

      expect(runs, 1, reason: 'five keystrokes should cost one request');
      debouncer.dispose();
    });

    test('runs again after the window passes', () async {
      var runs = 0;
      final debouncer = Debouncer(delay: const Duration(milliseconds: 30));
      debouncer.run(() => runs++);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      debouncer.run(() => runs++);
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(runs, 2);
      debouncer.dispose();
    });

    test('flush runs immediately and cancels what was pending', () async {
      var runs = 0;
      final debouncer = Debouncer(delay: const Duration(milliseconds: 200));
      debouncer.run(() => runs++);
      debouncer.flush(() => runs++);
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(runs, 1, reason: 'the pending call must not also fire');
      debouncer.dispose();
    });

    test('dispose cancels a pending call', () async {
      var runs = 0;
      final debouncer = Debouncer(delay: const Duration(milliseconds: 30));
      debouncer.run(() => runs++);
      debouncer.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // A timer firing into a disposed widget is a crash, not a wasted call.
      expect(runs, 0);
    });

    test('reports whether a call is pending', () async {
      final debouncer = Debouncer(delay: const Duration(milliseconds: 50));
      expect(debouncer.isPending, isFalse);
      debouncer.run(() {});
      expect(debouncer.isPending, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(debouncer.isPending, isFalse);
      debouncer.dispose();
    });
  });

  group('InfiniteScroll', () {
    testWidgets('asks for more as the list nears its end', (tester) async {
      var loadMoreCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: InfiniteScroll(
            threshold: 200,
            onLoadMore: () => loadMoreCalls++,
            child: ListView.builder(
              itemCount: 40,
              itemBuilder: (context, index) =>
                  SizedBox(height: 80, child: Text('$index')),
            ),
          ),
        ),
      );

      expect(loadMoreCalls, 0, reason: 'nothing at the top of a long list');

      await tester.drag(find.byType(ListView), const Offset(0, -2800));
      await tester.pump();

      expect(
        loadMoreCalls,
        greaterThan(0),
        reason: 'reaching the end should ask for more',
      );
    });

    testWidgets('does not fire on a short list that needs no paging', (
      tester,
    ) async {
      var loadMoreCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: InfiniteScroll(
            threshold: 200,
            onLoadMore: () => loadMoreCalls++,
            child: ListView.builder(
              itemCount: 2,
              itemBuilder: (context, index) => const SizedBox(height: 40),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(loadMoreCalls, 0);
    });
  });
}
