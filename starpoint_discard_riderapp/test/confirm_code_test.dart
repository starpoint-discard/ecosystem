import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/app/router.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/auth/presentation/confirm_code_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The screen somebody is left on when a sign up code does not arrive.
///
/// Written against a real report: a code took several attempts to come
/// through. The delivery fault is on the mail path and is fixed there, but this
/// screen made it worse than it had to be. It showed the address the person had
/// typed in 12px grey inside a longer sentence, said nothing about a spam
/// folder, and offered a resend as the only thing to do, which pushes another
/// message into the same queue.
///
/// Of the three reasons a code does not arrive, this screen can answer two:
/// the mail is in spam, and the address was mistyped.
const _narrow = Size(320, 640);

void main() {
  Future<void> pump(
    WidgetTester tester, {
    String email = 'ama@example.com',
    double textScale = 1,
  }) async {
    tester.view.physicalSize = _narrow;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();

    // Started at sign up and pushed from there, which is the only way this
    // screen is ever reached. Rendering it as the initial route would leave it
    // with nothing to pop back to, so the way out of a mistyped address would
    // appear to work in the test and do nothing on a phone.
    final router = GoRouter(
      initialLocation: Routes.signUp,
      routes: [
        GoRoute(
          path: Routes.signUp,
          builder: (_, _) => const Scaffold(body: Text('sign up again')),
        ),
        GoRoute(
          path: Routes.confirmCode,
          builder: (_, _) => ConfirmCodePage(email: email),
        ),
      ],
    );
    addTearDown(router.dispose);

    final client = SupabaseClient(
      'https://stub.invalid',
      'stub-publishable-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localCacheProvider.overrideWithValue(LocalCache(preferences)),
          supabaseClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp.router(theme: SpdTheme.dark, routerConfig: router),
      ),
    );
    await tester.pump();
    router.push(Routes.confirmCode);
    // Bounded, not pumpAndSettle. The resend cooldown is an AnimationController
    // running for 45 seconds, and pumpAndSettle advances until nothing is
    // scheduled, which runs the countdown out and hides the very state most of
    // these tests are about.
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  group('the address being confirmed', () {
    testWidgets('is shown in the primary text colour, on its own line', (
      tester,
    ) async {
      // A typo here is a perfectly good reason for a code never to arrive, and
      // it is the one cause the person can fix themselves. It was buried mid
      // sentence at 12px in the muted grey.
      await pump(tester);
      final address = tester.widget<Text>(find.text('ama@example.com'));
      expect(address.style?.color, SpdPalette.dark.textPrimary);
      expect(
        address.style?.fontSize,
        greaterThanOrEqualTo(SpdText.titleMedium.fontSize ?? 16),
      );
    });
  });

  group('when the code has not arrived', () {
    testWidgets('the spam folder is named', (tester) async {
      // The likeliest answer and the one nobody thinks of.
      await pump(tester);
      expect(find.textContaining('spam'), findsOneWidget);
    });

    testWidgets('it says resending more often does not help', (tester) async {
      // Tapping resend repeatedly is the first thing anyone does, and with a
      // throttling relay it lengthens the wait rather than shortening it.
      await pump(tester);
      expect(find.textContaining('Resending too often'), findsOneWidget);
    });

    testWidgets('there is a way back to fix a mistyped address', (
      tester,
    ) async {
      // Advice without an exit is not help: somebody who mistyped their
      // address can wait for a code forever.
      await pump(tester);
      final back = find.textContaining('wrong? Go back');
      expect(back, findsOneWidget);

      // Below the primary action, so on a short screen it is reached by
      // scrolling. That is the intended order: the button everybody needs
      // comes first.
      await tester.ensureVisible(back);
      await tester.pump();
      await tester.tap(back);
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(find.text('sign up again'), findsOneWidget);
    });

    testWidgets(
      'resend is held behind a cooldown rather than offered at once',
      (tester) async {
        await pump(tester);
        // The countdown is showing, so the control cannot be hammered.
        expect(find.textContaining('Resend code in'), findsOneWidget);
        expect(find.text('Resend code'), findsNothing);
      },
    );

    testWidgets('and becomes available once the cooldown passes', (
      tester,
    ) async {
      await pump(tester);
      await tester.pump(const Duration(seconds: 46));
      expect(find.text('Resend code'), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('fits a narrow phone at the largest text scale', (
      tester,
    ) async {
      // The side padding here was a hardcoded 38 traced off the fixed Figma
      // canvas, the third screen in the apps to carry one. Overflow is
      // reported as a framework error, so any of it fails this test.
      await pump(tester, textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('spam'), findsOneWidget);
    });

    testWidgets('Continue is reachable without scrolling', (tester) async {
      // The help block went in above the button first, which pushed Continue
      // off the bottom of a 320 by 640 screen. Most people arrive here with
      // the code in front of them and need nothing but that button, so it has
      // to be the thing in view.
      await pump(tester);
      final button = find.widgetWithText(SpdPrimaryButton, 'Continue');
      expect(button, findsOneWidget);

      final rect = tester.getRect(button);
      final screen =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(
        rect.bottom,
        lessThanOrEqualTo(screen),
        reason: 'Continue sits ${rect.bottom - screen} past the bottom',
      );
    });

    testWidgets('uses the spacing token, not a traced canvas offset', (
      tester,
    ) async {
      await pump(tester);
      final padding = tester.widget<Padding>(
        find
            .ancestor(of: find.byType(ListView), matching: find.byType(Padding))
            .first,
      );
      expect(
        padding.padding,
        const EdgeInsets.symmetric(horizontal: SpdSpacing.s24),
      );
    });

    testWidgets('a long address does not break the help block', (tester) async {
      await pump(
        tester,
        email: 'a.very.long.address.someone.actually.uses@averylongdomain.com',
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
