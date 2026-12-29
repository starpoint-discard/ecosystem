import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;
import 'package:material_symbols_icons/symbols.dart';

import '../core/env.dart';
import '../geo/geo_models.dart' show CongestionLevel;
import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// What a marker represents. The shape carries the meaning, so a marker is still
/// readable in a screenshot, at a glance, and to someone who cannot separate the
/// two brand colours.
enum SpdMarkerKind {
  /// Where the waste is. A pin that points at an exact spot.
  pickup,

  /// The rider. A heading-aware arrow in a disc.
  rider,

  /// Where the rider is going after collection.
  destination,
}

/// A point drawn on an [SpdMap].
@immutable
class SpdMapMarker {
  const SpdMapMarker({
    required this.position,
    this.kind = SpdMarkerKind.pickup,
    this.heading = 0,
    this.color,
  });

  final LatLng position;
  final SpdMarkerKind kind;

  /// Degrees clockwise from north. Only meaningful for [SpdMarkerKind.rider].
  final double heading;

  /// Overrides the colour the kind would otherwise use.
  final Color? color;

  @override
  bool operator ==(Object other) =>
      other is SpdMapMarker &&
      other.position == position &&
      other.kind == kind &&
      other.heading == heading &&
      other.color == color;

  @override
  int get hashCode => Object.hash(position, kind, heading, color);
}

/// A route line drawn on an [SpdMap].
@immutable
class SpdMapLine {
  const SpdMapLine({
    required this.points,
    this.color,
    this.width = 7,
    this.casingColor,
    this.congestion = const [],
  });

  final List<LatLng> points;
  final Color? color;
  final double width;

  /// Traffic level per segment, one shorter than [points].
  ///
  /// Given, the line is drawn as runs of a single level so the rider can see
  /// where the hold-up is. Coverage in Ghana is partial and most entries can be
  /// [CongestionLevel.unknown], which draws in the brand colour rather than a
  /// dead grey: a road nobody has data for is not a road that is known to be
  /// clear, and it is certainly not a road that should look broken.
  final List<CongestionLevel> congestion;

  /// Drawn underneath and slightly wider, so the line stays legible over both
  /// pale roads and dark parkland. Without it a route disappears wherever it
  /// happens to cross something of a similar tone.
  final Color? casingColor;

  @override
  bool operator ==(Object other) =>
      other is SpdMapLine &&
      other.width == width &&
      other.color == color &&
      other.casingColor == casingColor &&
      listEquals(other.congestion, congestion) &&
      listEquals(other.points, points);

  @override
  int get hashCode =>
      Object.hash(width, color, casingColor, points.length, congestion.length);
}

/// One stretch of route drawn in a single colour.
class _Run {
  const _Run(this.points, this.colour);
  final List<LatLng> points;
  final Color colour;
}

/// Splits a line into consecutive runs of the same traffic level.
///
/// Adjacent runs share a point, or the line would be drawn with a gap at every
/// colour change.
List<_Run> _congestionRuns(SpdMapLine line, SpdPalette palette) {
  final base = line.color ?? palette.routeLine;
  if (line.congestion.length < line.points.length - 1) {
    return [_Run(line.points, base)];
  }

  Color colourOf(CongestionLevel level) => switch (level) {
    CongestionLevel.low => palette.trafficLow,
    CongestionLevel.moderate => palette.trafficModerate,
    CongestionLevel.heavy => palette.trafficHeavy,
    CongestionLevel.severe => palette.trafficSevere,
    CongestionLevel.unknown => base,
  };

  final runs = <_Run>[];
  var start = 0;
  for (var i = 1; i <= line.congestion.length; i++) {
    final ended = i == line.congestion.length;
    if (ended || line.congestion[i] != line.congestion[start]) {
      runs.add(
        _Run(
          line.points.sublist(start, i + 1),
          colourOf(line.congestion[start]),
        ),
      );
      start = i;
    }
  }
  return runs;
}

/// Imperative camera control, handed to an [SpdMap] and usable once the map has
/// been created.
///
/// Camera calls made before the map exists are not dropped: the last one is
/// remembered and applied on creation. A screen that resolves an address and
/// recentres immediately would otherwise land on the default camera, which is
/// the kind of race that only shows up on a slow device.
class SpdMapController {
  mb.MapboxMap? _map;
  _PendingCamera? _pending;

  bool get isReady => _map != null;

  void _attach(mb.MapboxMap map) {
    _map = map;
    final pending = _pending;
    _pending = null;
    if (pending != null) {
      move(
        pending.centre,
        zoom: pending.zoom,
        bearing: pending.bearing,
        pitch: pending.pitch,
        animate: false,
      );
    }
  }

  void _detach() => _map = null;

  /// Releases the map reference. A controller outlives the widget when a screen
  /// owns it as a field, so holding the platform map past disposal would keep a
  /// dead view alive and let a late camera call target it.
  void dispose() {
    _pending = null;
    _detach();
  }

  /// Moves the camera. [animate] eases rather than jumping, which is what you
  /// want for a user action and not for following a GPS fix.
  Future<void> move(
    LatLng centre, {
    double? zoom,
    double? bearing,
    double? pitch,
    bool animate = true,
    Duration duration = const Duration(milliseconds: 420),
  }) async {
    final map = _map;
    if (map == null) {
      _pending = _PendingCamera(centre, zoom, bearing, pitch);
      return;
    }
    final options = mb.CameraOptions(
      center: _point(centre),
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
    );
    if (!animate) return map.setCamera(options);
    return map.easeTo(
      options,
      mb.MapAnimationOptions(duration: duration.inMilliseconds),
    );
  }

  /// Frames every point with padding, for showing a whole route at once.
  Future<void> fitPoints(
    List<LatLng> points, {
    EdgeInsets padding = const EdgeInsets.all(56),
    double? maxZoom,
  }) async {
    final map = _map;
    if (map == null || points.isEmpty) return;
    if (points.length == 1) return move(points.first, zoom: maxZoom ?? 15);

    final camera = await map.cameraForCoordinates(
      points.map(_point).toList(),
      mb.MbxEdgeInsets(
        top: padding.top,
        left: padding.left,
        bottom: padding.bottom,
        right: padding.right,
      ),
      null,
      null,
    );
    if (maxZoom != null && (camera.zoom ?? 0) > maxZoom) camera.zoom = maxZoom;
    return map.easeTo(camera, mb.MapAnimationOptions(duration: 500));
  }

  Future<double> currentZoom() async {
    final map = _map;
    if (map == null) return 0;
    return (await map.getCameraState()).zoom;
  }

  Future<void> zoomBy(double delta) async {
    final map = _map;
    if (map == null) return;
    final state = await map.getCameraState();
    return map.easeTo(
      mb.CameraOptions(
        center: state.center,
        zoom: (state.zoom + delta).clamp(2, 20),
      ),
      mb.MapAnimationOptions(duration: 220),
    );
  }
}

class _PendingCamera {
  const _PendingCamera(this.centre, this.zoom, this.bearing, this.pitch);
  final LatLng centre;
  final double? zoom;
  final double? bearing;
  final double? pitch;
}

mb.Point _point(LatLng p) =>
    mb.Point(coordinates: mb.Position(p.longitude, p.latitude));

/// The one map widget, shared by both apps.
///
/// Mapbox renders the basemap, which is tinted to the brand palette through the
/// Standard style's configuration rather than left as stock Mapbox. Markers are
/// rasterised from the design tokens at runtime, because this SDK version has no
/// view annotations and therefore cannot host Flutter widgets on the map.
/// The basemap's lighting, chosen by the clock but bounded by the theme.
///
/// The preset is not a colour, it is a light source: it decides the sky, the
/// shadows and how far the ground is lifted or sunk. So it has to agree with
/// the palette being sent alongside it. Picking purely by the hour meant a
/// light-themed app at nine in the evening sent the light map colours and the
/// `night` preset together, and the preset won: a near black basemap under a
/// white interface.
///
/// Within a theme the clock still gets a say, because dawn and dusk are the
/// cheapest way to make a map feel like it belongs to the moment. They are
/// given narrow windows rather than a quarter of the day each, since that is
/// how long they actually last this close to the equator.
///
/// A free function taking its clock as an argument, rather than a private
/// method reading DateTime.now(), so the rule can be tested across every hour
/// in both themes instead of only at whatever time the suite happens to run.
String spdMapLightPreset(Brightness brightness, {DateTime? now}) {
  final hour = (now ?? DateTime.now()).hour;
  if (brightness == Brightness.light) {
    return hour >= 6 && hour < 8 ? 'dawn' : 'day';
  }
  return hour >= 17 && hour < 19 ? 'dusk' : 'night';
}

/// The presets [spdMapLightPreset] can return, by theme.
///
/// Named so a test can assert the split without restating it, and so the
/// relationship is visible here: nothing dim belongs to the light theme and
/// nothing bright belongs to the dark one.
const spdMapLightPresets = <Brightness, Set<String>>{
  Brightness.light: {'dawn', 'day'},
  Brightness.dark: {'dusk', 'night'},
};

class SpdMap extends StatefulWidget {
  const SpdMap({
    super.key,
    required this.centre,
    this.controller,
    this.zoom = 15,
    this.pitch = 0,
    this.bearing = 0,
    this.markers = const [],
    this.lines = const [],
    this.onTap,
    this.onCameraChanged,
    this.interactive = true,
    // On by default. It was off, and every screen took the default, so the
    // "3D" map was a flat plan view everywhere except turn by turn.
    this.show3d = true,
    this.padding = EdgeInsets.zero,
    this.lightPreset,
    this.showLabels = true,
    this.onReady,
  });

  final LatLng centre;
  final SpdMapController? controller;
  final double zoom;
  final double pitch;
  final double bearing;
  final List<SpdMapMarker> markers;
  final List<SpdMapLine> lines;
  final ValueChanged<LatLng>? onTap;

  /// Fires as the user moves the camera, not when it is moved in code, so a
  /// screen that recentres cannot feed its own callback back into itself.
  final ValueChanged<LatLng>? onCameraChanged;

  final bool interactive;
  final bool show3d;

  /// Screen area the map should keep clear of its own centre.
  ///
  /// A sheet over the lower half of the screen means the map's centre is
  /// behind it. On the pin picker that put the pin, which marks the exact
  /// point being chosen, underneath the card asking about it. Padding moves
  /// the camera's centre into the free area, so what is drawn at the middle of
  /// that area really is the coordinate being reported.
  final EdgeInsets padding;

  /// Overrides the time-of-day lighting. Left null it follows the device clock,
  /// so navigation at night is actually dark.
  final String? lightPreset;

  final bool showLabels;

  /// Fires once the map exists, the style has loaded and the annotation layers
  /// are in place. A screen that wants to frame a route has to wait for this:
  /// camera calls before it are queued, but annotations before it are dropped.
  final VoidCallback? onReady;

  @override
  State<SpdMap> createState() => _SpdMapState();
}

class _SpdMapState extends State<SpdMap> {
  late final SpdMapController _controller =
      widget.controller ?? SpdMapController();

  mb.MapboxMap? _map;
  mb.PointAnnotationManager? _points;
  mb.PolylineAnnotationManager? _polylines;

  List<SpdMapMarker> _drawnMarkers = const [];
  List<SpdMapLine> _drawnLines = const [];
  bool _styleFailed = false;
  bool _styleLoaded = false;
  bool _userGesture = false;
  bool _announcedReady = false;

  /// The brightness the basemap and the markers were last drawn for.
  ///
  /// The map is the one surface in the app that cannot follow the theme by
  /// rebuilding. Its colours live in the native renderer, set once over a
  /// platform channel, and its markers are rasterised to PNG bytes and handed
  /// over. So a theme switch left a dark basemap and dark-drawn pins sitting on
  /// a light scaffold: the one screen in either app that ignored the setting
  /// entirely, and the most visible.
  Brightness? _drawnFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _drawnFor) return;
    final isFirst = _drawnFor == null;
    _drawnFor = brightness;
    // Nothing to re-send before the style has loaded: _onStyleLoaded does the
    // first pass itself, and calling in before the map exists is a no-op that
    // would only make the first paint look like it needed two.
    if (isFirst || !_styleLoaded) return;
    _applyStyle();
    // The pins carry the palette baked into their pixels, so they have to be
    // redrawn, not merely recoloured.
    _redraw();
  }

  @override
  void dispose() {
    _controller._detach();
    super.dispose();
  }

  Future<void> _onMapCreated(mb.MapboxMap map) async {
    _map = map;
    // The initial camera is applied here rather than through MapWidget, which
    // takes none. Setting it before attaching the controller means a camera
    // queued while the map did not yet exist still wins over this default.
    await map.setCamera(
      mb.CameraOptions(
        center: _point(widget.centre),
        zoom: widget.zoom,
        pitch: widget.pitch,
        bearing: widget.bearing,
        padding: _edges,
      ),
    );
    _controller._attach(map);

    // The SDK's own logo and attribution satisfy Mapbox's attribution
    // requirement, so they stay visible. Only the ornaments that duplicate our
    // own controls are turned off.
    await map.scaleBar.updateSettings(mb.ScaleBarSettings(enabled: false));
    await map.compass.updateSettings(mb.CompassSettings(enabled: false));

    map.addInteraction(
      mb.TapInteraction.onMap((context) {
        final onTap = widget.onTap;
        if (onTap == null) return;
        final position = context.point.coordinates;
        onTap(LatLng(position.lat.toDouble(), position.lng.toDouble()));
      }),
    );

    _points = await map.annotations.createPointAnnotationManager();
    _polylines = await map.annotations.createPolylineAnnotationManager();
    await _redraw();
    _maybeAnnounceReady();
  }

  /// Ready means both halves are done, and they finish in either order: the
  /// style can load before the annotation managers exist, or after.
  void _maybeAnnounceReady() {
    if (_announcedReady || !_styleLoaded || _points == null) return;
    _announcedReady = true;
    widget.onReady?.call();
  }

  /// Tints the basemap to the brand palette.
  ///
  /// Sent in two batches, because `setStyleImportConfigProperties` rejects the
  /// whole map it is given if one key is unknown to the installed SDK. With a
  /// single batch, one unsupported enhancement would silently cost every
  /// colour too and leave the stock Mapbox style behind, looking like the
  /// tinting was never written. Essentials go first and alone.
  Future<void> _applyStyle() async {
    final map = _map;
    // Reached from an async style callback, so the screen may already be gone.
    // Reading the palette off a dead element throws rather than returning a
    // stale one.
    if (map == null || !mounted) return;
    final p = context.spd;
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

    // Batch one: the look of the map itself.
    //
    // `default`, not `monochrome`. Monochrome strips the basemap of every
    // distinction it draws between water, park, road and ground, and the
    // overrides on top were all interface greys taken from card surfaces, so
    // the map came out as one flat grey sheet that said nothing about the
    // city. These colours are the map's own tokens: water looks like water
    // and a park looks like a park, in the brand's register.
    await _configure({
      'theme': 'default',
      'lightPreset':
          widget.lightPreset ?? spdMapLightPreset(Theme.of(context).brightness),
      'colorLand': hex(p.mapLand),
      'colorWater': hex(p.mapWater),
      'colorGreenspace': hex(p.mapGreenspace),
      'colorRoads': hex(p.mapRoad),
      'colorMotorways': hex(p.mapMotorway),
      'colorTrunks': hex(p.mapMotorway),
      'colorPlaceLabels': hex(p.mapPlaceLabel),
      'colorRoadLabels': hex(p.mapRoadLabel),
      'showPlaceLabels': widget.showLabels,
      'showRoadLabels': widget.showLabels,
      'showTransitLabels': false,
    });

    // Batch two: depth and detail. Worth having, not worth losing the colours
    // over, which is the whole reason these are separated.
    //
    // Buildings and landmarks are how anybody actually navigates Accra, where
    // a street name is often the least useful thing on the map. Points of
    // interest were off entirely, and "opposite the blue kiosk" is how an
    // address is given here, so the filling station on the corner is what
    // makes a pin mean something. Density 2 of 5 keeps the useful ones
    // without burying the route line.
    await _configure({
      'show3dObjects': widget.show3d,
      'show3dBuildings': widget.show3d,
      'show3dLandmarks': widget.show3d,
      'showLandmarkIcons': widget.showLabels,
      'showPointOfInterestLabels': widget.showLabels,
      'densityPointOfInterestLabels': 2,
      'colorPointOfInterestLabels': hex(p.mapPoiLabel),
      // Much of a Ghanaian compound is reached on foot from the road.
      'showPedestrianRoads': true,
    });
  }

  /// Applies one batch, and says so rather than failing the screen.
  ///
  /// A map that is not tinted is a nicety lost. A map that does not render is
  /// the screen gone, so nothing here is allowed to throw upward.
  Future<void> _configure(Map<String, Object> properties) async {
    try {
      await _map?.setStyleImportConfigProperties('basemap', properties);
    } catch (error) {
      // Once, not per frame.
      if (kDebugMode) {
        debugPrint(
          'SpdMap: style config rejected (${properties.keys.join(', ')}): '
          '$error',
        );
      }
    }
  }

  /// The widget's padding in the shape the SDK wants.
  mb.MbxEdgeInsets get _edges => mb.MbxEdgeInsets(
    top: widget.padding.top,
    left: widget.padding.left,
    bottom: widget.padding.bottom,
    right: widget.padding.right,
  );

  @override
  void didUpdateWidget(SpdMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.padding != widget.padding) {
      _map?.setCamera(mb.CameraOptions(padding: _edges));
    }
    if (!listEquals(oldWidget.markers, widget.markers) ||
        !listEquals(oldWidget.lines, widget.lines)) {
      _redraw();
    }
    if (oldWidget.lightPreset != widget.lightPreset ||
        oldWidget.show3d != widget.show3d ||
        oldWidget.showLabels != widget.showLabels) {
      _applyStyle();
    }
  }

  /// Annotations are replaced wholesale rather than diffed.
  ///
  /// There are a handful of them on any screen in this product, and a diff that
  /// has to match a rider marker across a heading change is more code and more
  /// ways to be wrong than deleting two and adding two.
  Future<void> _redraw() async {
    final points = _points;
    final polylines = _polylines;
    if (points == null || polylines == null) return;

    final markers = widget.markers;
    final lines = widget.lines;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final palette = context.spd;

    if (!listEquals(_drawnLines, lines)) {
      await polylines.deleteAll();
      for (final line in lines) {
        if (line.points.length < 2) continue;
        for (final run in _congestionRuns(line, palette)) {
          await polylines.create(
            mb.PolylineAnnotationOptions(
              geometry: mb.LineString(
                coordinates: run.points
                    .map((p) => mb.Position(p.longitude, p.latitude))
                    .toList(),
              ),
              lineColor: run.colour.toARGB32(),
              lineWidth: line.width,
              lineBorderColor: (line.casingColor ?? palette.routeCasing)
                  .toARGB32(),
              lineBorderWidth: 2,
              lineJoin: mb.LineJoin.ROUND,
            ),
          );
        }
      }
      _drawnLines = List.of(lines);
    }

    if (!listEquals(_drawnMarkers, markers)) {
      await points.deleteAll();
      for (final marker in markers) {
        final image = await _markerImage(marker, palette, dpr);
        await points.create(
          mb.PointAnnotationOptions(
            geometry: _point(marker.position),
            image: image,
            // The bitmap is rendered at device pixel ratio for sharpness, so it
            // has to be scaled back down to its logical size.
            iconSize: 1 / dpr,
            iconRotate: marker.kind == SpdMarkerKind.rider
                ? marker.heading
                : null,
            iconAnchor: marker.kind == SpdMarkerKind.pickup
                ? mb.IconAnchor.BOTTOM
                : mb.IconAnchor.CENTER,
          ),
        );
      }
      _drawnMarkers = List.of(markers);
    }
  }

  @override
  Widget build(BuildContext context) {
    final map = mb.MapWidget(
      key: const ValueKey('spd-map'),
      styleUri: SpdEnv.mapboxStyle,
      textureView: true,
      onMapCreated: _onMapCreated,
      onStyleLoadedListener: (_) async {
        _styleLoaded = true;
        await _applyStyle();
        _maybeAnnounceReady();
      },
      onMapLoadErrorListener: (_) {
        if (mounted && !_styleFailed) setState(() => _styleFailed = true);
      },
      onCameraChangeListener: (data) {
        // Only a gesture should feed the callback. Without this guard a screen
        // that recentres the camera reacts to its own move and can loop.
        if (!_userGesture) return;
        final onChanged = widget.onCameraChanged;
        if (onChanged == null) return;
        final centre = data.cameraState.center.coordinates;
        onChanged(LatLng(centre.lat.toDouble(), centre.lng.toDouble()));
      },
    );

    Widget child = Listener(
      onPointerDown: (_) => _userGesture = true,
      onPointerUp: (_) => _userGesture = false,
      child: map,
    );

    if (!widget.interactive) child = IgnorePointer(child: child);

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: context.spd.surfaceSunken, child: child),
        // A map that fails to load has to say so. A blank one reads as "nothing
        // here" rather than as broken, which is exactly how a zero byte tile
        // source once survived a full build and test pass in this codebase.
        if (_styleFailed)
          Positioned(
            left: SpdSpacing.s12,
            right: SpdSpacing.s12,
            bottom: SpdSpacing.s12,
            child: _MapWarning(),
          ),
      ],
    );
  }
}

class _MapWarning extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.warningMuted,
        borderRadius: BorderRadius.circular(SpdRadius.r12),
        border: Border.all(color: p.warning),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SpdSpacing.s12),
        child: Row(
          children: [
            Icon(Symbols.wifi_off_rounded, size: 18, color: p.warning),
            const SizedBox(width: SpdSpacing.s8),
            Expanded(
              child: Text(
                'Map not loading. Your pickup still works.',
                style: SpdText.labelMedium.copyWith(color: p.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Marker bitmaps
// ---------------------------------------------------------------------------

/// Rasterised markers, keyed so the same marker is drawn once per run.
///
/// This SDK version has no view annotations, so a marker cannot be a Flutter
/// widget and has to be a bitmap. Drawing them here rather than shipping PNGs
/// keeps the design tokens as the single source of the brand: change the palette
/// and the markers change with it.
final Map<String, Uint8List> _markerCache = {};

Future<Uint8List> _markerImage(
  SpdMapMarker marker,
  SpdPalette palette,
  double dpr,
) async {
  final colour = marker.color ?? _defaultColour(marker.kind, palette);
  final key = '${marker.kind.name}-${colour.toARGB32()}-$dpr';
  final cached = _markerCache[key];
  if (cached != null) return cached;

  final bytes = await _drawMarker(marker.kind, colour, palette, dpr);
  _markerCache[key] = bytes;
  return bytes;
}

Color _defaultColour(SpdMarkerKind kind, SpdPalette palette) => switch (kind) {
  SpdMarkerKind.pickup => palette.primary,
  SpdMarkerKind.rider => palette.textPrimary,
  SpdMarkerKind.destination => palette.accent,
};

Future<Uint8List> _drawMarker(
  SpdMarkerKind kind,
  Color colour,
  SpdPalette palette,
  double dpr,
) async {
  // Logical sizes; the canvas is scaled by dpr so the bitmap is sharp.
  const pinWidth = 34.0;
  const pinHeight = 44.0;
  const discSize = 38.0;

  final size = kind == SpdMarkerKind.pickup
      ? const Size(pinWidth, pinHeight)
      : const Size(discSize, discSize);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(dpr);

  final shadow = Paint()
    ..color = const Color(0x59000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

  switch (kind) {
    case SpdMarkerKind.pickup:
    case SpdMarkerKind.destination:
      if (kind == SpdMarkerKind.pickup) {
        // A teardrop: a disc with a tail that points at the exact coordinate,
        // which is why this kind anchors to the bottom of the bitmap.
        const radius = pinWidth / 2;
        final head = Offset(radius, radius);
        final path = Path()
          ..addOval(Rect.fromCircle(center: head, radius: radius))
          ..moveTo(radius - 7, radius + 9)
          ..lineTo(radius, pinHeight)
          ..lineTo(radius + 7, radius + 9)
          ..close();

        canvas.drawPath(path.shift(const Offset(0, 1)), shadow);
        canvas.drawPath(path, Paint()..color = colour);
        canvas.drawCircle(
          head,
          radius - 4,
          Paint()..color = palette.textInverse.withValues(alpha: 0.18),
        );
        canvas.drawCircle(
          head,
          radius - 9,
          Paint()..color = palette.textInverse,
        );
      } else {
        final centre = Offset(discSize / 2, discSize / 2);
        canvas.drawCircle(centre.translate(0, 1), discSize / 2 - 2, shadow);
        canvas.drawCircle(centre, discSize / 2 - 2, Paint()..color = colour);
        canvas.drawCircle(
          centre,
          discSize / 2 - 8,
          Paint()..color = palette.textInverse,
        );
      }

    case SpdMarkerKind.rider:
      // A disc with a chevron. The chevron points up in the bitmap and is
      // rotated by the annotation's iconRotate, so the heading is applied by
      // the renderer rather than by redrawing the bitmap on every GPS fix.
      final centre = Offset(discSize / 2, discSize / 2);
      canvas.drawCircle(centre.translate(0, 1), discSize / 2 - 2, shadow);
      canvas.drawCircle(centre, discSize / 2 - 2, Paint()..color = colour);
      canvas.drawCircle(
        centre,
        discSize / 2 - 4,
        Paint()
          ..color = palette.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final chevron = Path()
        ..moveTo(centre.dx, centre.dy - 9)
        ..lineTo(centre.dx + 7, centre.dy + 8)
        ..lineTo(centre.dx, centre.dy + 3.5)
        ..lineTo(centre.dx - 7, centre.dy + 8)
        ..close();
      canvas.drawPath(chevron, Paint()..color = palette.textInverse);
  }

  final image = await recorder.endRecording().toImage(
    (size.width * dpr).ceil(),
    (size.height * dpr).ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

/// Zoom and recentre, as a glass pill that floats over the map.
class SpdMapControls extends StatelessWidget {
  const SpdMapControls({super.key, required this.controller, this.onRecentre});

  final SpdMapController controller;
  final VoidCallback? onRecentre;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onRecentre != null) ...[
          _ControlButton(
            icon: Symbols.my_location_rounded,
            semanticLabel: 'Recentre the map',
            onTap: onRecentre!,
          ),
          const SizedBox(height: SpdSpacing.s8),
        ],
        SpdGlassPill(
          children: [
            _ControlButton(
              icon: Symbols.add_rounded,
              semanticLabel: 'Zoom in',
              onTap: () => controller.zoomBy(1),
              transparent: true,
            ),
            Container(height: 1, width: 24, color: context.spd.divider),
            _ControlButton(
              icon: Symbols.remove_rounded,
              semanticLabel: 'Zoom out',
              onTap: () => controller.zoomBy(-1),
              transparent: true,
            ),
          ],
        ),
      ],
    );
  }
}

/// A vertical glass container for map controls.
class SpdGlassPill extends StatelessWidget {
  const SpdGlassPill({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: SpdGlass.blurMedium,
          sigmaY: SpdGlass.blurMedium,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: SpdGlass.tintDark,
            borderRadius: BorderRadius.circular(SpdRadius.r20),
            border: Border.all(color: SpdGlass.borderDark),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.transparent = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String semanticLabel;
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    // 44 square is the floor for a touch target, whatever the drawn size.
    final button = SizedBox(
      width: 44,
      height: 44,
      child: Center(child: Icon(icon, size: 20, color: p.textPrimary)),
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      child: SpdScaleTap(
        onTap: onTap,
        child: transparent ? button : SpdGlassPill(children: [button]),
      ),
    );
  }
}

/// Bearing between two points, in degrees clockwise from north.
///
/// Kept here because the rider marker needs a heading even when the device is
/// not reporting one, and two consecutive positions are enough to infer it.
double spdBearing(LatLng from, LatLng to) {
  final lat1 = from.latitude * math.pi / 180;
  final lat2 = to.latitude * math.pi / 180;
  final dLon = (to.longitude - from.longitude) * math.pi / 180;
  final y = math.sin(dLon) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}
