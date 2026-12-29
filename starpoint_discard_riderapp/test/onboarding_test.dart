import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/app/router.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/onboarding/data/onboarding_store.dart';
import 'package:starpoint_discard_riderapp/features/onboarding/presentation/onboarding_page.dart';

/// First run onboarding for a rider, and the gate that decides when it shows.
///
/// This app had neither. It went from the splash straight to a sign in form, so
/// a rider was asked to sign up to work with nothing having said what the work
/// pays, how jobs reach them or what the app needs from their phone. The gate
/// is the only place that decides what a signed out person may see, so it is
/// tested exhaustively as a pure function rather than through a widget tree.
void main() {
  late SharedPreferences preferences;

  Future<ProviderContainer> container() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        localCacheProvider.overrideWithValue(LocalCache(preferences)),
      ],
    );
  }

  group('OnboardingStore', () {
    test('starts incomplete and persists completion', () async {
      final c = await container();
      addTearDown(c.dispose);
      final store = c.read(onboardingStoreProvider);

      expect(store.isComplete, isFalse);
      await store.complete();
      expect(store.isComplete, isTrue);

      // A second store over the same preferences sees it, which is what makes
      // it survive a restart.
      expect(OnboardingStore(preferences).isComplete, isTrue);
    });

    test('survives a cache clear, because sign out wipes the cache', () async {
      final c = await container();
      addTearDown(c.dispose);
      await c.read(onboardingStoreProvider).complete();

      // Sign out calls this. If the flag lived in LocalCache it would go with
      // it and the walkthrough would reappear for the next person signing in
      // on the same handset, which on a shared phone is most of them.
      await c.read(localCacheProvider).clear();

      expect(c.read(onboardingStoreProvider).isComplete, isTrue);
    });
  });

  group('spdRouteGuard', () {
    const loading = AsyncValue<SpdUser?>.loading();
    const signedOut = AsyncValue<SpdUser?>.data(null);
    final signedIn = AsyncValue<SpdUser?>.data(
      const SpdUser(id: 'r1', role: UserRole.rider, fullName: 'App Rider'),
    );

    test('holds on the splash while the session is being restored', () {
      expect(
        spdRouteGuard(
          location: Routes.home,
          profile: loading,
          onboardingComplete: true,
        ),
        Routes.splash,
      );
      // Already there, so no redirect, or the router would loop.
      expect(
        spdRouteGuard(
          location: Routes.splash,
          profile: loading,
          onboardingComplete: true,
        ),
        isNull,
      );
    });

    test('first run goes to the walkthrough, not the sign in form', () {
      expect(
        spdRouteGuard(
          location: Routes.splash,
          profile: signedOut,
          onboardingComplete: false,
        ),
        Routes.onboarding,
      );
      // Including from a public route, which is the case that made the old
      // router skip it entirely: sign in was reachable, so first run never
      // happened.
      expect(
        spdRouteGuard(
          location: Routes.signIn,
          profile: signedOut,
          onboardingComplete: false,
        ),
        Routes.onboarding,
      );
    });

    test('the walkthrough itself is not redirected away from', () {
      expect(
        spdRouteGuard(
          location: Routes.onboarding,
          profile: signedOut,
          onboardingComplete: false,
        ),
        isNull,
      );
    });

    test('once complete, a signed out rider lands on sign in', () {
      expect(
        spdRouteGuard(
          location: Routes.home,
          profile: signedOut,
          onboardingComplete: true,
        ),
        Routes.signIn,
      );
    });

    test('public routes stay reachable when signed out', () {
      for (final route in [
        Routes.signIn,
        Routes.signUp,
        Routes.confirmCode,
        Routes.forgotPassword,
        Routes.legal,
        Routes.designSystem,
      ]) {
        expect(
          spdRouteGuard(
            location: route,
            profile: signedOut,
            onboardingComplete: true,
          ),
          isNull,
          reason: route,
        );
      }
    });

    test('someone signed in is moved off the pre-auth screens', () {
      for (final route in [
        Routes.splash,
        Routes.onboarding,
        Routes.signIn,
        Routes.signUp,
      ]) {
        expect(
          spdRouteGuard(
            location: route,
            profile: signedIn,
            onboardingComplete: true,
          ),
          Routes.home,
          reason: route,
        );
      }
    });

    test('a signed in rider is left alone everywhere else', () {
      for (final route in [Routes.jobs, Routes.earnings, Routes.settings]) {
        expect(
          spdRouteGuard(
            location: route,
            profile: signedIn,
            onboardingComplete: true,
          ),
          isNull,
          reason: route,
        );
      }
    });

    test('a signed in rider never sees the walkthrough again', () {
      // Even with the flag somehow unset: a restored session has plainly been
      // through it, and showing it again would be a dead end for someone who
      // cannot sign out from there.
      expect(
        spdRouteGuard(
          location: Routes.home,
          profile: signedIn,
          onboardingComplete: false,
        ),
        isNull,
      );
    });
  });

  group('OnboardingPage', () {
    /// Advances past a page transition.
    ///
    /// Not pumpAndSettle. The artwork animates on a loop, so there is never a
    /// frame with nothing scheduled and pumpAndSettle waits until it times out.
    /// That is a property of the screen rather than a fault in it: a loop has
    /// no final state to settle into. Jumping the clock past the transition is
    /// the equivalent, and it also pins the transition's own duration.
    Future<void> settle(WidgetTester tester) async {
      // A bounded stand-in for pumpAndSettle, which cannot be used here: the
      // artwork animates on a loop, so there is never a frame with nothing
      // scheduled and pumpAndSettle waits until it times out. That is a
      // property of the screen rather than a fault in it, since a loop has no
      // final state to settle into.
      //
      // Several frames rather than one long one, because a step that asks the
      // platform for a permission has real async in the middle of it: the
      // channel call has to resolve, the handler has to catch it, and only then
      // does the page advance. One jump of the clock renders a frame without
      // ever giving those futures a turn.
      for (var frame = 0; frame < 9; frame++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    /// The same, but long enough for a permission check to give up.
    ///
    /// Geolocator's futures never complete in a widget test, which is the same
    /// shape as the wedged location service the timeout exists for, so a step
    /// that asks for a position only moves on once that bound is reached.
    Future<void> settleAfterAsking(WidgetTester tester) async {
      for (var frame = 0; frame < 14; frame++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
    }

    Future<void> pump(WidgetTester tester, ProviderContainer c) =>
        tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: const MaterialApp(home: OnboardingPage()),
          ),
        );

    /// Walks to the end, tapping whichever primary control the step offers.
    Future<int> advanceToEnd(WidgetTester tester) async {
      for (var taps = 0; taps < 10; taps++) {
        final next = find.text('Continue');
        if (next.evaluate().isEmpty) return taps;
        await tester.tap(next);
        await settle(tester);
      }
      fail('the walkthrough never reached a last step');
    }

    testWidgets('opens on what the work is, not on a permission', (
      tester,
    ) async {
      // The first thing a rider sees has to be the offer, not a request. An app
      // that asks for a location before saying what it is for is the one people
      // deny, and denial on Android is sticky.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      expect(find.textContaining('Work comes'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Use my location'), findsNothing);
      expect(find.text('Turn on job alerts'), findsNothing);
    });

    testWidgets('explains the work before asking for anything', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.textContaining('Turn by turn'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.textContaining('See what the'), findsOneWidget);
    });

    testWidgets('asks for location and notifications, in our words first', (
      tester,
    ) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);
      await advanceToEnd(tester);

      // The location step says what it is for and offers a way past.
      expect(find.text('Use my location'), findsOneWidget);
      expect(find.text('Skip this'), findsOneWidget);
      expect(
        find.text('Shared with the customer only during a pickup'),
        findsOneWidget,
      );

      await tester.tap(find.text('Skip this'));
      await settle(tester);

      // Then notifications, which is the one that decides whether a rider
      // hears about work or finds out by looking.
      expect(find.text('Turn on job alerts'), findsOneWidget);
      expect(find.text('Only for job offers, nothing else'), findsOneWidget);
      // On the last step the way past ends the walkthrough rather than moving
      // on, and the wording says so.
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('Skip this'), findsNothing);
      // Skip is gone by now, so there are not two ways to dismiss the step.
      expect(find.text('Skip'), findsNothing);
    });

    testWidgets('declining the last step still finishes onboarding', (
      tester,
    ) async {
      // A refusal is an answer, not a reason to hold somebody on a walkthrough.
      // Offers still appear in the app without a notification.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);
      await advanceToEnd(tester);

      await tester.tap(find.text('Skip this'));
      await settle(tester);
      await tester.tap(find.text('Not now'));
      await settle(tester);

      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('granting a permission also moves on, whatever the answer', (
      tester,
    ) async {
      // There is no platform behind these calls in a test, so the plugin throws
      // and the handler swallows it. That is the point: a platform that cannot
      // answer must not strand a rider on the walkthrough.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);
      await advanceToEnd(tester);

      await tester.tap(find.text('Use my location'));
      await settleAfterAsking(tester);
      expect(find.text('Turn on job alerts'), findsOneWidget);

      await tester.tap(find.text('Turn on job alerts'));
      await settleAfterAsking(tester);
      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('a platform that never answers does not strand a rider', (
      tester,
    ) async {
      // Not a hypothetical, and not merely a test artefact. Geolocator's
      // futures never complete under test, which is the same shape as a wedged
      // location service, and that does happen on these handsets. Before the
      // timeout the step simply stopped: the primary control spun forever and
      // the decline was greyed out because a request was in flight, so the
      // walkthrough had no exit at all and the app could not be reached.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);
      await advanceToEnd(tester);

      await tester.tap(find.text('Use my location'));
      await tester.pump(const Duration(milliseconds: 120));

      // Still waiting, and the way past is still reachable. That is the half
      // of the fix a timeout alone would not give: five seconds of spinner is
      // survivable, five seconds with nothing to press is not.
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Skip this'))
            .onPressed,
        isNotNull,
        reason: 'the only way past was disabled while the platform hung',
      );

      // And it gives up on its own rather than waiting forever.
      await settleAfterAsking(tester);
      expect(find.text('Turn on job alerts'), findsOneWidget);
    });

    testWidgets('declining mid request does not reopen the walkthrough', (
      tester,
    ) async {
      // The permission call outlives the tap that started it, so its
      // completion lands after the rider has already declined and moved on.
      // Without a guard it advanced the page again, which on the last step
      // meant finishing an onboarding that was already finished.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);
      await advanceToEnd(tester);

      await tester.tap(find.text('Use my location'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('Skip this'));
      await settle(tester);

      // The label being present is itself the assertion: a primary button
      // showing a spinner renders no label at all and refuses presses, so a
      // rider carrying the abandoned request forward arrived at a step whose
      // only control was already dead.
      expect(find.text('Turn on job alerts'), findsOneWidget);
      expect(
        tester
            .widget<SpdPrimaryButton>(find.byType(SpdPrimaryButton))
            .isLoading,
        isFalse,
        reason: 'the abandoned request carried its spinner onto this step',
      );

      // Now decline the last step while its own request is in flight.
      await tester.tap(find.text('Turn on job alerts'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('Not now'));
      await settleAfterAsking(tester);

      expect(c.read(onboardingCompleteProvider), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skip completes it from the first step', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      await tester.tap(find.text('Skip'));
      await settle(tester);
      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('back returns to the previous step', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      // Nothing to go back to on the first step, so nothing is offered.
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNull,
      );

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.textContaining('Turn by turn'), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await settle(tester);
      expect(find.textContaining('Work comes'), findsOneWidget);
    });

    testWidgets('a step can be reached from the progress rail', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      await tester.tap(find.bySemanticsLabel('Step 3 of 5'));
      await settle(tester);
      expect(find.textContaining('See what the'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Step 1 of 5'));
      await settle(tester);
      expect(find.textContaining('Work comes'), findsOneWidget);
    });

    testWidgets('every step is illustrated', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      final seen = <SpdOnboardingScene>[];
      for (var step = 0; step < 5; step++) {
        final art = tester.widgetList<SpdOnboardingArt>(
          find.byType(SpdOnboardingArt),
        );
        expect(art, isNotEmpty, reason: 'step $step has no artwork');
        seen.add(
          art
              .firstWhere(
                (widget) => widget.offset.abs() < 0.01,
                orElse: () => art.first,
              )
              .scene,
        );
        if (find.text('Continue').evaluate().isEmpty) break;
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }

      // The three explaining steps each get their own scene. The location step
      // shares the radar with the customer app, which is correct: it is the
      // same request about the same thing.
      expect(seen.take(3).toSet().length, 3, reason: 'a scene was reused');
      expect(seen[3], SpdOnboardingScene.location);
    });

    testWidgets('fits a small screen at a large text scale', (tester) async {
      // The worst case this app allows: the narrowest phone it supports, short,
      // at the 1.3 text scale it clamps to. A walkthrough that cuts off its own
      // explanation is worse than one that scrolls. Overflow is reported as a
      // framework error, so any of it fails this test.
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final c = await container();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: const MaterialApp(home: OnboardingPage()),
          ),
        ),
      );
      await settle(tester);

      // That the scale genuinely reached the page, so the rest of this test is
      // asserting something.
      expect(
        MediaQuery.textScalerOf(
          tester.element(find.byType(OnboardingPage)),
        ).scale(10),
        closeTo(13, 0.01),
      );
      expect(tester.takeException(), isNull);

      await advanceToEnd(tester);
      expect(find.text('Use my location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders with animations disabled', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: MaterialApp(home: OnboardingPage()),
          ),
        ),
      );
      await settle(tester);
      expect(find.textContaining('Work comes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
