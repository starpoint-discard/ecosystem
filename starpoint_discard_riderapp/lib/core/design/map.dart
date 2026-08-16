import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/env.dart';
import 'tokens.g.dart';

/// The map used by every screen in the app.
///
/// flutter_map draws OpenStreetMap data as raster tiles from the source in
/// [SpdEnv.tileUrlTemplate]: no API key, no billing, and self hostable. The
/// credit in the corner satisfies the licence, which requires it.
///
/// Tile failures are surfaced rather than swallowed. They were previously
/// discarded by an empty `errorTileCallback`, so when the configured source
/// began answering with empty bodies every map went blank in silence and the
/// only clue was decoder noise in the platform log.
class SpdMap extends StatefulWidget {
  const SpdMap({
    super.key,
    required this.centre,
    this.controller,
    this.zoom = 15,
    this.markers = const [],
    this.polylines = const [],
    this.onTap,
    this.onPositionChanged,
    this.interactive = true,
    this.showAttribution = true,
  });

  final LatLng centre;
  final MapController? controller;
  final double zoom;
  final List<Marker> markers;
  final List<Polyline> polylines;
  final ValueChanged<LatLng>? onTap;
  final ValueChanged<LatLng>? onPositionChanged;
  final bool interactive;
  final bool showAttribution;

  @override
  State<SpdMap> createState() => _SpdMapState();
}

class _SpdMapState extends State<SpdMap> {
  /// Tiles that failed since the last one succeeded.
  ///
  /// A handful of failures is normal on a patchy connection and recovers on its
  /// own, so the warning only appears once enough have failed in a row that the
  /// map is plainly not drawing. Otherwise a single dropped tile would accuse a
  /// working map of being broken.
  int _consecutiveTileErrors = 0;
  bool get _tilesUnavailable => _consecutiveTileErrors >= _errorsBeforeWarning;

  static const _errorsBeforeWarning = 6;

  void _onTileError(Object error) {
    if (_tilesUnavailable) return;
    _consecutiveTileErrors++;
    // Logged once, on the transition, so a failing source cannot spam the log
    // the way the raw decoder errors did.
    if (_tilesUnavailable) {
      debugPrint(
        'SpdMap: tiles are not loading from ${SpdEnv.tileUrlTemplate} '
        '($error). Check SPD_TILE_URL points at a raster tile endpoint.',
      );
      _rebuild();
    }
  }

  void _onTileLoaded() {
    if (_consecutiveTileErrors == 0) return;
    _consecutiveTileErrors = 0;
    _rebuild();
  }

  /// Both callers can fire mid build: `tileBuilder` runs inside the layer's
  /// build, and an image stream can complete synchronously. Rebuilding on the
  /// next frame keeps either from calling setState during a build.
  void _rebuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _buildMap(context),
        if (_tilesUnavailable)
          const Align(alignment: Alignment.topCenter, child: _TileWarning()),
      ],
    );
  }

  Widget _buildMap(BuildContext context) {
    return FlutterMap(
      mapController: widget.controller,
      options: MapOptions(
        initialCenter: widget.centre,
        initialZoom: widget.zoom,
        minZoom: 3,
        maxZoom: 19,
        backgroundColor: SpdColors.neutral850,
        interactionOptions: InteractionOptions(
          flags: widget.interactive
              ? InteractiveFlag.pinchZoom |
                    InteractiveFlag.drag |
                    InteractiveFlag.doubleTapZoom
              : InteractiveFlag.none,
        ),
        onTap: widget.onTap == null
            ? null
            : (tapPosition, point) => widget.onTap!(point),
        onPositionChanged: widget.onPositionChanged == null
            ? null
            : (position, hasGesture) {
                // Only report gestures, or programmatic recentring would feed
                // back into whatever the caller does with the new centre.
                if (hasGesture) widget.onPositionChanged!(position.center);
              },
      ),
      children: [
        TileLayer(
          urlTemplate: SpdEnv.tileUrlTemplate,
          subdomains: SpdEnv.tileSubdomains,
          userAgentPackageName: 'com.starpointdiscard.app',
          // Cancels tile requests for panes the user has already scrolled past,
          // which matters a lot on the patchy connections this service runs on.
          tileProvider: CancellableNetworkTileProvider(),
          maxNativeZoom: 20,
          // Fills {r} with @2x where the source offers it, so the map is not
          // the one soft thing on an otherwise sharp screen.
          retinaMode: RetinaMode.isHighDensity(context),
          errorTileCallback: (tile, error, stack) => _onTileError(error),
          tileBuilder: (context, tileWidget, tile) {
            // The only signal flutter_map gives that a tile arrived intact.
            if (!tile.loadError) _onTileLoaded();
            return tileWidget;
          },
        ),
        if (widget.polylines.isNotEmpty)
          PolylineLayer(polylines: widget.polylines),
        if (widget.markers.isNotEmpty) MarkerLayer(markers: widget.markers),
        if (widget.showAttribution)
          const Align(alignment: Alignment.bottomRight, child: _Attribution()),
      ],
    );
  }
}

/// Shown when tiles stop arriving, so a blank map explains itself.
///
/// The failure it was written for produced a perfectly plausible empty grey
/// rectangle, which reads as "no map here" rather than "the map is broken".
class _TileWarning extends StatelessWidget {
  const _TileWarning();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(SpdSpacing.s12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SpdColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(SpdRadius.r12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SpdSpacing.s12,
            vertical: SpdSpacing.s8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Symbols.wifi_off,
                size: 16,
                color: SpdColors.textSecondary,
              ),
              const SizedBox(width: SpdSpacing.s8),
              Flexible(
                child: Text(
                  'Map not loading. Your pickup still works.',
                  style: SpdText.labelSmall.copyWith(
                    color: SpdColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// OpenStreetMap's licence requires visible credit wherever its data is shown,
/// and the tile renderer's terms require crediting it too. Both names come from
/// [SpdEnv.tileAttribution] so pointing the app at another source cannot leave
/// it crediting one it no longer uses.
class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: SpdColors.background.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            SpdEnv.tileAttribution,
            style: SpdText.labelSmall.copyWith(
              fontSize: 9,
              color: SpdColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pin marking the pickup location, matching the map pin in the Figma frame.
Marker spdPinMarker(LatLng position, {Color? color}) => Marker(
  point: position,
  width: 44,
  height: 52,
  alignment: Alignment.topCenter,
  child: Icon(
    Symbols.location_on,
    fill: 1,
    size: 44,
    color: color ?? SpdColors.danger,
  ),
);

/// Rider marker, rotated to face travel direction.
///
/// Kept separate from the pin because it moves: the tracking screen animates
/// between position updates rather than teleporting the marker.
Marker spdRiderMarker(LatLng position, {double heading = 0}) => Marker(
  point: position,
  width: 44,
  height: 44,
  child: Transform.rotate(
    angle: heading * 3.1415926535 / 180,
    child: Container(
      decoration: const BoxDecoration(
        color: SpdColors.textPrimary,
        shape: BoxShape.circle,
      ),
      padding: const EdgeInsets.all(6),
      child: const Icon(
        Symbols.navigation,
        fill: 1,
        size: 24,
        color: SpdColors.background,
      ),
    ),
  ),
);

/// Zoom and recentre controls, drawn as the 43x108 pill in the Figma map frame.
class SpdMapControls extends StatelessWidget {
  const SpdMapControls({super.key, required this.controller, this.onRecentre});

  final MapController controller;
  final VoidCallback? onRecentre;

  void _zoomBy(double delta) {
    final camera = controller.camera;
    controller.move(camera.center, (camera.zoom + delta).clamp(3, 19));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onRecentre != null)
          _ControlButton(
            icon: Symbols.my_location,
            tooltip: 'Centre on me',
            onPressed: onRecentre!,
          ),
        const SizedBox(height: SpdSpacing.s8),
        Container(
          width: 43,
          decoration: BoxDecoration(
            color: SpdColors.neutral600,
            borderRadius: BorderRadius.circular(SpdRadius.r9),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ControlButton(
                icon: Symbols.add,
                tooltip: 'Zoom in',
                onPressed: () => _zoomBy(1),
                flat: true,
              ),
              Container(
                height: 1,
                width: 24,
                color: SpdColors.textPrimary.withValues(alpha: 0.3),
              ),
              _ControlButton(
                icon: Symbols.remove,
                tooltip: 'Zoom out',
                onPressed: () => _zoomBy(-1),
                flat: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.flat = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: flat ? Colors.transparent : SpdColors.neutral600,
        borderRadius: BorderRadius.circular(SpdRadius.r9),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(SpdRadius.r9),
          // 44 square keeps these above the accessible touch target size even
          // though the Figma control is narrower.
          child: SizedBox(
            width: 43,
            height: 44,
            child: Icon(icon, color: SpdColors.textPrimary, size: 22),
          ),
        ),
      ),
    );
  }
}
