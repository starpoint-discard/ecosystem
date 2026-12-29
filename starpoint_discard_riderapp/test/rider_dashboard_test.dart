import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/home/presentation/dashboard_page.dart';
import 'package:starpoint_discard_riderapp/features/pickups/domain/pickup_models.dart';
import 'package:starpoint_discard_riderapp/features/pickups/presentation/available_jobs_page.dart';
import 'package:starpoint_discard_riderapp/features/rider/data/rider_repository.dart';
import 'package:starpoint_discard_riderapp/features/support/data/support_repository.dart';

/// The rider's home screen, at the size it breaks at.
///
/// Every provider the screen reads is overridden, so this lays out the real
/// tree: the header band, the online card, the next job card, the quick tiles,
/// the performance row and the tips card. The screen is a stack of rows
/// holding a label beside a fixed sibling, which is the shape this codebase
/// has shipped broken more than once, and it always breaks in the same place:
/// a 320dp screen at the 1.3 text scale the app clamps to.
///
/// The approval branch is pinned too. A rider who is not yet approved has to
/// be given the way to apply; that card was once the end of the road, and a
/// rebuild of this screen is exactly when it would be dropped again.
///
/// The text scale goes through the platform dispatcher rather than a
/// MediaQuery above MaterialApp, because MaterialApp builds its own MediaQuery
/// from the view and would discard an override wrapped around it.
const double _screenWidth = 320;

SpdUser _profile() => const SpdUser(
  id: 'rider-1',
  role: UserRole.rider,
  fullName: 'Kwabena Mensah',
);

/// An approved rider row, as `rider_profiles` returns it.
Map<String, dynamic> _approved({bool online = true}) => {
  'id': 'rider-1',
  'status': 'approved',
  'is_online': online,
  'id_document_path': 'id.jpg',
  'licence_document_path': 'licence.jpg',
};

NearbyJob _nearby(String id) => NearbyJob(
  id: id,
  reference: 'SPD-000$id',
  scheduledFor: DateTime(2026, 11, 30, 8, 35),
  totalPrice: 915,
  wasteType: 'Industrial Waste',
  binSize: 'Skip (1100L)',
  locality: 'Kanda',
  distanceMetres: 10800,
);

/// Pumps the dashboard and returns every error the frames reported, except
/// one.
///
/// The exception is the live map. `MapWidget` reaches for
/// `MapboxMapsFlutterPlatform.instance` in its build, and that instance is
/// registered by plugin registration in a real app, which a widget test does
/// not run. So an approved rider's dashboard always reports that assertion
/// here, and only that one is dropped: everything else, a layout overflow
/// included, is collected and asserted on. Filtering rather than calling
/// takeException matters, because takeException keeps only the first error of
/// a frame and the map's assertion arrives before layout runs, so an overflow
/// behind it would be swallowed.
Future<List<Object>> _pump(
  WidgetTester tester, {
  Map<String, dynamic>? riderRow,
  List<NearbyJob> nearby = const [],
  int unread = 0,
  double textScale = 1.3,
}) async {
  tester.view.physicalSize = const Size(_screenWidth, 900);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final errors = <Object>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception.toString().contains('MapboxMapsFlutterPlatform')) {
      return;
    }
    errors.add(details.exception);
  };
  addTearDown(() => FlutterError.onError = previous);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentProfileProvider.overrideWith((ref) async => _profile()),
        riderProfileProvider.overrideWith((ref) async => riderRow),
        nearbyJobsProvider.overrideWith((ref) async => nearby),
        myJobsProvider.overrideWith((ref) async => const <Pickup>[]),
        riderPerformanceProvider.overrideWith(
          (ref, days) async => RiderPerformance.empty,
        ),
        unreadCountProvider.overrideWithValue(unread),
      ],
      child: MaterialApp(theme: SpdTheme.dark, home: const DashboardPage()),
    ),
  );
  // Twice: on the first frame every provider is still loading, so without the
  // second one the test would only ever see the loading state.
  await tester.pump();
  await tester.pump();

  return errors;
}

void main() {
  group('an approved rider at 320dp and 1.3 text scale', () {
    testWidgets('lays out with nothing reported but the absent map SDK', (
      tester,
    ) async {
      final errors = await _pump(
        tester,
        riderRow: _approved(),
        nearby: [_nearby('1'), _nearby('2')],
      );
      expect(errors, isEmpty);
    });

    testWidgets('renders all four quick tiles', (tester) async {
      final errors = await _pump(tester, riderRow: _approved());

      expect(find.byType(SpdQuickTile), findsNWidgets(4));
      for (final label in const [
        'Available jobs',
        'Earnings',
        'My documents',
        'Report an issue',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$label is missing');
      }
      expect(errors, isEmpty);
    });

    testWidgets('the header status line follows the online flag', (
      tester,
    ) async {
      final errors = await _pump(
        tester,
        riderRow: _approved(),
        nearby: [_nearby('1')],
      );

      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Offline'), findsNothing);
      // The card says the same thing in words, and says how much work there
      // is, which is the reason a rider looks at it.
      expect(find.text('You are online'), findsOneWidget);
      expect(find.text('1 open job nearby'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('and reads Offline when the rider is not online', (
      tester,
    ) async {
      final errors = await _pump(
        tester,
        riderRow: _approved(online: false),
        nearby: [_nearby('1'), _nearby('2')],
      );

      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Online'), findsNothing);
      expect(find.text('You are offline'), findsOneWidget);
      expect(find.text('2 open jobs nearby'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('keeps the online card inside the screen', (tester) async {
      await _pump(tester, riderRow: _approved(), nearby: [_nearby('1')]);

      // Geometry rather than error reporting, because a release build clips
      // instead of painting overflow stripes: a control past the right edge
      // looks like a control that was never built.
      for (final text in const ['You are online', '1 open job nearby']) {
        final box = tester.getRect(find.text(text));
        expect(box.left, greaterThanOrEqualTo(0), reason: text);
        expect(box.right, lessThanOrEqualTo(_screenWidth), reason: text);
        expect(box.width, greaterThan(0), reason: text);
      }
    });

    testWidgets('shows the next job card empty rather than hiding it', (
      tester,
    ) async {
      await _pump(tester, riderRow: _approved());

      expect(find.text('Next job'), findsOneWidget);
      expect(find.text('Nothing assigned'), findsOneWidget);
      // The empty state still leads somewhere.
      expect(find.text('Find work'), findsOneWidget);
    });
  });

  group('a rider who is not approved', () {
    testWidgets('lays out with no exception at all', (tester) async {
      // No map on this branch, so this is the clean run: every other shape on
      // the screen is here, and nothing at all may be reported.
      final errors = await _pump(tester, riderRow: null, unread: 3);
      expect(errors, isEmpty);
    });

    testWidgets('still gets the action that leads to applying', (tester) async {
      final errors = await _pump(tester, riderRow: null);

      expect(find.text('Apply to ride'), findsOneWidget);
      // The card was once the end of the road: a verification notice with
      // nothing in the app that could accept the documents it asked for.
      expect(find.text('Apply'), findsOneWidget);
      expect(find.text('Not approved'), findsOneWidget);
      // And the quick tiles stay reachable, documents among them.
      expect(find.text('My documents'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('is asked for documents when the application has none', (
      tester,
    ) async {
      final errors = await _pump(
        tester,
        riderRow: {
          'id': 'rider-1',
          'status': 'pending',
          'is_online': false,
          'id_document_path': null,
          'licence_document_path': null,
        },
      );

      expect(find.text('Documents needed'), findsOneWidget);
      expect(find.text('Add documents'), findsOneWidget);
      expect(errors, isEmpty);
    });
  });

  testWidgets('the bell carries the unread count', (tester) async {
    final errors = await _pump(tester, riderRow: null, unread: 3);

    expect(find.text('3'), findsOneWidget);
    expect(errors, isEmpty);
  });
}
