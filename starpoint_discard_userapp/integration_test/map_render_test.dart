import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart'
    show MapboxOptions;
import 'package:starpoint_discard_userapp/core/core.dart';

/// Proves the map actually renders on a device.
///
/// This exists because of the blank map that shipped in this product once
/// already. Tiles were being fetched from a vector-only source that answered
/// every raster request with HTTP 200 and an empty body, so every map in the app
/// was blank while every unit test, every build and every status code check
/// passed. Nothing short of running the real SDK against the real network
/// catches that class of failure.
///
/// So this is deliberately not a widget test. It needs a device, a GPU and a
/// network, and it asserts that Mapbox reached the style endpoint with the
/// configured token and reported the style loaded.
///
/// Run with:
///   flutter test integration_test/map_render_test.dart \
///     --dart-define-from-file=env.json
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // The real binary does this in main(). A test drives the widget directly,
    // so it has to do it too, or the SDK has no credentials and renders nothing.
    expect(
      SpdEnv.mapboxToken,
      isNotEmpty,
      reason: 'run with --dart-define-from-file=env.json',
    );
    MapboxOptions.setAccessToken(SpdEnv.mapboxToken);
  });

  testWidgets('the map loads its style and reports ready', (tester) async {
    final ready = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        theme: SpdTheme.dark,
        home: Scaffold(
          body: SpdMap(
            // Accra, where the service operates.
            centre: const LatLng(5.556, -0.1969),
            zoom: 14,
            markers: const [
              SpdMapMarker(position: LatLng(5.556, -0.1969)),
              SpdMapMarker(
                position: LatLng(5.5605, -0.1975),
                kind: SpdMarkerKind.rider,
                heading: 45,
              ),
            ],
            lines: const [
              SpdMapLine(
                points: [LatLng(5.556, -0.1969), LatLng(5.5605, -0.1975)],
              ),
            ],
            onReady: () {
              if (!ready.isCompleted) ready.complete();
            },
          ),
        ),
      ),
    );

    // The platform view, the network fetch and the style parse all have to
    // happen, so this needs real time rather than a pumped frame budget.
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    while (!ready.isCompleted && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 250));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    expect(
      ready.isCompleted,
      isTrue,
      reason:
          'Mapbox never reported the style loaded. Either the token was '
          'rejected, the style URI is wrong, or the device has no network.',
    );
  });

  testWidgets('the glass nav bar composites over the live map', (tester) async {
    // The bar blurs whatever is behind it, and behind it on the tracking and
    // booking screens is a Mapbox platform view rendering into a texture.
    // Compositing a BackdropFilter over a platform view is the combination most
    // likely to render badly on Android, and no widget test can see it: the
    // blur only does real work against a real GPU surface.
    final ready = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        theme: SpdTheme.dark,
        home: Scaffold(
          extendBody: true,
          body: SpdMap(
            centre: const LatLng(5.556, -0.1969),
            zoom: 14,
            onReady: () {
              if (!ready.isCompleted) ready.complete();
            },
          ),
          bottomNavigationBar: SpdNavBar(
            slots: const [
              SpdNavSlot(icon: SpdNavIcons.home, label: 'Home'),
              SpdNavSlot(icon: SpdNavIcons.pickups, label: 'Pickups'),
              SpdNavSlot.action(icon: SpdNavIcons.book, label: 'Book'),
              SpdNavSlot(
                icon: SpdNavIcons.alerts,
                label: 'Alerts',
                badgeCount: 3,
              ),
              SpdNavSlot(icon: SpdNavIcons.profile, label: 'Profile'),
            ],
            currentIndex: 0,
            onSelected: (_) {},
            onAction: () {},
          ),
        ),
      ),
    );

    final deadline = DateTime.now().add(const Duration(seconds: 45));
    while (!ready.isCompleted && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 250));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(ready.isCompleted, isTrue, reason: 'the map never became ready');

    // Both layers survived a real composite rather than one taking the frame
    // down with it.
    expect(find.byType(BackdropFilter), findsWidgets);
    expect(find.byType(SpdNavBar), findsOneWidget);
    expect(find.text('Pickups'), findsOneWidget);

    // Pump a few more frames: a platform-view composite failure typically
    // throws on a later frame rather than the first.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
  });
}
