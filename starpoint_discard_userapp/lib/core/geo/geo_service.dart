import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../core/env.dart';
import '../core/result.dart';
import 'geo_models.dart';

/// Geocoding and routing over free, open source services.
///
/// Nominatim and OSRM are both OpenStreetMap projects with public instances that
/// cost nothing and need no API key, and both can be self-hosted later without
/// touching a line of app code. Their usage policies require an identifying user
/// agent and modest request rates, so this client sends one and debounces search.
class GeoService {
  GeoService({HttpClient? httpClient})
    : _http =
          httpClient ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  final HttpClient _http;

  /// Nominatim asks for at most one request per second. Search callers should
  /// debounce as well; this is the backstop that keeps the app a good citizen.
  static const _minRequestGap = Duration(milliseconds: 1100);
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  Future<Result<GeoPlace>> reverseGeocode(LatLng position) async {
    final uri = Uri.parse('${SpdEnv.nominatimBaseUrl}/reverse').replace(
      queryParameters: {
        'lat': position.latitude.toString(),
        'lon': position.longitude.toString(),
        'format': 'jsonv2',
        'addressdetails': '1',
      },
    );
    final result = await _getJson(uri, throttle: true);
    return result.map(
      (json) =>
          _placeFromNominatim(json as Map<String, dynamic>, fallback: position),
    );
  }

  /// Free text search, biased to Ghana since that is where the service operates.
  Future<Result<List<GeoPlace>>> search(
    String query, {
    String countryCodes = 'gh',
  }) async {
    if (query.trim().length < 3) return const Ok([]);
    final uri = Uri.parse('${SpdEnv.nominatimBaseUrl}/search').replace(
      queryParameters: {
        'q': query.trim(),
        'format': 'jsonv2',
        'addressdetails': '1',
        'limit': '8',
        'countrycodes': countryCodes,
      },
    );
    final result = await _getJson(uri, throttle: true);
    return result.map(
      (json) => (json as List)
          .cast<Map<String, dynamic>>()
          .map((e) => _placeFromNominatim(e))
          .toList(growable: false),
    );
  }

  /// Driving route for rider navigation, with turn by turn steps.
  Future<Result<GeoRoute>> route(LatLng from, LatLng to) async {
    final coords =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri = Uri.parse('${SpdEnv.osrmBaseUrl}/route/v1/driving/$coords')
        .replace(
          queryParameters: {
            'overview': 'full',
            'geometries': 'polyline6',
            'steps': 'true',
            'annotations': 'false',
          },
        );
    final result = await _getJson(uri);
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(:final value) => _routeFromOsrm(value as Map<String, dynamic>),
    };
  }

  Result<GeoRoute> _routeFromOsrm(Map<String, dynamic> json) {
    final routes = json['routes'] as List?;
    if (json['code'] != 'Ok' || routes == null || routes.isEmpty) {
      return const Err(
        Failure(FailureKind.notFound, 'No route to that location.'),
      );
    }
    final route = routes.first as Map<String, dynamic>;
    final steps = <RouteStep>[];
    for (final leg in (route['legs'] as List? ?? const [])) {
      for (final step in ((leg as Map)['steps'] as List? ?? const [])) {
        final s = step as Map<String, dynamic>;
        final loc = (s['maneuver'] as Map?)?['location'] as List?;
        if (loc == null) continue;
        steps.add(
          RouteStep(
            instruction: _instruction(s),
            distanceMetres: (s['distance'] as num).toDouble(),
            duration: Duration(seconds: (s['duration'] as num).round()),
            location: LatLng(
              (loc[1] as num).toDouble(),
              (loc[0] as num).toDouble(),
            ),
          ),
        );
      }
    }
    final geometry = route['geometry'] as String;
    return Ok(
      GeoRoute(
        points: decodePolyline(geometry, precision: 6),
        distanceMetres: (route['distance'] as num).toDouble(),
        duration: Duration(seconds: (route['duration'] as num).round()),
        steps: steps,
        encodedGeometry: geometry,
      ),
    );
  }

  /// OSRM returns a manoeuvre plus a road name rather than a ready sentence.
  static String _instruction(Map<String, dynamic> step) {
    final maneuver = step['maneuver'] as Map<String, dynamic>? ?? const {};
    final road = (step['name'] as String?)?.trim();
    final modifier = maneuver['modifier'] as String?;
    final type = maneuver['type'] as String? ?? 'continue';

    final action = switch (type) {
      'depart' => 'Head ${modifier ?? 'out'}',
      'arrive' => 'Arrive at your destination',
      'roundabout' || 'rotary' => 'Take the roundabout',
      'merge' => 'Merge ${modifier ?? ''}'.trim(),
      'fork' => 'Keep ${modifier ?? 'straight'}',
      'end of road' => 'Turn ${modifier ?? ''}'.trim(),
      'new name' || 'continue' => 'Continue ${modifier ?? 'straight'}',
      _ => 'Turn ${modifier ?? ''}'.trim(),
    };
    return road == null || road.isEmpty || type == 'arrive'
        ? action
        : '$action onto $road';
  }

  GeoPlace _placeFromNominatim(Map<String, dynamic> json, {LatLng? fallback}) {
    final address = json['address'] as Map<String, dynamic>? ?? const {};
    final position = LatLng(
      double.tryParse('${json['lat']}') ?? fallback?.latitude ?? 0,
      double.tryParse('${json['lon']}') ?? fallback?.longitude ?? 0,
    );
    String? pick(List<String> keys) {
      for (final key in keys) {
        final value = address[key] as String?;
        if (value != null && value.isNotEmpty) return value;
      }
      return null;
    }

    return GeoPlace(
      position: position,
      label: (json['display_name'] as String?) ?? 'Dropped pin',
      street: pick(['road', 'pedestrian', 'residential', 'neighbourhood']),
      locality: pick(['suburb', 'village', 'town', 'city', 'county']),
      region: pick(['state', 'region']),
      country: address['country'] as String?,
    );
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
/// OSRM returns geometry in Google's polyline format. Implemented here rather
/// than pulled in as a dependency because it is a dozen lines and avoids adding
/// a package for one function.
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
