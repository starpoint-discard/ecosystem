import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../support/data/support_repository.dart';

/// The tabbed frame every signed in screen sits inside.
///
/// The app used to be a flat stack: home was a grid of buttons and every
/// feature was pushed on top of it, so getting between two features meant going
/// back to home first. The four places a customer returns to are now always one
/// tap away, and the flows they start from are still pushed over the top.
///
/// Booking is the exception and is deliberately not a tab. It is a flow with an
/// end, not a place, so it opens over the bar from the raised centre button.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider);

    return PopScope(
      // Back from a tab returns to Home rather than leaving the app. Exiting
      // from a side tab is almost never what someone means, and with an
      // IndexedStack there is no page to pop underneath.
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        navigationShell.goBranch(0);
      },
      child: Scaffold(
        backgroundColor: context.spd.background,
        // The bar floats over the content rather than shortening it, so a map
        // or a hero image still reaches the bottom of the screen.
        extendBody: true,
        body: navigationShell,
        bottomNavigationBar: SpdNavBar(
          slots: [
            const SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
            const SpdNavSlot(icon: SpdNavIcons.pickups, label: 'Pickups'),
            const SpdNavSlot.action(
              icon: SpdNavIcons.book,
              label: 'Book a pickup',
            ),
            SpdNavSlot(
              icon: SpdNavIcons.alerts,
              label: 'Alerts',
              badgeCount: unread,
            ),
            const SpdNavSlot(icon: SpdNavIcons.profile, label: 'Profile'),
          ],
          currentIndex: navigationShell.currentIndex,
          onSelected: (index) => navigationShell.goBranch(
            index,
            // Tapping the tab you are already on returns to the top of it,
            // which is the behaviour every other app has trained people to
            // expect.
            initialLocation: index == navigationShell.currentIndex,
          ),
          onAction: () => context.push(Routes.requestPickup),
        ),
      ),
    );
  }
}

/// Padding that keeps scrollable content clear of the floating bar.
///
/// `extendBody` lets content paint underneath the bar, which is what makes a map
/// or a hero image reach the bottom of the screen. The cost is that the last
/// list item would otherwise sit behind the bar, so every tab adds this to the
/// bottom of its scroll view.
///
/// One term, not three. Scaffold replaces the bottom padding it hands a body it
/// is extending with the height the bottom widgets actually occupy, so inside a
/// tab that padding already is the whole bar: the pill, the gap beneath it, the
/// raised action's overhang and the gesture inset. Adding the bar's own
/// constants on top of it counted all of that twice and left about 100dp of
/// dead space under the last card. Outside the shell the same term falls back
/// to the real safe area inset, which is what a pushed page wants.
EdgeInsets spdShellScrollPadding(BuildContext context) => EdgeInsets.only(
  bottom: MediaQuery.paddingOf(context).bottom + SpdSpacing.s24,
);
