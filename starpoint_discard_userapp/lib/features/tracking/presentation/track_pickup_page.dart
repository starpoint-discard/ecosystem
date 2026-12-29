import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/core.dart';
import '../../pickups/data/pickup_repository.dart';
import '../../pickups/domain/pickup_models.dart';
import '../../pickups/presentation/manage_pickups_controller.dart';
import '../data/tracking_repository.dart';

/// Live pickup tracking.
///
/// Follows the Figma "Check Pickups Status" frame: the stepper at 57,196 with
/// its check circles and connecting rules, then the 280x342 detail card at
/// 42,330 with radius 25 listing location, waste type, schedule, Pick and wash
/// and the total, and the Edit and Delete buttons at y735.
///
/// The map above the card is an addition. The design has no live map on this
/// screen, but the backend streams rider position, and watching a rider
/// approach is the whole point of a tracking screen. Listed in PROGRESS.md.
class TrackPickupPage extends ConsumerStatefulWidget {
  const TrackPickupPage({super.key, required this.pickupId});

  final String pickupId;

  @override
  ConsumerState<TrackPickupPage> createState() => _TrackPickupPageState();
}

class _TrackPickupPageState extends ConsumerState<TrackPickupPage>
    with SingleTickerProviderStateMixin {
  final _mapController = SpdMapController();

  /// Drives the marker between position updates so it glides rather than
  /// teleporting every few seconds.
  late final AnimationController _markerAnimation;
  LatLng? _fromPosition;
  LatLng? _toPosition;

  @override
  void initState() {
    super.initState();
    _markerAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _markerAnimation.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _moveMarkerTo(LatLng next) {
    if (_toPosition == next) return;
    _fromPosition = _toPosition ?? next;
    _toPosition = next;
    _markerAnimation.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final pickup = ref.watch(pickupProvider(widget.pickupId));
    final tracking = ref.watch(trackingProvider(widget.pickupId));

    ref.listen(trackingProvider(widget.pickupId), (_, next) {
      final position = next.valueOrNull?.riderPosition;
      if (position != null) _moveMarkerTo(position);
    });

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Manage pickup Request'),
      ),
      body: pickup.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.spd.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load this pickup.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
          ),
        ),
        data: (data) => ListView(
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s20,
            SpdSpacing.s8,
            SpdSpacing.s20,
            SpdSpacing.s40,
          ),
          children: [
            Center(
              child: Text(
                'Pickup Status',
                style: SpdText.headlineSmall.copyWith(fontSize: 20),
              ),
            ),
            const SizedBox(height: SpdSpacing.s24),
            _StatusStepper(status: data.status),
            const SizedBox(height: SpdSpacing.s24),
            if (data.status.isActive && data.riderId != null)
              _LiveMap(
                pickup: data,
                tracking: tracking.valueOrNull,
                controller: _mapController,
                markerAnimation: _markerAnimation,
                from: _fromPosition,
                to: _toPosition,
              ),
            if (data.status.isActive && data.riderId != null)
              const SizedBox(height: SpdSpacing.s20),
            _DetailCard(pickup: data),
            const SizedBox(height: SpdSpacing.s24),
            if (data.status.isEditable || data.status.isCancellable)
              _Actions(pickup: data, onCancel: () => _cancel(data)),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel(Pickup pickup) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.spd.surface,
        title: Text('Cancel this pickup?', style: SpdText.headlineSmall),
        content: Text(
          'Pickup ${pickup.reference} will be cancelled. This cannot be undone.',
          style: SpdText.bodyMedium.copyWith(color: context.spd.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: context.spd.danger),
            child: const Text('Cancel pickup'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final result = await ref
        .read(pickupRepositoryProvider)
        .cancelPickup(pickup.id, reason: 'Cancelled by customer');
    if (!mounted) return;

    switch (result) {
      case Ok():
        ref.invalidate(pickupProvider(widget.pickupId));
        ref.invalidate(managePickupsProvider);
        showSpdError(context, 'Pickup ${pickup.reference} cancelled.');
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }
}

/// The two step progress indicator from the design, extended to cover every
/// state the backend can actually be in.
class _StatusStepper extends StatelessWidget {
  const _StatusStepper({required this.status});

  final PickupStatus status;

  static const _stages = <(String, List<PickupStatus>)>[
    ('Request Complete', [PickupStatus.pending]),
    (
      'Awaiting pickup',
      [PickupStatus.claimed, PickupStatus.enRoute, PickupStatus.arrived],
    ),
    ('Collected', [PickupStatus.collecting, PickupStatus.completed]),
  ];

  int get _reachedIndex {
    if (status == PickupStatus.cancelled || status == PickupStatus.failed) {
      return -1;
    }
    for (var i = _stages.length - 1; i >= 0; i--) {
      if (_stages[i].$2.contains(status)) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    if (_reachedIndex < 0) {
      return Container(
        padding: const EdgeInsets.all(SpdSpacing.s16),
        decoration: BoxDecoration(
          color: context.spd.surface,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          border: Border.all(color: context.spd.danger.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(Symbols.cancel, color: context.spd.danger),
            const SizedBox(width: SpdSpacing.s12),
            Text(status.label, style: SpdText.titleSmall),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < _stages.length; i++) ...[
              _StepDot(reached: i <= _reachedIndex),
              if (i < _stages.length - 1)
                Expanded(
                  child: Container(
                    height: 1,
                    color: i < _reachedIndex
                        ? context.spd.textPrimary
                        : context.spd.textPrimary.withValues(alpha: 0.3),
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: SpdSpacing.s8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < _stages.length; i++)
              Expanded(
                child: Text(
                  _stages[i].$1,
                  textAlign: i == 0
                      ? TextAlign.start
                      : (i == _stages.length - 1
                            ? TextAlign.end
                            : TextAlign.center),
                  style: SpdText.labelSmall.copyWith(
                    fontSize: 10,
                    color: i <= _reachedIndex
                        ? context.spd.textPrimary
                        : context.spd.textTertiary,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({required this.reached});
  final bool reached;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: SpdMotion.resolve(context, SpdMotion.normal),
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: reached ? context.spd.textPrimary : Colors.transparent,
      border: Border.all(
        color: reached ? context.spd.textPrimary : context.spd.textTertiary,
        width: 2,
      ),
    ),
    child: reached
        ? Icon(Symbols.check, size: 20, color: context.spd.background)
        : null,
  );
}

/// The live map, with the arrival card floating over it.
///
/// Taller than it was and framed to the whole journey rather than pinned to the
/// rider: watching a dot move with no idea how far is left is not tracking. The
/// camera fits the rider, the destination and the route once, and then leaves
/// the view alone so a customer can look around without being dragged back.
class _LiveMap extends StatefulWidget {
  const _LiveMap({
    required this.pickup,
    required this.tracking,
    required this.controller,
    required this.markerAnimation,
    this.from,
    this.to,
  });

  final Pickup pickup;
  final TrackingSnapshot? tracking;
  final SpdMapController controller;
  final Animation<double> markerAnimation;
  final LatLng? from;
  final LatLng? to;

  @override
  State<_LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<_LiveMap> {
  /// Framed once per route. Refitting on every fix would fight the customer
  /// for control of the camera every few seconds.
  String? _fittedRouteKey;

  void _fitIfNewRoute() {
    final points = widget.tracking?.routePoints ?? const <LatLng>[];
    if (points.length < 2) return;
    final key = '${points.length}:${points.first}:${points.last}';
    if (key == _fittedRouteKey) return;
    _fittedRouteKey = key;
    widget.controller.fitPoints(
      [...points, widget.pickup.position],
      padding: const EdgeInsets.all(64),
      maxZoom: 16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracking = widget.tracking;
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitIfNewRoute());

    return SizedBox(
      height: 340,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: widget.markerAnimation,
                builder: (context, _) {
                  // Interpolating between the last two fixes is what makes the
                  // rider glide rather than jump every few seconds.
                  final from = widget.from;
                  final to = widget.to;
                  final rider = (from != null && to != null)
                      ? LatLng(
                          from.latitude +
                              (to.latitude - from.latitude) *
                                  widget.markerAnimation.value,
                          from.longitude +
                              (to.longitude - from.longitude) *
                                  widget.markerAnimation.value,
                        )
                      : to;

                  return SpdMap(
                    centre: rider ?? widget.pickup.position,
                    controller: widget.controller,
                    zoom: 15,
                    markers: [
                      SpdMapMarker(position: widget.pickup.position),
                      if (rider != null)
                        SpdMapMarker(
                          position: rider,
                          kind: SpdMarkerKind.rider,
                          heading: tracking?.heading ?? 0,
                        ),
                    ],
                    lines: [
                      if (tracking?.routePoints.isNotEmpty ?? false)
                        SpdMapLine(points: tracking!.routePoints, width: 7),
                    ],
                  );
                },
              ),
            ),
            if (tracking != null)
              Positioned(
                left: SpdSpacing.s12,
                right: SpdSpacing.s12,
                bottom: SpdSpacing.s12,
                child: _ArrivalCard(tracking: tracking, pickup: widget.pickup),
              ),
          ],
        ),
      ),
    );
  }
}

/// Who is coming, how long, and how to reach them.
class _ArrivalCard extends StatelessWidget {
  const _ArrivalCard({required this.tracking, required this.pickup});

  final TrackingSnapshot tracking;
  final Pickup pickup;

  /// What the status means to somebody waiting, rather than its wire name.
  (String, Color) _headline(SpdPalette p) => switch (tracking.status) {
    PickupStatus.claimed => ('A rider has your pickup', p.info),
    PickupStatus.enRoute => (
      '${pickup.riderName ?? 'Your rider'} is on the way',
      p.primary,
    ),
    PickupStatus.arrived => ('Your rider has arrived', p.success),
    PickupStatus.collecting => ('Collecting now', p.success),
    PickupStatus.completed => ('Collected', p.success),
    _ => ('Finding you a rider', p.textSecondary),
  };

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final (headline, tone) = _headline(p);
    final waiting = tracking.status == PickupStatus.pending;
    final travelling = tracking.status == PickupStatus.enRoute;
    final remaining = Duration(seconds: tracking.durationRemainingSeconds);

    return SpdGlassPanel(
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      shadows: const [SpdShadows.shadow5],
      padding: const EdgeInsets.all(SpdSpacing.s12),
      child: Row(
        children: [
          // A pulsing dot says the screen is live. A static one looks like a
          // snapshot that may be minutes old.
          if (waiting || travelling)
            Padding(
              padding: const EdgeInsets.only(right: SpdSpacing.s12),
              child: SpdPulse(
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: tone,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SpdText.titleSmall.copyWith(color: p.textPrimary),
                ),
                if (travelling)
                  Text(
                    '${formatDuration(remaining)} away, '
                    '${formatDistance(tracking.distanceRemainingMetres)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.labelMedium.copyWith(color: p.textSecondary),
                  )
                else if (tracking.currentInstruction != null)
                  Text(
                    tracking.currentInstruction!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.labelMedium.copyWith(color: p.textSecondary),
                  ),
              ],
            ),
          ),
          // The number exists only while the job is live, by design, so the
          // button is only offered when there is something to call.
          if (tracking.riderPhone != null)
            Padding(
              padding: const EdgeInsets.only(left: SpdSpacing.s8),
              child: Semantics(
                button: true,
                label: 'Call your rider',
                child: SpdScaleTap(
                  onTap: () => _call(context, tracking.riderPhone!),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Symbols.call,
                      size: 18,
                      fill: 1,
                      color: p.primaryText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _call(BuildContext context, String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (!await launchUrl(uri) && context.mounted) {
      showSpdError(context, 'Could not open the dialler.');
    }
  }
}

/// The 280x342 detail card from the design, radius 25 on `#212121`.
class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.pickup});

  final Pickup pickup;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Row(label: 'Pickup Location:', value: pickup.addressSummary),
          const _Rule(),
          _Row(label: 'Waste Type:', value: pickup.wasteTypeName),
          const _Rule(),
          _Row(
            label: 'Scheduled Pickup Time and Date',
            value: DateFormat(
              'h:mma - dd/MM/yyyy',
            ).format(pickup.scheduledFor).toLowerCase(),
          ),
          const _Rule(),
          _Row(label: 'Bin Size:', value: pickup.binSizeName),
          const _Rule(),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            'Total Charge:',
            style: SpdText.headlineLarge.copyWith(fontSize: 24),
          ),
          const SizedBox(height: SpdSpacing.s4),
          Text(
            'GHc${pickup.totalPrice.toStringAsFixed(2)}',
            style: SpdText.titleMedium.copyWith(fontSize: 32),
          ),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            'Reference ${pickup.reference}  ·  ${pickup.paymentMethod.label}',
            style: SpdText.labelSmall.copyWith(color: context.spd.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpdSpacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: SpdText.bodySmall.copyWith(fontSize: 15)),
          const SizedBox(height: 2),
          Text(value, style: SpdText.titleMedium.copyWith(fontSize: 16)),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: SpdSpacing.s8),
    child: Container(
      height: 1,
      color: context.spd.textPrimary.withValues(alpha: 0.2),
    ),
  );
}

/// The Edit and Delete pair from the design, 129x38 at radius 11.
class _Actions extends ConsumerWidget {
  const _Actions({required this.pickup, required this.onCancel});

  final Pickup pickup;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton(
              // Editing is only allowed while pending, which is what the
              // database enforces too.
              onPressed: pickup.status.isEditable
                  ? () => showSpdError(
                      context,
                      'Editing opens in the next build.',
                    )
                  : null,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SpdRadius.r11),
                ),
              ),
              child: const Text('Edit'),
            ),
          ),
        ),
        const SizedBox(width: SpdSpacing.s20),
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: pickup.status.isCancellable ? onCancel : null,
              style: FilledButton.styleFrom(
                backgroundColor: context.spd.textPrimary,
                foregroundColor: context.spd.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SpdRadius.r11),
                ),
              ),
              child: const Text('Delete'),
            ),
          ),
        ),
      ],
    );
  }
}
