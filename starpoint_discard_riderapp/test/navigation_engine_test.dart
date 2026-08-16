import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// The navigation engine decides what the rider sees on every GPS fix and what
/// the customer's ETA says. Getting it wrong is not cosmetic: a marker that
/// jumps off the road, a countdown that swings wildly, or a reroute that fires
/// on one bad fix all read as a broken app.
void main() {
  // A straight run east along a line of latitude, roughly 111 m per 0.001 deg.
  final straightRoute = GeoRoute(
    points: const [
      LatLng(5.5560, -0.1969),
      LatLng(5.5560, -0.1959),
      LatLng(5.5560, -0.1949),
      LatLng(5.5560, -0.1939),
    ],
    distanceMetres: 332,
    duration: const Duration(seconds: 60),
    steps: const [
      RouteStep(
        instruction: 'Head east',
        distanceMetres: 110,
        duration: Duration(seconds: 20),
        location: LatLng(5.5560, -0.1969),
      ),
      RouteStep(
        instruction: 'Turn right onto Loso Park',
        distanceMetres: 110,
        duration: Duration(seconds: 20),
        location: LatLng(5.5560, -0.1959),
      ),
      RouteStep(
        instruction: 'Arrive at your destination',
        distanceMetres: 112,
        duration: Duration(seconds: 20),
        location: LatLng(5.5560, -0.1939),
      ),
    ],
  );

  group('NavigationEngine progress', () {
    test('total distance matches the sum of the segments', () {
      final engine = NavigationEngine(route: straightRoute);
      expect(engine.totalDistance, closeTo(332, 10));
    });

    test('at the start, everything is still remaining', () {
      final engine = NavigationEngine(route: straightRoute);
      final progress = engine.update(straightRoute.points.first);

      expect(progress.distanceCovered, closeTo(0, 1));
      expect(progress.distanceRemaining, closeTo(engine.totalDistance, 1));
      expect(progress.isOffRoute, isFalse);
    });

    test('at the end, nothing is remaining', () {
      final engine = NavigationEngine(route: straightRoute);
      final progress = engine.update(straightRoute.points.last);

      expect(progress.distanceRemaining, closeTo(0, 1));
      expect(progress.distanceCovered, closeTo(engine.totalDistance, 1));
    });

    test('halfway along splits the distance', () {
      final engine = NavigationEngine(route: straightRoute);
      final progress = engine.update(const LatLng(5.5560, -0.1954));

      expect(progress.distanceCovered, closeTo(engine.totalDistance / 2, 15));
      expect(progress.distanceRemaining, closeTo(engine.totalDistance / 2, 15));
    });

    test('covered and remaining always sum to the route length', () {
      final engine = NavigationEngine(route: straightRoute);
      for (final lng in [-0.1969, -0.1964, -0.1959, -0.1944, -0.1939]) {
        final progress = engine.update(LatLng(5.5560, lng));
        expect(
          progress.distanceCovered + progress.distanceRemaining,
          closeTo(engine.totalDistance, 2),
          reason: 'at $lng',
        );
      }
    });

    test('a fix beside the road snaps onto it', () {
      final engine = NavigationEngine(route: straightRoute);
      // About 11 m north of the line, which is ordinary urban GPS error.
      final progress = engine.update(const LatLng(5.5561, -0.1954));

      expect(progress.snapped.latitude, closeTo(5.5560, 0.00001));
      expect(progress.deviationMetres, closeTo(11, 4));
      expect(progress.isOffRoute, isFalse, reason: '11 m is within tolerance');
    });

    test('a fix beyond the end clamps to the end rather than overshooting', () {
      final engine = NavigationEngine(route: straightRoute);
      final progress = engine.update(const LatLng(5.5560, -0.1900));

      expect(progress.distanceRemaining, 0);
      expect(
        progress.distanceCovered,
        lessThanOrEqualTo(engine.totalDistance + 1),
      );
    });
  });

  group('NavigationEngine off route detection', () {
    test('a large deviation is flagged', () {
      final engine = NavigationEngine(route: straightRoute);
      // Roughly 110 m off the line.
      final progress = engine.update(const LatLng(5.5570, -0.1954));

      expect(progress.isOffRoute, isTrue);
      expect(progress.deviationMetres, greaterThan(45));
    });

    test('one bad fix does not trigger a reroute', () {
      final engine = NavigationEngine(route: straightRoute);
      engine.update(const LatLng(5.5570, -0.1954));
      expect(
        engine.needsReroute,
        isFalse,
        reason: 'a single outlier is not a wrong turn',
      );
    });

    test('three consecutive bad fixes do trigger a reroute', () {
      final engine = NavigationEngine(route: straightRoute);
      for (var i = 0; i < 3; i++) {
        engine.update(const LatLng(5.5570, -0.1954));
      }
      expect(engine.needsReroute, isTrue);
    });

    test('returning to the route clears the counter', () {
      final engine = NavigationEngine(route: straightRoute);
      engine.update(const LatLng(5.5570, -0.1954));
      engine.update(const LatLng(5.5570, -0.1954));
      engine.update(const LatLng(5.5560, -0.1954));

      expect(engine.needsReroute, isFalse);
    });
  });

  group('NavigationEngine steps', () {
    test('the live instruction advances as the route is covered', () {
      final engine = NavigationEngine(route: straightRoute);

      expect(
        engine.update(straightRoute.points.first).currentInstruction,
        'Head east',
      );
      expect(
        engine.update(const LatLng(5.5560, -0.1954)).currentInstruction,
        'Turn right onto Loso Park',
      );
      expect(
        engine.update(straightRoute.points.last).currentInstruction,
        'Arrive at your destination',
      );
    });

    test('the step index never runs past the last step', () {
      final engine = NavigationEngine(route: straightRoute);
      final progress = engine.update(const LatLng(5.5560, -0.1900));
      expect(progress.stepIndex, lessThan(straightRoute.steps.length));
    });

    test('distance to the next manoeuvre shrinks as it is approached', () {
      final engine = NavigationEngine(route: straightRoute);
      final far = engine
          .update(straightRoute.points.first)
          .distanceToNextManoeuvre!;
      final near = engine
          .update(const LatLng(5.5560, -0.1964))
          .distanceToNextManoeuvre!;
      expect(near, lessThan(far));
    });
  });

  group('NavigationEngine degenerate routes', () {
    test('an empty route does not throw', () {
      final engine = NavigationEngine(
        route: const GeoRoute(
          points: [],
          distanceMetres: 0,
          duration: Duration.zero,
        ),
      );
      final progress = engine.update(const LatLng(5.556, -0.1969));

      expect(progress.distanceRemaining, 0);
      expect(progress.isOffRoute, isFalse);
    });

    test('a route of one point does not throw', () {
      final engine = NavigationEngine(
        route: const GeoRoute(
          points: [LatLng(5.556, -0.1969)],
          distanceMetres: 0,
          duration: Duration.zero,
        ),
      );
      expect(
        () => engine.update(const LatLng(5.556, -0.1969)),
        returnsNormally,
      );
    });

    test('a route with a repeated point does not divide by zero', () {
      final engine = NavigationEngine(
        route: const GeoRoute(
          points: [
            LatLng(5.556, -0.1969),
            LatLng(5.556, -0.1969),
            LatLng(5.556, -0.1959),
          ],
          distanceMetres: 111,
          duration: Duration(seconds: 20),
        ),
      );
      final progress = engine.update(const LatLng(5.556, -0.1964));
      expect(progress.distanceRemaining.isFinite, isTrue);
    });
  });

  group('EtaEstimator', () {
    test('a steady pace gives the obvious answer', () {
      final eta = EtaEstimator();
      for (var i = 0; i < 10; i++) {
        eta.addSample(10);
      }
      // 1000 m at about 10 m/s is about 100 s.
      final seconds = eta.estimateSeconds(
        distanceRemaining: 1000,
        routeDistance: 2000,
        routeDuration: 200,
      );
      expect(seconds, closeTo(100, 10));
    });

    test('stopping at a junction does not send the ETA to infinity', () {
      final eta = EtaEstimator();
      for (var i = 0; i < 5; i++) {
        eta.addSample(9);
      }
      final moving = eta.estimateSeconds(
        distanceRemaining: 900,
        routeDistance: 1800,
        routeDuration: 200,
      );

      // A run of near zero speeds, as at a red light.
      for (var i = 0; i < 5; i++) {
        eta.addSample(0.1);
      }
      final stopped = eta.estimateSeconds(
        distanceRemaining: 900,
        routeDistance: 1800,
        routeDuration: 200,
      );

      expect(
        stopped,
        closeTo(moving, moving * 0.5),
        reason: 'a stop must not swing the estimate wildly',
      );
    });

    test('with no speed samples it falls back to the routed estimate', () {
      final eta = EtaEstimator();
      // Half the route left, so about half the routed duration.
      final seconds = eta.estimateSeconds(
        distanceRemaining: 1000,
        routeDistance: 2000,
        routeDuration: 400,
      );
      expect(seconds, closeTo(200, 5));
    });

    test(
      'with neither samples nor a route it still returns something sane',
      () {
        final eta = EtaEstimator();
        final seconds = eta.estimateSeconds(
          distanceRemaining: 1000,
          routeDistance: 0,
          routeDuration: 0,
        );
        expect(seconds, greaterThan(30));
        expect(seconds, lessThan(600));
      },
    );

    test('arriving returns zero rather than a negative countdown', () {
      final eta = EtaEstimator()..addSample(8);
      expect(
        eta.estimateSeconds(
          distanceRemaining: 0,
          routeDistance: 1000,
          routeDuration: 120,
        ),
        0,
      );
    });

    test('smoothing weights history over a single sample', () {
      final eta = EtaEstimator(historyWeight: 0.7);
      eta.addSample(10);
      eta.addSample(20);
      // 10 * 0.7 + 20 * 0.3 = 13, not 20.
      expect(eta.smoothedSpeedMps, closeTo(13, 0.01));
    });

    test('estimated arrival is the estimate applied to now', () {
      final eta = EtaEstimator()..addSample(10);
      final now = DateTime(2026, 8, 16, 12);
      final arrival = eta.estimateArrival(
        distanceRemaining: 1000,
        routeDistance: 2000,
        routeDuration: 200,
        now: now,
      );
      expect(arrival.difference(now).inSeconds, closeTo(100, 10));
    });
  });
}
