import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';

/// Open jobs near the rider.
///
/// The Figma "Available Pickups" frame is Lorem ipsum, so the card content is
/// extrapolated. It is built from the same pieces as the rest of the design:
/// the `#3d3d3d` surface, radius 15, the same type ramp. Listed in PROGRESS.md.
///
/// The feed is empty unless the rider is approved, online and has reported a
/// position, because that is exactly what `nearby_pickups` requires. Rather
/// than showing a blank list, each of those conditions is named.
class AvailableJobsPage extends ConsumerStatefulWidget {
  const AvailableJobsPage({super.key});

  @override
  ConsumerState<AvailableJobsPage> createState() => _AvailableJobsPageState();
}

class _AvailableJobsPageState extends ConsumerState<AvailableJobsPage> {
  String? _claimingId;

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(nearbyJobsProvider);
    final rider = ref.watch(riderStatusProvider);

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Available Pickups'),
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(nearbyJobsProvider),
            icon: const Icon(Symbols.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: RefreshIndicator(
        color: SpdColors.textPrimary,
        backgroundColor: SpdColors.surface,
        onRefresh: () async {
          await _reportPosition();
          ref.invalidate(nearbyJobsProvider);
        },
        child: jobs.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: SpdColors.textPrimary),
          ),
          error: (error, _) => _Message(
            icon: Symbols.cloud_off,
            title: 'Could not load jobs',
            body: error is Failure ? error.message : 'Pull down to try again.',
          ),
          data: (list) => list.isEmpty
              ? _EmptyFeed(rider: rider.valueOrNull, onGoOnline: _goOnline)
              : ListView.separated(
                  padding: const EdgeInsets.all(SpdSpacing.s20),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: SpdSpacing.s12),
                  itemBuilder: (context, index) => SpdFadeIn(
                    delay: SpdMotion.stagger(index),
                    child: _JobCard(
                      job: list[index],
                      isClaiming: _claimingId == list[index].id,
                      onClaim: () => _claim(list[index]),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// A fresh position is what makes the PostGIS search return anything useful,
  /// so it is pushed before every refresh rather than only when going online.
  Future<void> _reportPosition() async {
    final position = await _currentPosition();
    if (position == null) return;
    await ref
        .read(pickupRepositoryProvider)
        .pushPosition(
          position: LatLng(position.latitude, position.longitude),
          heading: position.heading,
          speedMps: position.speed,
          accuracyMetres: position.accuracy,
        );
  }

  Future<Position?> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }

  Future<void> _goOnline() async {
    final result = await ref.read(pickupRepositoryProvider).setOnline(true);
    if (!mounted) return;

    if (result case Err(:final failure)) {
      showSpdError(context, failure.message);
      return;
    }
    await _reportPosition();
    if (!mounted) return;
    ref.invalidate(riderStatusProvider);
    ref.invalidate(nearbyJobsProvider);
  }

  Future<void> _claim(NearbyJob job) async {
    setState(() => _claimingId = job.id);
    final result = await ref.read(pickupRepositoryProvider).claimJob(job.id);
    if (!mounted) return;
    setState(() => _claimingId = null);

    switch (result) {
      case Ok(:final value):
        // The job leaves the open pool the moment it is claimed, so both the
        // feed and the rider's own list are stale.
        ref.invalidate(nearbyJobsProvider);
        ref.invalidate(myJobsProvider);
        // Straight into navigation: a rider who has just accepted a job wants
        // directions, not a list to hunt through.
        context.push('${Routes.navigateJob}/${value.id}');
      case Err(:final failure):
        // Losing a race is ordinary, not an error worth alarming anyone about.
        showSpdError(context, failure.message);
        ref.invalidate(nearbyJobsProvider);
    }
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.job,
    required this.onClaim,
    this.isClaiming = false,
  });

  final NearbyJob job;
  final VoidCallback onClaim;
  final bool isClaiming;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
              child: Text(
                job.wasteType,
                style: SpdText.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: SpdSpacing.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SpdSpacing.s8,
                  vertical: SpdSpacing.s4,
                ),
                decoration: BoxDecoration(
                  color: SpdColors.background,
                  borderRadius: BorderRadius.circular(SpdRadius.r9),
                ),
                child: Text(
                  job.distanceLabel,
                  style: SpdText.labelMedium.copyWith(color: SpdColors.info),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s8),
          _DetailRow(icon: Symbols.location_on, text: job.locality),
          _DetailRow(icon: Symbols.delete, text: job.binSize),
          _DetailRow(
            icon: Symbols.schedule,
            text: DateFormat('h:mma, d MMM').format(job.scheduledFor),
          ),
          const SizedBox(height: SpdSpacing.s12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'GHS ${job.totalPrice.toStringAsFixed(2)}',
                  style: SpdText.headlineSmall.copyWith(fontSize: 20),
                ),
              ),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: isClaiming ? null : onClaim,
                  child: isClaiming
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: SpdColors.background,
                          ),
                        )
                      : const Text('Accept'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: SpdSpacing.s4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: SpdColors.textTertiary),
          const SizedBox(width: SpdSpacing.s8),
          Expanded(
            child: Text(
              text,
              style: SpdText.bodySmall.copyWith(color: SpdColors.textSecondary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Names the specific reason the feed is empty rather than showing nothing.
class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({this.rider, required this.onGoOnline});

  final Map<String, dynamic>? rider;
  final VoidCallback onGoOnline;

  @override
  Widget build(BuildContext context) {
    final status = rider?['status'] as String?;
    final isOnline = (rider?['is_online'] as bool?) ?? false;

    if (rider == null) {
      return const _Message(
        icon: Symbols.assignment,
        title: 'Apply to ride',
        body:
            'Submit your vehicle and licence details before you can take jobs.',
      );
    }
    if (status != 'approved') {
      return _Message(
        icon: Symbols.hourglass_top,
        title: 'Not approved yet',
        body:
            'Jobs appear here once an administrator approves your account. '
            'Current status: ${status ?? 'pending'}.',
      );
    }
    if (!isOnline) {
      return _Message(
        icon: Symbols.toggle_off,
        title: 'You are offline',
        body: 'Go online to start seeing pickups near you.',
        action: FilledButton(
          onPressed: onGoOnline,
          child: const Text('Go online'),
        ),
      );
    }
    return const _Message(
      icon: Symbols.inbox,
      title: 'No jobs nearby',
      body: 'Nothing within range right now. Pull down to check again.',
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // A scrollable so pull to refresh still works on an empty list.
    return ListView(
      padding: const EdgeInsets.all(SpdSpacing.s32),
      children: [
        const SizedBox(height: SpdSpacing.s48),
        Icon(icon, size: 56, color: SpdColors.textTertiary),
        const SizedBox(height: SpdSpacing.s16),
        Text(title, textAlign: TextAlign.center, style: SpdText.headlineSmall),
        const SizedBox(height: SpdSpacing.s8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: SpdText.bodyMedium.copyWith(
            color: SpdColors.textSecondary,
            height: 1.5,
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: SpdSpacing.s24),
          Center(child: action!),
        ],
      ],
    );
  }
}

final nearbyJobsProvider = FutureProvider.autoDispose<List<NearbyJob>>((
  ref,
) async {
  final result = await ref.watch(pickupRepositoryProvider).nearbyJobs();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final myJobsProvider = FutureProvider.autoDispose<List<Pickup>>((ref) async {
  final result = await ref.watch(pickupRepositoryProvider).loadMyJobs();
  return switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw failure,
  };
});

final riderStatusProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((
  ref,
) async {
  final client = ref.watch(supabaseClientProvider);
  final id = client.auth.currentUser?.id;
  if (id == null) return null;
  return client
      .from('rider_profiles')
      .select('id, status, is_online, vehicle_type')
      .eq('id', id)
      .maybeSingle();
});
