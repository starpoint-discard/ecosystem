import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../pickups/domain/pickup_models.dart';

/// Where the work is, on the rider's own home screen.
///
/// The dashboard used to say "2 jobs near you right now" over a screen that
/// was otherwise empty, and a number is not something a rider can act on. They
/// are deciding whether it is worth going out, and that decision is about
/// direction: three jobs clustered along the road they are already on is a
/// different answer from three scattered across the city.
///
/// Non interactive on purpose. It is a view of the situation, and a map you
/// can accidentally drag while thumbing past it is a map that fights the list
/// it sits in. Tapping it opens the Jobs tab, where panning belongs.
class WorkMap extends ConsumerWidget {
  const WorkMap({super.key, required this.jobs, required this.isOnline});

  final List<NearbyJob> jobs;
  final bool isOnline;

  /// Accra, for a rider who has not reported a position yet.
  static const _fallback = LatLng(5.6037, -0.1870);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placed = jobs.where((job) => job.position != null).toList();

    final centre = placed.isEmpty
        ? _fallback
        // The nearest job. Centring on the average of a scattered set puts the
        // camera in the middle of nowhere, between the jobs rather than on any
        // of them.
        : placed.first.position!;

    return ClipRRect(
      borderRadius: BorderRadius.circular(SpdRadius.r24),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            Positioned.fill(
              child: SpdMap(
                centre: centre,
                zoom: placed.length > 1 ? 12.5 : 14,
                pitch: 45,
                interactive: false,
                markers: [
                  for (final job in placed)
                    SpdMapMarker(
                      position: job.position!,
                      kind: SpdMarkerKind.pickup,
                    ),
                ],
              ),
            ),

            // A tap target over the whole thing, above the map so the map does
            // not swallow it.
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: () => context.go(Routes.jobs)),
              ),
            ),

            Positioned(
              left: SpdSpacing.s12,
              bottom: SpdSpacing.s12,
              right: SpdSpacing.s12,
              child: IgnorePointer(
                child: _Caption(count: placed.length, isOnline: isOnline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A glass strip saying what the map is showing.
class _Caption extends StatelessWidget {
  const _Caption({required this.count, required this.isOnline});

  final int count;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;

    final (icon, text) = switch ((isOnline, count)) {
      (false, _) => (Symbols.toggle_off, 'Go online to see work near you'),
      (true, 0) => (Symbols.radar, 'Nothing open nearby just now'),
      (true, 1) => (Symbols.pin_drop, '1 job waiting nearby'),
      (true, final n) => (Symbols.pin_drop, '$n jobs waiting nearby'),
    };

    return SpdGlassPanel(
      borderRadius: BorderRadius.circular(SpdRadius.r16),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SpdSpacing.s12,
          vertical: SpdSpacing.s8,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: isOnline && count > 0
                  ? palette.primary
                  : palette.textSecondary,
            ),
            const SizedBox(width: SpdSpacing.s8),
            Expanded(
              child: Text(
                text,
                style: SpdText.labelLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (count > 0)
              Icon(
                Symbols.chevron_right,
                size: 18,
                color: palette.textSecondary,
              ),
          ],
        ),
      ),
    );
  }
}
