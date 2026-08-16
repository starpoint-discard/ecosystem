import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// A place resolved from coordinates or from a search.
class GeoPlace {
  const GeoPlace({
    required this.position,
    required this.label,
    this.street,
    this.locality,
    this.region,
    this.country,
    this.digitalAddress,
  });

  final LatLng position;

  /// Full human readable address, safe to display as written.
  final String label;

  final String? street;
  final String? locality;
  final String? region;
  final String? country;

  /// Ghana Post GPS code, for example "GA-183-9425". The design asks for this
  /// alongside the street address because it is how addresses are given locally.
  final String? digitalAddress;

  /// The name to lead a suggestion with.
  ///
  /// Nominatim's full label runs to seven comma separated parts, down to the
  /// municipal district and the country, which is unreadable as a list title.
  /// The first part is the place itself, which is what someone scans for.
  String get shortLabel {
    final head = label.split(',').first.trim();
    return head.isEmpty ? label : head;
  }

  GeoPlace copyWith({String? digitalAddress}) => GeoPlace(
    position: position,
    label: label,
    street: street,
    locality: locality,
    region: region,
    country: country,
    digitalAddress: digitalAddress ?? this.digitalAddress,
  );
}

/// A driving route between two points, as returned by OSRM.
class GeoRoute {
  const GeoRoute({
    required this.points,
    required this.distanceMetres,
    required this.duration,
    this.steps = const [],
    this.encodedGeometry,
    this.geometryPrecision = 6,
  });

  /// Decoded polyline, ready to draw straight onto the map.
  final List<LatLng> points;
  final double distanceMetres;
  final Duration duration;
  final List<RouteStep> steps;

  /// The polyline exactly as OSRM returned it. Cached verbatim so the customer's
  /// tracking screen decodes the same geometry the ETA was computed from.
  final String? encodedGeometry;
  final int geometryPrecision;

  bool get isEmpty => points.isEmpty;
}

/// One manoeuvre in a route, used for turn by turn guidance in the rider app.
class RouteStep {
  const RouteStep({
    required this.instruction,
    required this.distanceMetres,
    required this.duration,
    required this.location,
  });

  final String instruction;
  final double distanceMetres;
  final Duration duration;
  final LatLng location;
}

/// Ghana Post GPS digital address, for example "GA-183-9425".
///
/// Validated locally rather than through a paid lookup service: the format is
/// a region code, a district block and a unique suffix.
abstract final class DigitalAddress {
  static final RegExp _pattern = RegExp(r'^[A-Z]{2}-\d{3,4}-\d{4}$');

  static String normalise(String input) =>
      // Users paste digital addresses from messages where the hyphen has been
      // auto-corrected into an en dash, so it is normalised back here.
      input
          .toUpperCase()
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll('–', '-'); // allow-banned-character

  static bool isValid(String input) => _pattern.hasMatch(normalise(input));
}

/// Great circle distance in metres.
///
/// Used for cheap client side checks such as "is the rider near the pickup".
/// Anything that must be authoritative is computed in Postgres with PostGIS.
double distanceMetres(LatLng a, LatLng b) {
  const earthRadius = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.latitude)) *
          math.cos(_rad(b.latitude)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return earthRadius * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

/// Initial bearing from [a] to [b] in degrees, used to rotate the rider marker.
double bearingDegrees(LatLng a, LatLng b) {
  final dLon = _rad(b.longitude - a.longitude);
  final y = math.sin(dLon) * math.cos(_rad(b.latitude));
  final x =
      math.cos(_rad(a.latitude)) * math.sin(_rad(b.latitude)) -
      math.sin(_rad(a.latitude)) * math.cos(_rad(b.latitude)) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

double _rad(double degrees) => degrees * math.pi / 180;

/// Human readable distance, for example "850 m" or "2.4 km".
String formatDistance(double metres) => metres < 1000
    ? '${metres.round()} m'
    : '${(metres / 1000).toStringAsFixed(1)} km';

/// Human readable duration, for example "6 min" or "1 h 12 min".
String formatDuration(Duration d) {
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  return '${d.inHours} h ${d.inMinutes.remainder(60)} min';
}
