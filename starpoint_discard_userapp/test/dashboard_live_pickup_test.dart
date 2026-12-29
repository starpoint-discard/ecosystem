import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:starpoint_discard_userapp/features/home/presentation/dashboard_page.dart';
import 'package:starpoint_discard_userapp/features/payments/data/payment_repository.dart';
import 'package:starpoint_discard_userapp/features/pickups/domain/pickup_models.dart';
import 'package:starpoint_discard_userapp/features/pickups/presentation/manage_pickups_controller.dart';
import 'package:starpoint_discard_userapp/features/support/data/support_repository.dart';

/// The customer home screen with a collection actually in progress.
///
/// Every other test of this screen pumps it with nothing booked, which skips
/// the half of the status card that only exists while something is live: the
/// map strip, the status pill and the pulsing dot beside it. That is the half
/// a customer looks at, and the dot is the only thing on the screen reduce
/// motion switches off entirely, so it is the only thing whose teardown is
/// never reached by any other test.
class _FakePickups extends StateNotifier<PagedState<Pickup>>
    implements ManagePickupsController {
  _FakePickups(List<Pickup> items)
    : super(PagedState(items: items, isLoadingFirst: false, hasMore: false));

  @override
  Future<void> loadFirst() async {}

  @override
  Future<void> loadMore() async {}
}

Pickup _live() => Pickup(
  id: 'p1',
  reference: 'SPD-00042',
  status: PickupStatus.claimed,
  scheduledFor: DateTime(2026, 11, 30, 8, 35),
  totalPrice: 915,
  paymentMethod: PaymentMethod.mobileMoney,
  position: const LatLng(5.6037, -0.187),
  addressSummary: 'House 12, Nii Nortei Nyanchi Street, Kanda',
);

/// Collects every error the frames report, except the absent map SDK.
///
/// `MapWidget` reaches for a platform instance that only plugin registration
/// provides, so a live pickup always reports that assertion in a widget test.
/// Collecting rather than calling takeException matters because takeException
/// keeps only the first error of a frame, and the map's assertion is thrown
/// during build, before layout runs: an overflow behind it would be swallowed.
/// [release] has to run before the first expect, or a failing expect is
/// collected here instead of failing the test.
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

Future<void> _pump(WidgetTester tester, {bool reduceMotion = false}) async {
  tester.view.physicalSize = const Size(320, 2600);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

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
          (ref, activeOnly) => _FakePickups(activeOnly ? [_live()] : const []),
        ),
        mySubscriptionProvider.overrideWith((ref) async => null),
        unreadCountProvider.overrideWithValue(0),
      ],
      child: MaterialApp(
        theme: SpdTheme.dark,
        // Below MaterialApp, not above it: WidgetsApp installs its own
        // MediaQuery from the view and an override wrapped outside is lost.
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
  // Twice: every provider is still loading on the first frame, so without the
  // second one this would only ever see the empty state.
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a live pickup lays out at 320dp and the 1.3 text scale', (
    tester,
  ) async {
    final trap = _ErrorTrap();
    await _pump(tester);
    trap.release();

    expect(find.text('Next pickup'), findsOneWidget);
    // The band carries the full phrase and the pill the short form, so the
    // two never say the same words twice.
    expect(find.text('Rider assigned'), findsOneWidget);
    expect(find.text('Assigned'), findsOneWidget);
    expect(find.text('Track pickup'), findsOneWidget);
    expect(find.byType(SpdMap), findsOneWidget);
    expect(trap.errors, isEmpty);
  });

  testWidgets('the live card survives being left under reduce motion', (
    tester,
  ) async {
    final trap = _ErrorTrap();
    await _pump(tester, reduceMotion: true);
    expect(trap.errors, isEmpty, reason: 'while the screen is on');

    // Leaving the screen disposes the card. Reduce motion is the path that
    // never starts the pulse, so it is the path where a controller built only
    // on demand has still never been built by the time dispose asks for it.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    trap.release();

    expect(trap.errors, isEmpty, reason: 'after leaving the screen');
  });
}
