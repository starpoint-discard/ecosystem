import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cancellable_tile_provider/flutter_map_cancellable_tile_provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/env.dart';
import 'tokens.g.dart';

/// The map used by every screen in the app.
///
/// flutter_map draws OpenStreetMap data through OpenFreeMap tiles: no API key,
/// no quota, no billing, and self hostable if the project ever wants to stop
/// depending on a third party. OSM's attribution requirement is met by the
/// credit in the corner, which is a licence condition rather than a nicety.
class SpdMap extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: centre,
        initialZoom: zoom,
        minZoom: 3,
        maxZoom: 19,
        backgroundColor: SpdColors.neutral850,
        interactionOptions: InteractionOptions(
          flags: interactive
              ? InteractiveFlag.pinchZoom |
                    InteractiveFlag.drag |
                    InteractiveFlag.doubleTapZoom
              : InteractiveFlag.none,
        ),
        onTap: onTap == null ? null : (tapPosition, point) => onTap!(point),
        onPositionChanged: onPositionChanged == null
            ? null
            : (position, hasGesture) {
                // Only report gestures, or programmatic recentring would feed
                // back into whatever the caller does with the new centre.
                if (hasGesture) onPositionChanged!(position.center);
              },
      ),
      children: [
        TileLayer(
          urlTemplate: SpdEnv.tileUrlTemplate,
          userAgentPackageName: 'com.starpointdiscard.app',
          // Cancels tile requests for panes the user has already scrolled past,
          // which matters a lot on the patchy connections this service runs on.
          tileProvider: CancellableNetworkTileProvider(),
          maxNativeZoom: 19,
          errorTileCallback: (tile, error, stack) {},
        ),
        if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
        if (markers.isNotEmpty) MarkerLayer(markers: markers),
        if (showAttribution)
          const Align(alignment: Alignment.bottomRight, child: _Attribution()),
      ],
    );
  }
}

/// OpenStreetMap's licence requires visible credit wherever its data is shown.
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
            'OpenStreetMap',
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
