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
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Subscription'),
      ),
      body: plans.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load the plans.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(color: SpdColors.textSecondary),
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
            ],
            for (final (index, plan) in list.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: SpdSpacing.s16),
                child: SpdFadeIn(
                  delay: SpdMotion.stagger(index),
                  child: _PlanCard(
                    plan: plan,
                    isCurrent: current.valueOrNull?.planId == plan.id,
                    // One live subscription at a time, which is what the
                    // database enforces too.
                    canSubscribe: current.valueOrNull == null,
                    onSubscribe: () => _subscribe(context, ref, plan),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _subscribe(
    BuildContext context,
    WidgetRef ref,
    SubscriptionPlan plan,
  ) async {
    final result = await ref.read(paymentRepositoryProvider).subscribe(plan.id);
    if (!context.mounted) return;

    switch (result) {
      case Ok(:final value):
        ref.invalidate(mySubscriptionProvider);
        // Created past due: entitlement starts when the money lands, so the
        // payment sheet opens straight away.
        await _pay(context, ref, value);
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }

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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: SpdColors.surface,
        title: Text('Cancel subscription?', style: SpdText.headlineSmall),
        content: Text(
          'You keep your plan until '
          '${DateFormat('d MMMM').format(subscription.currentPeriodEnd)}, '
          'and it will not renew after that.',
          style: SpdText.bodyMedium.copyWith(color: SpdColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: SpdColors.danger),
            child: const Text('Cancel'),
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
        showSpdError(context, 'Your subscription will not renew.');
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
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        border: Border.all(
          color: needsPayment ? SpdColors.warning : SpdColors.success,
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
                ),
              ),
              Text(
                subscription.status.label,
                style: SpdText.labelLarge.copyWith(
                  color: needsPayment ? SpdColors.warning : SpdColors.success,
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
            style: SpdText.labelMedium.copyWith(color: SpdColors.textSecondary),
          ),
          const SizedBox(height: SpdSpacing.s16),
          if (needsPayment)
            SpdPrimaryButton(
              label: 'Pay GHS ${subscription.price.toStringAsFixed(2)}',
              height: 48,
              onPressed: onPay,
            )
          else
            OutlinedButton(
              onPressed: onCancel,
              child: const Text('Cancel subscription'),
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
  });

  final SubscriptionPlan plan;
  final bool isCurrent;
  final bool canSubscribe;
  final VoidCallback onSubscribe;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: SpdColors.neutral850,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                    ),
                    const SizedBox(height: SpdSpacing.s4),
                    Text(
                      plan.allowanceLabel,
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'GHS ${plan.price.toStringAsFixed(0)}',
                    style: SpdText.titleMedium.copyWith(fontSize: 24),
                  ),
                  Text(
                    'per ${plan.billingInterval}',
                    style: SpdText.labelSmall.copyWith(
                      color: SpdColors.textTertiary,
                    ),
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
              color: SpdColors.textSecondary,
            ),
          ),
          if (plan.features.isNotEmpty) ...[
            const SizedBox(height: SpdSpacing.s12),
            for (final feature in plan.features)
              Padding(
                padding: const EdgeInsets.only(bottom: SpdSpacing.s4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Symbols.check_circle,
                      fill: 1,
                      size: 18,
                      color: SpdColors.success,
                    ),
                    const SizedBox(width: SpdSpacing.s8),
                    Expanded(
                      child: Text(
                        feature,
                        style: SpdText.bodySmall.copyWith(
                          color: SpdColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: SpdSpacing.s16),
          SpdPrimaryButton(
            label: isCurrent ? 'Your current plan' : 'Choose ${plan.name}',
            height: 48,
            onPressed: isCurrent || !canSubscribe ? null : onSubscribe,
          ),
        ],
      ),
    );
  }
}
