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
  SpdNavSlot(
    icon: SpdNavIcons.alerts,
    label: 'Alerts',
    badgeCount: unread,
  ),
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
        tester
            .getSemantics(find.text('Alerts'))
            .label
            .contains('3 unread'),
        isTrue,
      );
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
}
