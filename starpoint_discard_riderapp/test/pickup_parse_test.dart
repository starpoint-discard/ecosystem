import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/features/pickups/domain/pickup_models.dart';

/// Parsing a pickup row as PostgREST actually returns it.
///
/// A pickup that could be booked but never read back made three screens fail at
/// once: the notification opened onto "Something went wrong", and both Request
/// History and Manage Pickups showed "Could not load".
///
/// One defect caused all three. `_pickupSelect` asks for
/// `addresses(street, locality, region, location)`, with no `id`, but the
/// parser fed that map into `Address.fromRow`, which casts `id` non-nullably.
/// Every row threw a `TypeError`, `guard()` caught it with a bare `catch`, and
/// it reached the user as a server error.
///
/// Booking kept working because `create_pickup` returns a flat row with no
/// `addresses` key, so the crash only ever happened on the way back out. These
/// tests therefore use the exact embed shape rather than a convenient one: a
/// fixture that includes `id` would pass against the broken code and prove
/// nothing.
void main() {
  /// The shape `_pickupSelect` returns. Do not add keys it does not request.
  Map<String, dynamic> row({
    Map<String, dynamic>? addresses = const {
      'street': 'Oxford Street',
      'locality': 'Osu',
      'region': 'Greater Accra',
      'location': 'SRID=4326;POINT(-0.187 5.6037)',
    },
    Map<String, dynamic>? rider,
    String? riderId,
  }) => {
    'id': '7b1f8c2e-0000-4000-8000-000000000001',
    'reference': 'SPD-5B5AF0',
    'status': 'claimed',
    'scheduled_for': '2026-08-20T09:30:00Z',
    'total_price': 45.5,
    'payment_method': 'mobile_money',
    'location': 'SRID=4326;POINT(-0.187 5.6037)',
    'notes': 'Gate is blue',
    'created_at': '2026-08-17T08:00:00Z',
    'rider_id': riderId,
    'waste_types': {'name': 'Household Waste'},
    'bin_sizes': {'name': 'Medium'},
    'addresses': addresses,
    'rider': rider,
  };

  group('Pickup.fromRow', () {
    test('parses the embed that the select actually asks for', () {
      // The regression. Before the fix this threw:
      //   type 'Null' is not a subtype of type 'String' in type cast
      final pickup = Pickup.fromRow(row());

      expect(pickup.reference, 'SPD-5B5AF0');
      expect(pickup.status, PickupStatus.claimed);
      expect(pickup.wasteTypeName, 'Household Waste');
      expect(pickup.binSizeName, 'Medium');
    });

    test('builds the address summary without needing an id', () {
      final pickup = Pickup.fromRow(row());

      // The summary is the only thing the pickup ever wanted from the address,
      // which is why constructing a whole Address here was the mistake.
      expect(pickup.addressSummary, 'Oxford Street, Osu, Greater Accra');
    });

    test('skips blank address parts rather than leaving empty commas', () {
      final pickup = Pickup.fromRow(
        row(
          addresses: const {
            'street': '',
            'locality': 'Osu',
            'region': '',
            'location': null,
          },
        ),
      );

      expect(pickup.addressSummary, 'Osu');
    });

    test('falls back when the address carries nothing usable', () {
      final pickup = Pickup.fromRow(
        row(
          addresses: const {
            'street': '',
            'locality': '',
            'region': '',
            'location': null,
          },
        ),
      );

      // A pin with no street still has to read as something.
      expect(pickup.addressSummary, 'Dropped pin');
    });

    test('survives a pickup with no address embed at all', () {
      // create_pickup returns a flat row, so this path has to keep working.
      final pickup = Pickup.fromRow(row(addresses: null));

      expect(pickup.addressSummary, '');
      expect(pickup.reference, 'SPD-5B5AF0');
    });

    test('reads the rider name out of the nested profile', () {
      final pickup = Pickup.fromRow(
        row(
          riderId: '7b1f8c2e-0000-4000-8000-000000000002',
          rider: const {
            'profiles': {'full_name': 'Kwame Mensah'},
          },
        ),
      );

      expect(pickup.riderName, 'Kwame Mensah');
      expect(pickup.riderId, '7b1f8c2e-0000-4000-8000-000000000002');
    });

    test('leaves the rider unset while the job is unclaimed', () {
      final pickup = Pickup.fromRow(row());

      expect(pickup.riderName, isNull);
      expect(pickup.riderId, isNull);
    });

    test('reads the pickup position from the EWKT point', () {
      final pickup = Pickup.fromRow(row());

      expect(pickup.position.latitude, closeTo(5.6037, 0.0001));
      expect(pickup.position.longitude, closeTo(-0.187, 0.0001));
    });
  });

  group('Address.fromRow', () {
    test('still requires an id, because a saved address always has one', () {
      // Kept strict deliberately. This parses reads of the addresses table,
      // where a row without an id would mean something is genuinely wrong.
      final address = Address.fromRow(const {
        'id': '7b1f8c2e-0000-4000-8000-000000000003',
        'label': 'Home',
        'street': 'Oxford Street',
        'locality': 'Osu',
        'region': 'Greater Accra',
        'location': 'SRID=4326;POINT(-0.187 5.6037)',
        'is_default': true,
      });

      expect(address.id, '7b1f8c2e-0000-4000-8000-000000000003');
      expect(address.isDefault, isTrue);
      expect(address.summary, 'Oxford Street, Osu, Greater Accra');
    });
  });
}
