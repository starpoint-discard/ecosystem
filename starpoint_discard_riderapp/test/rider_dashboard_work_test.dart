import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/home/presentation/dashboard_page.dart';
import 'package:starpoint_discard_riderapp/features/pickups/domain/pickup_models.dart';
import 'package:starpoint_discard_riderapp/features/pickups/presentation/available_jobs_page.dart';
import 'package:starpoint_discard_riderapp/features/pickups/presentation/job_card.dart';
import 'package:starpoint_discard_riderapp/features/rider/data/rider_repository.dart';
import 'package:starpoint_discard_riderapp/features/support/data/support_repository.dart';

/// The nearest work section of the rider's home screen.
///
/// It only exists for a rider who is approved and online with open jobs, which
/// is the one combination the other dashboard test does not assert anything
/// about, and it carries an Accept button. An Accept button in a Row is the
/// exact control this app once shipped laid out at an unbounded width, where
/// it painted nothing at all in release, so its geometry is measured here
/// rather than its presence in the tree.
///
/// The viewport is deliberately tall. A ListView only builds what is near the
/// viewport, so at a phone's height the section would be absent from the tree
/// and every assertion here would pass by default.
const double _screenWidth = 320;

SpdUser _profile() => const SpdUser(
  id: 'rider-1',
  role: UserRole.rider,
  fullName: 'Kwabena Mensah',
);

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
  position: const LatLng(5.6037, -0.187),
);

/// Collects every error reported, except the absent map SDK.
///
/// `MapWidget` reaches for a platform instance only plugin registration
/// provides, so an approved rider's dashboard always reports that assertion in
/// a widget test. Collecting rather than calling takeException matters because
/// takeException keeps only the first error of a frame and the map's assertion
/// is thrown during build, before layout: an overflow behind it would be lost.
/// [release] has to run before the first expect, or a failing expect lands in
/// this list instead of failing the test.
class _ErrorTrap {
  _ErrorTrap() {
    _previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception.toString().contains('MapboxMapsFlutterPlatform')) {
        return;
      }
      errors.add(details.exception);
    };
  }

  final List<Object> errors = <Object>[];
  void Function(FlutterErrorDetails)? _previous;

  void release() => FlutterError.onError = _previous;
}

Future<void> _pump(
  WidgetTester tester, {
  bool online = true,
  List<NearbyJob> nearby = const [],
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(_screenWidth, 3200);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentProfileProvider.overrideWith((ref) async => _profile()),
        riderProfileProvider.overrideWith(
          (ref) async => _approved(online: online),
        ),
        nearbyJobsProvider.overrideWith((ref) async => nearby),
        myJobsProvider.overrideWith((ref) async => const <Pickup>[]),
        riderPerformanceProvider.overrideWith(
          (ref, days) async => RiderPerformance.empty,
        ),
        unreadCountProvider.overrideWithValue(0),
      ],
      child: MaterialApp(
        theme: SpdTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: const DashboardPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('the nearest jobs carry an Accept button that has real size', (
    tester,
  ) async {
    final trap = _ErrorTrap();
    await _pump(tester, nearby: [_nearby('1'), _nearby('2')]);
    trap.release();

    expect(find.text('Nearest to you'), findsOneWidget);
    expect(find.byType(JobCard), findsNWidgets(2));

    final accepts = find.widgetWithText(FilledButton, 'Accept');
    expect(accepts, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final box = tester.getRect(accepts.at(i));
      expect(box.width, greaterThan(100), reason: 'accept $i has no width');
      expect(box.height, greaterThan(40), reason: 'accept $i has no height');
      expect(
        box.left,
        greaterThanOrEqualTo(0),
        reason: 'accept $i is off left',
      );
      expect(
        box.right,
        lessThanOrEqualTo(_screenWidth),
        reason: 'accept $i is off right',
      );
    }
    expect(trap.errors, isEmpty);
  });

  testWidgets('the price on each nearest job is readable, not one character '
      'per line', (tester) async {
    final trap = _ErrorTrap();
    await _pump(tester, nearby: [_nearby('1')]);
    trap.release();

    final price = find.text('GHS 915.00');
    expect(price, findsOneWidget);
    // One character per line is what an unbounded footer produced last time.
    expect(tester.getRect(price).width, greaterThan(60));
    expect(trap.errors, isEmpty);
  });

  testWidgets('an offline rider is not shown work they cannot take', (
    tester,
  ) async {
    final trap = _ErrorTrap();
    await _pump(tester, online: false, nearby: [_nearby('1')]);
    trap.release();

    expect(find.text('Nearest to you'), findsNothing);
    expect(find.byType(JobCard), findsNothing);
    expect(trap.errors, isEmpty);
  });

  testWidgets('the header band reaches the top of the screen on the first '
      'frame', (tester) async {
    final trap = _ErrorTrap();
    await _pump(tester, nearby: [_nearby('1')]);
    trap.release();

    // The band is full bleed and runs under the status bar, taking the top
    // inset itself. Anything that rises it into place, an entrance animation
    // included, shows a strip of bare page above it for as long as it runs,
    // which is why this is measured before the first animation has settled
    // rather than after.
    final band = tester.getRect(find.byType(SpdHeaderBand));
    expect(band.top, 0);
    expect(band.left, 0);
    expect(band.right, _screenWidth);
    expect(trap.errors, isEmpty);
  });

  testWidgets('the screen survives being left under reduce motion', (
    tester,
  ) async {
    final trap = _ErrorTrap();
    await _pump(tester, nearby: [_nearby('1')], reduceMotion: true);
    expect(trap.errors, isEmpty, reason: 'while the screen is on');

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    trap.release();

    expect(trap.errors, isEmpty, reason: 'after leaving the screen');
  });
}
