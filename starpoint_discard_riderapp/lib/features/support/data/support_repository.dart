import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/core.dart';
import '../domain/support_models.dart';

/// Notifications, issue reports and editable content.
class SupportRepository {
  SupportRepository(this._client);

  final SupabaseClient _client;

  // -- Notifications ---------------------------------------------------------

  Future<Result<List<AppNotification>>> loadNotifications() => guard(() async {
    final rows =
        await _client
                .from('notifications')
                .select('id, title, body, category, data, read_at, created_at')
                .order('created_at', ascending: false)
                .limit(100)
            as List;
    return rows
        .map((r) => AppNotification.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  /// New rows arrive over Realtime, so the bell updates without polling.
  Stream<List<AppNotification>> watchNotifications() {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const Stream.empty();

    return _client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(100)
        .map((rows) => rows.map(AppNotification.fromRow).toList());
  }

  /// Marks the caller's unread notifications read. The database scopes this to
  /// the caller, so no id list can be used to touch someone else's rows.
  Future<Result<int>> markRead({List<String>? ids}) => guard(() async {
    final count = await _client.rpc(
      'mark_notifications_read',
      params: {'p_ids': ids},
    );
    return (count as num?)?.toInt() ?? 0;
  });

  // -- Report an Issue Form --------------------------------------------------

  Future<Result<IssueReport>> reportIssue({
    required String body,
    String subject = '',
    String? pickupId,
    List<String> attachmentPaths = const [],
  }) => guard(() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw const Failure(
        FailureKind.unauthorised,
        'Sign in to report an issue.',
      );
    }
    if (body.trim().isEmpty) {
      throw const Failure(
        FailureKind.validation,
        'Describe the issue so we can help.',
      );
    }

    final row = await _client
        .from('issue_reports')
        .insert({
          'user_id': userId,
          'subject': subject.trim(),
          'body': body.trim(),
          'pickup_id': pickupId,
          'attachment_paths': attachmentPaths,
        })
        .select()
        .single();
    return IssueReport.fromRow(row);
  });

  Future<Result<List<IssueReport>>> loadIssues() => guard(() async {
    final rows =
        await _client
                .from('issue_reports')
                .select(
                  'id, reference, subject, body, status, resolution, created_at, resolved_at',
                )
                .order('created_at', ascending: false)
            as List;
    return rows
        .map((r) => IssueReport.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  // -- Content ---------------------------------------------------------------

  Future<Result<List<ContentPage>>> loadContentPages() => guard(() async {
    final rows =
        await _client
                .from('content_pages')
                .select('slug, title, body, audience, version, updated_at')
                .eq('is_published', true)
                .order('slug')
            as List;
    return rows
        .map((r) => ContentPage.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  /// The four waste streams with their copy and tints, as the Waste Types
  /// screen shows them.
  Future<Result<List<WasteTypeInfo>>> loadWasteTypes() => guard(() async {
    final rows =
        await _client
                .from('waste_types')
                .select('slug, name, description, accent_color')
                .eq('is_active', true)
                .order('sort_order')
            as List;
    return rows
        .map((r) => WasteTypeInfo.fromRow(r as Map<String, dynamic>))
        .toList();
  });

  Future<Result<Map<String, dynamic>>> loadSettings() => guard(() async {
    final rows =
        await _client.from('app_settings').select('key, value') as List;
    return {
      for (final row in rows.cast<Map<String, dynamic>>())
        row['key'] as String: (row['value'] as Map<String, dynamic>?)?['value'],
    };
  });
}

final supportRepositoryProvider = Provider<SupportRepository>(
  (ref) => SupportRepository(ref.watch(supabaseClientProvider)),
);

/// Live notification list, streamed rather than polled.
final notificationsProvider = StreamProvider.autoDispose<List<AppNotification>>(
  (ref) => ref.watch(supportRepositoryProvider).watchNotifications(),
);

/// Unread count for the bell badge.
final unreadCountProvider = Provider.autoDispose<int>((ref) {
  final notifications =
      ref.watch(notificationsProvider).valueOrNull ?? const [];
  return notifications.where((n) => !n.isRead).length;
});

final issuesProvider = FutureProvider.autoDispose<List<IssueReport>>((
  ref,
) async {
  final result = await ref.watch(supportRepositoryProvider).loadIssues();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final wasteTypeInfoProvider = FutureProvider<List<WasteTypeInfo>>((ref) async {
  final result = await ref.watch(supportRepositoryProvider).loadWasteTypes();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final appSettingsProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final result = await ref.watch(supportRepositoryProvider).loadSettings();
  return switch (result) {
    Ok(:final value) => value,
    Err() => const {},
  };
});
