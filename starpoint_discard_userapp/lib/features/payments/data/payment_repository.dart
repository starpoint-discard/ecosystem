import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/core.dart';
import '../domain/payment_models.dart';

/// Payments, wallets, subscriptions and event plans.
///
/// The app starts a charge and then watches for the outcome. It never settles
/// one: `settle_payment` is closed to clients precisely because it is the call
/// that says money arrived. The provider integration lives in an Edge Function,
/// so swapping mobile money providers never touches this file.
class PaymentRepository {
  PaymentRepository(this._client);

  final SupabaseClient _client;

  // -- Wallets ---------------------------------------------------------------

  Future<Result<List<MobileMoneyWallet>>> loadWallets() => guard(() async {
    final rows =
        await _client
                .from('payment_methods')
                .select('id, provider, phone, account_name, is_default')
                .order('is_default', ascending: false)
                .order('created_at')
            as List;
    return rows
        .map((r) => MobileMoneyWallet.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  Future<Result<MobileMoneyWallet>> addWallet({
    required MomoProvider provider,
    required String phone,
    String accountName = '',
    bool makeDefault = false,
  }) => guard(() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const Failure(FailureKind.unauthorised, 'Sign in to add a wallet.');
    }

    final normalised = GhanaPhone.normalise(phone);
    if (normalised == null) {
      throw const Failure(
        FailureKind.validation,
        'Enter a Ghana number, for example 054 749 9601.',
      );
    }

    // Only one default is allowed by a unique index, so the previous one is
    // stood down first rather than letting the insert fail.
    if (makeDefault) {
      await _client
          .from('payment_methods')
          .update({'is_default': false})
          .eq('user_id', userId)
          .eq('is_default', true);
    }

    final row = await _client
        .from('payment_methods')
        .insert({
          'user_id': userId,
          'provider': provider.wireName,
          'phone': normalised,
          'account_name': accountName.trim(),
          'is_default': makeDefault,
        })
        .select()
        .single();
    return MobileMoneyWallet.fromRow(row);
  });

  Future<Result<void>> removeWallet(String id) =>
      guard(() => _client.from('payment_methods').delete().eq('id', id));

  // -- Payments --------------------------------------------------------------

  /// Starts a charge. Returns the payment in `processing`, which the app then
  /// watches until the provider settles it.
  Future<Result<Payment>> beginPayment({
    String? pickupId,
    String? subscriptionId,
    String? walletId,
  }) => guard(() async {
    final row =
        await _client.rpc(
              'begin_payment',
              params: {
                'p_pickup_id': pickupId,
                'p_subscription_id': subscriptionId,
                'p_payment_method_id': walletId,
              },
            )
            as Map<String, dynamic>;
    return Payment.fromRow(row);
  });

  /// Hands a started charge to the payment provider.
  ///
  /// Returns a checkout URL when the provider wants the customer to approve on
  /// a page, and null when it prompts their handset directly. The app never
  /// settles the charge either way: it keeps watching the payment row, and the
  /// provider's webhook is what moves it.
  ///
  /// Until provider keys are configured this fails with the function's own
  /// sentence saying payments are not switched on. That is the point. The sheet
  /// used to start a charge and then wait forever on a row nothing could
  /// settle, which reads to a customer as a payment in progress.
  Future<Result<Uri?>> authorisePayment(String paymentId) => guard(() async {
    final response = await _client.functions.invoke(
      'payments/initialize',
      body: {'payment_id': paymentId},
    );
    final url = (response.data as Map?)?['authorization_url'];
    return url is String && url.isNotEmpty ? Uri.tryParse(url) : null;
  });

  /// Emits whenever the payment row changes, which is how the app learns the
  /// provider settled without polling.
  Stream<Payment> watchPayment(String paymentId) => _client
      .from('payments')
      .stream(primaryKey: ['id'])
      .eq('id', paymentId)
      .map((rows) => Payment.fromRow(rows.first));

  Future<Result<List<Payment>>> loadPayments() => guard(() async {
    final rows =
        await _client
                .from('payments')
                .select(
                  'id, reference, status, method, amount, currency, pickup_id, '
                  'subscription_id, paid_at, created_at, failure_reason',
                )
                .order('created_at', ascending: false)
                .limit(100)
            as List;
    return rows.map((r) => Payment.fromRow(r as Map<String, dynamic>)).toList();
  });

  // -- Subscriptions ---------------------------------------------------------

  Future<Result<List<SubscriptionPlan>>> loadPlans() => guard(() async {
    final rows =
        await _client
                .from('subscription_plans')
                .select(
                  'id, slug, name, description, price, billing_interval, '
                  'pickups_included, features',
                )
                .eq('is_active', true)
                .order('sort_order')
            as List;
    return rows
        .map((r) => SubscriptionPlan.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  Future<Result<Subscription?>> loadMySubscription() => guard(() async {
    final row = await _client
        .from('subscriptions')
        .select(
          'id, plan_id, status, price, pickups_included, pickups_used, '
          'started_at, current_period_end, auto_renew, '
          'subscription_plans(name, slug)',
        )
        .inFilter('status', ['active', 'past_due'])
        .maybeSingle();
    return row == null ? null : Subscription.fromRow(row);
  });

  Future<Result<Subscription>> subscribe(String planId) => guard(() async {
    final row =
        await _client.rpc('subscribe', params: {'p_plan_id': planId})
            as Map<String, dynamic>;
    return Subscription.fromRow(row);
  });

  Future<Result<void>> cancelSubscription(String id) => guard(
    () => _client.rpc('cancel_subscription', params: {'p_subscription_id': id}),
  );

  // -- Event plans -----------------------------------------------------------

  Future<Result<EventPlan>> bookEventPlan({
    required String eventType,
    required String locationText,
    required DateTime startsAt,
    required String contactName,
    required String contactPhone,
    String description = '',
    DateTime? endsAt,
    int? attendees,
    double? latitude,
    double? longitude,
  }) => guard(() async {
    final phone = GhanaPhone.normalise(contactPhone);
    if (phone == null) {
      throw const Failure(
        FailureKind.validation,
        'Enter a Ghana contact number, for example 054 749 9601.',
      );
    }

    final row =
        await _client.rpc(
              'book_event_plan',
              params: {
                'p_event_type': eventType,
                'p_location_text': locationText,
                'p_starts_at': startsAt.toUtc().toIso8601String(),
                'p_contact_name': contactName,
                'p_contact_phone': phone,
                'p_description': description,
                'p_ends_at': endsAt?.toUtc().toIso8601String(),
                'p_attendees': attendees,
                // Only sent together: the function stores a point or nothing,
                // and half a coordinate pair would be worse than none.
                'p_lat': longitude == null ? null : latitude,
                'p_lng': latitude == null ? null : longitude,
              },
            )
            as Map<String, dynamic>;
    return EventPlan.fromRow(row);
  });

  Future<Result<List<EventPlan>>> loadEventPlans() => guard(() async {
    final rows =
        await _client
                .from('event_plans')
                .select(
                  'id, reference, event_type, description, location_text, starts_at, '
                  'ends_at, contact_name, contact_phone, status, quoted_price, created_at',
                )
                .order('created_at', ascending: false)
            as List;
    return rows
        .map((r) => EventPlan.fromRow(r as Map<String, dynamic>))
        .toList();
  });
}

final paymentRepositoryProvider = Provider<PaymentRepository>(
  (ref) => PaymentRepository(ref.watch(supabaseClientProvider)),
);

final walletsProvider = FutureProvider.autoDispose<List<MobileMoneyWallet>>((
  ref,
) async {
  final result = await ref.watch(paymentRepositoryProvider).loadWallets();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final plansProvider = FutureProvider<List<SubscriptionPlan>>((ref) async {
  final result = await ref.watch(paymentRepositoryProvider).loadPlans();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final mySubscriptionProvider = FutureProvider.autoDispose<Subscription?>((
  ref,
) async {
  final result = await ref
      .watch(paymentRepositoryProvider)
      .loadMySubscription();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final eventPlansProvider = FutureProvider.autoDispose<List<EventPlan>>((
  ref,
) async {
  final result = await ref.watch(paymentRepositoryProvider).loadEventPlans();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});
