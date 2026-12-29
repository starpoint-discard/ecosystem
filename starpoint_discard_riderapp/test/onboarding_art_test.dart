import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The walkthrough artwork.
///
/// Drawn rather than bundled, and the two claims that justifies have to be
/// held: that it follows the theme, which a baked GIF cannot do, and that every
/// scene paints without throwing, which a painter can very easily fail to do
/// at some sizes and not others.
void main() {
  /// A scene on its own, ready to be captured.
  ///
  /// The MediaQuery goes inside the MaterialApp, through its builder, because
  /// one placed above is replaced by the view's own and never reaches the
  /// child. That mistake is quiet in the worst way here: reduce motion simply
  /// would not apply, and a test that meant to compare two still frames would
  /// be comparing two moving ones.
  Widget host(
    SpdOnboardingScene scene,
    ThemeData theme, {
    double offset = 0,
    bool reduced = false,
  }) => MaterialApp(
    theme: theme,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('capture'),
              child: SpdOnboardingArt(scene: scene, offset: offset),
            ),
          ),
        ),
      ),
    ),
  );

  /// Long enough for a theme change to have landed.
  ///
  /// MaterialApp animates between themes and the palette extension snaps at
  /// the midpoint rather than blending thirty-five roles, so immediately after
  /// a switch the tree is still painting the previous palette. Capturing there
  /// compares dark against dark and passes nothing.
  Future<void> afterThemeChange(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The painted pixels, so a claim about appearance is checked against the
  /// appearance rather than against the code that produced it.
  ///
  /// Inside runAsync, which is not optional. Rasterising goes out to the
  /// engine, and a widget test runs in a fake async zone where that future is
  /// never allowed to complete: without this the call simply hangs until the
  /// suite is killed.
  Future<Uint8List> pixels(WidgetTester tester) async {
    final boundary =
        tester.renderObject(find.byKey(const ValueKey('capture')))
            as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    return bytes!;
  }

  /// The painted frame, with its dimensions, for an assertion about colour.
  Future<({Uint8List bytes, int width, int height})> frame(
    WidgetTester tester,
  ) async {
    final boundary =
        tester.renderObject(find.byKey(const ValueKey('capture')))
            as RenderRepaintBoundary;
    final captured = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = (
        bytes: data!.buffer.asUint8List(),
        width: image.width,
        height: image.height,
      );
      image.dispose();
      return result;
    });
    return captured!;
  }

  group('every scene', () {
    for (final scene in SpdOnboardingScene.values) {
      testWidgets('$scene paints in both themes without throwing', (
        tester,
      ) async {
        for (final theme in [SpdTheme.dark, SpdTheme.light]) {
          await tester.pumpWidget(host(scene, theme));
          // Several frames rather than one: the scenes are animations, and a
          // painter that divides by a zero length path or reads past the end
          // of one fails at a particular point in the loop rather than at
          // rest. This walks most of a loop.
          for (var frame = 0; frame < 12; frame++) {
            await tester.pump(const Duration(milliseconds: 600));
            expect(
              tester.takeException(),
              isNull,
              reason: '$scene threw mid loop under $theme',
            );
          }
        }
      });

      testWidgets('$scene survives being swiped past', (tester) async {
        // The offset runs either side of zero as a page moves, and the layers
        // are positioned from it, so a scene has to cope with being off centre
        // in both directions as well as centred.
        for (final offset in [-1.0, -0.5, 0.0, 0.5, 1.0]) {
          await tester.pumpWidget(host(scene, SpdTheme.dark, offset: offset));
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            tester.takeException(),
            isNull,
            reason: '$scene threw at offset $offset',
          );
        }
      });
    }
  });

  group('it follows the theme', () {
    testWidgets('the same scene paints differently in light and dark', (
      tester,
    ) async {
      // The reason the artwork is drawn instead of bundled. An animated GIF
      // carries its own baked background, so on a light phone it is a dark
      // rectangle in the middle of a light screen, and the apps now follow the
      // system. This is the assertion that the alternative actually delivers
      // what it was chosen for, checked against the pixels.
      //
      // Reduce motion is on, so both captures are of the same resting frame
      // and the only difference between them can be the palette.
      await tester.pumpWidget(
        host(SpdOnboardingScene.tracking, SpdTheme.dark, reduced: true),
      );
      await afterThemeChange(tester);
      final dark = await pixels(tester);

      await tester.pumpWidget(
        host(SpdOnboardingScene.tracking, SpdTheme.light, reduced: true),
      );
      await afterThemeChange(tester);
      final light = await pixels(tester);

      expect(dark.length, light.length);
      expect(
        dark,
        isNot(light),
        reason: 'the artwork painted identically in both themes',
      );

      // And not merely different in a corner: a real repalette moves most of
      // the frame. Counting the bytes that changed guards against a difference
      // that is only one accent somewhere.
      var changed = 0;
      for (var i = 0; i < dark.length; i++) {
        if (dark[i] != light[i]) changed++;
      }
      expect(
        changed / dark.length,
        greaterThan(0.5),
        reason:
            'only ${(changed / dark.length * 100).toStringAsFixed(1)}% of '
            'the frame changed, so most of it is painted from fixed colours',
      );
    });

    testWidgets('the map scene uses the map roles, not the card greys', (
      tester,
    ) async {
      // The tracking scene draws a basemap, and a map tinted from interface
      // surfaces comes out as one flat sheet that says nothing about the city.
      // Water has to look like water, so the scene has to be painting with
      // the authored map tokens.
      await tester.pumpWidget(
        host(SpdOnboardingScene.tracking, SpdTheme.dark, reduced: true),
      );
      await afterThemeChange(tester);

      final (bytes: bytes, width: width, height: height) = await frame(tester);

      // Every distinct colour in the frame, so the assertion is about what was
      // actually painted rather than about which call painted it.
      final seen = <int>{};
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          seen.add((bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2]);
        }
      }

      int rgb(Color c) => c.toARGB32() & 0xFFFFFF;
      // Antialiasing and the glows blend everything slightly, so an exact hit
      // is not guaranteed for a thin stroke. Water and greenspace are large
      // flat areas, which are.
      for (final role in [
        SpdPalette.dark.mapWater,
        SpdPalette.dark.mapGreenspace,
      ]) {
        expect(
          seen,
          contains(rgb(role)),
          reason: 'the basemap is not painted with its own tokens',
        );
      }
    });
  });

  group('reduce motion', () {
    testWidgets('holds a frame rather than running the loop', (tester) async {
      // A looping animation has no final state to collapse to, so reduce
      // motion has to stop it rather than shorten it. Stopping it is only half
      // the job: stopped at zero, most of these scenes have not started, so
      // the frame would be an empty one.
      await tester.pumpWidget(
        host(SpdOnboardingScene.earnings, SpdTheme.dark, reduced: true),
      );
      await afterThemeChange(tester);
      final first = await pixels(tester);

      // Time passing changes nothing, which is what stopped means.
      await tester.pump(const Duration(seconds: 4));
      final later = await pixels(tester);
      expect(later, first, reason: 'the artwork animated under reduce motion');
    });

    testWidgets('and that frame is not an empty one', (tester) async {
      // The earnings scene grows its bars over the first half of the loop, so
      // at zero the panel is blank. Comparing the resting frame against a
      // deliberately zeroed one is what catches a scene that rests too early.
      for (final scene in SpdOnboardingScene.values) {
        expect(scene.restingFrame, greaterThan(0));
        expect(scene.restingFrame, lessThanOrEqualTo(1));
      }

      await tester.pumpWidget(
        host(SpdOnboardingScene.earnings, SpdTheme.dark, reduced: true),
      );
      await afterThemeChange(tester);
      final resting = await pixels(tester);

      // The same scene at the very start of its loop, which is the frame the
      // obvious implementation would have held.
      await tester.pumpWidget(host(SpdOnboardingScene.earnings, SpdTheme.dark));
      await tester.pump();
      final beginning = await pixels(tester);

      expect(
        resting,
        isNot(beginning),
        reason: 'reduce motion rests on the frame before anything has drawn',
      );
    });
  });
}
