import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/core.dart';
import '../data/payment_repository.dart';
import '../domain/payment_models.dart';

/// The mobile money authorisation prompt.
///
/// Follows the Figma "Comfirm payment" frame: the 316x141 card at radius 20 on
/// `#312f2f`, the authorisation line in 10/300, a rule at the foot and the
/// CANCEL and SEND pair in 14/700. It deliberately reads like the USSD prompt
/// a Ghanaian customer already knows, because that is what they are about to
/// approve on their handset.
///
/// After SEND the sheet waits on the payment row rather than closing
/// optimistically: the charge is only real once the provider settles it, and
/// pretending otherwise is how a customer ends up thinking they paid when they
/// did not.
Future<Payment?> showConfirmPaymentSheet(
  BuildContext context, {
  required double amount,
  String? pickupId,
  String? subscriptionId,
}) {
  return showModalBottomSheet<Payment>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    isDismissible: false,
    builder: (sheetContext) => _ConfirmPaymentSheet(
      amount: amount,
      pickupId: pickupId,
      subscriptionId: subscriptionId,
    ),
  );
}

class _ConfirmPaymentSheet extends ConsumerStatefulWidget {
  const _ConfirmPaymentSheet({
    required this.amount,
    this.pickupId,
    this.subscriptionId,
  });

  final double amount;
  final String? pickupId;
  final String? subscriptionId;

  @override
  ConsumerState<_ConfirmPaymentSheet> createState() =>
      _ConfirmPaymentSheetState();
}

class _ConfirmPaymentSheetState extends ConsumerState<_ConfirmPaymentSheet> {
  MobileMoneyWallet? _wallet;
  Payment? _payment;
  StreamSubscription<Payment>? _watch;
  bool _isSending = false;
  String? _error;

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  Future<void> _send() async {
    if (_wallet == null) {
      setState(() => _error = 'Choose a wallet to pay with.');
      return;
    }
    setState(() {
      _isSending = true;
      _error = null;
    });

    final result = await ref
        .read(paymentRepositoryProvider)
        .beginPayment(
          pickupId: widget.pickupId,
          subscriptionId: widget.subscriptionId,
          walletId: _wallet!.id,
        );
    if (!mounted) return;

    switch (result) {
      case Err(:final failure):
        setState(() {
          _isSending = false;
          _error = failure.message;
        });
        return;
      case Ok(:final value):
        await _authorise(value);
    }
  }

  /// Hands the charge to the provider, then waits on the row.
  ///
  /// Starting a charge and waiting was the whole flow before, and nothing in
  /// the system ever contacted a provider, so the wait could not end. If the
  /// provider cannot be reached the customer is told and SEND comes back,
  /// which is safe because `begin_payment` is idempotent and returns the same
  /// charge rather than billing again.
  Future<void> _authorise(Payment payment) async {
    final authorised = await ref
        .read(paymentRepositoryProvider)
        .authorisePayment(payment.id);
    if (!mounted) return;

    switch (authorised) {
      case Err(:final failure):
        setState(() {
          _isSending = false;
          _error = failure.message;
        });
      case Ok(:final value):
        setState(() {
          _payment = payment;
          _isSending = false;
        });
        _awaitSettlement(payment);
        if (value != null) {
          // Some providers approve on a page rather than on the handset. The
          // sheet stays open behind it, still watching the row, so the result
          // arrives whether or not the customer comes back to the app.
          await launchUrl(value, mode: LaunchMode.externalApplication);
        }
    }
  }

  /// Watches the payment row so the sheet reacts the moment the provider
  /// settles, rather than asking the customer to pull to refresh.
  void _awaitSettlement(Payment payment) {
    _watch?.cancel();
    _watch = ref
        .read(paymentRepositoryProvider)
        .watchPayment(payment.id)
        .listen((updated) {
          if (!mounted) return;
          setState(() => _payment = updated);
          if (updated.status.isSettled) {
            Navigator.of(context).pop(updated);
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    final wallets = ref.watch(walletsProvider);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: SpdSpacing.s24,
          right: SpdSpacing.s24,
          bottom: MediaQuery.viewInsetsOf(context).bottom + SpdSpacing.s24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_payment == null) ...[
              _WalletPicker(
                wallets: wallets,
                selected: _wallet,
                onSelect: (w) => setState(() {
                  _wallet = w;
                  _error = null;
                }),
              ),
              const SizedBox(height: SpdSpacing.s16),
            ],
            _AuthorisationCard(
              amount: widget.amount,
              wallet: _wallet,
              payment: _payment,
              isSending: _isSending,
              error: _error,
              onCancel: () => Navigator.of(context).pop(_payment),
              onSend: _send,
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletPicker extends ConsumerWidget {
  const _WalletPicker({
    required this.wallets,
    required this.selected,
    required this.onSelect,
  });

  final AsyncValue<List<MobileMoneyWallet>> wallets;
  final MobileMoneyWallet? selected;
  final ValueChanged<MobileMoneyWallet> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Select a wallet to pay with',
            style: SpdText.headlineSmall.copyWith(fontSize: 20),
          ),
          const SizedBox(height: SpdSpacing.s12),
          wallets.when(
            loading: () => Padding(
              padding: EdgeInsets.all(SpdSpacing.s16),
              child: CircularProgressIndicator(color: context.spd.textPrimary),
            ),
            error: (error, _) => Text(
              error is Failure ? error.message : 'Could not load your wallets.',
              style: SpdText.bodySmall.copyWith(color: context.spd.danger),
            ),
            data: (list) => list.isEmpty
                ? Text(
                    'Add a mobile money wallet in Settings to pay this way.',
                    style: SpdText.bodyMedium.copyWith(
                      color: context.spd.textSecondary,
                    ),
                  )
                // RadioGroup owns the selection now; the tiles just declare
                // their value, which is the current Flutter API.
                : RadioGroup<String>(
                    groupValue: selected?.id,
                    onChanged: (id) {
                      final chosen = list.where((w) => w.id == id).firstOrNull;
                      if (chosen != null) onSelect(chosen);
                    },
                    child: Column(
                      children: [
                        for (final wallet in list)
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: wallet.id,
                            activeColor: context.spd.textPrimary,
                            title: Text(
                              wallet.accountName.isEmpty
                                  ? wallet.provider.label
                                  : wallet.accountName,
                              style: SpdText.titleSmall,
                            ),
                            subtitle: Text(
                              '${wallet.provider.label}  ·  ${GhanaPhone.format(wallet.phone)}',
                              style: SpdText.labelMedium.copyWith(
                                color: context.spd.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The 316x141 authorisation card itself.
class _AuthorisationCard extends StatelessWidget {
  const _AuthorisationCard({
    required this.amount,
    required this.wallet,
    required this.payment,
    required this.isSending,
    required this.error,
    required this.onCancel,
    required this.onSend,
  });

  final double amount;
  final MobileMoneyWallet? wallet;
  final Payment? payment;
  final bool isSending;
  final String? error;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final settledOrWaiting = payment != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            settledOrWaiting
                ? _waitingCopy(payment!)
                : 'Authorize payment of ${amount.toStringAsFixed(2)} GHS'
                      '${wallet == null ? '' : ' from ${GhanaPhone.format(wallet!.phone)}'}'
                      ' to Starpoint Discard.',
            style: SpdText.labelSmall.copyWith(fontSize: 10, height: 1.6),
          ),
          if (error != null) ...[
            const SizedBox(height: SpdSpacing.s8),
            Text(
              error!,
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
            ),
          ],
          const SizedBox(height: SpdSpacing.s16),
          Container(
            height: 1,
            color: context.spd.textPrimary.withValues(alpha: 0.25),
          ),
          const SizedBox(height: SpdSpacing.s8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: onCancel,
                child: Text(
                  settledOrWaiting ? 'CLOSE' : 'CANCEL',
                  style: SpdText.labelLarge.copyWith(fontSize: 14),
                ),
              ),
              if (!settledOrWaiting)
                TextButton(
                  onPressed: isSending ? null : onSend,
                  child: isSending
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.spd.textPrimary,
                          ),
                        )
                      : Text(
                          'SEND',
                          style: SpdText.labelLarge.copyWith(fontSize: 14),
                        ),
                )
              else
                _WaitingIndicator(payment: payment!),
            ],
          ),
        ],
      ),
    );
  }

  static String _waitingCopy(Payment payment) => switch (payment.status) {
    PaymentStatus.processing =>
      'Approve the prompt on your handset to complete payment of '
          '${payment.amountLabel}. Reference ${payment.reference}.',
    PaymentStatus.paid =>
      'Payment of ${payment.amountLabel} received. Thank you.',
    PaymentStatus.failed =>
      payment.failureReason ??
          'That payment did not go through. Please try again.',
    _ => 'Reference ${payment.reference}.',
  };
}

class _WaitingIndicator extends StatelessWidget {
  const _WaitingIndicator({required this.payment});
  final Payment payment;

  @override
  Widget build(BuildContext context) {
    final (icon, colour) = switch (payment.status) {
      PaymentStatus.paid => (Symbols.check_circle, context.spd.success),
      PaymentStatus.failed => (Symbols.error, context.spd.danger),
      _ => (Symbols.hourglass_top, context.spd.warning),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: colour),
          const SizedBox(width: SpdSpacing.s8),
          Text(
            payment.status.label,
            style: SpdText.labelLarge.copyWith(fontSize: 14, color: colour),
          ),
        ],
      ),
    );
  }
}
