import 'package:latlong2/latlong.dart';

import '../../support/domain/support_models.dart';
import 'pickup_models.dart';

/// A job the system offered this rider, rather than one they went looking for.
///
/// The notification carries everything the offer card shows, so the sheet can
/// appear fully drawn. Fetching the detail on arrival would mean a blank sheet
/// on a weak connection, during the few seconds where the rider is deciding.
class JobOffer {
  const JobOffer({required this.notificationId, required this.job});

  final String notificationId;
  final NearbyJob job;

  /// Reads an offer out of a notification, or null if it is not one.
  ///
  /// Returns null rather than throwing on a malformed row: a notification the
  /// app cannot understand should be ignored, not crash the rider's screen
  /// while they are working.
  static JobOffer? fromNotification(AppNotification notification) {
    if (notification.category != NotificationCategory.jobOffer) return null;

    final data = notification.data;
    final id = data['pickup_id'];
    final scheduled = data['scheduled_for'];
    if (id is! String || scheduled is! String) return null;

    final when = DateTime.tryParse(scheduled);
    if (when == null) return null;

    return JobOffer(
      notificationId: notification.id,
      job: NearbyJob(
        id: id,
        reference: (data['reference'] as String?) ?? '',
        scheduledFor: when.toLocal(),
        totalPrice: (data['total_price'] as num?)?.toDouble() ?? 0,
        wasteType: (data['waste_type'] as String?) ?? '',
        binSize: (data['bin_size'] as String?) ?? '',
        locality: (data['locality'] as String?) ?? '',
        distanceMetres: (data['distance_m'] as num?)?.toDouble() ?? 0,
        position: switch ((data['lat'], data['lng'])) {
          (final num lat, final num lng) => LatLng(
            lat.toDouble(),
            lng.toDouble(),
          ),
          _ => null,
        },
      ),
    );
  }
}
