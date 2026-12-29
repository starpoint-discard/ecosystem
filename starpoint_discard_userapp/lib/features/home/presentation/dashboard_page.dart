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
import '../../support/data/support_repository.dart';

/// The customer's landing screen.
///
/// The screen answers three questions in order: is anything happening right
/// now, what can I do from here, and what do I need to know before the rider
/// arrives. Everything on it comes from a provider that already existed, so
/// nothing here can go stale differently from the screen it links to.
///
/// The photograph that used to sit behind the greeting is gone: it cost a full
/// screen decode on every cold start and fought the type laid over it. The
/// band that replaced it is drawn from gradients and costs nothing to ship.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final active = ref.watch(managePickupsProvider(true));
    final history = ref.watch(managePickupsProvider(false));
    final subscription = ref.watch(mySubscriptionProvider);
    final unread = ref.watch(unreadCountProvider);

    final user = profile.valueOrNull;
    final live = active.items.where((p) => p.status.isActive).toList();
    final next = live.isEmpty ? null : live.first;

    return Scaffold(
      backgroundColor: context.spd.background,
      body: RefreshIndicator(
        color: context.spd.textPrimary,
        backgroundColor: context.spd.surface,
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
            SliverToBoxAdapter(
              // The band is full bleed and pads itself, so it sits outside the
              // page padding below rather than inside it.
              child: SpdHeaderBand(
                greeting: _greetingFor(DateTime.now().hour),
                name: user?.displayName ?? '',
                status: next == null
                    ? 'No pickups scheduled'
                    : next.status.label,
                actions: [
                  _BellAction(unread: unread),
                  _Avatar(url: user?.avatarUrl, name: user?.displayName),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                SpdSpacing.s20,
                SpdSpacing.s16,
                SpdSpacing.s20,
                0,
              ).add(spdShellScrollPadding(context)),
              sliver: SliverList.list(
                children: [
                  SpdFadeIn(child: _NextPickupCard(pickup: next)),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(1),
                    child: const _PrimaryActions(),
                  ),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(2),
                    child: _SubscriptionCard(subscription: subscription),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(3),
                    child: _ImpactRow(
                      pickups: history.items,
                      isLoading: history.isLoadingFirst,
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(4),
                    child: const SpdInfoCard(
                      icon: Symbols.lightbulb,
                      title: 'Pickup rules',
                      points: _pickupRules,
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s24),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(5),
                    child: Text(
                      'Explore',
                      style: SpdText.titleLarge.copyWith(
                        color: context.spd.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(6),
                    child: const _SecondaryActions(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _greetingFor(int hour) => hour < 12
    ? 'Good morning'
    : hour < 17
    ? 'Good afternoon'
    : 'Good evening';

const _pickupRules = <String>[
  'Keep each bag within the bin size you booked. A bigger load needs a bigger booking.',
  'Put your refuse out before the start of your pickup window, not after it.',
  'No paint, batteries, gas cylinders or medical waste in a household pickup.',
  'Leave the gate open or someone at home, so the rider can reach the bins.',
];

/// The notifications bell, with the unread count on its shoulder.
class _BellAction extends StatelessWidget {
  const _BellAction({required this.unread});

  final int unread;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Semantics(
      button: true,
      label: unread > 0 ? 'Alerts, $unread unread' : 'Alerts',
      // Its own Material, or the splash would be drawn on the Scaffold's
      // canvas underneath the band's gradient and never be seen.
      child: Material(
        color: p.surfaceRaised,
        clipBehavior: Clip.antiAlias,
        shape: CircleBorder(side: BorderSide(color: p.border)),
        child: InkWell(
          onTap: () {
            // Alerts is a tab, so this selects the branch rather than pushing
            // a second shell over the navigation bar. Outside the shell there
            // is no branch to select and the route is pushed instead.
            final shell = StatefulNavigationShell.maybeOf(context);
            if (shell == null) {
              context.push(Routes.notifications);
            } else {
              shell.goBranch(2);
            }
          },
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(Symbols.notifications, size: 22, color: p.textPrimary),
                if (unread > 0)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: p.danger,
                        borderRadius: BorderRadius.circular(SpdRadius.r999),
                        border: Border.all(color: p.surfaceRaised, width: 1.5),
                      ),
                      child: Text(
                        // Three digits would be wider than the button.
                        unread > 99 ? '99+' : '$unread',
                        textAlign: TextAlign.center,
                        style: SpdText.labelSmall.copyWith(
                          color: p.textInverse,
                          fontSize: 9,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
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
      // Matched to the bell beside it, so the two actions line up as a pair.
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: context.spd.textPrimary,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: url == null
          ? Center(
              child: Text(
                _initials,
                style: SpdText.titleSmall.copyWith(
                  color: context.spd.background,
                ),
              ),
            )
          : Image.network(
              url!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  Icon(Symbols.person, color: context.spd.background),
            ),
    );
  }
}

/// The status card: what is booked, where it is up to, and the one action.
///
/// It renders in both states rather than being swapped for a prompt. A home
/// screen that is empty until the first booking tells a new customer nothing
/// about what the app does, so the empty state is the same card with dashes in
/// it and 'Book a pickup' on the button.
class _NextPickupCard extends StatelessWidget {
  const _NextPickupCard({required this.pickup});

  final Pickup? pickup;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final live = pickup;
    final tone = live == null ? p.textSecondary : _statusTone(p, live.status);

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The pickup, on the ground, in three dimensions. A live collection
          // is the one thing on this screen happening right now, and seeing the
          // street it is on is what makes it read as live.
          if (live != null)
            SizedBox(
              height: 140,
              width: double.infinity,
              child: IgnorePointer(
                child: SpdMap(
                  centre: live.position,
                  zoom: 16,
                  pitch: 50,
                  interactive: false,
                  showLabels: false,
                  markers: [
                    SpdMapMarker(
                      position: live.position,
                      kind: SpdMarkerKind.pickup,
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(SpdSpacing.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      // Shrinks rather than ellipsising. 'Next pickup' beside
                      // a status pill is wider than half a 320dp card at the
                      // 1.3 text scale, and a clipped title is worse than a
                      // slightly smaller one.
                      child: SpdFittedLabel(
                        'Next pickup',
                        alignment: Alignment.centerLeft,
                        style: SpdText.titleLarge.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: SpdSpacing.s12),
                    // Flexible, not a bare child: a Row lays a non-flex child
                    // out at unbounded width, and the pill is the side that
                    // should give up size here. The Align keeps it against the
                    // right edge once it is narrower than its share.
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _StatusPill(
                          label: live == null
                              ? 'Not booked'
                              : _pillLabel(live.status),
                          tone: tone,
                          showDot: live != null,
                        ),
                      ),
                    ),
                  ],
                ),
                if (live == null) ...[
                  const SizedBox(height: SpdSpacing.s8),
                  Text(
                    'Nothing booked yet. Book a collection and it shows up here.',
                    style: SpdText.bodySmall.copyWith(color: p.textSecondary),
                  ),
                ],
                const SizedBox(height: SpdSpacing.s16),
                _DetailRow(
                  icon: Symbols.calendar_month,
                  label: 'Date',
                  value: live == null
                      ? '---'
                      : DateFormat('EEEE d MMMM').format(live.scheduledFor),
                ),
                const SizedBox(height: SpdSpacing.s12),
                _DetailRow(
                  icon: Symbols.schedule,
                  label: 'Time',
                  value: live == null ? '---' : _timeLabel(live.scheduledFor),
                ),
                const SizedBox(height: SpdSpacing.s12),
                _DetailRow(
                  icon: Symbols.location_on,
                  label: 'Place',
                  value: live == null || live.addressSummary.isEmpty
                      ? '---'
                      : live.addressSummary,
                ),
                const SizedBox(height: SpdSpacing.s12),
                _DetailRow(
                  icon: Symbols.payments,
                  label: 'Amount',
                  // The only row whose icon does not say what the value is, so
                  // it is the only one that spells its label out on screen.
                  showLabel: true,
                  value: live == null
                      ? '---'
                      : 'GHS ${live.totalPrice.toStringAsFixed(2)}',
                ),
                const SizedBox(height: SpdSpacing.s20),
                SizedBox(
                  width: double.infinity,
                  child: SpdPrimaryButton(
                    label: live == null ? 'Book a pickup' : 'Track pickup',
                    height: 54,
                    onPressed: () => live == null
                        ? context.push(Routes.requestPickup)
                        : context.push('${Routes.trackPickup}/${live.id}'),
                  ),
                ),
                const SizedBox(height: SpdSpacing.s12),
                Text(
                  'Pickup ID: ${live == null || live.reference.isEmpty ? '---' : live.reference}',
                  style: SpdText.labelSmall.copyWith(color: p.textTertiary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _timeLabel(DateTime when) => DateFormat(
  'h:mma',
).format(when).replaceAll('AM', 'am').replaceAll('PM', 'pm');

/// The status as a tag rather than a sentence.
///
/// [PickupStatus.label] is a phrase, and a phrase in a pill beside a title has
/// to be scaled down to about two thirds on a 320dp screen before it fits. The
/// full wording is already on the header band at the top of this screen, so the
/// pill carries the short form.
String _pillLabel(PickupStatus status) => switch (status) {
  PickupStatus.pending => 'Pending',
  PickupStatus.claimed => 'Assigned',
  PickupStatus.enRoute => 'On the way',
  PickupStatus.arrived => 'Arrived',
  PickupStatus.collecting => 'Collecting',
  PickupStatus.completed => 'Completed',
  PickupStatus.cancelled => 'Cancelled',
  PickupStatus.failed => 'Not completed',
};

Color _statusTone(SpdPalette p, PickupStatus status) => switch (status) {
  PickupStatus.pending => p.accent,
  PickupStatus.completed => p.success,
  PickupStatus.cancelled || PickupStatus.failed => p.danger,
  _ => p.primary,
};

/// One labelled line of the status card.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.showLabel = false,
  });

  final IconData icon;

  /// Read out before the value. The icon carries this for sighted users, and
  /// carries nothing at all for a screen reader.
  final String label;

  final String value;

  /// Draws the label in front of the value as well as reading it out.
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Semantics(
      container: true,
      label: '$label: $value',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: p.textTertiary),
            const SizedBox(width: SpdSpacing.s12),
            Expanded(
              child: Text(
                showLabel ? '$label: $value' : value,
                style: SpdText.bodyMedium.copyWith(color: p.textPrimary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The status, as a tinted pill.
class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.tone,
    required this.showDot,
  });

  final String label;
  final Color tone;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s12,
        vertical: SpdSpacing.s4,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(SpdRadius.r999),
        border: Border.all(color: tone.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            _LiveDot(colour: tone),
            const SizedBox(width: SpdSpacing.s8),
          ],
          // Shrinks rather than ellipsising: 'Waiting for a rider' loses its
          // meaning as 'Waiting fo...', and it is the only part of this card a
          // customer is actually reading.
          Flexible(
            child: SpdFittedLabel(
              label,
              alignment: Alignment.centerRight,
              style: SpdText.labelMedium.copyWith(color: tone),
            ),
          ),
        ],
      ),
    );
  }
}

/// A slow pulse, so "live" is visible without reading anything.
///
/// [SpdPulse] rather than a controller of its own. The hand rolled version
/// built its controller lazily on first use and skipped that use entirely
/// under reduce motion, so dispose() was the first thing to touch it: the
/// controller was then constructed against an element that had already been
/// taken out of the tree, which throws. SpdPulse also stops rather than
/// shortens, which is the only correct answer for a loop.
class _LiveDot extends StatelessWidget {
  const _LiveDot({required this.colour});

  final Color colour;

  @override
  Widget build(BuildContext context) => SizedBox(
    // A box wider than the dot, so the pulse has room to grow into rather
    // than pushing the label beside it along.
    width: 10,
    height: 10,
    child: Center(
      child: SpdPulse(
        period: const Duration(milliseconds: 1400),
        minOpacity: 0.55,
        maxScale: 1.35,
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
        ),
      ),
    ),
  );
}

/// The four things a customer comes to this screen to do.
class _PrimaryActions extends StatelessWidget {
  const _PrimaryActions();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return SpdQuickTileRow(
      tiles: [
        SpdQuickTile(
          icon: Symbols.local_shipping,
          label: 'Request pickup',
          accent: p.primary,
          onTap: () => context.push(Routes.requestPickup),
        ),
        SpdQuickTile(
          icon: Symbols.fact_check,
          label: 'Manage pickups',
          accent: p.info,
          // The Pickups tab, so this selects the branch. Pushing a tab route
          // lands the page on a navigator that is not on screen.
          onTap: () => context.go(Routes.pickups),
        ),
        SpdQuickTile(
          icon: Symbols.workspace_premium,
          label: 'SPD Subscription',
          accent: p.accent,
          onTap: () => context.push(Routes.subscription),
        ),
        SpdQuickTile(
          icon: Symbols.history,
          label: 'Request history',
          accent: p.categoryBulky,
          onTap: () => context.go('${Routes.pickups}?view=history'),
        ),
      ],
    );
  }
}

/// The features that are not worth a tab but should not be buried in settings.
///
/// Event Plan in particular has no other entry point in the app, so this row is
/// not decoration: dropping it would orphan the screen.
class _SecondaryActions extends StatelessWidget {
  const _SecondaryActions();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return SpdQuickTileRow(
      tiles: [
        SpdQuickTile(
          icon: Symbols.stadium,
          label: 'Event plan',
          accent: p.accent,
          onTap: () => context.push(Routes.eventPlan),
        ),
        SpdQuickTile(
          icon: Symbols.category,
          label: 'Waste types',
          accent: p.categoryHousehold,
          onTap: () => context.push(Routes.wasteTypes),
        ),
        SpdQuickTile(
          icon: Symbols.developer_guide,
          label: 'Learn more',
          accent: p.info,
          onTap: () => context.push('${Routes.legal}?slug=learn_more'),
        ),
        SpdQuickTile(
          icon: Symbols.flag,
          label: 'Report an issue',
          accent: p.danger,
          onTap: () => context.push(Routes.reportIssue),
        ),
      ],
    );
  }
}

/// Plan allowance as a ring, because "3 of 8 left" is a proportion.
class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.subscription});

  final AsyncValue<Subscription?> subscription;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final value = subscription.valueOrNull;

    return Material(
      color: p.surface,
      clipBehavior: Clip.antiAlias,
      // The border comes from the shape rather than a wrapping container, so
      // the ink splash is clipped by the same outline that draws the hairline.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        side: BorderSide(color: p.border),
      ),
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
                Icon(
                  Symbols.workspace_premium,
                  size: 44,
                  fill: 1,
                  color: p.textTertiary,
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
                        null => 'Subscribe and save on every collection.',
                        final s when s.status == SubscriptionStatus.pastDue =>
                          'Waiting for payment.',
                        final s when s.isUnlimited => 'Unlimited pickups.',
                        final s =>
                          '${s.pickupsRemaining} of ${s.pickupsIncluded} pickups left.',
                      },
                      style: SpdText.bodySmall.copyWith(color: p.textSecondary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(Symbols.chevron_right, color: p.textTertiary),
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
                backgroundColor: context.spd.borderStrong,
                valueColor: AlwaysStoppedAnimation(
                  // Warns before it runs out rather than at zero, when it is
                  // already too late to act on.
                  fraction <= 0.25 ? context.spd.warning : context.spd.success,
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
        const SizedBox(width: SpdSpacing.s8),
        Expanded(
          child: _Stat(
            icon: Symbols.calendar_month,
            label: 'This month',
            value: '$thisMonth',
            isLoading: isLoading,
          ),
        ),
        const SizedBox(width: SpdSpacing.s8),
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
    final p = context.spd;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s12,
        vertical: SpdSpacing.s16,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: p.textTertiary),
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
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
