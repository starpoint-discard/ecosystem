import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:starpoint_discard_userapp/app/router.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:starpoint_discard_userapp/features/shell/presentation/app_shell.dart';
import 'package:starpoint_discard_userapp/features/support/data/support_repository.dart';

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
              GoRoute(path: Routes.home, builder: (_, __) => _leaf('Home')),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.pickups,
                builder: (_, __) => _leaf('Pickups'),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.notifications,
                builder: (_, __) => _leaf('Alerts'),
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
        path: Routes.requestPickup,
        parentNavigatorKey: rootKey,
        builder: (_, __) => _leaf('Booking'),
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
String _location(GoRouter router) => router
    .routerDelegate
    .currentConfiguration
    .matches
    .last
    .matchedLocation;

void main() {
  testWidgets('starts on Home with the bar showing', (tester) async {
    await _pump(tester);

    expect(find.text('Home page'), findsOneWidget);
    expect(find.byType(SpdNavBar), findsOneWidget);
  });

  testWidgets('each tab switches branch rather than stacking a screen', (
    tester,
  ) async {
    final router = await _pump(tester);

    for (final (label, path, page) in [
      ('Pickups', Routes.pickups, 'Pickups page'),
      ('Alerts', Routes.notifications, 'Alerts page'),
      ('Profile', Routes.settings, 'Profile page'),
      ('Home', Routes.home, 'Home page'),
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

  testWidgets('Profile is reachable, which is the slot after the action', (
    tester,
  ) async {
    // The five slot over four branch mapping in one assertion: the last slot
    // must select the last branch, not run off the end.
    final router = await _pump(tester);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(_location(router), Routes.settings);
  });

  testWidgets('the centre action covers the bar instead of switching tab', (
    tester,
  ) async {
    final router = await _pump(tester);

    await tester.tap(find.byIcon(SpdNavIcons.book));
    await tester.pumpAndSettle();

    expect(_location(router), Routes.requestPickup);
    expect(find.text('Booking page'), findsOneWidget);
    // Booking is a flow, not a place. It sits on the root navigator so it
    // covers the whole app rather than appearing inside a tab.
    expect(find.byType(SpdNavBar), findsNothing);
  });

  testWidgets('popping a pushed flow returns to the tab it came from', (
    tester,
  ) async {
    final router = await _pump(tester);

    await tester.tap(find.text('Pickups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(SpdNavIcons.book));
    await tester.pumpAndSettle();

    router.pop();
    await tester.pumpAndSettle();

    expect(_location(router), Routes.pickups);
    expect(find.byType(SpdNavBar), findsOneWidget);
  });

  testWidgets('a tab keeps its place when you come back to it', (tester) async {
    // The whole reason for an indexed stack rather than rebuilding each tab.
    final router = await _pump(tester);

    await tester.tap(find.text('Pickups'));
    await tester.pumpAndSettle();
    final pickups = tester.firstElement(find.text('Pickups page'));

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pickups'));
    await tester.pumpAndSettle();

    expect(_location(router), Routes.pickups);
    expect(
      tester.firstElement(find.text('Pickups page')),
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
