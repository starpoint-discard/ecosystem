import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../rider/data/rider_repository.dart';
import '../../shell/presentation/app_shell.dart';
import 'claim_job.dart';
import 'job_card.dart';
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
    final rider = ref.watch(riderProfileProvider);

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(
        // No back button: this is a tab root, so there is nothing beneath it
        // to return to and the arrow popped nothing.
        automaticallyImplyLeading: false,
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
        color: context.spd.textPrimary,
        backgroundColor: context.spd.surface,
        onRefresh: () async {
          await _reportPosition();
          ref.invalidate(nearbyJobsProvider);
        },
        child: jobs.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: context.spd.textPrimary),
          ),
          error: (error, _) => _Message(
            icon: Symbols.cloud_off,
            title: 'Could not load jobs',
            body: error is Failure ? error.message : 'Pull down to try again.',
          ),
          data: (list) => list.isEmpty
              ? _EmptyFeed(rider: rider.valueOrNull, onGoOnline: _goOnline)
              : ListView.separated(
                  // Clears the floating navigation bar, which otherwise sits
                  // over the last card's Accept button.
                  padding: const EdgeInsets.all(
                    SpdSpacing.s20,
                  ).add(spdShellScrollPadding(context)),
                  itemCount: list.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: SpdSpacing.s12),
                  itemBuilder: (context, index) => SpdFadeIn(
                    delay: SpdMotion.stagger(index),
                    child: JobCard(
                      job: list[index],
                      isAccepting: _claimingId == list[index].id,
                      onAccept: () => _claim(list[index]),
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
    ref.invalidate(riderProfileProvider);
    ref.invalidate(nearbyJobsProvider);
  }

  Future<void> _claim(NearbyJob job) async {
    setState(() => _claimingId = job.id);
    await claimJob(context, ref, job.id);
    if (mounted) setState(() => _claimingId = null);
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
      return _Message(
        icon: Symbols.assignment,
        title: 'Apply to ride',
        body:
            'Submit your vehicle and licence details before you can take jobs.',
        // This used to say what to do with nowhere to do it, which is the same
        // dead end the dashboard card had.
        action: FilledButton(
          onPressed: () => context.push(Routes.apply),
          child: const Text('Apply'),
        ),
      );
    }
    if (status != 'approved') {
      final documentsMissing =
          rider!['id_document_path'] == null ||
          rider!['licence_document_path'] == null;
      return _Message(
        icon: Symbols.hourglass_top,
        title: documentsMissing ? 'Documents needed' : 'Not approved yet',
        body: documentsMissing
            ? 'Nobody can review your application until your identity '
                  'document and licence are uploaded.'
            : 'Jobs appear here once an administrator approves your account. '
                  'Current status: ${status ?? 'pending'}.',
        action: status == 'suspended'
            ? null
            : FilledButton(
                onPressed: () => context.push(Routes.apply),
                child: Text(
                  documentsMissing ? 'Add documents' : 'View application',
                ),
              ),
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
      padding: const EdgeInsets.all(
        SpdSpacing.s32,
      ).add(spdShellScrollPadding(context)),
      children: [
        const SizedBox(height: SpdSpacing.s48),
        Icon(icon, size: 56, color: context.spd.textTertiary),
        const SizedBox(height: SpdSpacing.s16),
        Text(title, textAlign: TextAlign.center, style: SpdText.headlineSmall),
        const SizedBox(height: SpdSpacing.s8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: SpdText.bodyMedium.copyWith(
            color: context.spd.textSecondary,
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
