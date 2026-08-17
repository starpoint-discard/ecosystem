import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/core.dart';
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
  final _mapController = MapController();
  final _eta = EtaEstimator();

  StreamSubscription<Position>? _positionStream;
  NavigationEngine? _engine;
  NavigationProgress? _progress;
  GeoRoute? _route;
  LatLng? _position;
  bool _isAdvancing = false;
  String? _routeError;

  @override
  void initState() {
    super.initState();
    // Deferred so the first frame paints before permissions are requested.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _positionStream?.cancel();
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
    });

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
      await _fetchRoute();
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = ref.watch(jobProvider(widget.pickupId));

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: job.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load this job.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(color: SpdColors.textSecondary),
            ),
          ),
        ),
        data: (pickup) => Stack(
          children: [
            Positioned.fill(
              child: SpdMap(
                centre: _progress?.snapped ?? _position ?? pickup.position,
                controller: _mapController,
                zoom: 16,
                markers: [
                  spdPinMarker(pickup.position),
                  if (_progress?.snapped != null || _position != null)
                    spdRiderMarker(_progress?.snapped ?? _position!),
                ],
                polylines: [
                  if (_route != null && _route!.points.isNotEmpty)
                    Polyline(
                      points: _route!.points,
                      strokeWidth: 5,
                      color: SpdColors.info,
                    ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(SpdSpacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _MapViewPill(onBack: () => context.pop()),
                    const SizedBox(height: SpdSpacing.s12),
                    if (_progress?.currentInstruction != null)
                      _InstructionBanner(progress: _progress!),
                    if (_routeError != null)
                      _RouteWarning(message: _routeError!),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: SpdMapControls(
                        controller: _mapController,
                        onRecentre: () {
                          final centre = _progress?.snapped ?? _position;
                          if (centre != null) _mapController.move(centre, 16);
                        },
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

class _MapViewPill extends StatelessWidget {
  const _MapViewPill({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.surface,
      borderRadius: BorderRadius.circular(40),
      child: InkWell(
        onTap: onBack,
        borderRadius: BorderRadius.circular(40),
        child: SizedBox(
          width: 121,
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.arrow_back_ios_new,
                size: 16,
                color: SpdColors.textPrimary,
              ),
              const SizedBox(width: SpdSpacing.s8),
              Text(
                'Map View',
                style: SpdText.labelLarge.copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({required this.progress});
  final NavigationProgress progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: progress.isOffRoute ? SpdColors.warning : SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Row(
        children: [
          Icon(
            progress.isOffRoute ? Symbols.warning : Symbols.navigation,
            fill: 1,
            color: progress.isOffRoute
                ? SpdColors.background
                : SpdColors.textPrimary,
          ),
          const SizedBox(width: SpdSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  progress.isOffRoute
                      ? 'Off route, finding a new way'
                      : progress.currentInstruction!,
                  style: SpdText.titleSmall.copyWith(
                    color: progress.isOffRoute
                        ? SpdColors.background
                        : SpdColors.textPrimary,
                  ),
                ),
                if (progress.distanceToNextManoeuvre != null &&
                    !progress.isOffRoute)
                  Text(
                    'in ${formatDistance(progress.distanceToNextManoeuvre!)}',
                    style: SpdText.labelMedium.copyWith(
                      color: SpdColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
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
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r12),
      ),
      child: Text(
        '$message You can still drive there using the pin.',
        style: SpdText.labelMedium.copyWith(color: SpdColors.warning),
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
      decoration: const BoxDecoration(
        color: SpdColors.surface,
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
                        color: SpdColors.success,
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
                          color: SpdColors.textSecondary,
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
                    backgroundColor: SpdColors.textPrimary,
                    foregroundColor: SpdColors.background,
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
          color: SpdColors.textPrimary,
          borderRadius: BorderRadius.circular(SpdRadius.r20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Symbols.task_alt, size: 90, color: SpdColors.surface),
            const SizedBox(height: SpdSpacing.s16),
            Text(
              'Approval',
              style: SpdText.titleMedium.copyWith(
                fontSize: 32,
                color: SpdColors.surface,
              ),
            ),
            const SizedBox(height: SpdSpacing.s8),
            Text(
              'confirm that pickup job is complete',
              textAlign: TextAlign.center,
              style: SpdText.labelLarge.copyWith(
                fontSize: 14,
                color: SpdColors.surface,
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
                foregroundColor: SpdColors.surface,
                side: const BorderSide(color: SpdColors.surface),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(label),
            )
          : FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: SpdColors.surface,
                foregroundColor: SpdColors.textPrimary,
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
