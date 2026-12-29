import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_userapp/app/router.dart';
import 'package:starpoint_discard_userapp/core/core.dart';
import 'package:starpoint_discard_userapp/features/onboarding/data/onboarding_store.dart';
import 'package:starpoint_discard_userapp/features/onboarding/presentation/onboarding_page.dart';

/// First run onboarding, and the gate that decides when it is shown.
///
/// The gate is the only place in the app that decides what a signed out person
/// may see, so it is tested exhaustively as a pure function rather than through
/// a widget tree.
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
      // on the same handset.
      await c.read(localCacheProvider).clear();

      expect(c.read(onboardingStoreProvider).isComplete, isTrue);
    });

    test('the controller flips state as well as persisting', () async {
      final c = await container();
      addTearDown(c.dispose);

      expect(c.read(onboardingCompleteProvider), isFalse);
      await c.read(onboardingCompleteProvider.notifier).complete();
      expect(c.read(onboardingCompleteProvider), isTrue);
    });
  });

  group('spdRouteGuard', () {
    const loading = AsyncValue<SpdUser?>.loading();
    const signedOut = AsyncValue<SpdUser?>.data(null);
    final signedIn = AsyncValue<SpdUser?>.data(
      const SpdUser(id: 'u1', role: UserRole.user, fullName: 'Ama'),
    );

    test('holds on the splash while the session is being restored', () {
      // Flashing sign in at someone who turns out to be signed in is worse
      // than a moment of splash.
      expect(
        spdRouteGuard(
          location: Routes.home,
          profile: loading,
          onboardingComplete: true,
        ),
        Routes.splash,
      );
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
      for (final from in [Routes.splash, Routes.signIn, Routes.home]) {
        expect(
          spdRouteGuard(
            location: from,
            profile: signedOut,
            onboardingComplete: false,
          ),
          Routes.onboarding,
          reason: 'from $from',
        );
      }
    });

    test('the walkthrough itself is not redirected away from', () {
      // Without this the gate would bounce the walkthrough back to itself for
      // ever, which is a white screen rather than a crash.
      expect(
        spdRouteGuard(
          location: Routes.onboarding,
          profile: signedOut,
          onboardingComplete: false,
        ),
        isNull,
      );
    });

    test('once complete, a signed out visitor lands on sign in', () {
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

    test('a signed in person is left alone everywhere else', () {
      expect(
        spdRouteGuard(
          location: Routes.pickups,
          profile: signedIn,
          onboardingComplete: true,
        ),
        isNull,
      );
    });

    test('a signed in person never sees the walkthrough again', () {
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

    /// The same, but long enough for the location check to give up.
    ///
    /// Geolocator's futures never complete in a widget test, which is the same
    /// shape as the wedged location service the timeout exists for, so this
    /// step only moves on once that bound is reached.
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

    testWidgets('opens on the first slide and advances', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      expect(find.textContaining('Waste, collected'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.textContaining('Watch your rider'), findsOneWidget);
    });

    testWidgets('reaches the permission step, which asks rather than tells', (
      tester,
    ) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }

      expect(find.textContaining('Where should we'), findsOneWidget);
      expect(find.text('Use my location'), findsOneWidget);
      // A refusal has to be offered as plainly as the acceptance, or the only
      // way past is the system prompt.
      expect(find.text('Not now'), findsOneWidget);
      // Skip is gone by now, so there are not two ways to dismiss the step.
      expect(find.text('Skip'), findsNothing);
    });

    testWidgets('Not now completes onboarding rather than stranding anyone', (
      tester,
    ) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }
      await tester.tap(find.text('Not now'));
      await settle(tester);

      // Declining location is a decision, not a reason to hold someone on a
      // walkthrough: the booking screen works from a dragged pin without it.
      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('a platform that never answers does not strand anyone', (
      tester,
    ) async {
      // Not a hypothetical, and not merely a test artefact. Geolocator's
      // futures never complete under test, which is the same shape as a wedged
      // location service, and that does happen on these handsets. Before the
      // timeout this step simply stopped: the primary control spun forever and
      // "Not now" was greyed out because a request was in flight, so the
      // walkthrough had no exit at all and the app could not be reached.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }
      await tester.tap(find.text('Use my location'));
      await tester.pump(const Duration(milliseconds: 120));

      // Still waiting, and the way past is still reachable. That is the half
      // of the fix a timeout alone would not give: five seconds of spinner is
      // survivable, five seconds with nothing to press is not.
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Not now'))
            .onPressed,
        isNotNull,
        reason: 'the only way past was disabled while the platform hung',
      );

      // And it gives up on its own rather than waiting forever.
      await settleAfterAsking(tester);
      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('declining mid request finishes once, not twice', (
      tester,
    ) async {
      // The location call outlives the tap that started it, so its completion
      // lands after the customer has already declined and the gate has moved
      // the app on. Without a guard it completed onboarding a second time.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }
      await tester.tap(find.text('Use my location'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('Not now'));
      await settleAfterAsking(tester);

      expect(c.read(onboardingCompleteProvider), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Skip completes it from the first slide', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      await tester.tap(find.text('Skip'));
      await settle(tester);
      expect(c.read(onboardingCompleteProvider), isTrue);
    });

    testWidgets('fits a small screen at a large text scale', (tester) async {
      // Written against a real overflow: the permission step ran 49 pixels past
      // the bottom of the default test surface, which on a short phone is the
      // explanation being cut off. Both page bodies now centre when there is
      // room and scroll when there is not.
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
      expect(tester.takeException(), isNull);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester);
      }
      expect(find.text('Use my location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the text scale in these tests actually reaches the page', (
      tester,
    ) async {
      // A MediaQuery placed above MaterialApp is not always the one a page
      // ends up reading, so the large text scale case below could have been
      // asserting nothing. This pins that it is genuinely scaled.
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

      final scaler = MediaQuery.textScalerOf(
        tester.element(find.byType(OnboardingPage)),
      );
      expect(scaler.scale(10), closeTo(13, 0.01));
    });

    testWidgets('every step is illustrated, and no two the same', (
      tester,
    ) async {
      // The walkthrough used to show one flat symbol in a circle per step.
      // These are drawn, animated scenes, and the point of asserting the set
      // is that a copy and paste of a step cannot quietly reuse its artwork.
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      final seen = <SpdOnboardingScene>[];
      for (var step = 0; ; step++) {
        final art = tester.widgetList<SpdOnboardingArt>(
          find.byType(SpdOnboardingArt),
        );
        // PageView keeps neighbours alive, so take the one on the step in view.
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

      expect(seen.length, 4);
      expect(seen.toSet().length, seen.length, reason: 'a scene was reused');
      // The last step is the one asking for something, so it is the radar.
      expect(seen.last, SpdOnboardingScene.location);
    });

    testWidgets('back returns to the previous step', (tester) async {
      // There was no way back at all: a walkthrough you can only go forward
      // through punishes anyone who swipes past the thing they wanted to read.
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
      expect(find.textContaining('Watch your rider'), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await settle(tester);
      expect(find.textContaining('Waste, collected'), findsOneWidget);
    });

    testWidgets('a step can be reached from the progress rail', (tester) async {
      final c = await container();
      addTearDown(c.dispose);
      await pump(tester, c);

      // Jump straight to the third step rather than swiping past two.
      await tester.tap(find.bySemanticsLabel('Step 3 of 4'));
      await settle(tester);
      expect(find.textContaining('Pay the way'), findsOneWidget);

      // And back again, so the rail is navigation rather than a one way jump.
      await tester.tap(find.bySemanticsLabel('Step 1 of 4'));
      await settle(tester);
      expect(find.textContaining('Waste, collected'), findsOneWidget);
    });

    testWidgets('the artwork holds a composed frame under reduce motion', (
      tester,
    ) async {
      // A looping animation has no final state to collapse to, so reduce
      // motion has to stop it rather than shorten it. Stopping it at zero
      // would show an empty scene: no route drawn, no bars grown, no card
      // arrived. Each scene names a frame where it reads as finished.
      for (final scene in SpdOnboardingScene.values) {
        expect(
          scene.restingFrame,
          inInclusiveRange(0.0, 1.0),
          reason: '$scene has no usable resting frame',
        );
        expect(
          scene.restingFrame,
          greaterThan(0),
          reason: '$scene rests on an empty frame',
        );
      }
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
      expect(find.textContaining('Waste, collected'), findsOneWidget);
    });
  });
}
