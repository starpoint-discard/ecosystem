import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../core/env.dart';
import '../core/result.dart';
import 'geo_models.dart';

/// Geocoding and routing, both over Mapbox.
///
/// One provider for the whole map stack: tiles, routing, turn by turn and
/// search. Worth knowing what that costs in this market. Mapbox routes Accra
/// well, with real street names and live traffic, but its search is thinner
/// here than in most of the world: a query for a well known landmark can return
/// only the surrounding suburb, and some return nothing.
///
/// Ghana also runs on landmarks and Ghana Post GPS codes rather than street
/// addressing, so an address is set by placing a pin and confirming it, with
/// search as an assist and a landmark field the rider actually navigates by.
/// That flow is what makes the thin search acceptable rather than blocking.
class GeoService {
  GeoService({HttpClient? httpClient})
    : _http =
          httpClient ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  final HttpClient _http;

  /// Search callers debounce as well; this is the backstop that keeps the app
  /// debounce as well; this is the backstop that keeps the app a good citizen.
  static const _minRequestGap = Duration(milliseconds: 1100);
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  /// Names a point.
  ///
  /// Used to confirm a dragged pin, which is the primary way an address is set
  /// in this product. Coverage in Ghana is place level more often than street
  /// level, so the label here is a confirmation that the pin is in the right
  /// area rather than a precise address. The exact spot is the coordinate, and
  /// the landmark the customer types is what the rider actually navigates by.
  Future<Result<GeoPlace>> reverseGeocode(LatLng position) async {
    final uri = Uri.parse('https://api.mapbox.com/search/geocode/v6/reverse')
        .replace(
          queryParameters: {
            'longitude': position.longitude.toString(),
            'latitude': position.latitude.toString(),
            'access_token': SpdEnv.mapboxToken,
            'language': 'en',
            'limit': '1',
          },
        );
    final result = await _getJson(uri);
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => Ok(
        _placesFromMapbox(
              value as Map<String, dynamic>,
              fallback: position,
            ).firstOrNull ??
            GeoPlace(position: position, label: 'Dropped pin'),
      ),
    };
  }

  /// Free text search, biased to Ghana since that is where the service operates.
  /// Free text search, biased to Ghana and to the map's current centre.
  ///
  /// Mapbox is thinner here than it is in most of the world: a query for a
  /// well known Accra landmark can come back with only the suburb, or with
  /// nothing. That is why the booking flow places a pin first and treats this
  /// as an assist rather than the way an address is set.
  ///
  /// [proximity] matters more than usual for the same reason. Without it a
  /// short query is resolved globally and "Labone" can land in another country.
  Future<Result<List<GeoPlace>>> search(
    String query, {
    String countryCodes = 'gh',
    LatLng? proximity,
  }) async {
    final near = proximity ?? const LatLng(5.556, -0.1969);
    final uri = Uri.parse('https://api.mapbox.com/search/geocode/v6/forward')
        .replace(
          queryParameters: {
            'q': query,
            'access_token': SpdEnv.mapboxToken,
            'country': countryCodes,
            'proximity': '${near.longitude},${near.latitude}',
            'language': 'en',
            'limit': '8',
          },
        );
    final result = await _getJson(uri);
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => Ok(_placesFromMapbox(value as Map<String, dynamic>)),
    };
  }

  /// Driving route for rider navigation, with turn by turn steps.
  /// Routes between two points with Mapbox Directions.
  ///
  /// One call asks for everything the navigation UI needs: the full polyline,
  /// per step manoeuvres, banner and voice instructions, and per segment
  /// traffic. Asking for them separately would mean several round trips for a
  /// single route, on connections where one is already slow.
  ///
  /// `driving-traffic` rather than `driving`, because the whole point of the ETA
  /// is that it reflects the road now. It also returns `duration_typical`, which
  /// is what makes "slower than usual" possible.
  Future<Result<GeoRoute>> route(LatLng from, LatLng to) async {
    final coords =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri =
        Uri.parse(
          'https://api.mapbox.com/directions/v5/mapbox/driving-traffic/$coords',
        ).replace(
          queryParameters: {
            'access_token': SpdEnv.mapboxToken,
            'overview': 'full',
            // polyline6 keeps roughly 10cm of precision, which matters because
            // the engine snaps GPS fixes onto this line.
            'geometries': 'polyline6',
            'steps': 'true',
            'banner_instructions': 'true',
            'voice_instructions': 'true',
            'voice_units': 'metric',
            'annotations': 'congestion',
            'language': 'en',
          },
        );
    final result = await _getJson(uri);
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => parseMapboxRoute(value as Map<String, dynamic>),
    };
  }

  /// Parses a Mapbox geocoding response.
  ///
  /// Every field below is optional in the API, so a result with nothing but a
  /// coordinate still has to produce a usable place rather than throw.
  List<GeoPlace> _placesFromMapbox(
    Map<String, dynamic> json, {
    LatLng? fallback,
  }) {
    final features = json['features'] as List? ?? const [];
    final places = <GeoPlace>[];

    for (final feature in features) {
      final properties =
          (feature as Map<String, dynamic>)['properties']
              as Map<String, dynamic>?;
      if (properties == null) continue;

      final coordinates = properties['coordinates'] as Map<String, dynamic>?;
      final latitude = (coordinates?['latitude'] as num?)?.toDouble();
      final longitude = (coordinates?['longitude'] as num?)?.toDouble();
      if ((latitude == null || longitude == null) && fallback == null) continue;

      final context =
          properties['context'] as Map<String, dynamic>? ?? const {};
      String? named(String key) =>
          (context[key] as Map<String, dynamic>?)?['name'] as String?;

      places.add(
        GeoPlace(
          position: LatLng(
            latitude ?? fallback!.latitude,
            longitude ?? fallback!.longitude,
          ),
          label:
              (properties['full_address'] as String?) ??
              (properties['name'] as String?) ??
              'Dropped pin',
          street: named('street') ?? named('address'),
          locality:
              named('neighborhood') ?? named('locality') ?? named('place'),
          region: named('region'),
          country: named('country'),
        ),
      );
    }
    return places;
  }

  Future<Result<Object>> _getJson(Uri uri, {bool throttle = false}) async {
    try {
      if (throttle) {
        final since = DateTime.now().difference(_lastRequest);
        if (since < _minRequestGap) {
          await Future<void>.delayed(_minRequestGap - since);
        }
        _lastRequest = DateTime.now();
      }

      final request = await _http.getUrl(uri);
      // Both services' usage policies require identifying the client.
      request.headers.set(HttpHeaders.userAgentHeader, SpdEnv.userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 429) {
        return const Err(
          Failure(
            FailureKind.rateLimited,
            'Too many requests. Try again shortly.',
          ),
        );
      }
      if (response.statusCode >= 400) {
        return Err(
          Failure(
            FailureKind.server,
            'Location service unavailable.',
            code: '${response.statusCode}',
          ),
        );
      }
      return Ok(jsonDecode(body) as Object);
    } on SocketException {
      return const Err(Failure.network());
    } on TimeoutException {
      return const Err(
        Failure(FailureKind.timeout, 'Location lookup timed out.'),
      );
    } catch (error) {
      return Err(
        Failure(FailureKind.unknown, 'Location lookup failed.', cause: error),
      );
    }
  }

  void dispose() => _http.close(force: true);
}

/// Decodes an encoded polyline into coordinates.
///
/// Mapbox returns geometry in Google's polyline format, at precision 6 rather
/// than the usual 5. Implemented here rather than pulled in as a dependency
/// because it is a dozen lines and avoids adding a package for one function.
List<LatLng> decodePolyline(String encoded, {int precision = 5}) {
  final points = <LatLng>[];
  final factor = _pow10(precision);
  var index = 0;
  var lat = 0;
  var lng = 0;

  while (index < encoded.length) {
    int shift = 0, result = 0, byte;
    do {
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

    shift = 0;
    result = 0;
    do {
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

    points.add(LatLng(lat / factor, lng / factor));
  }
  return points;
}

double _pow10(int exponent) {
  var value = 1.0;
  for (var i = 0; i < exponent; i++) {
    value *= 10;
  }
  return value;
}

final geoServiceProvider = Provider<GeoService>((ref) {
  final service = GeoService();
  ref.onDispose(service.dispose);
  return service;
});

/// Parses a Mapbox Directions response into a [GeoRoute].
///
/// A top level function rather than a private method so it can be tested
/// against a real response shape without faking dart:io's HttpClient. The
/// parsing is where the risk lives: every field here is optional in the API, and
/// a missing one must degrade rather than throw.
Result<GeoRoute> parseMapboxRoute(Map<String, dynamic> json) {
  final routes = json['routes'] as List?;
  if (json['code'] != 'Ok' || routes == null || routes.isEmpty) {
    return const Err(
      Failure(FailureKind.notFound, 'No route to that location.'),
    );
  }
  final route = routes.first as Map<String, dynamic>;

  final steps = <RouteStep>[];
  final congestion = <CongestionLevel>[];

  for (final leg in (route['legs'] as List? ?? const [])) {
    final legMap = leg as Map<String, dynamic>;

    for (final level
        in ((legMap['annotation'] as Map?)?['congestion'] as List? ??
            const [])) {
      congestion.add(CongestionLevel.fromName(level as String?));
    }

    for (final step in (legMap['steps'] as List? ?? const [])) {
      final s = step as Map<String, dynamic>;
      final maneuver = s['maneuver'] as Map<String, dynamic>?;
      final location = maneuver?['location'] as List?;
      if (location == null) continue;

      final banner =
          (s['bannerInstructions'] as List?)?.firstOrNull
              as Map<String, dynamic>?;
      final primary = banner?['primary'] as Map<String, dynamic>?;
      final sub = banner?['sub'] as Map<String, dynamic>?;

      steps.add(
        RouteStep(
          instruction: (maneuver?['instruction'] as String?) ?? '',
          distanceMetres: (s['distance'] as num).toDouble(),
          duration: Duration(seconds: (s['duration'] as num).round()),
          location: LatLng(
            (location[1] as num).toDouble(),
            (location[0] as num).toDouble(),
          ),
          maneuverType: ManeuverType.fromName(maneuver?['type'] as String?),
          maneuverModifier: ManeuverModifier.fromName(
            maneuver?['modifier'] as String?,
          ),
          bannerPrimary: primary?['text'] as String?,
          bannerSub: sub?['text'] as String?,
          roadName: (s['name'] as String?)?.isEmpty ?? true
              ? null
              : s['name'] as String,
          exitNumber: (maneuver?['exit'] as num?)?.toInt(),
          voiceCues: [
            for (final cue in (s['voiceInstructions'] as List? ?? const []))
              VoiceCue(
                distanceAlongStepMetres:
                    ((cue as Map)['distanceAlongGeometry'] as num? ?? 0)
                        .toDouble(),
                // The plain announcement, not ssmlAnnouncement: the SSML
                // carries prosody tags that a device engine reads aloud.
                announcement: (cue['announcement'] as String?) ?? '',
              ),
          ],
        ),
      );
    }
  }

  final geometry = route['geometry'] as String;
  final typical = route['duration_typical'] as num?;
  return Ok(
    GeoRoute(
      points: decodePolyline(geometry, precision: 6),
      distanceMetres: (route['distance'] as num).toDouble(),
      duration: Duration(seconds: (route['duration'] as num).round()),
      steps: steps,
      encodedGeometry: geometry,
      typicalDuration: typical == null
          ? null
          : Duration(seconds: typical.round()),
      congestion: congestion,
    ),
  );
}
