import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Light and dark, and following the phone.
///
/// The app shipped pinned to `ThemeMode.dark` with a complete, contrast checked
/// light palette sitting unused behind it, because the condition for turning it
/// on was that no screen read the static [SpdColors] any more. That condition is
/// now met, so these tests hold the line on the things that would quietly undo
/// it: a screen reaching past the palette, a status bar that keeps its old
/// colours, and a stored preference that does not survive a restart.
void main() {
  Future<SharedPreferences> prefs([Map<String, Object> initial = const {}]) {
    SharedPreferences.setMockInitialValues(initial);
    return SharedPreferences.getInstance();
  }

  group('SpdThemeStore', () {
    test('defaults to following the system', () async {
      expect(SpdThemeStore(await prefs()).mode, ThemeMode.system);
    });

    test('round trips an explicit choice', () async {
      final store = SpdThemeStore(await prefs());
      for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.system]) {
        await store.write(mode);
        expect(store.mode, mode, reason: '$mode did not survive a write');
      }
    });

    test('an unreadable stored value means system, not a crash', () async {
      // The set of modes can change across an app update. Throwing on a value
      // this version does not know would be a crash on launch that no amount
      // of reinstalling explains, because the bad value is in the preferences.
      final store = SpdThemeStore(await prefs({'spd.theme.mode': 'sepia'}));
      expect(store.mode, ThemeMode.system);
    });

    test('choosing system clears the key rather than storing a word', () async {
      final preferences = await prefs();
      final store = SpdThemeStore(preferences);
      await store.write(ThemeMode.dark);
      expect(preferences.getString('spd.theme.mode'), 'dark');
      await store.write(ThemeMode.system);
      // So that a later change of default reaches everybody who never
      // expressed a preference.
      expect(preferences.getString('spd.theme.mode'), isNull);
    });

    test(
      'survives a restart, which is the whole point of storing it',
      () async {
        final preferences = await prefs();
        await SpdThemeStore(preferences).write(ThemeMode.light);
        // A second store over the same preferences stands in for a cold start.
        expect(SpdThemeStore(preferences).mode, ThemeMode.light);
      },
    );
  });

  group('SpdThemeController', () {
    ProviderContainer containerWith(SharedPreferences preferences) {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test(
      'is seeded from the store, with no frame of the default first',
      () async {
        // Read synchronously at construction. Resolving it asynchronously would
        // paint one frame of the wrong theme and then flip, which is the flash
        // every theme implementation has to avoid.
        final container = containerWith(
          await prefs({'spd.theme.mode': 'light'}),
        );
        expect(container.read(spdThemeModeProvider), ThemeMode.light);
      },
    );

    test('set changes the state and persists it', () async {
      final preferences = await prefs();
      final container = containerWith(preferences);
      await container.read(spdThemeModeProvider.notifier).set(ThemeMode.dark);

      expect(container.read(spdThemeModeProvider), ThemeMode.dark);
      expect(preferences.getString('spd.theme.mode'), 'dark');
    });

    test('cycle visits all three and comes back', () async {
      final container = containerWith(await prefs());
      final notifier = container.read(spdThemeModeProvider.notifier);
      final seen = <ThemeMode>[container.read(spdThemeModeProvider)];
      for (var i = 0; i < 3; i++) {
        await notifier.cycle();
        seen.add(container.read(spdThemeModeProvider));
      }
      expect(seen, [
        ThemeMode.system,
        ThemeMode.light,
        ThemeMode.dark,
        ThemeMode.system,
      ]);
    });
  });

  group('system bars', () {
    test('icons contrast with the bar they sit on', () {
      // This is the failure that hides the clock and the battery. The style was
      // set once at startup from the dark palette, so a light theme got white
      // icons on a near white bar and the status bar read as empty.
      final dark = SpdTheme.overlayStyle(Brightness.dark);
      expect(dark.statusBarIconBrightness, Brightness.light);
      expect(dark.systemNavigationBarIconBrightness, Brightness.light);
      expect(dark.systemNavigationBarColor, SpdPalette.dark.background);

      final light = SpdTheme.overlayStyle(Brightness.light);
      expect(light.statusBarIconBrightness, Brightness.dark);
      expect(light.systemNavigationBarIconBrightness, Brightness.dark);
      expect(light.systemNavigationBarColor, SpdPalette.light.background);
    });

    test('the status bar stays transparent in both themes', () {
      // Every screen in this product is laid out to run under the status bar.
      for (final brightness in Brightness.values) {
        expect(
          SpdTheme.overlayStyle(brightness).statusBarColor,
          Colors.transparent,
        );
      }
    });

    test('the app bar theme states its overlay style rather than guessing', () {
      // The app bar background is transparent, so an app bar left to infer a
      // style infers it from nothing and comes out wrong in one theme.
      expect(
        SpdTheme.dark.appBarTheme.systemOverlayStyle?.statusBarIconBrightness,
        Brightness.light,
      );
      expect(
        SpdTheme.light.appBarTheme.systemOverlayStyle?.statusBarIconBrightness,
        Brightness.dark,
      );
    });

    testWidgets('applies on first build and again when the theme changes', (
      tester,
    ) async {
      // The navigation bar colour, which is what identifies the style as ours.
      //
      // Deliberately not the status bar icon brightness. The framework sends
      // its own SystemUiOverlayStyle.dark during this sequence, and that style
      // carries the same status bar icon brightness as our light one, so an
      // assertion on that alone passes whether this widget works or not. It
      // did: with the bug put back deliberately, the test stayed green. The
      // navigation bar colour separates the two, because ours is the palette
      // background and the framework's is pure black.
      final applied = <int?>[];
      // SystemChrome goes out over a platform channel, so the call is observed
      // at the channel rather than by reaching into the widget.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method != 'SystemChrome.setSystemUIOverlayStyle') {
            return null;
          }
          final style = call.arguments as Map<Object?, Object?>;
          applied.add(style['systemNavigationBarColor'] as int?);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      Widget app(ThemeMode mode) => MaterialApp(
        theme: SpdTheme.light,
        darkTheme: SpdTheme.dark,
        themeMode: mode,
        builder: (context, child) =>
            SpdSystemBars(child: child ?? const SizedBox.shrink()),
        home: const SizedBox.shrink(),
      );

      await tester.pumpWidget(app(ThemeMode.dark));
      await tester.pumpAndSettle();
      expect(applied, contains(SpdPalette.dark.background.toARGB32()));

      applied.clear();
      await tester.pumpWidget(app(ThemeMode.light));
      // MaterialApp animates the theme change and the palette snaps at the
      // midpoint, so the new brightness arrives part way through.
      await tester.pumpAndSettle();
      expect(
        applied,
        contains(SpdPalette.light.background.toARGB32()),
        reason: 'the system bars kept their old colours through a switch',
      );
    });
  });

  group('SpdThemeToggle', () {
    Future<void> pump(
      WidgetTester tester, {
      required SharedPreferences preferences,
      double width = 360,
      double textScale = 1,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
          child: MaterialApp(
            theme: SpdTheme.dark,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: width,
                      child: const SpdThemeToggle(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('offers all three answers, not a two position switch', (
      tester,
    ) async {
      // Following the system is not a midpoint between light and dark, it is a
      // different kind of answer, so it needs its own segment.
      await pump(tester, preferences: await prefs());
      for (final mode in ThemeMode.values) {
        expect(
          find.bySemanticsLabel('${mode.spdLabel} theme'),
          findsOneWidget,
          reason: 'no segment for $mode',
        );
      }
    });

    testWidgets('a tap switches the theme and stores it', (tester) async {
      final preferences = await prefs();
      await pump(tester, preferences: preferences);

      await tester.tap(find.bySemanticsLabel('Light theme'));
      await tester.pumpAndSettle();
      expect(preferences.getString('spd.theme.mode'), 'light');

      await tester.tap(find.bySemanticsLabel('Dark theme'));
      await tester.pumpAndSettle();
      expect(preferences.getString('spd.theme.mode'), 'dark');
    });

    testWidgets('shows the labels when there is room for them', (tester) async {
      await pump(tester, preferences: await prefs(), width: 360);
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
    });

    testWidgets('drops to glyphs alone when there is not, without clipping', (
      tester,
    ) async {
      // The worst case this app allows: the narrowest phone it supports, at the
      // 1.3 text scale it clamps to. "System" cannot fit a third of that beside
      // a glyph, so the label goes and the tooltip and semantics carry the
      // name. Any overflow here fails the test, because overflow is reported as
      // a framework error.
      await pump(
        tester,
        preferences: await prefs(),
        width: 272 - 1,
        textScale: 1.3,
      );
      expect(find.text('System'), findsNothing);
      // The control is still fully operable, which is the part that matters.
      expect(find.bySemanticsLabel('System theme'), findsOneWidget);
      expect(find.bySemanticsLabel('Light theme'), findsOneWidget);
      expect(find.bySemanticsLabel('Dark theme'), findsOneWidget);
    });

    testWidgets('does not overflow with its labels at the largest scale', (
      tester,
    ) async {
      await pump(
        tester,
        preferences: await prefs(),
        width: 360,
        textScale: 1.3,
      );
      expect(find.text('System'), findsOneWidget);
    });
  });

  group('SpdAppearanceCard', () {
    testWidgets('says which theme the system actually resolved to', (
      tester,
    ) async {
      // "System" on its own does not tell somebody why their app is dark.
      SharedPreferences.setMockInitialValues(const {});
      final preferences = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
          child: MaterialApp(
            theme: SpdTheme.light,
            darkTheme: SpdTheme.dark,
            themeMode: ThemeMode.system,
            home: const Scaffold(body: SpdAppearanceCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final isDark =
          Theme.of(tester.element(find.byType(SpdAppearanceCard))).brightness ==
          Brightness.dark;
      expect(
        find.text(
          'Following your phone, which is ${isDark ? 'dark' : 'light'} right now',
        ),
        findsOneWidget,
      );
    });

    testWidgets('states the choice plainly once one has been made', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(const {'spd.theme.mode': 'light'});
      final preferences = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
          child: MaterialApp(
            theme: SpdTheme.light,
            darkTheme: SpdTheme.dark,
            themeMode: ThemeMode.light,
            home: const Scaffold(body: SpdAppearanceCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Always light'), findsOneWidget);
    });
  });

  group('the map, which cannot follow the theme by rebuilding', () {
    test('never sends a dim preset in light, or a bright one in dark', () {
      // The preset is a light source, not a colour: it sets the sky, the
      // shadows and how far the ground is lifted. So it has to agree with the
      // palette sent beside it. Chosen by the clock alone, as it was, a
      // light-themed app at nine in the evening sent the light map colours and
      // the `night` preset together and the preset won, which is a near black
      // basemap under a white interface.
      //
      // Every hour of the day, both themes, because the bug only showed up at
      // the hours the suite does not happen to run at.
      for (var hour = 0; hour < 24; hour++) {
        final now = DateTime(2026, 6, 15, hour);
        for (final brightness in Brightness.values) {
          expect(
            spdMapLightPresets[brightness],
            contains(spdMapLightPreset(brightness, now: now)),
            reason: 'at $hour:00 the $brightness theme picked the wrong preset',
          );
        }
      }
    });

    test('the clock still gets a say within a theme', () {
      // Bounded by the theme is not the same as ignoring the time: dawn and
      // dusk are the cheapest way to make the map belong to the moment.
      String at(int hour, Brightness brightness) =>
          spdMapLightPreset(brightness, now: DateTime(2026, 6, 15, hour));

      expect(at(7, Brightness.light), 'dawn');
      expect(at(12, Brightness.light), 'day');
      // Evening in the light theme is still bright, because the interface is.
      expect(at(21, Brightness.light), 'day');
      expect(at(18, Brightness.dark), 'dusk');
      expect(at(3, Brightness.dark), 'night');
      // Midday in the dark theme stays dark, for the same reason inverted.
      expect(at(12, Brightness.dark), 'night');
    });

    test('the two sets do not overlap', () {
      // An overlap would make the assertion above pass for the wrong reason.
      final light = spdMapLightPresets[Brightness.light]!;
      final dark = spdMapLightPresets[Brightness.dark]!;
      expect(light.intersection(dark), isEmpty);
      expect(light, isNotEmpty);
      expect(dark, isNotEmpty);
    });
  });

  group('the invariant that makes light mode safe', () {
    test('no screen reads the static dark colours directly', () {
      // SpdColors is permanently the dark roles. A screen that reads it is
      // hardcoded dark, so under the light theme it paints near white text onto
      // a near white scaffold. This is exactly the condition that kept the app
      // pinned to dark, and it is the one a future change is most likely to
      // break without noticing, because it looks right in the default theme.
      const allowed = {'design/theme.dart', 'design/tokens.g.dart'};
      final offenders = <String>[];

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final relative = entity.path
            .replaceAll(r'\', '/')
            .replaceFirst('lib/', '');
        if (allowed.any(relative.endsWith)) continue;
        if (entity.readAsStringSync().contains('SpdColors.')) {
          offenders.add(relative);
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'these read the dark palette directly, so they cannot follow the '
            'theme. Use context.spd instead.',
      );
    });

    test('every semantic role differs between the themes where it should', () {
      // A light palette that merely copied dark would pass a "light theme
      // exists" check and still render white on white.
      expect(SpdPalette.light.background, isNot(SpdPalette.dark.background));
      expect(SpdPalette.light.surface, isNot(SpdPalette.dark.surface));
      expect(
        SpdPalette.light.surfaceSunken,
        isNot(SpdPalette.dark.surfaceSunken),
      );
      expect(SpdPalette.light.textPrimary, isNot(SpdPalette.dark.textPrimary));
      expect(SpdPalette.light.border, isNot(SpdPalette.dark.border));
      // The map is included, because it is the one surface whose colours are
      // sent to a native renderer rather than read during build.
      expect(SpdPalette.light.mapLand, isNot(SpdPalette.dark.mapLand));
      expect(SpdPalette.light.mapWater, isNot(SpdPalette.dark.mapWater));
    });
  });
}
