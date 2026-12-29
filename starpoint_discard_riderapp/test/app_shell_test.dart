import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:starpoint_discard_riderapp/app/router.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/shell/presentation/app_shell.dart';
import 'package:starpoint_discard_riderapp/features/support/data/support_repository.dart';

/// The tab shell, driven through a real router.
///
/// `nav_bar_test.dart` covers the bar on its own. This covers what the bar is
/// wired to, which is where the interesting failures are: a tab destination
/// that is pushed instead of switched stacks a second copy of itself on top of
/// the bar, and a detail screen that is not on the root navigator appears
/// trapped inside a tab with a bar drawn across it. Neither crashes, so neither
/// shows up without a test like this.
///
/// The leaf pages are stubs. Rendering the real ones would drag in Supabase and
/// prove nothing about routing.
Widget _leaf(String name) => Scaffold(
  key: ValueKey('leaf-$name'),
  body: Center(child: Text('$name page')),
);

/// A leaf with the dashboard's own call to action on it.
///
/// The rider dashboard sends somebody to the jobs tab with `context.go`, not
/// with the shell's `goBranch`, and a rider reported that tapping it did
/// nothing. Whether those two are equivalent inside a `StatefulShellRoute` is
/// not something to take on faith.
Widget _leafWithCta(String name, String target) => Scaffold(
  key: ValueKey('leaf-$name'),
  body: Center(
    child: Builder(
      builder: (context) => TextButton(
        onPressed: () => context.go(target),
        child: const Text('See nearby jobs'),
      ),
    ),
  ),
);

GoRouter _buildRouter() {
  // A fresh key per router. One shared across tests stays attached to the
  // previous test's Navigator, and pushes then land on a tree that is no
  // longer on screen, which looks exactly like navigation silently failing.
  final rootKey = GlobalKey<NavigatorState>();

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: Routes.home,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (_, __) => _leafWithCta('Home', Routes.jobs),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: Routes.jobs, builder: (_, __) => _leaf('Jobs')),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.earnings,
                builder: (_, __) => _leaf('Earnings'),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (_, __) => _leaf('Profile'),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '${Routes.navigateJob}/:id',
        parentNavigatorKey: rootKey,
        builder: (_, __) => _leaf('Navigate'),
      ),
    ],
  );
}

Future<GoRouter> _pump(WidgetTester tester, {int unread = 0}) async {
  final router = _buildRouter();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unreadCountProvider.overrideWithValue(unread)],
      child: MaterialApp.router(theme: SpdTheme.dark, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Where the app actually is.
///
/// Not `currentConfiguration.uri`: with a shell route that reports the first
/// match, so a screen pushed over a tab still reads as the tab underneath it.
/// The top of the stack is the last match.
String _location(GoRouter router) =>
    router.routerDelegate.currentConfiguration.matches.last.matchedLocation;

void main() {
  testWidgets('starts on Home with the bar showing', (tester) async {
    await _pump(tester);

    expect(find.byKey(const ValueKey('leaf-Home')), findsOneWidget);
    expect(find.byType(SpdNavBar), findsOneWidget);
  });

  testWidgets('the dashboard call to action reaches the jobs tab', (
    tester,
  ) async {
    final router = await _pump(tester);

    await tester.tap(find.text('See nearby jobs'));
    await tester.pumpAndSettle();

    expect(find.text('Jobs page'), findsOneWidget);
    expect(_location(router), Routes.jobs);
    // It must switch the tab, not stack a second screen over the bar.
    expect(find.byType(SpdNavBar), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('each tab switches branch rather than stacking a screen', (
    tester,
  ) async {
    final router = await _pump(tester);

    for (final (label, path, page) in [
      ('Jobs', Routes.jobs, 'Jobs page'),
      ('Earnings', Routes.earnings, 'Earnings page'),
      ('Profile', Routes.settings, 'Profile page'),
      // Home's leaf shows the dashboard's call to action rather than a
      // label, so it is identified by its key like the others are by text.
      ('Home', Routes.home, 'See nearby jobs'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();

      expect(_location(router), path, reason: '$label should go to $path');
      expect(find.text(page), findsOneWidget);
      // The bar must survive every switch. If a tab were pushed instead of
      // switched, this would find two.
      expect(find.byType(SpdNavBar), findsOneWidget);
    }
  });

  testWidgets('Profile, the last tab, selects the last branch', (tester) async {
    final router = await _pump(tester);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(_location(router), Routes.settings);
  });

  testWidgets('a detail screen pushed on the root covers the bar', (
    tester,
  ) async {
    final router = await _pump(tester);

    // Navigating a job is a full screen map. Sharing the bottom of the screen
    // with a tab bar would both crowd it and invite a mis-tap while driving.
    router.push('${Routes.navigateJob}/abc');
    await tester.pumpAndSettle();

    expect(find.text('Navigate page'), findsOneWidget);
    expect(find.byType(SpdNavBar), findsNothing);
  });

  testWidgets('popping a pushed screen returns to the tab it came from', (
    tester,
  ) async {
    final router = await _pump(tester);

    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    router.push('${Routes.navigateJob}/abc');
    await tester.pumpAndSettle();

    router.pop();
    await tester.pumpAndSettle();

    expect(_location(router), Routes.jobs);
    expect(find.byType(SpdNavBar), findsOneWidget);
  });

  testWidgets('a tab keeps its place when you come back to it', (tester) async {
    // The whole reason for an indexed stack rather than rebuilding each tab.
    final router = await _pump(tester);

    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();
    final pickups = tester.firstElement(find.text('Jobs page'));

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jobs'));
    await tester.pumpAndSettle();

    expect(_location(router), Routes.jobs);
    expect(
      tester.firstElement(find.text('Jobs page')),
      same(pickups),
      reason: 'the tab was rebuilt rather than kept alive',
    );
  });

  testWidgets('system back from a side tab returns to Home', (tester) async {
    final router = await _pump(tester);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(_location(router), Routes.settings);

    // Android back. Leaving the app from a side tab is almost never what
    // someone means, and with an indexed stack there is nothing underneath.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(_location(router), Routes.home);
  });

  testWidgets('back from Home is allowed to leave the app', (tester) async {
    await _pump(tester);

    // Home is the root, so back here must not be swallowed, or the app becomes
    // impossible to exit with the system gesture.
    // Matched by predicate rather than by type: PopScope is generic, so a
    // raw `find.byType(PopScope)` matches nothing at all.
    final shell = tester
        .widgetList<Widget>(
          find.descendant(
            of: find.byType(AppShell),
            matching: find.byWidgetPredicate((w) => w is PopScope),
          ),
        )
        .whereType<PopScope<Object?>>()
        .first;
    expect(shell.canPop, isTrue);
  });

  testWidgets('the unread badge reaches the bar from the provider', (
    tester,
  ) async {
    await _pump(tester, unread: 4);

    expect(find.text('4'), findsOneWidget);
  });
}
