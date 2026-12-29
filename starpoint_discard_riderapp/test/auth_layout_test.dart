import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The frame every pre-auth screen sits in.
///
/// The version this replaces was traced from a 360x800 Figma frame and carried
/// its numbers literally: `top: -38`, `left: -39`, `height: 890`, a fixed 309dp
/// hero and a 99dp corner on one side only. That is correct on exactly one
/// screen size, and these tests are what stop it being written that way again.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required Size screen,
    double textScale = 1,
    Widget? child,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: MaterialApp(
          theme: SpdTheme.dark,
          home: SpdAuthScaffold(
            child:
                child ??
                const Padding(
                  padding: EdgeInsets.all(SpdSpacing.s24),
                  child: Column(
                    children: [
                      Text('Welcome back'),
                      SizedBox(height: 400),
                      Text('Sign In'),
                    ],
                  ),
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('SpdAuthScaffold', () {
    testWidgets('fits a small phone at a large text scale', (tester) async {
      await pump(tester, screen: const Size(320, 560), textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('gives the form the whole screen, not just the hero', (
      tester,
    ) async {
      // The bug this pins: the hero was a non-positioned child of the Stack, so
      // the Stack sized itself to the hero and the scroll view filled only
      // that. Every control below was clipped off screen while still being in
      // the widget tree, which is why a findsOneWidget assertion missed it
      // entirely. Measuring the viewport is what catches it.
      await pump(tester, screen: const Size(400, 900));
      final scrollView = tester.getSize(find.byType(SingleChildScrollView));
      expect(
        scrollView.height,
        greaterThan(600),
        reason: 'the form area collapsed to roughly the hero height',
      );
    });

    testWidgets('the first field is on screen without scrolling', (
      tester,
    ) async {
      await pump(
        tester,
        screen: const Size(400, 900),
        child: const Padding(
          padding: EdgeInsets.all(SpdSpacing.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 180),
              Text('Welcome back'),
              SizedBox(height: SpdSpacing.s32),
              SizedBox(key: ValueKey('field'), height: 60, width: 200),
            ],
          ),
        ),
      );
      // Present in the tree is not the same as visible, so this checks the
      // field actually sits inside the viewport.
      final field = tester.getRect(find.byKey(const ValueKey('field')));
      final screen = tester.getRect(find.byType(SpdAuthScaffold));
      expect(
        field.bottom,
        lessThanOrEqualTo(screen.bottom),
        reason: 'the first field was pushed off the bottom of the screen',
      );
    });

    testWidgets('scrolls rather than clipping when the content is tall', (
      tester,
    ) async {
      await pump(tester, screen: const Size(360, 600));
      // The second label is below the fold, so it is only reachable if the
      // frame scrolls. A fixed height frame would simply clip it.
      expect(find.text('Sign In'), findsOneWidget);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('caps the form width on a tablet instead of stretching it', (
      tester,
    ) async {
      await pump(
        tester,
        screen: const Size(1200, 900),
        // Must want the full width, or it collapses to its intrinsic size and
        // the measurement says nothing about the cap. An earlier version of
        // this test used a bare SizedBox and passed with the cap removed.
        child: const SizedBox(
          key: ValueKey('form'),
          width: double.infinity,
          height: 200,
        ),
      );
      final width = tester.getSize(find.byKey(const ValueKey('form'))).width;
      // A login form stretched across a tablet is a form nobody can read.
      expect(width, lessThanOrEqualTo(SpdAuthScaffold.maxContentWidth));
    });

    testWidgets('the hero is proportional, with a floor and a ceiling', (
      tester,
    ) async {
      // Short screen: the hero must not collapse to a stripe.
      await pump(tester, screen: const Size(360, 500));
      final short = tester.getSize(find.byKey(SpdAuthScaffold.heroKey)).height;
      expect(short, greaterThanOrEqualTo(200));

      // Tall screen: it must not swallow the page either.
      await pump(tester, screen: const Size(800, 1600));
      final tall = tester.getSize(find.byKey(SpdAuthScaffold.heroKey)).height;
      expect(tall, lessThanOrEqualTo(380 + 40));
    });

    testWidgets('needs no bundled artwork to draw its hero', (tester) async {
      // The hero used to be a photograph under a scrim heavy enough to bury
      // it, which meant decoding a full screen image to show a dark
      // rectangle. It is drawn now, and a change that reinstates the image
      // would be invisible without this.
      await pump(tester, screen: const Size(360, 720));
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byKey(SpdAuthScaffold.heroKey),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
    });
  });
}
