import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:starpoint_discard_userapp/core/core.dart';

void main() {
  // Two real Accra locations, roughly 9.4 km apart.
  const accraCentral = LatLng(5.5560, -0.1969);
  const dansoman = LatLng(5.5400, -0.2800);

  group('distanceMetres', () {
    test('is zero for the same point', () {
      expect(distanceMetres(accraCentral, accraCentral), closeTo(0, 0.001));
    });

    test('matches a known separation', () {
      // Haversine over these coordinates gives about 9.4 km.
      expect(distanceMetres(accraCentral, dansoman), closeTo(9400, 400));
    });

    test('is symmetric', () {
      expect(
        distanceMetres(accraCentral, dansoman),
        closeTo(distanceMetres(dansoman, accraCentral), 0.001),
      );
    });

    test('handles a one degree step near the equator', () {
      // A degree of latitude is close to 111 km anywhere on the globe.
      expect(
        distanceMetres(const LatLng(0, 0), const LatLng(1, 0)),
        closeTo(111195, 200),
      );
    });
  });

  group('bearingDegrees', () {
    test('due north is 0', () {
      expect(
        bearingDegrees(const LatLng(0, 0), const LatLng(1, 0)),
        closeTo(0, 0.5),
      );
    });

    test('due east is 90', () {
      expect(
        bearingDegrees(const LatLng(0, 0), const LatLng(0, 1)),
        closeTo(90, 0.5),
      );
    });

    test('due south is 180', () {
      expect(
        bearingDegrees(const LatLng(1, 0), const LatLng(0, 0)),
        closeTo(180, 0.5),
      );
    });

    test('always falls within 0 to 360', () {
      final bearing = bearingDegrees(const LatLng(0, 0), const LatLng(-1, -1));
      expect(bearing, inInclusiveRange(0, 360));
    });
  });

  group('DigitalAddress', () {
    test('accepts valid Ghana Post GPS codes', () {
      for (final code in ['GA-183-9425', 'AK-039-5028', 'GA-1234-5678']) {
        expect(DigitalAddress.isValid(code), isTrue, reason: code);
      }
    });

    test('normalises case, spaces and en dashes before validating', () {
      expect(DigitalAddress.isValid('ga-183-9425'), isTrue);
      expect(DigitalAddress.isValid(' GA - 183 - 9425 '), isTrue);
      expect(
        DigitalAddress.normalise('ga 183 9425'.replaceAll(' ', '-')),
        'GA-183-9425',
      );
    });

    test('rejects malformed codes', () {
      for (final code in [
        'GA-18-9425',
        'G-183-9425',
        'GA-183-942',
        '1834-9425',
        '',
      ]) {
        expect(DigitalAddress.isValid(code), isFalse, reason: '"$code"');
      }
    });
  });

  group('decodePolyline', () {
    test('decodes the canonical precision 5 example', () {
      // Google's documented sample decodes to three known points.
      final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(points, hasLength(3));
      expect(points[0].latitude, closeTo(38.5, 0.00001));
      expect(points[0].longitude, closeTo(-120.2, 0.00001));
      expect(points[2].latitude, closeTo(43.252, 0.00001));
      expect(points[2].longitude, closeTo(-126.453, 0.00001));
    });

    test('returns nothing for an empty geometry', () {
      expect(decodePolyline(''), isEmpty);
    });

    test('honours precision 6, which is what Mapbox is asked for', () {
      // The same encoded string at precision 6 yields coordinates ten times smaller.
      final p5 = decodePolyline('_p~iF~ps|U');
      final p6 = decodePolyline('_p~iF~ps|U', precision: 6);
      expect(p6.first.latitude, closeTo(p5.first.latitude / 10, 0.00001));
      expect(p6.first.longitude, closeTo(p5.first.longitude / 10, 0.00001));
    });
  });

  group('formatting', () {
    test('distance switches from metres to kilometres at 1 km', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(850), '850 m');
      expect(formatDistance(999), '999 m');
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(2449), '2.4 km');
    });

    test('duration switches from minutes to hours at 60', () {
      expect(formatDuration(const Duration(minutes: 6)), '6 min');
      expect(formatDuration(const Duration(minutes: 59)), '59 min');
      expect(formatDuration(const Duration(minutes: 60)), '1 h 0 min');
      expect(formatDuration(const Duration(minutes: 72)), '1 h 12 min');
    });
  });

  group('WasteStream', () {
    test('accent colours match the Figma Waste Types screen', () {
      expect(WasteStream.household.accent, SpdColors.categoryHousehold);
      expect(WasteStream.bulky.accent, SpdColors.categoryBulky);
      expect(WasteStream.industrial.accent, SpdColors.categoryIndustrial);
      expect(WasteStream.agricultural.accent, SpdColors.categoryAgricultural);
    });

    test('every stream has a distinct accent', () {
      final accents = WasteStream.values.map((s) => s.accent).toSet();
      expect(accents, hasLength(WasteStream.values.length));
    });

    test('fromSlug round trips and rejects unknown values', () {
      for (final stream in WasteStream.values) {
        expect(WasteStream.fromSlug(stream.name), stream);
      }
      expect(WasteStream.fromSlug('medical'), isNull);
    });
  });
}
