import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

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
  final _mapController = MapController();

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
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Manage pickup Request'),
      ),
      body: pickup.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s32),
            child: Text(
              error is Failure ? error.message : 'Could not load this pickup.',
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(color: SpdColors.textSecondary),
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
        backgroundColor: SpdColors.surface,
        title: Text('Cancel this pickup?', style: SpdText.headlineSmall),
        content: Text(
          'Pickup ${pickup.reference} will be cancelled. This cannot be undone.',
          style: SpdText.bodyMedium.copyWith(color: SpdColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: SpdColors.danger),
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
          color: SpdColors.surface,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          border: Border.all(color: SpdColors.danger.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            const Icon(Symbols.cancel, color: SpdColors.danger),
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
                        ? SpdColors.textPrimary
                        : SpdColors.textPrimary.withValues(alpha: 0.3),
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
                        ? SpdColors.textPrimary
                        : SpdColors.textTertiary,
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
      color: reached ? SpdColors.textPrimary : Colors.transparent,
      border: Border.all(
        color: reached ? SpdColors.textPrimary : SpdColors.textTertiary,
        width: 2,
      ),
    ),
    child: reached
        ? const Icon(Symbols.check, size: 20, color: SpdColors.background)
        : null,
  );
}

class _LiveMap extends StatelessWidget {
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
  final MapController controller;
  final Animation<double> markerAnimation;
  final LatLng? from;
  final LatLng? to;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 260,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(SpdRadius.r20),
            child: AnimatedBuilder(
              animation: markerAnimation,
              builder: (context, _) {
                // Interpolating between the last two fixes is what makes the
                // rider glide rather than jump every few seconds.
                final rider = (from != null && to != null)
                    ? LatLng(
                        from!.latitude +
                            (to!.latitude - from!.latitude) *
                                markerAnimation.value,
                        from!.longitude +
                            (to!.longitude - from!.longitude) *
                                markerAnimation.value,
                      )
                    : to;

                return SpdMap(
                  centre: rider ?? pickup.position,
                  controller: controller,
                  markers: [
                    spdPinMarker(pickup.position),
                    if (rider != null)
                      spdRiderMarker(rider, heading: tracking?.heading ?? 0),
                  ],
                  polylines: [
                    if (tracking?.routePoints.isNotEmpty ?? false)
                      Polyline(
                        points: tracking!.routePoints,
                        strokeWidth: 4,
                        color: SpdColors.info,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        if (tracking?.eta != null) ...[
          const SizedBox(height: SpdSpacing.s12),
          _EtaBar(tracking: tracking!, riderName: pickup.riderName),
        ],
      ],
    );
  }
}

class _EtaBar extends StatelessWidget {
  const _EtaBar({required this.tracking, this.riderName});

  final TrackingSnapshot tracking;
  final String? riderName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Row(
        children: [
          const Icon(Symbols.local_shipping, color: SpdColors.textPrimary),
          const SizedBox(width: SpdSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  riderName == null ? 'Your rider' : '$riderName is on the way',
                  style: SpdText.titleSmall,
                ),
                if (tracking.currentInstruction != null)
                  Text(
                    tracking.currentInstruction!,
                    style: SpdText.labelMedium.copyWith(
                      color: SpdColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatDuration(
                  Duration(seconds: tracking.durationRemainingSeconds),
                ),
                style: SpdText.headlineSmall.copyWith(
                  fontSize: 20,
                  color: SpdColors.success,
                ),
              ),
              Text(
                formatDistance(tracking.distanceRemainingMetres),
                style: SpdText.labelSmall.copyWith(
                  color: SpdColors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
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
        color: SpdColors.neutral850,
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
            style: SpdText.labelSmall.copyWith(color: SpdColors.textTertiary),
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
      color: SpdColors.textPrimary.withValues(alpha: 0.2),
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
                backgroundColor: SpdColors.textPrimary,
                foregroundColor: SpdColors.neutral850,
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
