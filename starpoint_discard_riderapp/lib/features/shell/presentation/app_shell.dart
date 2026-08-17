import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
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
        backgroundColor: SpdColors.background,
        extendBody: true,
        body: navigationShell,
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
EdgeInsets spdShellScrollPadding(BuildContext context) => EdgeInsets.only(
  bottom: 64 + MediaQuery.paddingOf(context).bottom + SpdSpacing.s24,
);
