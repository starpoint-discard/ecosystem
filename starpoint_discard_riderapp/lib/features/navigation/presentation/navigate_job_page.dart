import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/core.dart';
import '../data/voice_guidance.dart';
import '../../pickups/data/pickup_repository.dart';
import '../../pickups/domain/pickup_models.dart';
import '../../pickups/presentation/available_jobs_page.dart';

/// Turn by turn navigation to a claimed job.
///
/// Follows the Figma "map/ contact" frame: the Map View pill at 31,41 sized
/// 121x46 with radius 40, and the 360x144 sheet at y656 with the top corners
/// rounded to 30, carrying the location, the customer name and the pickup id.
/// The instruction banner and the status action are additions, since the design
/// has no navigation state; both are listed in PROGRESS.md.
///
/// The route is fetched once from OSRM and cached in the database. Progress is
/// then computed locally on each GPS fix, and only a genuine wrong turn asks for
/// a new route.
class NavigateJobPage extends ConsumerStatefulWidget {
  const NavigateJobPage({super.key, required this.pickupId});

  final String pickupId;

  @override
  ConsumerState<NavigateJobPage> createState() => _NavigateJobPageState();
}

class _NavigateJobPageState extends ConsumerState<NavigateJobPage> {
  final _mapController = SpdMapController();
  final _eta = EtaEstimator();

  StreamSubscription<Position>? _positionStream;
  NavigationEngine? _engine;
  NavigationProgress? _progress;
  GeoRoute? _route;
  LatLng? _position;

  /// Degrees clockwise from north, used to point the rider marker.
  ///
  /// A stationary GPS fix reports a heading of -1 rather than a bearing, so
  /// the last real heading is kept instead. Without that the marker snaps to
  /// north every time the rider stops at a light.
  double _heading = 0;

  bool _isAdvancing = false;
  String? _routeError;

  final _voice = VoiceGuidance();
  bool _muted = false;

  /// Whether the camera follows the rider.
  ///
  /// Panning the map turns it off, or the view is yanked back under the
  /// rider's finger every time a fix arrives. A control brings it back.
  bool _following = true;
  bool _rerouting = false;

  @override
  void initState() {
    super.initState();
    // Deferred so the first frame paints before permissions are requested.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    unawaited(_voice.init());
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    unawaited(_voice.dispose());
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!await _ensurePermission()) return;

    final first = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    if (!mounted) return;
    _position = LatLng(first.latitude, first.longitude);

    await _fetchRoute();

    // A distance filter rather than a timer: standing still should not burn
    // battery pushing identical positions to the server.
    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen(_onPosition, onError: (_) {});
  }

  Future<bool> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (mounted) showSpdError(context, 'Turn on location to navigate.');
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (mounted) {
        showSpdError(context, 'Location permission is needed to navigate.');
      }
      return false;
    }
    return true;
  }

  Future<void> _fetchRoute() async {
    final pickup = ref.read(jobProvider(widget.pickupId)).valueOrNull;
    final from = _position;
    if (pickup == null || from == null) return;

    final result = await ref
        .read(geoServiceProvider)
        .route(from, pickup.position);
    if (!mounted) return;

    switch (result) {
      case Ok(:final value):
        setState(() {
          _route = value;
          _engine = NavigationEngine(route: value);
          _routeError = null;
        });
        // Caching server side is what lets the customer's tracking screen draw
        // the same line and read the same instruction the rider is following.
        await ref
            .read(pickupRepositoryProvider)
            .saveRoute(
              pickupId: widget.pickupId,
              geometry: value.encodedGeometry ?? '',
              distanceMetres: value.distanceMetres,
              durationSeconds: value.duration.inSeconds,
              steps: value.steps,
              origin: from,
            );
      case Err(:final failure):
        // Routing is a convenience; the job is still doable without a line on
        // the map, so this reports rather than blocks.
        setState(() => _routeError = failure.message);
    }
  }

  Future<void> _onPosition(Position position) async {
    final point = LatLng(position.latitude, position.longitude);
    _eta.addSample(position.speed);

    final progress = _engine?.update(point);
    if (!mounted) return;
    setState(() {
      _position = point;
      _progress = progress;
      if (position.heading >= 0) _heading = position.heading;
    });

    // Speak the cue for where the rider actually is, not where the step began.
    await _voice.onProgress(
      stepIndex: progress?.stepIndex ?? 0,
      step: _stepAt(progress?.stepIndex),
      distanceToManoeuvre: progress?.distanceToNextManoeuvre ?? double.infinity,
    );

    // The camera leads slightly and tilts, which is what makes a navigation
    // view readable at speed: a flat overhead map gives no sense of what is
    // coming next.
    if (_following) {
      await _mapController.move(
        progress?.snapped ?? point,
        zoom: 17.5,
        bearing: _heading,
        pitch: 55,
        animate: false,
      );
    }

    await ref
        .read(pickupRepositoryProvider)
        .pushPosition(
          position: point,
          heading: position.heading,
          speedMps: position.speed,
          accuracyMetres: position.accuracy,
          pickupId: widget.pickupId,
          distanceRemainingMetres: progress?.distanceRemaining,
          stepIndex: progress?.stepIndex,
          isOffRoute: progress?.isOffRoute ?? false,
        );

    // Only a sustained departure from the route earns a new one.
    if (_engine?.needsReroute ?? false) {
      _engine!.resetRerouteCounter();
      if (mounted) setState(() => _rerouting = true);
      await _voice.announce('Getting a new route.');
      await _fetchRoute();
      if (mounted) setState(() => _rerouting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(jobProvider(widget.pickupId));

    return Scaffold(
      backgroundColor: context.spd.background,
      body: job.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.spd.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load this job.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
          ),
        ),
        data: (pickup) => Stack(
          children: [
            Positioned.fill(
              child: SpdMap(
                centre: _progress?.snapped ?? _position ?? pickup.position,
                controller: _mapController,
                zoom: 17.5,
                // Tilted and turned to face the way the rider is going. A flat
                // overhead map gives no sense of what is coming next.
                pitch: 55,
                bearing: _heading,
                show3d: true,
                // Road names matter here and nothing else does: a navigation
                // view cluttered with shops is harder to read at speed.
                showLabels: true,
                markers: [
                  SpdMapMarker(
                    position: pickup.position,
                    kind: SpdMarkerKind.destination,
                  ),
                  if (_progress?.snapped != null || _position != null)
                    SpdMapMarker(
                      position: _progress?.snapped ?? _position!,
                      kind: SpdMarkerKind.rider,
                      heading: _heading,
                    ),
                ],
                lines: [
                  if (_route != null && _route!.points.isNotEmpty)
                    SpdMapLine(
                      points: _route!.points,
                      congestion: _route!.congestion,
                      width: 9,
                    ),
                ],
                // Any pan is a deliberate look around, so stop fighting it.
                onCameraChanged: (_) {
                  if (_following) setState(() => _following = false);
                },
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(SpdSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ManoeuvreBanner(
                      step: _stepAt(_progress?.stepIndex),
                      distance: _progress?.distanceToNextManoeuvre,
                      offRoute: _progress?.isOffRoute ?? false,
                      rerouting: _rerouting,
                      muted: _muted,
                      onBack: () => context.pop(),
                      onToggleMute: () {
                        setState(() => _muted = !_muted);
                        unawaited(_voice.setMuted(_muted));
                      },
                    ),
                    if (_routeError != null)
                      _RouteWarning(message: _routeError!),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!_following)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: SpdSpacing.s8,
                              ),
                              child: _RecentreButton(
                                onTap: () {
                                  setState(() => _following = true);
                                  final centre =
                                      _progress?.snapped ?? _position;
                                  if (centre != null) {
                                    _mapController.move(
                                      centre,
                                      zoom: 17.5,
                                      bearing: _heading,
                                      pitch: 55,
                                    );
                                  }
                                },
                              ),
                            ),
                          SpdMapControls(controller: _mapController),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _JobSheet(
                pickup: pickup,
                progress: _progress,
                eta: _eta,
                route: _route,
                isAdvancing: _isAdvancing,
                onAdvance: () => _advance(pickup),
                onCall: () => _call(pickup),
              ),
            ),
          ],
        ),
      ),
    );
  }

  RouteStep? _stepAt(int? index) {
    final steps = _route?.steps;
    if (steps == null || index == null || index < 0 || index >= steps.length) {
      return null;
    }
    return steps[index];
  }

  Future<void> _call(Pickup pickup) async {
    final phone = pickup.customerPhone;
    if (phone == null) {
      showSpdError(context, 'No phone number on this booking.');
      return;
    }
    final uri = Uri(scheme: 'tel', path: phone);
    if (!await launchUrl(uri)) {
      if (mounted) showSpdError(context, 'Could not open the dialler.');
    }
  }

  /// Moves the job to its next state, or opens the Approval sheet at the end.
  Future<void> _advance(Pickup pickup) async {
    final next = switch (pickup.status) {
      PickupStatus.claimed => PickupStatus.enRoute,
      PickupStatus.enRoute => PickupStatus.arrived,
      PickupStatus.arrived => PickupStatus.collecting,
      _ => null,
    };

    setState(() => _isAdvancing = true);

    final repository = ref.read(pickupRepositoryProvider);
    final result = next == null
        ? await _confirmCompletion(pickup)
        : await repository.advanceStatus(pickup.id, next);

    if (!mounted) return;
    setState(() => _isAdvancing = false);
    if (result == null) return;

    switch (result) {
      case Ok():
        ref.invalidate(jobProvider(widget.pickupId));
        ref.invalidate(myJobsProvider);
        if (next == null && mounted) context.pop();
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }

  /// The Figma "Approval" frame, shown as a sheet before completing.
  Future<Result<void>?> _confirmCompletion(Pickup pickup) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      builder: (sheetContext) => _ApprovalSheet(
        onConfirm: () => Navigator.of(sheetContext).pop(true),
        onCancel: () => Navigator.of(sheetContext).pop(false),
      ),
    );
    if (confirmed != true) return null;

    final result = await ref
        .read(pickupRepositoryProvider)
        .completeJob(pickup.id);
    return result.map((_) {});
  }
}

/// The instruction the rider acts on.
///
/// This is the one piece of the screen that has to be readable in a glance at
/// speed, so it is the largest thing on it: the arrow and the distance carry
/// the instruction, and the road name is the confirmation underneath.
///
/// It also owns the two states that matter more than the turn itself. Off route
/// says the line on the map no longer applies, and rerouting says a new one is
/// coming, because silence in either case looks identical to working.
class _ManoeuvreBanner extends StatelessWidget {
  const _ManoeuvreBanner({
    required this.step,
    required this.distance,
    required this.offRoute,
    required this.rerouting,
    required this.muted,
    required this.onBack,
    required this.onToggleMute,
  });

  final RouteStep? step;
  final double? distance;
  final bool offRoute;
  final bool rerouting;
  final bool muted;
  final VoidCallback onBack;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final showing = step;

    return SpdGlassPanel(
      borderRadius: BorderRadius.circular(SpdRadius.r24),
      shadows: const [SpdShadows.shadow5],
      padding: const EdgeInsets.all(SpdSpacing.s12),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: 'Back',
            child: SpdScaleTap(
              onTap: onBack,
              child: Icon(
                Symbols.arrow_back_ios_new,
                size: 20,
                color: p.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: SpdSpacing.s12),
          if (rerouting)
            SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: p.primary,
              ),
            )
          else
            Icon(
              showing == null
                  ? Symbols.straight
                  : spdManeuverIcon(
                      showing.maneuverType,
                      showing.maneuverModifier,
                    ),
              size: 40,
              fill: 1,
              color: offRoute ? p.warning : p.primary,
            ),
          const SizedBox(width: SpdSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rerouting
                      ? 'Finding a new route'
                      : offRoute
                      ? 'Off the route'
                      : distance == null
                      ? 'Follow the route'
                      : spdManeuverDistance(distance!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SpdText.headlineSmall.copyWith(
                    color: offRoute ? p.warning : p.textPrimary,
                  ),
                ),
                Text(
                  rerouting
                      ? 'Keep going, this will update'
                      : showing?.bannerText.isNotEmpty == true
                      ? showing!.bannerText
                      : 'Head to the pickup',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SpdText.bodyMedium.copyWith(color: p.textSecondary),
                ),
                if (showing?.bannerSub != null)
                  Text(
                    showing!.bannerSub!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.labelMedium.copyWith(color: p.textTertiary),
                  ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: muted ? 'Unmute voice guidance' : 'Mute voice guidance',
            child: SpdScaleTap(
              onTap: onToggleMute,
              child: Container(
                padding: const EdgeInsets.all(SpdSpacing.s8),
                decoration: BoxDecoration(
                  color: muted ? p.surfaceRaised : p.primaryMuted,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  muted ? Symbols.volume_off : Symbols.volume_up,
                  size: 20,
                  fill: 1,
                  color: muted ? p.textTertiary : p.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Brings the camera back to the rider after a manual pan.
class _RecentreButton extends StatelessWidget {
  const _RecentreButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Semantics(
      button: true,
      label: 'Follow my position',
      child: SpdScaleTap(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: p.primary,
            shape: BoxShape.circle,
            boxShadow: const [SpdShadows.shadow3],
          ),
          child: Icon(
            Symbols.navigation,
            size: 20,
            fill: 1,
            color: p.primaryText,
          ),
        ),
      ),
    );
  }
}

class _RouteWarning extends StatelessWidget {
  const _RouteWarning({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: SpdSpacing.s8),
      padding: const EdgeInsets.all(SpdSpacing.s12),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r12),
      ),
      child: Text(
        '$message You can still drive there using the pin.',
        style: SpdText.labelMedium.copyWith(color: context.spd.warning),
      ),
    );
  }
}

/// The 360x144 bottom sheet from the design, rounded 30 at the top.
class _JobSheet extends StatelessWidget {
  const _JobSheet({
    required this.pickup,
    required this.progress,
    required this.eta,
    required this.route,
    required this.isAdvancing,
    required this.onAdvance,
    required this.onCall,
  });

  final Pickup pickup;
  final NavigationProgress? progress;
  final EtaEstimator eta;
  final GeoRoute? route;
  final bool isAdvancing;
  final VoidCallback onAdvance;
  final VoidCallback onCall;

  String get _actionLabel => switch (pickup.status) {
    PickupStatus.claimed => 'Start driving',
    PickupStatus.enRoute => 'I have arrived',
    PickupStatus.arrived => 'Start collecting',
    PickupStatus.collecting => 'Complete Request',
    _ => 'Done',
  };

  @override
  Widget build(BuildContext context) {
    final remaining = progress?.distanceRemaining;
    final seconds = remaining == null
        ? null
        : eta.estimateSeconds(
            distanceRemaining: remaining,
            routeDistance: route?.distanceMetres ?? 0,
            routeDuration: route?.duration.inSeconds ?? 0,
          );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        SpdSpacing.s24,
        SpdSpacing.s20,
        SpdSpacing.s24,
        SpdSpacing.s24,
      ),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    pickup.addressSummary.isEmpty
                        ? 'Pickup location'
                        : pickup.addressSummary,
                    style: SpdText.headlineSmall.copyWith(fontSize: 20),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (seconds != null) ...[
                  const SizedBox(width: SpdSpacing.s8),
                  // Unflexed, this claimed its full width first and squeezed
                  // the address, which is the more important of the two.
                  Flexible(
                    child: SpdFittedLabel(
                      formatDuration(Duration(seconds: seconds)),
                      alignment: Alignment.centerRight,
                      style: SpdText.headlineSmall.copyWith(
                        fontSize: 20,
                        color: context.spd.success,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: SpdSpacing.s4),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pickup.customerName ?? 'Customer',
                        style: SpdText.titleMedium.copyWith(fontSize: 16),
                      ),
                      Text(
                        'Pickup ID -${pickup.reference}'
                        '${remaining == null ? '' : '  ·  ${formatDistance(remaining)}'}',
                        style: SpdText.labelLarge.copyWith(
                          fontSize: 14,
                          color: context.spd.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filled(
                  onPressed: onCall,
                  icon: const Icon(Symbols.call, fill: 1),
                  tooltip: 'Call the customer',
                  style: IconButton.styleFrom(
                    backgroundColor: context.spd.textPrimary,
                    foregroundColor: context.spd.background,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SpdSpacing.s16),
            SpdPrimaryButton(
              label: _actionLabel,
              height: 52,
              isLoading: isAdvancing,
              onPressed: isAdvancing ? null : onAdvance,
            ),
          ],
        ),
      ),
    );
  }
}

/// The Figma "Approval" frame: a white card with the mark, the heading in
/// 32/900, the confirmation line, and the two 117x44 buttons at radius 18.
class _ApprovalSheet extends StatelessWidget {
  const _ApprovalSheet({required this.onConfirm, required this.onCancel});

  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(SpdSpacing.s24),
        padding: const EdgeInsets.symmetric(
          horizontal: SpdSpacing.s24,
          vertical: SpdSpacing.s32,
        ),
        decoration: BoxDecoration(
          color: context.spd.textPrimary,
          borderRadius: BorderRadius.circular(SpdRadius.r20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.task_alt, size: 90, color: context.spd.surface),
            const SizedBox(height: SpdSpacing.s16),
            Text(
              'Approval',
              style: SpdText.titleMedium.copyWith(
                fontSize: 32,
                color: context.spd.surface,
              ),
            ),
            const SizedBox(height: SpdSpacing.s8),
            Text(
              'confirm that pickup job is complete',
              textAlign: TextAlign.center,
              style: SpdText.labelLarge.copyWith(
                fontSize: 14,
                color: context.spd.surface,
              ),
            ),
            const SizedBox(height: SpdSpacing.s32),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ApprovalButton(
                  label: 'Cancel',
                  onPressed: onCancel,
                  outlined: true,
                ),
                _ApprovalButton(label: 'Confirm', onPressed: onConfirm),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ApprovalButton extends StatelessWidget {
  const _ApprovalButton({
    required this.label,
    required this.onPressed,
    this.outlined = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 117,
      height: 44,
      child: outlined
          ? OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                foregroundColor: context.spd.surface,
                side: BorderSide(color: context.spd.surface),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(label),
            )
          : FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: context.spd.surface,
                foregroundColor: context.spd.textPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(label),
            ),
    );
  }
}

final jobProvider = FutureProvider.autoDispose.family<Pickup, String>((
  ref,
  id,
) async {
  final result = await ref.watch(pickupRepositoryProvider).loadJobDetails(id);
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});
