import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../pickups/data/pickup_repository.dart';
import '../../pickups/domain/pickup_models.dart';
import '../../pickups/presentation/available_jobs_page.dart';
import '../../rider/data/rider_repository.dart';
import '../../shell/presentation/app_shell.dart';

/// The rider's landing screen.
///
/// The old one was a welcome card, a verification notice and a single button.
/// A rider opening the app wants to know three things immediately: am I online,
/// is there work, and what am I earning. None of those were on the screen, even
/// though the database already had every figure.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final rider = ref.watch(riderProfileProvider);
    final nearby = ref.watch(nearbyJobsProvider);
    final myJobs = ref.watch(myJobsProvider);
    final performance = ref.watch(riderPerformanceProvider(30));

    final row = rider.valueOrNull;
    final isApproved = row?['status'] == 'approved';
    final isOnline = (row?['is_online'] as bool?) ?? false;
    final active = (myJobs.valueOrNull ?? const <Pickup>[])
        .where((job) => job.status.isActive)
        .toList();

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: SpdColors.textPrimary,
          backgroundColor: SpdColors.surface,
          onRefresh: () async {
            // Tabs stay mounted, so nothing refetches by itself on return.
            ref
              ..invalidate(riderProfileProvider)
              ..invalidate(nearbyJobsProvider)
              ..invalidate(myJobsProvider)
              ..invalidate(riderPerformanceProvider);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
            ).add(spdShellScrollPadding(context)),
            children: [
              const SizedBox(height: SpdSpacing.s16),
              _Greeting(profile: profile),
              const SizedBox(height: SpdSpacing.s20),

              if (isApproved) ...[
                SpdFadeIn(
                  child: _OnlineCard(
                    isOnline: isOnline,
                    nearbyCount: nearby.valueOrNull?.length,
                    isBusy: rider.isLoading,
                    onChanged: (value) => _setOnline(context, ref, value),
                  ),
                ),
                const SizedBox(height: SpdSpacing.s16),
              ] else ...[
                SpdFadeIn(child: _VerificationState(row: row)),
                const SizedBox(height: SpdSpacing.s16),
              ],

              if (active.isNotEmpty) ...[
                SpdFadeIn(
                  delay: SpdMotion.stagger(1),
                  child: _ActiveJobCard(job: active.first),
                ),
                const SizedBox(height: SpdSpacing.s16),
              ],

              SpdFadeIn(
                delay: SpdMotion.stagger(2),
                child: _PerformanceRow(performance: performance),
              ),
              const SizedBox(height: SpdSpacing.s16),
              SpdFadeIn(
                delay: SpdMotion.stagger(3),
                child: _JobsPrompt(
                  count: nearby.valueOrNull?.length,
                  isOnline: isOnline,
                  isApproved: isApproved,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setOnline(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final result = await ref
        .read(pickupRepositoryProvider)
        .setOnline(value);
    if (!context.mounted) return;

    switch (result) {
      case Ok():
        // Going online changes which jobs are offered, so the list behind the
        // Jobs tab is stale the moment this returns.
        ref
          ..invalidate(riderProfileProvider)
          ..invalidate(nearbyJobsProvider);
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.profile});

  final AsyncValue<SpdUser?> profile;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: SpdText.bodyMedium.copyWith(
                  color: SpdColors.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                profile.valueOrNull?.displayName ?? ' ',
                style: SpdText.headlineLarge.copyWith(fontSize: 26),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(
            color: SpdColors.neutral850,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Symbols.local_shipping,
            color: SpdColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// The one control a rider touches most, so it is the largest thing on screen.
class _OnlineCard extends StatelessWidget {
  const _OnlineCard({
    required this.isOnline,
    required this.nearbyCount,
    required this.isBusy,
    required this.onChanged,
  });

  final bool isOnline;
  final int? nearbyCount;
  final bool isBusy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: SpdMotion.resolve(context, SpdMotion.normal),
      curve: SpdMotion.standard,
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        // The card itself carries the state, so it is readable across the room
        // rather than depending on the position of a small switch.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isOnline
              ? [
                  SpdColors.success.withValues(alpha: 0.28),
                  SpdColors.surface,
                ]
              : [SpdColors.neutral850, SpdColors.neutral850],
        ),
        border: Border.all(
          color: isOnline
              ? SpdColors.success.withValues(alpha: 0.6)
              : SpdColors.divider,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isOnline ? 'You are online' : 'You are offline',
                      style: SpdText.headlineSmall.copyWith(fontSize: 20),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: SpdSpacing.s4),
                    Text(
                      isOnline
                          ? nearbyCount == null
                                ? 'Looking for jobs near you.'
                                : '$nearbyCount ${nearbyCount == 1 ? 'job' : 'jobs'} near you right now.'
                          : 'Go online to start receiving pickups.',
                      style: SpdText.bodySmall.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Switch(
                value: isOnline,
                onChanged: isBusy ? null : onChanged,
                activeThumbColor: SpdColors.background,
                activeTrackColor: SpdColors.success,
                inactiveThumbColor: SpdColors.textPrimary,
                inactiveTrackColor: SpdColors.neutral700,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveJobCard extends StatelessWidget {
  const _ActiveJobCard({required this.job});

  final Pickup job;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('${Routes.navigateJob}/${job.id}'),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      job.status.label,
                      style: SpdText.titleSmall.copyWith(
                        color: SpdColors.success,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                  Flexible(
                    child: SpdFittedLabel(
                      job.reference,
                      alignment: Alignment.centerRight,
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SpdSpacing.s8),
              Text(
                job.addressSummary.isEmpty
                    ? 'Pickup location'
                    : job.addressSummary,
                style: SpdText.headlineSmall.copyWith(fontSize: 20),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: SpdSpacing.s16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Continue this job',
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                    ),
                  ),
                  const Icon(
                    Symbols.navigation,
                    fill: 1,
                    size: 18,
                    color: SpdColors.textPrimary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Earnings, rating and completed jobs, from `rider_performance`.
class _PerformanceRow extends StatelessWidget {
  const _PerformanceRow({required this.performance});

  final AsyncValue<RiderPerformance> performance;

  @override
  Widget build(BuildContext context) {
    final value = performance.valueOrNull;
    final loading = performance.isLoading;

    return Material(
      color: SpdColors.neutral850,
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go(Routes.earnings),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s20),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Last 30 days',
                      style: SpdText.labelMedium.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                    ),
                  ),
                  const Icon(
                    Symbols.chevron_right,
                    size: 18,
                    color: SpdColors.textTertiary,
                  ),
                ],
              ),
              const SizedBox(height: SpdSpacing.s12),
              Row(
                children: [
                  Expanded(
                    child: _Metric(
                      label: 'Earned',
                      value: loading
                          ? '--'
                          : 'GHS ${(value?.net ?? 0).round()}',
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      label: 'Rating',
                      value: loading || (value?.ratingCount ?? 0) == 0
                          ? '--'
                          : (value?.rating ?? 0).toStringAsFixed(1),
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      label: 'Jobs',
                      value: loading ? '--' : '${value?.completed ?? 0}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SpdFittedLabel(value, style: SpdText.headlineLarge.copyWith(fontSize: 22)),
      const SizedBox(height: 2),
      SpdFittedLabel(
        label,
        style: SpdText.labelSmall.copyWith(
          fontSize: 11,
          color: SpdColors.textSecondary,
        ),
      ),
    ],
  );
}

class _JobsPrompt extends StatelessWidget {
  const _JobsPrompt({
    required this.count,
    required this.isOnline,
    required this.isApproved,
  });

  final int? count;
  final bool isOnline;
  final bool isApproved;

  @override
  Widget build(BuildContext context) {
    if (!isApproved) return const SizedBox.shrink();

    return SpdPrimaryButton(
      label: isOnline && (count ?? 0) > 0
          ? 'See $count nearby ${count == 1 ? 'job' : 'jobs'}'
          : 'Browse available pickups',
      // A tab, so it switches rather than stacking another screen on top.
      onPressed: () => context.go(Routes.jobs),
    );
  }
}

class _VerificationState extends StatelessWidget {
  const _VerificationState({this.row});

  final Map<String, dynamic>? row;

  @override
  Widget build(BuildContext context) {
    if (row == null) {
      return const _StatusCard(
        icon: Symbols.assignment,
        accent: SpdColors.info,
        title: 'Apply to ride',
        body:
            'Submit your vehicle and licence details to start accepting jobs.',
      );
    }

    return switch (row!['status'] as String?) {
      'in_review' => const _StatusCard(
        icon: Symbols.hourglass_top,
        accent: SpdColors.warning,
        title: 'Under review',
        body: 'We are checking your documents. This usually takes a day.',
      ),
      'rejected' => _StatusCard(
        icon: Symbols.cancel,
        accent: SpdColors.danger,
        title: 'Application not approved',
        body:
            (row!['rejection_reason'] as String?) ??
            'Contact support to find out what is needed.',
      ),
      'suspended' => const _StatusCard(
        icon: Symbols.block,
        accent: SpdColors.danger,
        title: 'Account suspended',
        body: 'Contact support to restore your account.',
      ),
      _ => const _StatusCard(
        icon: Symbols.pending,
        accent: SpdColors.warning,
        title: 'Awaiting review',
        body:
            'Your application is with our team. We will let you know shortly.',
      ),
    };
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 28),
          const SizedBox(width: SpdSpacing.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: SpdText.titleSmall),
                const SizedBox(height: SpdSpacing.s4),
                Text(
                  body,
                  style: SpdText.bodySmall.copyWith(
                    color: SpdColors.textSecondary,
                    height: 1.4,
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
