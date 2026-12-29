import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:starpoint_discard_userapp/app/router.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:starpoint_discard_userapp/features/home/presentation/dashboard_page.dart';
import 'package:starpoint_discard_userapp/features/payments/data/payment_repository.dart';
import 'package:starpoint_discard_userapp/features/pickups/domain/pickup_models.dart';
import 'package:starpoint_discard_userapp/features/pickups/presentation/manage_pickups_controller.dart';
import 'package:starpoint_discard_userapp/features/support/data/support_repository.dart';

/// The rebuilt customer home screen.
///
/// Three things are pinned here. The screen has to survive a 320dp wide phone
/// at the 1.3 text scale the app clamps to, which is where every layout bug
/// this codebase has shipped showed up. The home hero photograph has to stay
/// gone, because a later change that quietly reinstates it would otherwise go
/// unnoticed. And the status card has to render with nothing booked: the empty
/// state is the version a new customer sees first, so it is the version most
/// likely to be broken without anyone noticing.
///
/// The viewport is deliberately tall. A sliver list only lays out what is near
/// the viewport, so at the default height the tiles below the fold would be
/// absent from the tree and an assertion about "every tile" would silently
/// cover the first two.
const Size _narrowTall = Size(320, 2600);

/// Stands in for the real controller, which fetches on construction.
class _FakePickups extends StateNotifier<PagedState<Pickup>>
    implements ManagePickupsController {
  _FakePickups(List<Pickup> items)
    : super(PagedState(items: items, isLoadingFirst: false, hasMore: false));

  @override
  Future<void> loadFirst() async {}

  @override
  Future<void> loadMore() async {}
}

/// A stub destination that prints the location it was reached at.
///
/// The location is read off the screen rather than off the router, because an
/// imperative push leaves the router's own configuration reporting the page
/// underneath it, and half of these tiles push while half switch tab.
Widget _leaf(String location) => Scaffold(
  key: ValueKey('leaf-$location'),
  body: Center(child: Text(location)),
);

GoRouter _buildRouter() {
  // A fresh key per router. One shared across tests stays attached to the
  // previous test's Navigator, and taps then land on a tree that is no longer
  // on screen, which looks exactly like navigation silently failing.
  final rootKey = GlobalKey<NavigatorState>();

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: Routes.home,
    routes: [
      GoRoute(path: Routes.home, builder: (_, __) => const DashboardPage()),
      for (final path in [
        Routes.requestPickup,
        Routes.pickups,
        Routes.subscription,
        Routes.eventPlan,
        Routes.wasteTypes,
        Routes.legal,
        Routes.reportIssue,
      ])
        GoRoute(
          path: path,
          builder: (context, state) => _leaf(state.uri.toString()),
        ),
    ],
  );
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  List<Pickup> active = const [],
  List<Pickup> history = const [],
  int unread = 0,
}) async {
  tester.view.physicalSize = _narrowTall;
  tester.view.devicePixelRatio = 1;
  // Set on the platform dispatcher rather than through a MediaQuery above
  // MaterialApp, which builds its own from the view and would discard it.
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final router = _buildRouter();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentProfileProvider.overrideWith(
          (ref) async => const SpdUser(
            id: 'u1',
            role: UserRole.user,
            fullName: 'Philip Gyekye',
          ),
        ),
        managePickupsProvider.overrideWith(
          (ref, activeOnly) => _FakePickups(activeOnly ? active : history),
        ),
        mySubscriptionProvider.overrideWith((ref) async => null),
        unreadCountProvider.overrideWithValue(unread),
      ],
      child: MaterialApp.router(theme: SpdTheme.dark, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// Label to the location its tile should reach.
const _tiles = <String, String>{
  'Request pickup': Routes.requestPickup,
  'Manage pickups': Routes.pickups,
  'SPD Subscription': Routes.subscription,
  'Request history': '${Routes.pickups}?view=history',
  'Event plan': Routes.eventPlan,
  'Waste types': Routes.wasteTypes,
  'Learn more': '${Routes.legal}?slug=learn_more',
  'Report an issue': Routes.reportIssue,
};

void main() {
  testWidgets('lays out at 320dp and the 1.3 text scale without overflowing', (
    tester,
  ) async {
    await _pump(tester, unread: 4);

    // An overflow is reported as a framework error, so this catches a clipped
    // row as well as a thrown build.
    expect(tester.takeException(), isNull);
    expect(find.byType(SpdHeaderBand), findsOneWidget);
    expect(find.text('Philip'), findsOneWidget);
    expect(find.text('No pickups scheduled'), findsOneWidget);
    expect(find.text('4'), findsOneWidget, reason: 'unread count on the bell');
  });

  testWidgets('the home hero photograph is gone', (tester) async {
    await _pump(tester);

    final hero = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == SpdAssets.homeHero,
    );
    expect(hero, findsNothing);
  });

  testWidgets('the empty state renders when nothing is booked', (tester) async {
    await _pump(tester);

    expect(find.text('Next pickup'), findsOneWidget);
    expect(find.text('Not booked'), findsOneWidget);
    // Date, time and place, with the amount and the reference carrying their
    // own labels. The card keeps its shape rather than being swapped out.
    expect(find.text('---'), findsNWidgets(3));
    expect(find.text('Amount: ---'), findsOneWidget);
    expect(find.text('Pickup ID: ---'), findsOneWidget);
    expect(find.text('Book a pickup'), findsOneWidget);
    expect(find.text('Track pickup'), findsNothing);
    // No live pickup means no map strip to draw.
    expect(find.byType(SpdMap), findsNothing);
  });

  testWidgets('every quick tile is present and reaches its screen', (
    tester,
  ) async {
    final router = await _pump(tester);

    expect(find.byType(SpdQuickTile), findsNWidgets(_tiles.length));

    for (final entry in _tiles.entries) {
      await tester.tap(find.widgetWithText(SpdQuickTile, entry.key));
      await tester.pumpAndSettle();

      expect(
        find.text(entry.value),
        findsOneWidget,
        reason: '${entry.key} should open ${entry.value}',
      );
      expect(tester.takeException(), isNull);

      router.go(Routes.home);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the rules card and the counts survive the narrow screen', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(SpdInfoCard), findsOneWidget);
    expect(find.text('Pickup rules'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
