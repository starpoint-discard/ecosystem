import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Covers the authored design system: that both themes are real, that a widget
/// can reach the active palette, and that the glass and motion primitives behave
/// under reduce motion.
void main() {
  group('palette', () {
    test('both themes define every role, and they are genuinely different', () {
      // The generated SpdPalette makes a missing role a compile error, so what is
      // worth asserting here is that light is not simply a copy of dark. Before
      // this was authored, SpdTheme.light was built from the dark tokens, so a
      // light theme existed on paper and rendered white-on-white.
      expect(SpdPalette.light.background, isNot(SpdPalette.dark.background));
      expect(SpdPalette.light.textPrimary, isNot(SpdPalette.dark.textPrimary));
      expect(SpdPalette.light.surface, isNot(SpdPalette.dark.surface));
      expect(SpdPalette.light.primary, isNot(SpdPalette.dark.primary));
    });

    test('dark text is light, and light text is dark', () {
      // Guards against the two palettes being swapped wholesale, which would
      // still pass every "they differ" assertion above.
      double luminance(Color c) => c.computeLuminance();
      expect(luminance(SpdPalette.dark.textPrimary), greaterThan(0.5));
      expect(luminance(SpdPalette.dark.background), lessThan(0.1));
      expect(luminance(SpdPalette.light.textPrimary), lessThan(0.1));
      expect(luminance(SpdPalette.light.background), greaterThan(0.5));
    });

    test('each theme builds from its own roles', () {
      expect(SpdTheme.dark.scaffoldBackgroundColor, SpdPalette.dark.background);
      expect(
        SpdTheme.light.scaffoldBackgroundColor,
        SpdPalette.light.background,
      );
      expect(SpdTheme.dark.colorScheme.primary, SpdPalette.dark.primary);
      expect(SpdTheme.light.colorScheme.primary, SpdPalette.light.primary);
    });
  });

  group('context.spd', () {
    Future<SpdPalette> paletteUnder(
      WidgetTester tester,
      ThemeData theme,
    ) async {
      late SpdPalette seen;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) {
              seen = context.spd;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      // MaterialApp animates a theme change, and the palette extension snaps at
      // the midpoint rather than blending 35 roles, so the new palette is only
      // in place once that transition has finished.
      await tester.pumpAndSettle();
      return seen;
    }

    testWidgets('resolves the palette of the active theme', (tester) async {
      expect(await paletteUnder(tester, SpdTheme.dark), SpdPalette.dark);
      expect(await paletteUnder(tester, SpdTheme.light), SpdPalette.light);
    });

    testWidgets('falls back on brightness when the extension is absent', (
      tester,
    ) async {
      // A screen rendered under a bare ThemeData, which happens in tests and in
      // any widget preview, must still get a sensible palette rather than throw.
      final palette = await paletteUnder(
        tester,
        ThemeData(brightness: Brightness.light),
      );
      expect(palette, SpdPalette.light);
    });
  });

  group('SpdGlassPanel', () {
    testWidgets('blurs when enabled and falls back to an opaque fill', (
      tester,
    ) async {
      Future<void> pump({required bool enabled}) => tester.pumpWidget(
        MaterialApp(
          theme: SpdTheme.dark,
          home: SpdGlassPanel(
            enabled: enabled,
            child: const Text('over the map'),
          ),
        ),
      );

      await pump(enabled: true);
      expect(find.text('over the map'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      // The blur must be clipped, or it bleeds past the rounded corners.
      expect(find.byType(ClipRRect), findsOneWidget);

      await pump(enabled: false);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('over the map'), findsOneWidget);
    });
  });

  group('motion', () {
    testWidgets('SpdScaleTap reports taps and settles back after one', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: SpdTheme.dark,
          home: SpdScaleTap(
            onTap: () => taps++,
            child: const SizedBox(width: 100, height: 48),
          ),
        ),
      );

      await tester.tap(find.byType(SpdScaleTap));
      await tester.pumpAndSettle();
      expect(taps, 1);
      final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
      expect(scale.scale, 1);
    });

    testWidgets('SpdPulse renders a static child under reduce motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SpdPulse(child: Text('live')),
          ),
        ),
      );
      // A looping animation has no final state to collapse to, so reduce motion
      // has to stop it rather than shorten it. If it kept ticking, this pump
      // would never settle.
      await tester.pumpAndSettle();
      expect(find.text('live'), findsOneWidget);
      expect(find.byType(AnimatedBuilder), findsNothing);
    });

    test('stagger is capped so a long list does not crawl', () {
      expect(SpdMotion.stagger(0), Duration.zero);
      expect(SpdMotion.stagger(3), const Duration(milliseconds: 120));
      expect(SpdMotion.stagger(50), SpdMotion.stagger(8));
    });
  });
}
