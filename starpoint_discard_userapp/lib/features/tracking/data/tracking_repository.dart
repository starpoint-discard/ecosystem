import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/core.dart';
import '../../pickups/data/pickup_repository.dart';
import '../../pickups/domain/pickup_models.dart';

/// One frame of live tracking, as `pickup_tracking` returns it.
class TrackingSnapshot {
  const TrackingSnapshot({
    required this.status,
    this.riderName,
    this.riderPhone,
    this.riderRating,
    this.vehicleType,
    this.riderPosition,
    this.heading,
    this.distanceRemainingMetres = 0,
    this.durationRemainingSeconds = 0,
    this.eta,
    this.routePoints = const [],
    this.currentInstruction,
  });

  final PickupStatus status;
  final String? riderName;

  /// Only present while the job is live, by design: there is no reason to hold
  /// a rider's number once the work is done.
  final String? riderPhone;

  final double? riderRating;
  final String? vehicleType;
  final LatLng? riderPosition;
  final double? heading;
  final double distanceRemainingMetres;
  final int durationRemainingSeconds;
  final DateTime? eta;
  final List<LatLng> routePoints;
  final String? currentInstruction;

  bool get hasRider => riderPosition != null;

  factory TrackingSnapshot.fromRow(Map<String, dynamic> row) {
    final lat = (row['rider_lat'] as num?)?.toDouble();
    final lng = (row['rider_lng'] as num?)?.toDouble();
    final geometry = row['route_geometry'] as String?;

    return TrackingSnapshot(
      status: PickupStatus.fromName(row['status'] as String?),
      riderName: row['rider_name'] as String?,
      riderPhone: row['rider_phone'] as String?,
      riderRating: (row['rider_rating'] as num?)?.toDouble(),
      vehicleType: row['vehicle_type'] as String?,
      riderPosition: lat == null || lng == null ? null : LatLng(lat, lng),
      heading: (row['heading'] as num?)?.toDouble(),
      distanceRemainingMetres:
          (row['distance_remaining_m'] as num?)?.toDouble() ?? 0,
      durationRemainingSeconds:
          (row['duration_remaining_s'] as num?)?.toInt() ?? 0,
      eta: switch (row['eta']) {
        final String value => DateTime.tryParse(value)?.toLocal(),
        _ => null,
      },
      // The geometry is stored exactly as OSRM returned it, at precision 6,
      // so it decodes against the same numbers the ETA was computed from.
      routePoints: geometry == null
          ? const []
          : decodePolyline(geometry, precision: 6),
      currentInstruction: row['current_instruction'] as String?,
    );
  }
}

class TrackingRepository {
  TrackingRepository(this._ref);

  final Ref _ref;

  Future<Result<TrackingSnapshot?>> load(String pickupId) => guard(() async {
    final rows =
        await _ref
                .read(supabaseClientProvider)
                .rpc('pickup_tracking', params: {'p_pickup_id': pickupId})
            as List;
    if (rows.isEmpty) return null;
    return TrackingSnapshot.fromRow(rows.first as Map<String, dynamic>);
  });
}

final trackingRepositoryProvider = Provider<TrackingRepository>(
  TrackingRepository.new,
);

/// One pickup, refetched when invalidated.
final pickupProvider = FutureProvider.autoDispose.family<Pickup, String>((
  ref,
  id,
) async {
  final result = await ref.watch(pickupRepositoryProvider).loadPickup(id);
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

/// Live tracking for one pickup.
///
/// `trip_progress` is in the Realtime publication, so a change to the rider's
/// position wakes this stream and it re-reads the tracking view. Reading the
/// view rather than the raw row keeps the joins, the phone number rule and the
/// current instruction in one place in the database.
final trackingProvider = StreamProvider.autoDispose
    .family<TrackingSnapshot?, String>((ref, pickupId) async* {
      final client = ref.watch(supabaseClientProvider);
      final repository = ref.watch(trackingRepositoryProvider);

      Future<TrackingSnapshot?> read() async {
        final result = await repository.load(pickupId);
        return result.valueOrNull;
      }

      yield await read();

      await for (final _
          in client
              .from('trip_progress')
              .stream(primaryKey: ['pickup_id'])
              .eq('pickup_id', pickupId)) {
        yield await read();
      }
    });
