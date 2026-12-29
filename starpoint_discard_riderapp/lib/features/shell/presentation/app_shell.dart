import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import '../../pickups/presentation/job_offer_host.dart';
import '../../support/data/support_repository.dart';

/// The tabbed frame every signed in rider screen sits inside.
///
/// The rider app was a welcome screen with one button on it, so reaching jobs,
/// settings or notifications meant going through home every time. A rider works
/// with one hand while holding a bin, so the four things they need are now
/// always one thumb press away.
///
/// There is no centre action here. Riders do not create work, they accept it,
/// so the equivalent of "book" is the Jobs tab itself.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider);

    return PopScope(
      canPop: navigationShell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        navigationShell.goBranch(0);
      },
      child: Scaffold(
        backgroundColor: context.spd.background,
        extendBody: true,
        // Wrapped around every tab rather than placed on one, because a job
        // offer has to reach the rider wherever they are. Before this they
        // were never told at all: the only way to find work was to open the
        // Jobs tab and pull to refresh.
        body: JobOfferHost(child: navigationShell),
        bottomNavigationBar: SpdNavBar(
          slots: [
            const SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
            const SpdNavSlot(icon: SpdNavIcons.jobs, label: 'Jobs'),
            const SpdNavSlot(icon: SpdNavIcons.earnings, label: 'Earnings'),
            SpdNavSlot(
              icon: SpdNavIcons.profile,
              label: 'Profile',
              badgeCount: unread,
            ),
          ],
          currentIndex: navigationShell.currentIndex,
          onSelected: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
        ),
      ),
    );
  }
}

/// Padding that keeps scrollable content clear of the floating bar.
///
/// One term, not three. Scaffold replaces the bottom padding it hands a body it
/// is extending with the height the bottom widgets actually occupy, so inside a
/// tab that padding already is the whole bar: the pill, the gap beneath it and
/// the gesture inset. Adding the bar's own constants on top of it counted all
/// of that twice and left about 80dp of dead space under the last card.
EdgeInsets spdShellScrollPadding(BuildContext context) => EdgeInsets.only(
  bottom: MediaQuery.paddingOf(context).bottom + SpdSpacing.s24,
);
