import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../payments/data/payment_repository.dart';
import '../../payments/domain/payment_models.dart';
import '../../pickups/domain/pickup_models.dart';
import '../../pickups/presentation/manage_pickups_controller.dart';
import '../../shell/presentation/app_shell.dart';

/// The customer's landing screen.
///
/// This replaces a grid of six identical white tiles. A grid of buttons is a
/// menu, not a dashboard: it tells you nothing until you tap something, and it
/// looks the same whether a rider is outside your gate or you have never booked
/// anything. Everything here answers a question instead:
///
///   - is anything happening right now, and where is it up to
///   - how much of my plan is left
///   - what have I actually done
///
/// Every figure comes from a provider that already existed. Nothing here needed
/// a new query, which is also why nothing here can go stale differently from
/// the screen it links to.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final active = ref.watch(managePickupsProvider(true));
    final history = ref.watch(managePickupsProvider(false));
    final subscription = ref.watch(mySubscriptionProvider);

    final live = active.items.where((p) => p.status.isActive).toList();

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: RefreshIndicator(
        color: SpdColors.textPrimary,
        backgroundColor: SpdColors.surface,
        onRefresh: () async {
          // The tabs stay alive in an IndexedStack, so nothing refetches on its
          // own when you come back to this one. Pulling is the explicit way to
          // ask, and it refreshes everything the screen shows at once.
          await Future.wait([
            ref.read(managePickupsProvider(true).notifier).loadFirst(),
            ref.read(managePickupsProvider(false).notifier).loadFirst(),
          ]);
          ref.invalidate(mySubscriptionProvider);
        },
        child: CustomScrollView(
          // Always scrollable, or pull to refresh does nothing on a short list.
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _Header(profile: profile)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                SpdSpacing.s20,
                0,
                SpdSpacing.s20,
                0,
              ).add(spdShellScrollPadding(context)),
              sliver: SliverList.list(
                children: [
                  if (live.isNotEmpty) ...[
                    SpdFadeIn(child: _LivePickupCard(pickup: live.first)),
                    const SizedBox(height: SpdSpacing.s16),
                  ] else ...[
                    SpdFadeIn(child: const _BookPrompt()),
                    const SizedBox(height: SpdSpacing.s16),
                  ],
                  SpdFadeIn(
                    delay: SpdMotion.stagger(1),
                    child: _SubscriptionCard(subscription: subscription),
                  ),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(2),
                    child: _ImpactRow(
                      pickups: history.items,
                      isLoading: history.isLoadingFirst,
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s24),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(3),
                    child: Text(
                      'Explore',
                      style: SpdText.headlineSmall.copyWith(fontSize: 18),
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  SpdFadeIn(delay: SpdMotion.stagger(4), child: const _Quick()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Greeting, avatar and the two things that are not tabs.
class _Header extends StatelessWidget {
  const _Header({required this.profile});

  final AsyncValue<SpdUser?> profile;

  @override
  Widget build(BuildContext context) {
    final user = profile.valueOrNull;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';

    return Stack(
      children: [
        // The hero photo fades into the background rather than ending on a
        // hard edge, so the cards below sit on one continuous surface.
        Positioned(
          top: 0,
          left: -36,
          right: -36,
          height: 300,
          child: ShaderMask(
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.45, 1],
            ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: Opacity(
              opacity: 0.5,
              child: Image.asset(
                SpdAssets.homeHero,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              SpdSpacing.s20,
              SpdSpacing.s16,
              SpdSpacing.s20,
              SpdSpacing.s24,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        greeting,
                        style: SpdText.bodyMedium.copyWith(
                          color: SpdColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.displayName ?? ' ',
                        style: SpdText.headlineLarge.copyWith(fontSize: 26),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SpdSpacing.s12),
                _Avatar(url: user?.avatarUrl, name: user?.displayName),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.url, this.name});

  final String? url;
  final String? name;

  String get _initials {
    final parts = (name ?? '').trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    return parts.length == 1
        ? parts.first.characters.first.toUpperCase()
        : '${parts.first.characters.first}${parts.last.characters.first}'
              .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: const BoxDecoration(
        color: SpdColors.textPrimary,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null
          ? Center(
              child: Text(
                _initials,
                style: SpdText.titleMedium.copyWith(
                  color: SpdColors.background,
                ),
              ),
            )
          : Image.network(
              url!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(
                Symbols.person,
                color: SpdColors.background,
              ),
            ),
    );
  }
}

/// The card that only exists when something is actually happening.
class _LivePickupCard extends StatelessWidget {
  const _LivePickupCard({required this.pickup});

  final Pickup pickup;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('${Routes.trackPickup}/${pickup.id}'),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _LiveDot(),
                  const SizedBox(width: SpdSpacing.s8),
                  Expanded(
                    child: Text(
                      pickup.status.label,
                      style: SpdText.titleSmall.copyWith(
                        color: SpdColors.success,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                  Flexible(
                    child: SpdFittedLabel(
                      pickup.reference,
                      alignment: Alignment.centerRight,
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SpdSpacing.s12),
              Text(
                pickup.addressSummary.isEmpty
                    ? 'Your pickup'
                    : pickup.addressSummary,
                style: SpdText.headlineSmall.copyWith(fontSize: 20),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: SpdSpacing.s4),
              Text(
                DateFormat(
                  "EEEE d MMMM 'at' h:mma",
                ).format(pickup.scheduledFor).replaceAll('AM', 'am').replaceAll('PM', 'pm'),
                style: SpdText.bodySmall.copyWith(
                  color: SpdColors.textSecondary,
                ),
              ),
              const SizedBox(height: SpdSpacing.s16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      pickup.riderName == null
                          ? 'Finding you a rider'
                          : '${pickup.riderName} is on this job',
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(
                    Symbols.arrow_forward,
                    size: 18,
                    color: SpdColors.textPrimary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A slow pulse, so "live" is visible without reading anything.
class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A repeating animation is exactly what reduce motion is for, so it stops
    // rather than being slowed down.
    if (MediaQuery.disableAnimationsOf(context)) {
      return const _Dot(scale: 1, opacity: 1);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => _Dot(
        scale: 1 + (_controller.value * 0.35),
        opacity: 1 - (_controller.value * 0.45),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.scale, required this.opacity});

  final double scale;
  final double opacity;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 12,
    height: 12,
    child: Center(
      child: Transform.scale(
        scale: scale,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: SpdColors.success.withValues(alpha: opacity),
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}

/// Shown instead of the live card when nothing is booked.
class _BookPrompt extends StatelessWidget {
  const _BookPrompt();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [SpdColors.surface, SpdColors.neutral850],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nothing booked',
                  style: SpdText.headlineSmall.copyWith(fontSize: 20),
                ),
                const SizedBox(height: SpdSpacing.s4),
                Text(
                  'Tap the button below to have your waste collected.',
                  style: SpdText.bodySmall.copyWith(
                    color: SpdColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SpdSpacing.s12),
          const Icon(
            Symbols.recycling,
            size: 40,
            color: SpdColors.textTertiary,
          ),
        ],
      ),
    );
  }
}

/// Plan allowance as a ring, because "3 of 8 left" is a proportion.
class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.subscription});

  final AsyncValue<Subscription?> subscription;

  @override
  Widget build(BuildContext context) {
    final value = subscription.valueOrNull;

    return Material(
      color: SpdColors.neutral850,
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(Routes.subscription),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s20),
          child: Row(
            children: [
              if (value != null && !value.isUnlimited)
                _AllowanceRing(
                  used: value.pickupsUsed,
                  included: value.pickupsIncluded,
                )
              else
                const Icon(
                  Symbols.workspace_premium,
                  size: 44,
                  fill: 1,
                  color: SpdColors.textTertiary,
                ),
              const SizedBox(width: SpdSpacing.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value == null
                          ? 'No plan yet'
                          : value.planName.isEmpty
                          ? 'Your plan'
                          : value.planName,
                      style: SpdText.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      switch (value) {
                        null =>
                          'Subscribe and save on every collection.',
                        final s when s.status == SubscriptionStatus.pastDue =>
                          'Waiting for payment.',
                        final s when s.isUnlimited => 'Unlimited pickups.',
                        final s =>
                          '${s.pickupsRemaining} of ${s.pickupsIncluded} pickups left.',
                      },
                      style: SpdText.bodySmall.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(
                Symbols.chevron_right,
                color: SpdColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AllowanceRing extends StatelessWidget {
  const _AllowanceRing({required this.used, required this.included});

  final int used;
  final int included;

  @override
  Widget build(BuildContext context) {
    final remaining = (included - used).clamp(0, included);
    final fraction = included == 0 ? 0.0 : remaining / included;

    return SizedBox(
      width: 44,
      height: 44,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction),
        duration: SpdMotion.resolve(context, SpdMotion.slow),
        curve: SpdMotion.enter,
        builder: (context, t, _) => Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: t,
                strokeWidth: 4,
                backgroundColor: SpdColors.neutral700,
                valueColor: AlwaysStoppedAnimation(
                  // Warns before it runs out rather than at zero, when it is
                  // already too late to act on.
                  fraction <= 0.25 ? SpdColors.warning : SpdColors.success,
                ),
              ),
            ),
            Text('$remaining', style: SpdText.titleMedium),
          ],
        ),
      ),
    );
  }
}

/// What the customer has actually done, counted from their own history.
class _ImpactRow extends StatelessWidget {
  const _ImpactRow({required this.pickups, required this.isLoading});

  final List<Pickup> pickups;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final completed = pickups
        .where((p) => p.status == PickupStatus.completed)
        .toList();
    final thisMonth = completed
        .where(
          (p) =>
              p.scheduledFor.year == now.year &&
              p.scheduledFor.month == now.month,
        )
        .length;
    final spent = completed.fold<double>(0, (sum, p) => sum + p.totalPrice);

    return Row(
      children: [
        Expanded(
          child: _Stat(
            icon: Symbols.check_circle,
            label: 'Completed',
            value: '${completed.length}',
            isLoading: isLoading,
          ),
        ),
        const SizedBox(width: SpdSpacing.s12),
        Expanded(
          child: _Stat(
            icon: Symbols.calendar_month,
            label: 'This month',
            value: '$thisMonth',
            isLoading: isLoading,
          ),
        ),
        const SizedBox(width: SpdSpacing.s12),
        Expanded(
          child: _Stat(
            icon: Symbols.payments,
            label: 'Spent',
            value: 'GHS ${spent.round()}',
            isLoading: isLoading,
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.label,
    required this.value,
    required this.isLoading,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s12,
        vertical: SpdSpacing.s16,
      ),
      decoration: BoxDecoration(
        color: SpdColors.neutral850,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: SpdColors.textTertiary),
          const SizedBox(height: SpdSpacing.s8),
          // The value is the one thing here that is definitely dynamic, so it
          // is the one thing allowed to shrink rather than wrap.
          SpdFittedLabel(
            isLoading ? '--' : value,
            style: SpdText.titleMedium.copyWith(fontSize: 18),
          ),
          const SizedBox(height: 2),
          SpdFittedLabel(
            label,
            style: SpdText.labelSmall.copyWith(
              fontSize: 11,
              color: SpdColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// The features that are not worth a tab but should not be buried in settings.
class _Quick extends StatelessWidget {
  const _Quick();

  static const _items = <(String, IconData, String)>[
    ('Event Plan', Symbols.stadium, Routes.eventPlan),
    ('Waste Types', Symbols.category, Routes.wasteTypes),
    ('Learn More', Symbols.developer_guide, '${Routes.legal}?slug=learn_more'),
    ('Report an Issue', Symbols.flag, Routes.reportIssue),
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SpdSpacing.s12,
      runSpacing: SpdSpacing.s12,
      children: [
        for (final (label, icon, route) in _items)
          _QuickChip(label: label, icon: icon, route: route),
      ],
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.label,
    required this.icon,
    required this.route,
  });

  final String label;
  final IconData icon;
  final String route;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.neutral850,
      borderRadius: BorderRadius.circular(SpdRadius.r15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(route),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SpdSpacing.s16,
            vertical: SpdSpacing.s12,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: SpdColors.textPrimary),
              const SizedBox(width: SpdSpacing.s8),
              Text(label, style: SpdText.labelLarge, maxLines: 1),
            ],
          ),
        ),
      ),
    );
  }
}
