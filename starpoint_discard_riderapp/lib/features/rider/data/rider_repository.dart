import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';

/// The rider's own row, and how they are doing.
///
/// These used to live inside two different screens, and two of them read the
/// same `rider_profiles` row with slightly different column lists. That was
/// tolerable while each screen was pushed on its own; inside a tab shell every
/// tab stays mounted, so both would have fetched the same row on every start.
/// One provider, one query.

/// Verification state, vehicle, online flag and headline counters.
final riderProfileProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((
  ref,
) async {
  // Depending on the profile means this refetches after a sign in rather than
  // holding a previous rider's row.
  final user = await ref.watch(currentProfileProvider.future);
  if (user == null) return null;

  final client = ref.watch(supabaseClientProvider);
  return client
      .from('rider_profiles')
      .select(
        'id, status, vehicle_type, is_online, rating_average, '
        'completed_pickups, rejection_reason, '
        // Read by the dashboard and the jobs feed to tell "waiting on us" from
        // "waiting on you", which are different sentences to a rider.
        'id_document_path, licence_document_path',
      )
      .eq('id', user.id)
      .maybeSingle();
});

/// Everything the Earnings tab shows, over a rolling window.
///
/// `rider_performance` already existed in the database, was granted to
/// `authenticated`, and was covered by the backend suite. No screen had ever
/// called it, so a rider could not see a single figure about their own work.
/// This is the provider that was missing, not the query.
final riderPerformanceProvider = FutureProvider.autoDispose
    .family<RiderPerformance, int>((ref, days) async {
      final client = ref.watch(supabaseClientProvider);
      final rows =
          await client.rpc('rider_performance', params: {'p_days': days})
              as List;
      // The function returns a table, so an empty result means a rider with no
      // work yet rather than an error.
      return rows.isEmpty
          ? RiderPerformance.empty
          : RiderPerformance.fromRow(rows.first as Map<String, dynamic>);
    });

/// One window of a rider's performance.
class RiderPerformance {
  const RiderPerformance({
    required this.completed,
    required this.cancelled,
    required this.acceptanceRate,
    required this.distanceMetres,
    required this.gross,
    required this.net,
    required this.rating,
    required this.ratingCount,
  });

  final int completed;
  final int cancelled;

  /// 0 to 1, not a percentage, so the formatting decision stays in the UI.
  final double acceptanceRate;
  final double distanceMetres;
  final double gross;

  /// What actually reaches the rider, after commission.
  final double net;
  final double rating;
  final int ratingCount;

  static const empty = RiderPerformance(
    completed: 0,
    cancelled: 0,
    acceptanceRate: 0,
    distanceMetres: 0,
    gross: 0,
    net: 0,
    rating: 0,
    ratingCount: 0,
  );

  factory RiderPerformance.fromRow(Map<String, dynamic> row) {
    double number(Object? value) => (value as num?)?.toDouble() ?? 0;
    int count(Object? value) => (value as num?)?.toInt() ?? 0;

    return RiderPerformance(
      completed: count(row['completed_pickups']),
      cancelled: count(row['cancelled_pickups']),
      acceptanceRate: number(row['acceptance_rate']),
      distanceMetres: number(row['total_distance_m']),
      gross: number(row['gross_earnings']),
      net: number(row['net_earnings']),
      rating: number(row['rating_average']),
      ratingCount: count(row['rating_count']),
    );
  }
}
