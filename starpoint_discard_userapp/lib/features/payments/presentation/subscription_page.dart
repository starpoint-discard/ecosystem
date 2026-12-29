import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/payment_repository.dart';
import '../domain/payment_models.dart';
import 'confirm_payment_sheet.dart';

/// SPD Subscription.
///
/// The Figma frame renders the three plans as flat images, which cannot carry a
/// price that changes. These are real cards built from `subscription_plans`, so
/// a price change is a data change rather than a redesign. The layout keeps the
/// design's proportions: full width cards down a scrolling page under the
/// "Subscription" title in 20/900.
class SubscriptionPage extends ConsumerWidget {
  const SubscriptionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(plansProvider);
    final current = ref.watch(mySubscriptionProvider);

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Subscription'),
      ),
      body: plans.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.spd.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load the plans.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
          ),
        ),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s20,
            SpdSpacing.s8,
            SpdSpacing.s20,
            SpdSpacing.s40,
          ),
          children: [
            if (current.valueOrNull != null) ...[
              _CurrentSubscription(
                subscription: current.value!,
                onCancel: () => _cancel(context, ref, current.value!),
                onPay: () => _pay(context, ref, current.value!),
              ),
              const SizedBox(height: SpdSpacing.s24),
              Text(
                'Other plans',
                style: SpdText.headlineSmall.copyWith(fontSize: 20),
              ),
              const SizedBox(height: SpdSpacing.s12),
            ] else ...[
              SpdFadeIn(child: const _PlansIntro()),
              const SizedBox(height: SpdSpacing.s20),
            ],
            for (final (index, plan) in list.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: SpdSpacing.s16),
                child: SpdFadeIn(
                  delay: SpdMotion.stagger(index),
                  child: _PlanCard(
                    plan: plan,
                    isCurrent: current.valueOrNull?.planId == plan.id,
                    // Only a paid up subscription locks the others. An unpaid
                    // one must stay switchable: choosing a plan created a
                    // past_due row, and disabling every card on the strength of
                    // it left the wrong choice permanent with no way back.
                    canSubscribe: _canChoose(current.valueOrNull),
                    // The middle plan of three is the conventional "popular"
                    // slot. Only highlighted when nothing is chosen yet, so it
                    // never competes with the card the user is actually on.
                    popular:
                        current.valueOrNull == null &&
                        list.length >= 3 &&
                        index == 1,
                    onSubscribe: () => _choose(context, ref, plan, current),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Whether the plan cards should still be tappable.
  ///
  /// An unpaid subscription is a choice in progress, not a commitment, so it
  /// must not lock the list. Only a paid one does, which is also the only state
  /// the database refuses to subscribe over.
  static bool _canChoose(Subscription? current) =>
      current == null || current.status == SubscriptionStatus.pastDue;

  /// Picks a plan, replacing an unpaid choice if there is one.
  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    SubscriptionPlan plan,
    AsyncValue<Subscription?> current,
  ) async {
    final pending = current.valueOrNull;

    if (pending != null) {
      if (pending.planId == plan.id) return;
      final confirmed = await _confirmSwitch(context, pending, plan);
      if (confirmed != true || !context.mounted) return;

      // Cancel before subscribing, and not only for tidiness. The unique index
      // covers active rows only, so a second past_due row is insertable, and
      // loadMySubscription reads with maybeSingle and would then throw.
      final cancelled = await ref
          .read(paymentRepositoryProvider)
          .cancelSubscription(pending.id);
      if (!context.mounted) return;
      if (cancelled case Err(:final failure)) {
        showSpdError(context, failure.message);
        return;
      }
    }

    final result = await ref.read(paymentRepositoryProvider).subscribe(plan.id);
    if (!context.mounted) return;

    switch (result) {
      case Ok(:final value):
        ref.invalidate(mySubscriptionProvider);
        // Created past due: entitlement starts when the money lands, so the
        // payment sheet opens straight away.
        await _pay(context, ref, value);
      case Err(:final failure):
        ref.invalidate(mySubscriptionProvider);
        showSpdError(context, failure.message);
    }
  }

  Future<bool?> _confirmSwitch(
    BuildContext context,
    Subscription pending,
    SubscriptionPlan plan,
  ) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: context.spd.surface,
      title: Text('Switch to ${plan.name}?', style: SpdText.headlineSmall),
      content: Text(
        'Your unpaid ${pending.planName.isEmpty ? 'plan' : pending.planName} '
        'will be dropped and nothing has been charged for it.',
        style: SpdText.bodyMedium.copyWith(color: context.spd.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Switch'),
        ),
      ],
    ),
  );

  Future<void> _pay(
    BuildContext context,
    WidgetRef ref,
    Subscription subscription,
  ) async {
    final payment = await showConfirmPaymentSheet(
      context,
      amount: subscription.price,
      subscriptionId: subscription.id,
    );
    if (!context.mounted) return;

    ref.invalidate(mySubscriptionProvider);
    if (payment?.status == PaymentStatus.paid) {
      showSpdError(context, 'Your subscription is active.');
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    Subscription subscription,
  ) async {
    // An unpaid plan has no period to keep, so promising one would be a lie.
    final isUnpaid = subscription.status == SubscriptionStatus.pastDue;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.spd.surface,
        title: Text(
          isUnpaid ? 'Discard this plan?' : 'Cancel subscription?',
          style: SpdText.headlineSmall,
        ),
        content: Text(
          isUnpaid
              ? 'Nothing has been charged. You can choose another plan straight '
                    'away.'
              : 'You keep your plan until '
                    '${DateFormat('d MMMM').format(subscription.currentPeriodEnd)}, '
                    'and it will not renew after that.',
          style: SpdText.bodyMedium.copyWith(color: context.spd.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: context.spd.danger),
            child: Text(isUnpaid ? 'Discard' : 'Cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await ref
        .read(paymentRepositoryProvider)
        .cancelSubscription(subscription.id);
    if (!context.mounted) return;

    switch (result) {
      case Ok():
        ref.invalidate(mySubscriptionProvider);
        showSpdError(
          context,
          isUnpaid
              ? 'Discarded. Choose another plan below.'
              : 'Your subscription will not renew.',
        );
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }
}

class _CurrentSubscription extends StatelessWidget {
  const _CurrentSubscription({
    required this.subscription,
    required this.onCancel,
    required this.onPay,
  });

  final Subscription subscription;
  final VoidCallback onCancel;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final needsPayment = subscription.status == SubscriptionStatus.pastDue;

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        border: Border.all(
          color: needsPayment ? context.spd.warning : context.spd.success,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  subscription.planName.isEmpty
                      ? 'Your plan'
                      : subscription.planName,
                  style: SpdText.headlineSmall.copyWith(fontSize: 20),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: SpdSpacing.s8),
              // "Awaiting payment" is wide enough to take the plan name's room
              // and push it onto a second line, so it shrinks first.
              Flexible(
                child: SpdFittedLabel(
                  subscription.status.label,
                  alignment: Alignment.centerRight,
                  style: SpdText.labelLarge.copyWith(
                    color: needsPayment
                        ? context.spd.warning
                        : context.spd.success,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            subscription.isUnlimited
                ? 'Unlimited pickups'
                : '${subscription.pickupsRemaining} of ${subscription.pickupsIncluded} pickups left',
            style: SpdText.bodyMedium.copyWith(fontSize: 15),
          ),
          Text(
            'Renews ${DateFormat('d MMMM yyyy').format(subscription.currentPeriodEnd)}',
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textSecondary,
            ),
          ),
          const SizedBox(height: SpdSpacing.s16),
          if (needsPayment) ...[
            SpdPrimaryButton(
              label: 'Pay GHS ${subscription.price.toStringAsFixed(2)}',
              height: 48,
              onPressed: onPay,
            ),
            const SizedBox(height: SpdSpacing.s8),
            // Cancel used to be hidden in exactly this state, which is the one
            // state a user needs it: chosen but unpaid, with every other plan
            // card disabled and no way back.
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Not the right plan? Pick another below.',
                    style: SpdText.labelMedium.copyWith(
                      color: context.spd.textSecondary,
                    ),
                  ),
                ),
                TextButton(onPressed: onCancel, child: const Text('Discard')),
              ],
            ),
          ] else
            OutlinedButton(
              onPressed: onCancel,
              child: const Text('Cancel subscription'),
            ),
        ],
      ),
    );
  }
}

/// A short lead in above the plan list, shown only to someone with no plan.
class _PlansIntro extends StatelessWidget {
  const _PlansIntro();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.primary.withValues(alpha: 0.18),
            p.primaryMuted.withValues(alpha: 0.10),
          ],
        ),
        border: Border.all(color: p.primary.withValues(alpha: 0.30)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.primary.withValues(alpha: 0.22),
              shape: BoxShape.circle,
            ),
            child: Icon(Symbols.workspace_premium, fill: 1, color: p.primary),
          ),
          const SizedBox(width: SpdSpacing.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Subscribe and save',
                  style: SpdText.titleMedium.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 2),
                Text(
                  'A set number of collections each month at a lower price than '
                  'booking one at a time.',
                  style: SpdText.bodySmall.copyWith(
                    color: p.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.isCurrent,
    required this.canSubscribe,
    required this.onSubscribe,
    this.popular = false,
  });

  final SubscriptionPlan plan;
  final bool isCurrent;
  final bool canSubscribe;
  final bool popular;
  final VoidCallback onSubscribe;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final radius = BorderRadius.circular(SpdRadius.r20);

    return DecoratedBox(
      // The popular card lifts off the page with a soft brand glow. The others
      // sit flat, so the one worth looking at is obvious before a word is read.
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: popular
            ? [
                BoxShadow(
                  color: p.primary.withValues(alpha: 0.22),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ]
            : const [SpdShadows.shadow2],
      ),
      child: Container(
        padding: const EdgeInsets.all(SpdSpacing.s20),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: popular
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.primaryMuted.withValues(alpha: 0.35), p.surface],
                )
              : null,
          color: popular ? null : p.surface,
          border: Border.all(
            color: popular ? p.primary : p.border,
            width: popular ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // On its own line, so it never competes with the name or the price
            // for width on a narrow screen.
            if (popular) ...[
              const _PopularTag(),
              const SizedBox(height: SpdSpacing.s12),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.name,
                        style: SpdText.headlineSmall.copyWith(fontSize: 20),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: SpdSpacing.s4),
                      Text(
                        plan.allowanceLabel,
                        style: SpdText.labelMedium.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SpdSpacing.s8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'GHS ${plan.price.toStringAsFixed(0)}',
                      style: SpdText.titleMedium.copyWith(
                        fontSize: 26,
                        color: popular ? p.primary : p.textPrimary,
                      ),
                    ),
                    Text(
                      'per ${plan.billingInterval}',
                      style: SpdText.labelSmall.copyWith(color: p.textTertiary),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: SpdSpacing.s12),
            Text(
              plan.description,
              style: SpdText.bodyMedium.copyWith(
                fontSize: 15,
                color: p.textSecondary,
              ),
            ),
            if (plan.features.isNotEmpty) ...[
              const SizedBox(height: SpdSpacing.s16),
              for (final feature in plan.features)
                Padding(
                  padding: const EdgeInsets.only(bottom: SpdSpacing.s8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Symbols.check_circle,
                        fill: 1,
                        size: 18,
                        color: p.success,
                      ),
                      const SizedBox(width: SpdSpacing.s8),
                      Expanded(
                        child: Text(
                          feature,
                          style: SpdText.bodySmall.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: SpdSpacing.s16),
            SpdPrimaryButton(
              // Every plan button reads the same, so the plan id is what tells
              // them apart to a test or a screen reader.
              key: ValueKey('choose-${plan.id}'),
              // "Choose <name>" repeats the heading directly above it and is the
              // longest label in the app. The card already says which plan this
              // is, so the button only has to say what tapping does.
              label: switch ((isCurrent, canSubscribe)) {
                (true, true) => 'Selected, not paid',
                (true, false) => 'Your current plan',
                _ => 'Choose this plan',
              },
              height: 48,
              onPressed: isCurrent || !canSubscribe ? null : onSubscribe,
            ),
          ],
        ),
      ),
    );
  }
}

/// The "Popular" badge on the recommended plan.
class _PopularTag extends StatelessWidget {
  const _PopularTag();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: p.primary,
        borderRadius: BorderRadius.circular(SpdRadius.r999),
      ),
      child: Text(
        'Popular',
        style: SpdText.labelSmall.copyWith(
          color: p.primaryText,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
