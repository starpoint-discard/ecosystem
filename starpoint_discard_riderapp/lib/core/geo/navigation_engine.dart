import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'geo_models.dart';

/// Where the rider is along a route, recomputed on every position fix.
class NavigationProgress {
  const NavigationProgress({
    required this.snapped,
    required this.distanceRemaining,
    required this.distanceCovered,
    required this.stepIndex,
    required this.isOffRoute,
    required this.deviationMetres,
    this.currentInstruction,
    this.distanceToNextManoeuvre,
  });

  /// The position projected onto the route line, which is what should be drawn.
  /// A raw GPS fix sits beside the road often enough that showing it unsnapped
  /// makes the marker look broken.
  final LatLng snapped;

  final double distanceRemaining;
  final double distanceCovered;
  final int stepIndex;
  final bool isOffRoute;

  /// How far the raw fix was from the route, before snapping.
  final double deviationMetres;

  final String? currentInstruction;
  final double? distanceToNextManoeuvre;
}

/// Tracks a rider's progress along a cached route.
///
/// The route is fetched once from OSRM and then all progress is computed
/// locally: projecting each fix onto the line, measuring what is left, and
/// deciding when the rider has actually left the route. Re-requesting a route on
/// every GPS tick would be both slow and rude to a free public service.
class NavigationEngine {
  NavigationEngine({
    required this.route,
    this.offRouteThresholdMetres = 45,
    this.offRouteFixesBeforeReroute = 3,
  }) : _cumulative = _buildCumulative(route.points);

  final GeoRoute route;

  /// How far off the line counts as leaving it. Tight enough to notice a wrong
  /// turn, loose enough to tolerate ordinary urban GPS error.
  final double offRouteThresholdMetres;

  /// Consecutive off route fixes before a reroute is called for. A single bad
  /// fix under a bridge should not trigger one.
  final int offRouteFixesBeforeReroute;

  /// Distance from the route start to each point, so "remaining" is a lookup
  /// rather than a walk over the whole line every time.
  final List<double> _cumulative;

  int _consecutiveOffRoute = 0;

  /// True once enough consecutive fixes have been off route to justify asking
  /// OSRM for a new one.
  bool get needsReroute => _consecutiveOffRoute >= offRouteFixesBeforeReroute;

  void resetRerouteCounter() => _consecutiveOffRoute = 0;

  double get totalDistance => _cumulative.isEmpty ? 0 : _cumulative.last;

  static List<double> _buildCumulative(List<LatLng> points) {
    if (points.isEmpty) return const [];
    final out = <double>[0];
    for (var i = 1; i < points.length; i++) {
      out.add(out[i - 1] + distanceMetres(points[i - 1], points[i]));
    }
    return out;
  }

  /// Projects [position] onto the route and works out what is left.
  NavigationProgress update(LatLng position) {
    if (route.points.length < 2) {
      return NavigationProgress(
        snapped: position,
        distanceRemaining: 0,
        distanceCovered: 0,
        stepIndex: 0,
        isOffRoute: false,
        deviationMetres: 0,
      );
    }

    var bestSegment = 0;
    var bestPoint = route.points.first;
    var bestDistance = double.infinity;
    var bestAlong = 0.0;

    // The route is at most a few thousand points, so a full scan per fix is
    // cheap and avoids the bookkeeping errors a windowed search invites when
    // the rider doubles back.
    for (var i = 0; i < route.points.length - 1; i++) {
      final (point, along) = _projectOnSegment(
        position,
        route.points[i],
        route.points[i + 1],
      );
      final gap = distanceMetres(position, point);
      if (gap < bestDistance) {
        bestDistance = gap;
        bestSegment = i;
        bestPoint = point;
        bestAlong = along;
      }
    }

    final covered = _cumulative[bestSegment] + bestAlong;
    final remaining = math.max(0, totalDistance - covered).toDouble();
    final offRoute = bestDistance > offRouteThresholdMetres;

    if (offRoute) {
      _consecutiveOffRoute++;
    } else {
      _consecutiveOffRoute = 0;
    }

    final stepIndex = _stepIndexFor(covered);
    return NavigationProgress(
      snapped: bestPoint,
      distanceRemaining: remaining,
      distanceCovered: covered,
      stepIndex: stepIndex,
      isOffRoute: offRoute,
      deviationMetres: bestDistance,
      currentInstruction: stepIndex < route.steps.length
          ? route.steps[stepIndex].instruction
          : null,
      distanceToNextManoeuvre: _distanceToNextManoeuvre(covered, stepIndex),
    );
  }

  /// Which manoeuvre is live, found by walking the step distances.
  int _stepIndexFor(double covered) {
    var travelled = 0.0;
    for (var i = 0; i < route.steps.length; i++) {
      travelled += route.steps[i].distanceMetres;
      if (covered < travelled) return i;
    }
    return math.max(0, route.steps.length - 1);
  }

  double? _distanceToNextManoeuvre(double covered, int stepIndex) {
    if (route.steps.isEmpty) return null;
    var travelled = 0.0;
    for (var i = 0; i <= stepIndex && i < route.steps.length; i++) {
      travelled += route.steps[i].distanceMetres;
    }
    return math.max(0, travelled - covered).toDouble();
  }

  /// Closest point on segment a-b to p, plus how far along the segment it sits.
  ///
  /// Works in a local flat approximation: over a segment of a few tens of
  /// metres the curvature of the earth is far smaller than GPS error, and
  /// longitude is scaled by cos(latitude) so the projection is not skewed.
  static (LatLng, double) _projectOnSegment(LatLng p, LatLng a, LatLng b) {
    final latScale = math.cos(a.latitude * math.pi / 180);
    final ax = a.longitude * latScale, ay = a.latitude;
    final bx = b.longitude * latScale, by = b.latitude;
    final px = p.longitude * latScale, py = p.latitude;

    final dx = bx - ax, dy = by - ay;
    final lengthSquared = dx * dx + dy * dy;
    if (lengthSquared == 0) return (a, 0);

    // Clamped, so a fix beyond either end projects onto the endpoint rather
    // than off the end of the segment.
    final t = (((px - ax) * dx + (py - ay) * dy) / lengthSquared).clamp(
      0.0,
      1.0,
    );
    final snapped = LatLng(ay + dy * t, (ax + dx * t) / latScale);
    return (snapped, distanceMetres(a, snapped));
  }
}

/// Smooths an ETA so the countdown does not jump at every traffic light.
///
/// The raw "remaining distance over current speed" is unusable: a rider stopped
/// at a junction has a speed near zero and an ETA near infinity. An exponential
/// moving average weighted towards history, plus a floor on the speed used,
/// keeps the number steady while still reacting to real changes in pace.
class EtaEstimator {
  EtaEstimator({this.historyWeight = 0.7, this.minimumSpeedMps = 1.5});

  final double historyWeight;

  /// Below this, the rider is treated as stopped and the last usable pace is
  /// kept rather than letting the estimate run away.
  final double minimumSpeedMps;

  double? _smoothedSpeed;

  double? get smoothedSpeedMps => _smoothedSpeed;

  void addSample(double? speedMps) {
    if (speedMps == null || speedMps < 0.5) return;
    _smoothedSpeed = _smoothedSpeed == null
        ? speedMps
        : _smoothedSpeed! * historyWeight + speedMps * (1 - historyWeight);
  }

  /// Seconds remaining, preferring observed pace and falling back to the
  /// routing estimate scaled by how much of the route is left.
  int estimateSeconds({
    required double distanceRemaining,
    required double routeDistance,
    required int routeDuration,
  }) {
    if (distanceRemaining <= 0) return 0;

    final speed = _smoothedSpeed;
    if (speed != null && speed >= minimumSpeedMps) {
      return math.max(30, (distanceRemaining / speed).round());
    }
    if (routeDistance > 0) {
      return math.max(
        30,
        (routeDuration * (distanceRemaining / routeDistance)).round(),
      );
    }
    // Nothing to go on: fall back to a typical Accra city pace.
    return math.max(30, (distanceRemaining / 6.1).round());
  }

  DateTime estimateArrival({
    required double distanceRemaining,
    required double routeDistance,
    required int routeDuration,
    DateTime? now,
  }) => (now ?? DateTime.now()).add(
    Duration(
      seconds: estimateSeconds(
        distanceRemaining: distanceRemaining,
        routeDistance: routeDistance,
        routeDuration: routeDuration,
      ),
    ),
  );
}
