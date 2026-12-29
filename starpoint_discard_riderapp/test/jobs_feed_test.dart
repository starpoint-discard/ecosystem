import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/pickups/domain/pickup_models.dart';
import 'package:starpoint_discard_riderapp/features/pickups/presentation/job_card.dart';

/// The card a rider takes a job from.
///
/// Reported from a device: the price rendered one character per line down the
/// left of the card and the Accept button was nowhere on screen, so a rider
/// could see jobs and had no way to take one.
///
/// The cause was `SizedBox(height: 44, child: FilledButton(...))` inside a
/// `Row`. A `Row` lays its non flexible children out with an unbounded width,
/// and a `SizedBox` carrying only a height hands that straight to its child,
/// so the button was asked to lay out at infinite width. Debug asserts;
/// release strips the assert, lays the button out at infinity, paints nothing,
/// and leaves `Expanded` with no room. Every device, every build, since the
/// card was written, because no test had ever rendered it.
///
/// These run at the worst case the app allows, a 320dp screen at the 1.3 text
/// scale it clamps to, and assert the two things that matter: the price reads
/// as a price, and Accept can be tapped.
NearbyJob _job({
  String wasteType = 'Industrial Waste',
  double price = 915,
  String locality = 'Kanda',
}) => NearbyJob(
  id: 'job-1',
  reference: 'SPD-0001',
  scheduledFor: DateTime(2026, 10, 30, 8, 35),
  totalPrice: price,
  wasteType: wasteType,
  binSize: 'Skip (1100L)',
  locality: locality,
  distanceMetres: 10800,
);

/// Renders the card at a given width with a given text scale.
///
/// The scale goes through the platform dispatcher rather than a `MediaQuery`
/// above `MaterialApp`, because `MaterialApp` builds its own `MediaQuery` from
/// the view and would discard one wrapped around it. A test that sets the
/// scale somewhere it is thrown away is a test that only ever runs at 1.0.
Future<void> _pump(
  WidgetTester tester, {
  required NearbyJob job,
  double width = 320,
  double textScale = 1.3,
  VoidCallback? onAccept,
  bool accepting = false,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    MaterialApp(
      theme: SpdTheme.dark,
      home: Scaffold(
        body: Padding(
          // The feed's own horizontal padding, so the card is as wide here as
          // it is in the app.
          padding: const EdgeInsets.all(SpdSpacing.s20),
          child: JobCard(
            job: job,
            isAccepting: accepting,
            onAccept: onAccept ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('at 320dp and 1.3 text scale', () {
    testWidgets('lays out with no exception at all', (tester) async {
      await _pump(tester, job: _job());
      // The old card threw "BoxConstraints forces an infinite width" here.
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the price on one line, not one glyph per line', (
      tester,
    ) async {
      await _pump(tester, job: _job());

      final price = find.text('GHS 915.00');
      expect(price, findsOneWidget);

      final size = tester.getSize(price);
      expect(
        size.width,
        greaterThan(size.height),
        reason: 'the price wrapped per character: $size',
      );
    });

    testWidgets('keeps Accept on screen', (tester) async {
      await _pump(tester, job: _job());

      final box = tester.getRect(find.text('Accept'));
      // Release builds clip instead of painting overflow stripes, so a button
      // past the right edge looks like a button that was never built.
      expect(box.right, lessThanOrEqualTo(320));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.width, greaterThan(0));
    });

    testWidgets('Accept actually fires', (tester) async {
      var taps = 0;
      await _pump(tester, job: _job(), onAccept: () => taps++);

      await tester.tap(find.text('Accept'));
      await tester.pump();
      expect(taps, 1, reason: 'the rider could not take the job');
    });

    testWidgets('a long waste type does not break the header', (tester) async {
      await _pump(
        tester,
        job: _job(wasteType: 'Construction and Demolition Waste'),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Accept')).right, lessThanOrEqualTo(320));
    });

    testWidgets('a five figure price still fits', (tester) async {
      await _pump(tester, job: _job(price: 12500));
      final size = tester.getSize(find.text('GHS 12500.00'));
      expect(size.width, greaterThan(size.height));
    });
  });

  group('across the sizes a phone can be', () {
    for (final (width, scale) in const [
      (320.0, 1.3),
      (320.0, 1.0),
      (360.0, 1.3),
      (411.0, 1.0),
      (480.0, 0.85),
    ]) {
      testWidgets('${width.toInt()}dp at ${scale}x', (tester) async {
        await _pump(tester, job: _job(), width: width, textScale: scale);

        expect(tester.takeException(), isNull);
        final accept = tester.getRect(find.text('Accept'));
        expect(accept.right, lessThanOrEqualTo(width));
        expect(accept.width, greaterThan(0));

        final price = tester.getSize(find.text('GHS 915.00'));
        expect(price.width, greaterThan(price.height));
      });
    }
  });

  group('while a claim is in flight', () {
    testWidgets('the button is disabled and shows progress', (tester) async {
      var taps = 0;
      await _pump(tester, job: _job(), accepting: true, onAccept: () => taps++);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Accept'), findsNothing);

      // Tapping twice is how a rider ends up in a claim race with themselves.
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      expect(taps, 0);
    });
  });
}
