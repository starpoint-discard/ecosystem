/// Payment, subscription and event plan types.
library;

/// Ghana's mobile money networks, as the Confirm payment screens list them.
enum MomoProvider {
  mtn('mtn', 'MTN MoMo'),
  telecel('telecel', 'Telecel Cash'),
  airteltigo('airteltigo', 'AirtelTigo Money');

  const MomoProvider(this.wireName, this.label);

  final String wireName;
  final String label;

  static MomoProvider fromName(String? value) => switch (value) {
        'telecel' => MomoProvider.telecel,
        'airteltigo' => MomoProvider.airteltigo,
        _ => MomoProvider.mtn,
      };

  /// Ghanaian mobile prefixes, used to preselect the likely network so the
  /// customer does not have to know which one their number belongs to.
  static MomoProvider? guessFromPhone(String e164) {
    if (e164.length < 6) return null;
    return switch (e164.substring(4, 6)) {
      '24' || '54' || '55' || '59' => MomoProvider.mtn,
      '20' || '50' => MomoProvider.telecel,
      '27' || '57' || '26' || '56' => MomoProvider.airteltigo,
      _ => null,
    };
  }
}

class MobileMoneyWallet {
  const MobileMoneyWallet({
    required this.id,
    required this.provider,
    required this.phone,
    this.accountName = '',
    this.isDefault = false,
  });

  final String id;
  final MomoProvider provider;
  final String phone;
  final String accountName;
  final bool isDefault;

  factory MobileMoneyWallet.fromRow(Map<String, dynamic> row) => MobileMoneyWallet(
        id: row['id'] as String,
        provider: MomoProvider.fromName(row['provider'] as String?),
        phone: row['phone'] as String,
        accountName: (row['account_name'] as String?) ?? '',
        isDefault: (row['is_default'] as bool?) ?? false,
      );
}

enum PaymentStatus {
  pending,
  processing,
  paid,
  failed,
  refunded,
  cancelled;

  static PaymentStatus fromName(String? value) => switch (value) {
        'processing' => PaymentStatus.processing,
        'paid' => PaymentStatus.paid,
        'failed' => PaymentStatus.failed,
        'refunded' => PaymentStatus.refunded,
        'cancelled' => PaymentStatus.cancelled,
        _ => PaymentStatus.pending,
      };

  String get label => switch (this) {
        PaymentStatus.pending => 'Awaiting payment',
        PaymentStatus.processing => 'Waiting for approval',
        PaymentStatus.paid => 'Paid',
        PaymentStatus.failed => 'Failed',
        PaymentStatus.refunded => 'Refunded',
        PaymentStatus.cancelled => 'Cancelled',
      };

  /// While processing, the customer is expected to approve on their handset,
  /// so the screen waits rather than offering another action.
  bool get isSettled => switch (this) {
        PaymentStatus.paid || PaymentStatus.refunded => true,
        _ => false,
      };

  bool get isRetryable => switch (this) {
        PaymentStatus.failed || PaymentStatus.cancelled => true,
        _ => false,
      };
}

class Payment {
  const Payment({
    required this.id,
    required this.reference,
    required this.status,
    required this.amount,
    this.currency = 'GHS',
    this.method,
    this.pickupId,
    this.subscriptionId,
    this.failureReason,
    this.paidAt,
    this.createdAt,
  });

  final String id;
  final String reference;
  final PaymentStatus status;
  final double amount;
  final String currency;
  final String? method;
  final String? pickupId;
  final String? subscriptionId;
  final String? failureReason;
  final DateTime? paidAt;
  final DateTime? createdAt;

  String get amountLabel => 'GHS ${amount.toStringAsFixed(2)}';

  factory Payment.fromRow(Map<String, dynamic> row) => Payment(
        id: row['id'] as String,
        reference: (row['reference'] as String?) ?? '',
        status: PaymentStatus.fromName(row['status'] as String?),
        amount: (row['amount'] as num?)?.toDouble() ?? 0,
        currency: (row['currency'] as String?) ?? 'GHS',
        method: row['method'] as String?,
        pickupId: row['pickup_id'] as String?,
        subscriptionId: row['subscription_id'] as String?,
        failureReason: row['failure_reason'] as String?,
        paidAt: switch (row['paid_at']) {
          final String value => DateTime.tryParse(value)?.toLocal(),
          _ => null,
        },
        createdAt: switch (row['created_at']) {
          final String value => DateTime.tryParse(value)?.toLocal(),
          _ => null,
        },
      );
}

class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    required this.price,
    required this.billingInterval,
    required this.pickupsIncluded,
    this.features = const [],
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final double price;
  final String billingInterval;

  /// Zero means unlimited, which is how the Premium plan is described.
  final int pickupsIncluded;

  final List<String> features;

  bool get isUnlimited => pickupsIncluded == 0;

  String get allowanceLabel =>
      isUnlimited ? 'Unlimited pickups' : '$pickupsIncluded pickups a $billingInterval';

  factory SubscriptionPlan.fromRow(Map<String, dynamic> row) => SubscriptionPlan(
        id: row['id'] as String,
        slug: row['slug'] as String,
        name: row['name'] as String,
        description: (row['description'] as String?) ?? '',
        price: (row['price'] as num).toDouble(),
        billingInterval: (row['billing_interval'] as String?) ?? 'month',
        pickupsIncluded: (row['pickups_included'] as num?)?.toInt() ?? 0,
        features: switch (row['features']) {
          final List list => list.map((e) => e.toString()).toList(),
          _ => const [],
        },
      );
}

enum SubscriptionStatus {
  active,
  pastDue,
  cancelled,
  expired;

  static SubscriptionStatus fromName(String? value) => switch (value) {
        'past_due' => SubscriptionStatus.pastDue,
        'cancelled' => SubscriptionStatus.cancelled,
        'expired' => SubscriptionStatus.expired,
        _ => SubscriptionStatus.active,
      };

  String get label => switch (this) {
        SubscriptionStatus.active => 'Active',
        SubscriptionStatus.pastDue => 'Awaiting payment',
        SubscriptionStatus.cancelled => 'Cancelled',
        SubscriptionStatus.expired => 'Expired',
      };
}

class Subscription {
  const Subscription({
    required this.id,
    required this.planId,
    required this.status,
    required this.price,
    required this.pickupsIncluded,
    required this.pickupsUsed,
    required this.currentPeriodEnd,
    this.planName = '',
    this.autoRenew = true,
  });

  final String id;
  final String planId;
  final SubscriptionStatus status;
  final double price;
  final int pickupsIncluded;
  final int pickupsUsed;
  final DateTime currentPeriodEnd;
  final String planName;
  final bool autoRenew;

  bool get isUnlimited => pickupsIncluded == 0;
  int get pickupsRemaining =>
      isUnlimited ? -1 : (pickupsIncluded - pickupsUsed).clamp(0, pickupsIncluded);

  /// Only an active subscription inside its period actually covers a booking,
  /// which is the same condition `create_pickup` applies.
  bool get coversBookings =>
      status == SubscriptionStatus.active &&
      currentPeriodEnd.isAfter(DateTime.now()) &&
      (isUnlimited || pickupsUsed < pickupsIncluded);

  factory Subscription.fromRow(Map<String, dynamic> row) {
    final plan = row['subscription_plans'] as Map<String, dynamic>?;
    return Subscription(
      id: row['id'] as String,
      planId: row['plan_id'] as String,
      status: SubscriptionStatus.fromName(row['status'] as String?),
      price: (row['price'] as num?)?.toDouble() ?? 0,
      pickupsIncluded: (row['pickups_included'] as num?)?.toInt() ?? 0,
      pickupsUsed: (row['pickups_used'] as num?)?.toInt() ?? 0,
      currentPeriodEnd: DateTime.parse(row['current_period_end'] as String).toLocal(),
      planName: (plan?['name'] as String?) ?? '',
      autoRenew: (row['auto_renew'] as bool?) ?? true,
    );
  }
}

class EventPlan {
  const EventPlan({
    required this.id,
    required this.reference,
    required this.eventType,
    required this.locationText,
    required this.startsAt,
    required this.contactName,
    required this.contactPhone,
    required this.status,
    this.description = '',
    this.endsAt,
    this.quotedPrice,
    this.createdAt,
  });

  final String id;
  final String reference;
  final String eventType;
  final String locationText;
  final DateTime startsAt;
  final String contactName;
  final String contactPhone;
  final String status;
  final String description;
  final DateTime? endsAt;
  final double? quotedPrice;
  final DateTime? createdAt;

  String get statusLabel => switch (status) {
        'quoted' => 'Quoted',
        'confirmed' => 'Confirmed',
        'completed' => 'Completed',
        'cancelled' => 'Cancelled',
        _ => 'Awaiting quote',
      };

  factory EventPlan.fromRow(Map<String, dynamic> row) => EventPlan(
        id: row['id'] as String,
        reference: (row['reference'] as String?) ?? '',
        eventType: (row['event_type'] as String?) ?? '',
        locationText: (row['location_text'] as String?) ?? '',
        startsAt: DateTime.parse(row['starts_at'] as String).toLocal(),
        contactName: (row['contact_name'] as String?) ?? '',
        contactPhone: (row['contact_phone'] as String?) ?? '',
        status: (row['status'] as String?) ?? 'requested',
        description: (row['description'] as String?) ?? '',
        endsAt: switch (row['ends_at']) {
          final String value => DateTime.tryParse(value)?.toLocal(),
          _ => null,
        },
        quotedPrice: (row['quoted_price'] as num?)?.toDouble(),
        createdAt: switch (row['created_at']) {
          final String value => DateTime.tryParse(value)?.toLocal(),
          _ => null,
        },
      );
}
