/// Notification, issue report and content types.
library;

enum NotificationCategory {
  general,
  pickup,
  payment,
  subscription,
  account,
  promo,

  /// A job offered to this rider because they were near it and online.
  ///
  /// Kept apart from [pickup] because it is something to act on within a
  /// minute or two rather than news to read later, and the two are presented
  /// completely differently.
  jobOffer;

  static NotificationCategory fromName(String? value) => switch (value) {
    'pickup' => NotificationCategory.pickup,
    'payment' => NotificationCategory.payment,
    'subscription' => NotificationCategory.subscription,
    'account' => NotificationCategory.account,
    'promo' => NotificationCategory.promo,
    'job_offer' => NotificationCategory.jobOffer,
    _ => NotificationCategory.general,
  };
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.createdAt,
    this.data = const {},
    this.readAt,
  });

  final String id;
  final String title;
  final String body;
  final NotificationCategory category;
  final DateTime createdAt;

  /// Where tapping should land, for example `{'pickup_id': '...'}`.
  final Map<String, dynamic> data;

  final DateTime? readAt;

  bool get isRead => readAt != null;

  String? get pickupId => data['pickup_id'] as String?;

  /// Relative age, as a notification list reads better than a timestamp.
  String get ageLabel {
    final age = DateTime.now().difference(createdAt);
    if (age.inMinutes < 1) return 'just now';
    if (age.inMinutes < 60) return '${age.inMinutes}m ago';
    if (age.inHours < 24) return '${age.inHours}h ago';
    if (age.inDays < 7) return '${age.inDays}d ago';
    return '${(age.inDays / 7).floor()}w ago';
  }

  factory AppNotification.fromRow(Map<String, dynamic> row) => AppNotification(
    id: row['id'] as String,
    title: (row['title'] as String?) ?? '',
    body: (row['body'] as String?) ?? '',
    category: NotificationCategory.fromName(row['category'] as String?),
    createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
    data: (row['data'] as Map<String, dynamic>?) ?? const {},
    readAt: switch (row['read_at']) {
      final String value => DateTime.tryParse(value)?.toLocal(),
      _ => null,
    },
  );
}

enum IssueStatus {
  open,
  inProgress,
  resolved,
  closed;

  static IssueStatus fromName(String? value) => switch (value) {
    'in_progress' => IssueStatus.inProgress,
    'resolved' => IssueStatus.resolved,
    'closed' => IssueStatus.closed,
    _ => IssueStatus.open,
  };

  String get label => switch (this) {
    IssueStatus.open => 'Open',
    IssueStatus.inProgress => 'Being looked at',
    IssueStatus.resolved => 'Resolved',
    IssueStatus.closed => 'Closed',
  };
}

class IssueReport {
  const IssueReport({
    required this.id,
    required this.reference,
    required this.body,
    required this.status,
    required this.createdAt,
    this.subject = '',
    this.resolution,
    this.resolvedAt,
  });

  final String id;
  final String reference;
  final String body;
  final IssueStatus status;
  final DateTime createdAt;
  final String subject;
  final String? resolution;
  final DateTime? resolvedAt;

  factory IssueReport.fromRow(Map<String, dynamic> row) => IssueReport(
    id: row['id'] as String,
    reference: (row['reference'] as String?) ?? '',
    body: (row['body'] as String?) ?? '',
    status: IssueStatus.fromName(row['status'] as String?),
    createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
    subject: (row['subject'] as String?) ?? '',
    resolution: row['resolution'] as String?,
    resolvedAt: switch (row['resolved_at']) {
      final String value => DateTime.tryParse(value)?.toLocal(),
      _ => null,
    },
  );
}

class ContentPage {
  const ContentPage({
    required this.slug,
    required this.title,
    required this.body,
    this.audience = 'all',
    this.version = 1,
  });

  final String slug;
  final String title;
  final String body;
  final String audience;
  final int version;

  factory ContentPage.fromRow(Map<String, dynamic> row) => ContentPage(
    slug: row['slug'] as String,
    title: (row['title'] as String?) ?? '',
    body: (row['body'] as String?) ?? '',
    audience: (row['audience'] as String?) ?? 'all',
    version: (row['version'] as num?)?.toInt() ?? 1,
  );
}

/// A waste stream as the Waste Types reference screen presents it.
class WasteTypeInfo {
  const WasteTypeInfo({
    required this.slug,
    required this.name,
    required this.description,
    required this.accentColor,
  });

  final String slug;
  final String name;
  final String description;
  final String accentColor;

  factory WasteTypeInfo.fromRow(Map<String, dynamic> row) => WasteTypeInfo(
    slug: row['slug'] as String,
    name: (row['name'] as String?) ?? '',
    description: (row['description'] as String?) ?? '',
    accentColor: (row['accent_color'] as String?) ?? '#ffffff',
  );
}
