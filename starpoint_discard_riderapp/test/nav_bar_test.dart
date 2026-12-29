import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The bottom navigation bar.
///
/// The part worth testing is the index mapping. The user app's bar has five
/// slots over four destinations, because the centre Book button is an action
/// that opens a flow rather than a tab you return to. Every slot after the
/// action is therefore offset by one, and getting that wrong does not crash: it
/// quietly selects the neighbouring tab, which is the kind of bug that ships.
///
/// So the mapping is derived from the slot list rather than hardcoded, and
/// these tests pin both directions of it.
List<SpdNavSlot> _userSlots({int unread = 0}) => [
  const SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
  const SpdNavSlot(icon: SpdNavIcons.pickups, label: 'Pickups'),
  const SpdNavSlot.action(icon: SpdNavIcons.book, label: 'Book a pickup'),
  SpdNavSlot(icon: SpdNavIcons.alerts, label: 'Alerts', badgeCount: unread),
  const SpdNavSlot(icon: SpdNavIcons.profile, label: 'Profile'),
];

List<SpdNavSlot> _riderSlots() => const [
  SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
  SpdNavSlot(icon: SpdNavIcons.jobs, label: 'Jobs'),
  SpdNavSlot(icon: SpdNavIcons.earnings, label: 'Earnings'),
  SpdNavSlot(icon: SpdNavIcons.profile, label: 'Profile'),
];

Future<SpdNavBar> _pump(
  WidgetTester tester, {
  required List<SpdNavSlot> slots,
  int currentIndex = 0,
  ValueChanged<int>? onSelected,
  VoidCallback? onAction,
  bool disableAnimations = false,
}) async {
  final bar = SpdNavBar(
    slots: slots,
    currentIndex: currentIndex,
    onSelected: onSelected ?? (_) {},
    onAction: onAction,
  );

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: MaterialApp(
        theme: SpdTheme.dark,
        home: Scaffold(bottomNavigationBar: bar),
      ),
    ),
  );
  await tester.pump();
  return bar;
}

/// Rebuilds the bar at a new index so the selection animates.
///
/// A second `pumpWidget` with the same widget type keeps the element and its
/// state, which is what lets the tween run instead of the bar being rebuilt
/// already selected.
Future<void> _select(
  WidgetTester tester,
  List<SpdNavSlot> slots,
  int index,
) async {
  await tester.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(),
      child: MaterialApp(
        theme: SpdTheme.dark,
        home: Scaffold(
          bottomNavigationBar: SpdNavBar(
            slots: slots,
            currentIndex: index,
            onSelected: (_) {},
          ),
        ),
      ),
    ),
  );
}

/// How filled a slot's glyph currently is, from the variable font axis.
double _fill(WidgetTester tester, IconData icon) =>
    tester.widget<Icon>(find.byIcon(icon)).fill ?? 0;

void main() {
  group('index mapping over an action slot', () {
    testWidgets('slot to destination skips the action', (tester) async {
      final bar = await _pump(tester, slots: _userSlots());

      // Home and Pickups are unshifted; Alerts and Profile sit after the
      // action and so are one slot further right than their index.
      expect(bar.destinationIndexOf(0), 0);
      expect(bar.destinationIndexOf(1), 1);
      expect(bar.destinationIndexOf(2), isNull, reason: 'slot 2 is the action');
      expect(bar.destinationIndexOf(3), 2);
      expect(bar.destinationIndexOf(4), 3);
    });

    testWidgets('destination to slot is the exact inverse', (tester) async {
      final bar = await _pump(tester, slots: _userSlots());

      for (var destination = 0; destination < 4; destination++) {
        final slot = bar.slotIndexOf(destination);
        expect(
          bar.destinationIndexOf(slot),
          destination,
          reason: 'round trip must land back on the same destination',
        );
      }
      expect(bar.slotIndexOf(2), 3, reason: 'Alerts is drawn at slot 3');
    });

    testWidgets('a bar with no action maps one to one', (tester) async {
      final bar = await _pump(tester, slots: _riderSlots());

      for (var i = 0; i < 4; i++) {
        expect(bar.destinationIndexOf(i), i);
        expect(bar.slotIndexOf(i), i);
      }
    });
  });

  group('selection', () {
    testWidgets('tapping a slot after the action reports the right tab', (
      tester,
    ) async {
      // The regression this mapping exists to prevent: tapping Profile, the
      // last slot, must select destination 3 and not slot 4.
      int? selected;
      await _pump(
        tester,
        slots: _userSlots(),
        onSelected: (index) => selected = index,
      );

      await tester.tap(find.text('Profile'));
      await tester.pump();

      expect(selected, 3);
    });

    testWidgets('tapping Alerts selects the destination, not the slot', (
      tester,
    ) async {
      int? selected;
      await _pump(
        tester,
        slots: _userSlots(),
        onSelected: (index) => selected = index,
      );

      await tester.tap(find.text('Alerts'));
      await tester.pump();

      expect(selected, 2, reason: 'Alerts is destination 2 at slot 3');
    });

    testWidgets('the action never reports a destination', (tester) async {
      var selectedCalls = 0;
      var actionCalls = 0;
      await _pump(
        tester,
        slots: _userSlots(),
        onSelected: (_) => selectedCalls++,
        onAction: () => actionCalls++,
      );

      await tester.tap(find.byIcon(SpdNavIcons.book));
      await tester.pump();

      // Booking opens a flow. Treating it as a tab would both switch away from
      // the current one and leave the bar highlighting nothing.
      expect(actionCalls, 1);
      expect(selectedCalls, 0);
    });
  });

  group('badge', () {
    testWidgets('shows the unread count', (tester) async {
      await _pump(tester, slots: _userSlots(unread: 7));

      expect(find.text('7'), findsOneWidget);
    });

    testWidgets('is absent at zero rather than showing a nought', (
      tester,
    ) async {
      await _pump(tester, slots: _userSlots());

      expect(find.text('0'), findsNothing);
    });

    testWidgets('caps at 99 so it cannot cover the icon beside it', (
      tester,
    ) async {
      await _pump(tester, slots: _userSlots(unread: 250));

      expect(find.text('99+'), findsOneWidget);
      expect(find.text('250'), findsNothing);
    });

    testWidgets('announces the count to a screen reader', (tester) async {
      await _pump(tester, slots: _userSlots(unread: 3));

      // A red dot means nothing without sight, so the count belongs in the
      // semantic label rather than only in the painted badge.
      expect(
        tester.getSemantics(find.text('Alerts')).label.contains('3 unread'),
        isTrue,
      );
    });
  });

  group('floating glass', () {
    testWidgets('reserves its height from its own constants', (tester) async {
      // The bar floats, so the space it occupies is the pill plus the gap under
      // it plus the overhang the raised action needs. A screen computes its
      // scroll padding from the same constants, so if this drifts the last list
      // item ends up behind the bar.
      await _pump(tester, slots: _userSlots());
      final height = tester.getSize(find.byType(SpdNavBar)).height;
      expect(
        height,
        SpdNavBar.actionOverhang + SpdNavBar.barHeight + SpdNavBar.floatGap,
      );
    });

    testWidgets('a bar with no action reserves no overhang', (tester) async {
      await _pump(tester, slots: _riderSlots());
      final height = tester.getSize(find.byType(SpdNavBar)).height;
      expect(height, SpdNavBar.barHeight + SpdNavBar.floatGap);
    });

    testWidgets('is inset from both screen edges, so it floats', (
      tester,
    ) async {
      await _pump(tester, slots: _riderSlots());
      final screen = tester.getSize(find.byType(MaterialApp)).width;
      // Measured on a slot rather than the pill, which is private. The first
      // slot starts one inset in from the left edge.
      final first = tester.getTopLeft(find.text('Home'));
      expect(first.dx, greaterThanOrEqualTo(SpdNavBar.sideInset));
      final last = tester.getTopRight(find.text('Profile'));
      expect(last.dx, lessThanOrEqualTo(screen - SpdNavBar.sideInset));
    });

    testWidgets('blurs what is behind it', (tester) async {
      // The glass is the point. Without the backdrop filter this is just a
      // translucent box, and content shows through it unreadably.
      await _pump(tester, slots: _userSlots());
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('the raised action rises above the top of the pill', (
      tester,
    ) async {
      await _pump(tester, slots: _userSlots(), onAction: () {});
      final bar = tester.getRect(find.byType(SpdNavBar));
      final action = tester.getRect(find.byIcon(SpdNavIcons.book));
      // A 56dp disc overhanging by 18dp still has most of itself over the
      // pill, so what marks it as raised is sitting above the pill's own centre
      // line rather than on it.
      final pillCentre =
          bar.top + SpdNavBar.actionOverhang + SpdNavBar.barHeight / 2;
      expect(
        action.center.dy,
        lessThan(pillCentre),
        reason:
            'the action should break the line of the bar, not sit inside it',
      );
      // And it genuinely crosses the pill's top edge.
      expect(action.top, lessThan(bar.top + SpdNavBar.actionOverhang));
    });

    testWidgets('the action is placed over its own slot, not assumed centre', (
      tester,
    ) async {
      // Deriving the position from the slot index is what lets the action move.
      // Hardcoding the middle would look right only for an odd slot count with
      // the action in the middle, and silently wrong for anything else.
      await _pump(
        tester,
        slots: const [
          SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
          SpdNavSlot.action(icon: SpdNavIcons.book, label: 'Book'),
          SpdNavSlot(icon: SpdNavIcons.profile, label: 'Profile'),
          SpdNavSlot(icon: SpdNavIcons.jobs, label: 'Jobs'),
        ],
        onAction: () {},
      );
      final bar = tester.getRect(find.byType(SpdNavBar));
      final inner = bar.width - SpdNavBar.sideInset * 2;
      final slotWidth = inner / 4;
      // Slot 1 of 4, so its centre is 1.5 slot widths from the pill's left.
      final expected = bar.left + SpdNavBar.sideInset + slotWidth * 1.5;
      final action = tester.getRect(find.byIcon(SpdNavIcons.book));
      expect(action.center.dx, closeTo(expected, 1));
    });
  });

  group('motion', () {
    testWidgets('settles on the first frame when animations are disabled', (
      tester,
    ) async {
      await _pump(
        tester,
        slots: _userSlots(),
        currentIndex: 3,
        disableAnimations: true,
      );

      // No pumping the animation forward. With reduce motion on, the bar has
      // to arrive already selected rather than animating into place.
      expect(find.text('Profile'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders every slot without overflowing a narrow screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await _pump(tester, slots: _userSlots(unread: 99));

      // Five slots on a 320dp screen is the tightest this bar ever gets.
      expect(tester.takeException(), isNull);
      for (final label in ['Home', 'Pickups', 'Alerts', 'Profile']) {
        expect(find.text(label), findsOneWidget);
      }
    });
  });

  group('the selection glide', () {
    // The bar used to animate the pill with AnimatedPositioned on one curve
    // while each slot ran its own separate tween on another, so the pill and
    // the colours disagreed about where they were halfway through and the
    // whole bar read as loose. One animated value now drives all of it.
    testWidgets('hands over continuously between neighbours', (tester) async {
      final slots = _riderSlots();
      await _pump(tester, slots: slots, currentIndex: 0);

      expect(_fill(tester, SpdNavIcons.home), 1);
      expect(_fill(tester, SpdNavIcons.jobs), 0);

      await _select(tester, slots, 1);
      await tester.pump();
      await tester.pump(SpdMotion.navGlide ~/ 2);

      final leaving = _fill(tester, SpdNavIcons.home);
      final arriving = _fill(tester, SpdNavIcons.jobs);

      // Mid flight both are partly filled. If either had snapped, one of these
      // would already be at its end value.
      expect(leaving, greaterThan(0));
      expect(leaving, lessThan(1));
      expect(arriving, greaterThan(0));
      expect(arriving, lessThan(1));
      // They are read off one number, so what one gives up the other takes.
      expect(leaving + arriving, closeTo(1, 0.001));
    });

    testWidgets('lights each slot the pill passes over', (tester) async {
      // Travelling from Home to Earnings means physically crossing Jobs. The
      // tab under the pill is the lit one, which is what makes the movement
      // read as one object sliding rather than a colour teleporting.
      //
      // Sampled across the whole glide rather than at one instant, because the
      // curve leaves quickly and the crossing is over early.
      final slots = _riderSlots();
      await _pump(tester, slots: slots, currentIndex: 0);

      await _select(tester, slots, 2);
      await tester.pump();

      var brightestMiddle = 0.0;
      for (var i = 0; i < 16; i++) {
        await tester.pump(SpdMotion.navGlide ~/ 16);
        final middle = _fill(tester, SpdNavIcons.jobs);
        if (middle > brightestMiddle) brightestMiddle = middle;
      }

      expect(
        brightestMiddle,
        greaterThan(0.5),
        reason: 'the pill jumped the middle tab instead of crossing it',
      );
      await tester.pumpAndSettle();
      expect(_fill(tester, SpdNavIcons.jobs), 0);
    });

    testWidgets('arrives fully selected', (tester) async {
      final slots = _riderSlots();
      await _pump(tester, slots: slots, currentIndex: 0);

      await _select(tester, slots, 2);
      await tester.pumpAndSettle();

      expect(_fill(tester, SpdNavIcons.earnings), 1);
      expect(_fill(tester, SpdNavIcons.home), 0);
    });

    testWidgets('does not relayout the row while the pill travels', (
      tester,
    ) async {
      // The pill moves by transform now. If it went back to moving by `left`
      // the row above the blur would relayout on every frame, which is what
      // made the bar stutter on a real phone.
      final slots = _riderSlots();
      await _pump(tester, slots: slots, currentIndex: 0);

      final before = [
        for (final icon in const [
          SpdNavIcons.home,
          SpdNavIcons.jobs,
          SpdNavIcons.earnings,
          SpdNavIcons.profile,
        ])
          tester.getCenter(find.byIcon(icon)).dx,
      ];

      await _select(tester, slots, 3);
      await tester.pump();
      await tester.pump(SpdMotion.navGlide ~/ 3);

      final during = [
        for (final icon in const [
          SpdNavIcons.home,
          SpdNavIcons.jobs,
          SpdNavIcons.earnings,
          SpdNavIcons.profile,
        ])
          tester.getCenter(find.byIcon(icon)).dx,
      ];

      for (var i = 0; i < before.length; i++) {
        expect(during[i], closeTo(before[i], 0.01), reason: 'slot $i moved');
      }
    });

    testWidgets('reduce motion still lands fully selected at once', (
      tester,
    ) async {
      final slots = _riderSlots();
      await _pump(
        tester,
        slots: slots,
        currentIndex: 1,
        disableAnimations: true,
      );

      expect(_fill(tester, SpdNavIcons.jobs), 1);
      expect(tester.takeException(), isNull);
    });
  });
}
