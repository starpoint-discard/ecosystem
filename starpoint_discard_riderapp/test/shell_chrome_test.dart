import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The home screen chrome, and the removal of the photographs behind it.
///
/// Two separate regressions are pinned here. The first is layout: a four up
/// row of tiles and a header holding a name beside a status are both shapes
/// this codebase has shipped broken before, and both fail at the same place,
/// which is a 320dp screen at the 1.3 text scale the app clamps to. The second
/// is the photography: the auth hero was a bundled image, and a later change
/// that quietly reinstates it would otherwise go unnoticed.
///
/// The text scale is set on the platform dispatcher rather than with a
/// MediaQuery above MaterialApp, because MaterialApp builds its own MediaQuery
/// from the view and would discard the override.
const Size _narrow = Size(320, 640);
const Size _wide = Size(480, 800);

/// Longer than anything in either app, so the rule is tested rather than the
/// current copy.
const String _longLabel = 'Book a bulky collection';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size screen = _narrow,
    double textScale = 1.3,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: SpdTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(SpdSpacing.s16),
              child: child,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  List<SpdQuickTile> tiles({VoidCallback? onTap}) => [
    SpdQuickTile(icon: Symbols.add, label: _longLabel, onTap: onTap ?? () {}),
    SpdQuickTile(
      icon: Symbols.local_shipping,
      label: 'Track pickup',
      onTap: onTap ?? () {},
    ),
    SpdQuickTile(
      icon: Symbols.payments,
      label: 'Billing and plan',
      onTap: onTap ?? () {},
    ),
    SpdQuickTile(
      icon: Symbols.support_agent,
      label: 'Support',
      onTap: onTap ?? () {},
      badgeCount: 3,
    ),
  ];

  group('SpdQuickTileRow', () {
    testWidgets('does not overflow on a narrow screen at a large text scale', (
      tester,
    ) async {
      await pump(tester, SpdQuickTileRow(tiles: tiles()));

      // An overflow is reported as a framework error, so this is what catches
      // a row that paints a clipped label instead of wrapping.
      expect(tester.takeException(), isNull);
      expect(find.text(_longLabel), findsOneWidget);
    });

    testWidgets('drops to two columns when four would be too narrow', (
      tester,
    ) async {
      await pump(tester, SpdQuickTileRow(tiles: tiles()));

      final tops = tester
          .widgetList<SpdQuickTile>(find.byType(SpdQuickTile))
          .map((tile) => tester.getTopLeft(find.byWidget(tile)).dy)
          .toSet();
      expect(tops.length, 2, reason: 'expected two rows of two');
    });

    testWidgets('lays all four out across a wider screen', (tester) async {
      await pump(tester, SpdQuickTileRow(tiles: tiles()), screen: _wide);

      expect(tester.takeException(), isNull);
      final rects = tester
          .widgetList<SpdQuickTile>(find.byType(SpdQuickTile))
          .map((tile) => tester.getRect(find.byWidget(tile)))
          .toList();
      expect(rects.length, 4);
      expect(
        rects.map((rect) => rect.top).toSet().length,
        1,
        reason: 'expected a single row',
      );
      // Equal width columns, and equal height so a one line label beside a two
      // line one does not read as a shorter button.
      expect(rects.map((rect) => rect.width.round()).toSet().length, 1);
      expect(rects.map((rect) => rect.height.round()).toSet().length, 1);
    });
  });

  group('SpdQuickTile', () {
    testWidgets('a null onTap does not fire', (tester) async {
      var taps = 0;
      await pump(
        tester,
        SpdQuickTileRow(
          tiles: [
            SpdQuickTile(
              icon: Symbols.add,
              label: 'Disabled',
              onTap: null,
              key: const ValueKey('disabled'),
            ),
            SpdQuickTile(
              icon: Symbols.add,
              label: 'Enabled',
              onTap: () => taps++,
              key: const ValueKey('enabled'),
            ),
          ],
        ),
      );

      await tester.tap(find.byKey(const ValueKey('disabled')));
      await tester.pump();
      expect(taps, 0);

      // Taps the enabled peer too, so a tile that fires nothing at all cannot
      // pass this test.
      await tester.tap(find.byKey(const ValueKey('enabled')));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('a disabled tile is dimmed rather than hidden', (tester) async {
      await pump(
        tester,
        SpdQuickTileRow(
          tiles: const [
            SpdQuickTile(icon: Symbols.add, label: 'Disabled', onTap: null),
          ],
        ),
      );

      expect(find.text('Disabled'), findsOneWidget);
      final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
      expect(opacity.opacity, lessThan(1));
      expect(opacity.opacity, greaterThan(0));
    });
  });

  group('SpdHeaderBand', () {
    const longName = 'Konadu Yiadom Agyemang-Badu';
    const status = 'Plan active';

    testWidgets('a long name does not push the status off screen', (
      tester,
    ) async {
      await pump(
        tester,
        const SpdHeaderBand(
          greeting: 'Good morning',
          name: longName,
          status: status,
        ),
      );

      expect(tester.takeException(), isNull);
      final band = tester.getRect(find.byType(SpdHeaderBand));
      final line = tester.getRect(find.text(status));
      expect(line.right, lessThanOrEqualTo(band.right + 0.5));
      expect(line.left, greaterThanOrEqualTo(band.left - 0.5));
      // The name is the one that has to give way, so it must be ellipsising
      // rather than claiming its natural width.
      final name = tester.widget<Text>(find.text(longName));
      expect(name.maxLines, 1);
      expect(name.overflow, TextOverflow.ellipsis);
    });

    testWidgets('renders without a status and with an empty name', (
      tester,
    ) async {
      await pump(
        tester,
        const SpdHeaderBand(greeting: 'Good evening', name: ''),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Good evening'), findsOneWidget);
    });

    testWidgets('keeps its actions inside the band', (tester) async {
      await pump(
        tester,
        SpdHeaderBand(
          greeting: 'Good morning',
          name: longName,
          status: status,
          actions: [
            IconButton(
              onPressed: () {},
              icon: const Icon(Symbols.notifications),
            ),
            IconButton(onPressed: () {}, icon: const Icon(Symbols.person)),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      final band = tester.getRect(find.byType(SpdHeaderBand));
      for (final button in tester.widgetList<IconButton>(
        find.byType(IconButton),
      )) {
        expect(
          tester.getRect(find.byWidget(button)).right,
          lessThanOrEqualTo(band.right + 0.5),
        );
      }
    });
  });

  group('SpdInfoCard', () {
    testWidgets('wraps a long point without clipping', (tester) async {
      await pump(
        tester,
        const SpdInfoCard(
          icon: Symbols.info,
          title: 'Before your pickup',
          points: [
            'Bag anything loose, and leave the bin where the crew can reach it '
                'from the kerb without moving a vehicle.',
            'Keep rubble and garden waste separate.',
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.text('Keep rubble and garden waste separate.'),
        findsOneWidget,
      );
    });
  });

  group('SpdAuthScaffold', () {
    testWidgets('draws its hero instead of loading the auth photograph', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: SpdTheme.dark,
          home: const SpdAuthScaffold(child: Text('Welcome back')),
        ),
      );
      await tester.pumpAndSettle();

      // The photograph cost a full screen decode on every cold start to show
      // what the gradient under it was already showing. Nothing in the frame
      // may point at it again.
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        final provider = image.image;
        expect(
          provider is AssetImage && provider.assetName == SpdAssets.authHero,
          isFalse,
          reason: 'the auth hero photograph is back',
        );
      }
      expect(
        find.descendant(
          of: find.byKey(SpdAuthScaffold.heroKey),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
      expect(find.text('Welcome back'), findsOneWidget);
    });
  });
}
