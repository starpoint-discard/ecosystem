import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../support/data/support_repository.dart';

/// Customer home.
///
/// Built from the Figma "Home" frame (node 7:16): a full bleed hero photo, a
/// greeting card at 32,149 sized 296x98 on `#212121` with a circular avatar,
/// then a three by two grid of white action tiles at y 294 and y 406, each
/// 67.73 wide with an icon above a label.
///
/// The tiles that lead to features from later slices say so when tapped rather
/// than opening an empty screen.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final user = profile.valueOrNull;

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: -36,
            right: -36,
            height: 520,
            child: ShaderMask(
              // Fading the photo into the background lets the tiles below stay
              // legible without a flat scrim covering the artwork.
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.55, 1],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: Image.asset(
                SpdAssets.homeHero,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                SpdSpacing.s32,
                SpdSpacing.s48,
                SpdSpacing.s32,
                SpdSpacing.s40,
              ),
              children: [
                const _TopBar(),
                const SizedBox(height: SpdSpacing.s16),
                _GreetingCard(user: user, isLoading: profile.isLoading),
                const SizedBox(height: SpdSpacing.s48),
                Text(
                  'Your Smart Waste Disposal',
                  style: SpdText.bodyMedium.copyWith(fontSize: 15),
                ),
                const SizedBox(height: SpdSpacing.s20),
                const _ActionGrid(),
                const SizedBox(height: SpdSpacing.s24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Notification bell and settings, as the bottom bar in the Figma frames
/// carries. Placed at the top here because the customer home is a single
/// scrolling page rather than a tabbed shell.
class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadCountProvider);

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton.filledTonal(
          onPressed: () => context.push(Routes.notifications),
          tooltip: unread == 0
              ? 'Notifications'
              : '$unread unread notifications',
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            backgroundColor: SpdColors.danger,
            child: const Icon(Symbols.notifications),
          ),
        ),
        const SizedBox(width: SpdSpacing.s8),
        IconButton.filledTonal(
          onPressed: () => context.push(Routes.settings),
          tooltip: 'Settings',
          icon: const Icon(Symbols.settings),
        ),
      ],
    );
  }
}

class _GreetingCard extends StatelessWidget {
  const _GreetingCard({this.user, this.isLoading = false});

  final SpdUser? user;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return SpdFadeIn(
      child: Container(
        height: 98,
        padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s24),
        decoration: BoxDecoration(
          color: SpdColors.neutral850,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hello,',
                    style: SpdText.headlineLarge.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: SpdSpacing.s4),
                  Text(
                    // A skeleton rather than a spinner, so the card does not
                    // change height between loading and loaded.
                    isLoading && user == null
                        ? ' '
                        : (user?.displayName ?? 'there'),
                    style: SpdText.headlineLarge.copyWith(fontSize: 24),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            _Avatar(user: user),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.user});
  final SpdUser? user;

  @override
  Widget build(BuildContext context) {
    final url = user?.avatarUrl;
    return Container(
      width: 70,
      height: 70,
      decoration: const BoxDecoration(
        color: SpdColors.textPrimary,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null || url.isEmpty
          ? Center(
              child: Text(
                _initials(user?.fullName ?? ''),
                style: SpdText.headlineLarge.copyWith(
                  fontSize: 24,
                  color: SpdColors.background,
                ),
              ),
            )
          : Image.network(
              url,
              fit: BoxFit.cover,
              // A broken avatar must never take the home screen down with it.
              errorBuilder: (context, error, stack) => const Icon(
                Symbols.person,
                color: SpdColors.background,
                size: 32,
              ),
            ),
    );
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

/// The six actions from the Figma home grid, in their designed order.
class _ActionGrid extends StatelessWidget {
  const _ActionGrid();

  /// Label, icon, and where it goes. A null route means the feature lands in a
  /// later slice and the tile says so rather than opening an empty screen.
  static const _actions = <(String, IconData, String?)>[
    ('Request Pickup', Symbols.add_task, Routes.requestPickup),
    ('Manage Pickups', Symbols.task_alt, Routes.managePickups),
    ('SPD Subscription', Symbols.workspace_premium, Routes.subscription),
    ('Event Plan', Symbols.stadium, Routes.eventPlan),
    ('Learn More', Symbols.developer_guide, '${Routes.legal}?slug=learn_more'),
    ('Request History', Symbols.history, Routes.requestHistory),
  ];

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: SpdSpacing.s24,
      crossAxisSpacing: SpdSpacing.s16,
      childAspectRatio: 67.73 / 84.44,
      children: [
        for (final (index, (label, icon, route)) in _actions.indexed)
          SpdFadeIn(
            delay: SpdMotion.stagger(index),
            child: _ActionTile(label: label, icon: icon, route: route),
          ),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.label, required this.icon, this.route});

  final String label;
  final IconData icon;
  final String? route;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.textPrimary,
      borderRadius: BorderRadius.circular(SpdRadius.r12),
      child: InkWell(
        borderRadius: BorderRadius.circular(SpdRadius.r12),
        onTap: () {
          if (route != null) {
            context.push(route!);
          } else {
            showSpdError(context, '$label opens in the next build.');
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: SpdColors.neutral850, size: 30),
              const SizedBox(height: SpdSpacing.s8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: SpdText.labelSmall.copyWith(
                  color: SpdColors.neutral850,
                  fontSize: 11,
                  height: 1.2,
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
