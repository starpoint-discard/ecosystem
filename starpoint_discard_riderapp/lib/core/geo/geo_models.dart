import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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
  /// A geocoder's full label runs to several comma separated parts, down to the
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
    this.typicalDuration,
    this.congestion = const [],
  });

  /// Decoded polyline, ready to draw straight onto the map.
  final List<LatLng> points;
  final double distanceMetres;
  final Duration duration;
  final List<RouteStep> steps;

  /// The polyline exactly as the routing service returned it. Cached verbatim so
  /// the customer's tracking screen decodes the same geometry the ETA was
  /// computed from.
  final String? encodedGeometry;
  final int geometryPrecision;

  /// How long this route usually takes, ignoring current traffic.
  ///
  /// Comparing it with [duration] is what lets the rider be told "6 min slower
  /// than usual" instead of a bare number that means nothing on its own.
  final Duration? typicalDuration;

  /// Traffic level per geometry segment, so the route line can be coloured.
  ///
  /// There is one entry per pair of adjacent points, so this is one shorter than
  /// [points]. Coverage is partial in Ghana and most entries can be
  /// [CongestionLevel.unknown], which has to render as the brand colour rather
  /// than as a dead grey.
  final List<CongestionLevel> congestion;

  bool get isEmpty => points.isEmpty;

  /// Positive when traffic is making this slower than usual. Null when the
  /// service gave no typical duration to compare against.
  Duration? get delay {
    final typical = typicalDuration;
    if (typical == null) return null;
    final difference = duration - typical;
    return difference.isNegative ? Duration.zero : difference;
  }

  bool get hasCongestionData =>
      congestion.any((level) => level != CongestionLevel.unknown);
}

/// Traffic level on one segment of a route.
enum CongestionLevel {
  unknown,
  low,
  moderate,
  heavy,
  severe;

  static CongestionLevel fromName(String? name) => switch (name) {
    'low' => CongestionLevel.low,
    'moderate' => CongestionLevel.moderate,
    'heavy' => CongestionLevel.heavy,
    'severe' => CongestionLevel.severe,
    _ => CongestionLevel.unknown,
  };
}

/// The shape of a manoeuvre, which is what picks the arrow shown to the rider.
///
/// Kept deliberately coarse: the renderer needs an icon, not a taxonomy, and an
/// unrecognised value has to fall back to something sensible rather than crash.
enum ManeuverType {
  depart,
  turn,
  merge,
  fork,
  roundabout,
  ramp,
  arrive,
  straight;

  static ManeuverType fromName(String? name) => switch (name) {
    'depart' => ManeuverType.depart,
    'turn' || 'end of road' || 'new name' => ManeuverType.turn,
    'merge' => ManeuverType.merge,
    'fork' => ManeuverType.fork,
    'roundabout' || 'rotary' || 'roundabout turn' => ManeuverType.roundabout,
    'on ramp' || 'off ramp' => ManeuverType.ramp,
    'arrive' => ManeuverType.arrive,
    _ => ManeuverType.straight,
  };
}

/// Which way a manoeuvre goes.
enum ManeuverModifier {
  none,
  left,
  right,
  slightLeft,
  slightRight,
  sharpLeft,
  sharpRight,
  straight,
  uTurn;

  static ManeuverModifier fromName(String? name) => switch (name) {
    'left' => ManeuverModifier.left,
    'right' => ManeuverModifier.right,
    'slight left' => ManeuverModifier.slightLeft,
    'slight right' => ManeuverModifier.slightRight,
    'sharp left' => ManeuverModifier.sharpLeft,
    'sharp right' => ManeuverModifier.sharpRight,
    'straight' => ManeuverModifier.straight,
    'uturn' => ManeuverModifier.uTurn,
    _ => ManeuverModifier.none,
  };
}

/// A spoken cue and how far into its step it should be said.
@immutable
class VoiceCue {
  const VoiceCue({
    required this.distanceAlongStepMetres,
    required this.announcement,
  });

  /// Measured from the start of the step, counting down.
  final double distanceAlongStepMetres;

  /// Plain text rather than the SSML variant, because the SSML carries prosody
  /// tags that a device text to speech engine reads out literally.
  final String announcement;
}

/// One manoeuvre in a route, used for turn by turn guidance in the rider app.
class RouteStep {
  const RouteStep({
    required this.instruction,
    required this.distanceMetres,
    required this.duration,
    required this.location,
    this.maneuverType = ManeuverType.straight,
    this.maneuverModifier = ManeuverModifier.none,
    this.bannerPrimary,
    this.bannerSub,
    this.voiceCues = const [],
    this.roadName,
    this.exitNumber,
  });

  final String instruction;
  final double distanceMetres;
  final Duration duration;
  final LatLng location;

  final ManeuverType maneuverType;
  final ManeuverModifier maneuverModifier;

  /// The large line on the navigation banner, as the service phrased it.
  /// Falls back to [instruction] when the service sent no banner.
  final String? bannerPrimary;

  /// The smaller line under it, usually the road being joined.
  final String? bannerSub;

  final List<VoiceCue> voiceCues;
  final String? roadName;

  /// Which exit to take, for a roundabout.
  final int? exitNumber;

  String get bannerText => bannerPrimary ?? instruction;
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
