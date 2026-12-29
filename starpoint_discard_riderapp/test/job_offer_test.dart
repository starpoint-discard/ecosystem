import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/features/pickups/domain/job_offer.dart';
import 'package:starpoint_discard_riderapp/features/support/domain/support_models.dart';

/// Reading a job offer off the notification that carries it.
///
/// The offer arrives as a `job_offer` notification whose `data` holds
/// everything the card shows, so the sheet can appear fully drawn. Fetching
/// the detail on arrival would mean a blank sheet on a weak connection during
/// the few seconds the rider is deciding.
///
/// The rules that matter here are about what happens when the row is not what
/// the app expects. A rider is working while this parses, so a malformed
/// notification has to be ignored, never thrown.
AppNotification _notification({
  String category = 'job_offer',
  Map<String, dynamic>? data,
}) => AppNotification(
  id: 'note-1',
  title: 'New pickup nearby',
  body: 'Household Waste in Nima, GHS 40.00',
  category: NotificationCategory.fromName(category),
  createdAt: DateTime(2026, 11, 4, 9),
  data:
      data ??
      const {
        'pickup_id': 'pickup-1',
        'reference': 'SPD-0001',
        'waste_type': 'Household Waste',
        'bin_size': 'Small (120L)',
        'locality': 'Nima',
        'total_price': 40.0,
        'scheduled_for': '2026-11-04T07:00:00Z',
        'distance_m': 10800,
      },
);

void main() {
  group('a well formed offer', () {
    test('becomes a job the card can render without another request', () {
      final offer = JobOffer.fromNotification(_notification());

      expect(offer, isNotNull);
      expect(offer!.notificationId, 'note-1');
      expect(offer.job.id, 'pickup-1');
      expect(offer.job.wasteType, 'Household Waste');
      expect(offer.job.binSize, 'Small (120L)');
      expect(offer.job.locality, 'Nima');
      expect(offer.job.totalPrice, 40.0);
      expect(offer.job.distanceMetres, 10800);
      expect(offer.job.distanceLabel, isNotEmpty);
    });

    test('keeps the schedule in local time, as every other screen does', () {
      final offer = JobOffer.fromNotification(_notification())!;
      expect(offer.job.scheduledFor.isUtc, isFalse);
      expect(offer.job.scheduledFor.toUtc(), DateTime.utc(2026, 11, 4, 7));
    });

    test('a price sent as an integer still reads as money', () {
      // Postgres numeric can come back either way depending on the value.
      final offer = JobOffer.fromNotification(
        _notification(
          data: const {
            'pickup_id': 'pickup-1',
            'scheduled_for': '2026-11-04T07:00:00Z',
            'total_price': 40,
          },
        ),
      );
      expect(offer!.job.totalPrice, 40.0);
    });
  });

  group('anything else is ignored rather than thrown', () {
    test('a notification of another kind is not an offer', () {
      for (final category in ['pickup', 'payment', 'general', 'promo']) {
        expect(
          JobOffer.fromNotification(_notification(category: category)),
          isNull,
          reason: category,
        );
      }
    });

    test('an offer with no pickup id is dropped', () {
      expect(
        JobOffer.fromNotification(
          _notification(data: const {'scheduled_for': '2026-11-04T07:00:00Z'}),
        ),
        isNull,
      );
    });

    test('an unparseable date is dropped rather than guessed', () {
      // A job shown at the wrong time is worse than a job not shown: a rider
      // turns up on the wrong day for it.
      expect(
        JobOffer.fromNotification(
          _notification(
            data: const {
              'pickup_id': 'pickup-1',
              'scheduled_for': 'sometime tuesday',
            },
          ),
        ),
        isNull,
      );
    });

    test('empty data is dropped', () {
      expect(JobOffer.fromNotification(_notification(data: const {})), isNull);
    });

    test('missing optional fields fall back instead of failing', () {
      final offer = JobOffer.fromNotification(
        _notification(
          data: const {
            'pickup_id': 'pickup-1',
            'scheduled_for': '2026-11-04T07:00:00Z',
          },
        ),
      );
      expect(offer, isNotNull);
      expect(offer!.job.wasteType, '');
      expect(offer.job.totalPrice, 0);
      expect(offer.job.distanceMetres, 0);
    });
  });

  group('the category', () {
    test('maps the wire name the database writes', () {
      expect(
        NotificationCategory.fromName('job_offer'),
        NotificationCategory.jobOffer,
      );
    });

    test('an unknown category is general, not an offer to accept', () {
      // Treating something unrecognised as a job offer would put a sheet with
      // an Accept button in front of a rider for no reason.
      expect(
        NotificationCategory.fromName('something_new'),
        NotificationCategory.general,
      );
    });
  });
}
