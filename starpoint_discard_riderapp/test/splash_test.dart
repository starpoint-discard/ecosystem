import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/auth/presentation/splash_page.dart';

/// The splash used to decode the logo pattern photograph full bleed behind the
/// mark, on the one frame shown before the session is even restored. The
/// backdrop is drawn now, and a change that reinstates the image would look
/// close enough to pass review without these.
void main() {
  bool pointsAt(Image image, String asset) {
    final provider = image.image;
    return provider is AssetImage && provider.assetName == asset;
  }

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: SpdTheme.dark,
        // Below MaterialApp, not above it: WidgetsApp installs its own
        // MediaQuery from the view, so an override wrapped outside is lost.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: const SplashPage(),
      ),
    );
  }

  group('SplashPage', () {
    testWidgets('draws its backdrop instead of bundling one', (tester) async {
      await pump(tester);
      // The spinner never stops, so pumpAndSettle would time out here.
      await tester.pump(
        SpdMotion.deliberate + const Duration(milliseconds: 50),
      );

      expect(tester.takeException(), isNull);

      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(
        images.where((image) => pointsAt(image, SpdAssets.logoPattern)),
        isEmpty,
        reason: 'the logo pattern background is back',
      );
      expect(
        find.descendant(
          of: find.byKey(SplashPage.backdropKey),
          matching: find.byType(Image),
        ),
        findsNothing,
      );

      // The mark itself is a foreground brand asset and stays.
      expect(
        images.where((image) => pointsAt(image, SpdAssets.logo)),
        hasLength(1),
      );
      expect(find.text('Powered by'), findsOneWidget);
    });

    testWidgets('reduce motion shows the mark at its final state at once', (
      tester,
    ) async {
      await pump(tester, reduceMotion: true);

      // Anchored on the mark rather than on the first transition in the tree,
      // because the page route wraps the whole screen in transitions of its
      // own.
      final mark = find.byWidgetPredicate(
        (widget) => widget is Image && pointsAt(widget, SpdAssets.logo),
      );
      // No pump past the first frame: with animations disabled the entrance
      // must already be over rather than being played quickly.
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: mark, matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, 1);
      final scale = tester.widget<ScaleTransition>(
        find.ancestor(of: mark, matching: find.byType(ScaleTransition)).first,
      );
      expect(scale.scale.value, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
