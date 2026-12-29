import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../pickups/data/pickup_repository.dart';
import '../../pickups/domain/pickup_models.dart';
import '../../pickups/presentation/available_jobs_page.dart';
import '../../pickups/presentation/claim_job.dart';
import '../../pickups/presentation/job_card.dart';
import '../../rider/data/rider_repository.dart';
import '../../support/data/support_repository.dart';
import 'work_map.dart';
import '../../shell/presentation/app_shell.dart';

/// The rider's landing screen.
///
/// A rider opening the app is answering three questions in order: am I online,
/// where is the work, and what am I on right now. The screen is built in that
/// order, on the shared home chrome both apps now use, so the two apps no
/// longer carry two different headers with two different safe area bugs.
///
/// There is no photograph behind any of it. The band, the glow and every card
/// are drawn, which costs no decode on a cold start and cannot fight the type
/// sitting over it.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final rider = ref.watch(riderProfileProvider);
    final nearby = ref.watch(nearbyJobsProvider);
    final myJobs = ref.watch(myJobsProvider);
    final performance = ref.watch(riderPerformanceProvider(30));
    final unread = ref.watch(unreadCountProvider);

    final row = rider.valueOrNull;
    final isApproved = row?['status'] == 'approved';
    final isOnline = (row?['is_online'] as bool?) ?? false;
    final jobs = nearby.valueOrNull ?? const <NearbyJob>[];
    final active = (myJobs.valueOrNull ?? const <Pickup>[])
        .where((job) => job.status.isActive)
        .toList();

    return Scaffold(
      backgroundColor: context.spd.background,
      // No SafeArea around this. The band runs under the status bar on purpose
      // and takes the top inset itself; one here would consume that inset
      // first and leave a strip of bare background above the band.
      body: RefreshIndicator(
        color: context.spd.textPrimary,
        backgroundColor: context.spd.surface,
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
          // Side padding belongs to the sections rather than the list, because
          // the band is full bleed and carries its own.
          padding: spdShellScrollPadding(context),
          children: [
            // Not faded in with the cards below it. SpdFadeIn rises its child
            // from 12dp down, and this band is full bleed and runs under the
            // status bar, so a rise leaves a 12dp strip of bare page showing
            // above it for the length of the entrance.
            SpdHeaderBand(
              greeting: _greetingForNow(),
              name: profile.valueOrNull?.displayName ?? '',
              status: isApproved
                  ? (isOnline ? 'Online' : 'Offline')
                  : 'Not approved',
              actions: [_BellAction(unread: unread)],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isApproved) ...[
                    SpdFadeIn(
                      delay: SpdMotion.stagger(1),
                      child: _OnlineCard(
                        isOnline: isOnline,
                        nearbyCount: nearby.valueOrNull?.length,
                        isBusy: rider.isLoading,
                        onChanged: (value) => _setOnline(context, ref, value),
                      ),
                    ),
                    const SizedBox(height: SpdSpacing.s16),

                    // Where the work is, rather than only how much of it there
                    // is. A count is not something a rider can act on; a
                    // direction is.
                    SpdFadeIn(
                      delay: SpdMotion.stagger(2),
                      child: WorkMap(jobs: jobs, isOnline: isOnline),
                    ),
                  ] else
                    SpdFadeIn(
                      delay: SpdMotion.stagger(1),
                      child: _VerificationState(row: row),
                    ),

                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(3),
                    child: _NextJobCard(
                      job: active.isEmpty ? null : active.first,
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(4),
                    child: SpdQuickTileRow(
                      tiles: [
                        SpdQuickTile(
                          icon: Symbols.work,
                          label: 'Available jobs',
                          badgeCount: isApproved ? jobs.length : 0,
                          // A tab, so it switches rather than stacking another
                          // screen on top.
                          onTap: () => context.go(Routes.jobs),
                        ),
                        SpdQuickTile(
                          icon: Symbols.payments,
                          label: 'Earnings',
                          accent: context.spd.accent,
                          onTap: () => context.go(Routes.earnings),
                        ),
                        SpdQuickTile(
                          icon: Symbols.badge,
                          label: 'My documents',
                          accent: context.spd.info,
                          onTap: () => context.push(Routes.apply),
                        ),
                        SpdQuickTile(
                          icon: Symbols.report,
                          label: 'Report an issue',
                          accent: context.spd.warning,
                          onTap: () => context.push(Routes.reportIssue),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(5),
                    child: _PerformanceRow(performance: performance),
                  ),

                  // The nearest work, takeable from here.
                  //
                  // The screen used to end at a button, leaving the bottom
                  // half blank while there were jobs one tap away. A rider who
                  // can see the job can decide about the job.
                  // jobs.isNotEmpty is part of the condition, not left to the
                  // section: an empty section collapses to nothing and the
                  // spacer above it would still be drawn, leaving a double gap
                  // between the performance row and the tips card.
                  if (isApproved && isOnline && jobs.isNotEmpty) ...[
                    const SizedBox(height: SpdSpacing.s24),
                    _NearestWork(jobs: jobs),
                  ],

                  const SizedBox(height: SpdSpacing.s16),
                  SpdFadeIn(
                    delay: SpdMotion.stagger(6),
                    child: const SpdInfoCard(
                      icon: Symbols.tips_and_updates,
                      title: 'Rider tips',
                      points: [
                        'Accept one job at a time and finish it before taking '
                            'another.',
                        'Keep location on while you are online, or jobs near '
                            'you cannot be offered to you.',
                        'Confirm collection only once the waste is on the '
                            'vehicle.',
                        'Report undeclared hazardous waste instead of loading '
                            'it.',
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setOnline(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final result = await ref.read(pickupRepositoryProvider).setOnline(value);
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

String _greetingForNow() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

/// The notifications button in the header band, carrying the unread count.
class _BellAction extends StatelessWidget {
  const _BellAction({required this.unread});

  final int unread;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Semantics(
      button: true,
      label: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
      child: Stack(
        // The count sits on the shoulder of the button, outside its circle.
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: p.surfaceRaised,
              shape: CircleBorder(side: BorderSide(color: p.border)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push(Routes.notifications),
                child: Icon(
                  Symbols.notifications,
                  size: 22,
                  color: p.textPrimary,
                ),
              ),
            ),
          ),
          if (unread > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                constraints: const BoxConstraints(minWidth: 18),
                decoration: BoxDecoration(
                  color: p.danger,
                  borderRadius: BorderRadius.circular(SpdRadius.r999),
                  border: Border.all(color: p.background, width: 1.5),
                ),
                child: Text(
                  // Three digits would be wider than the button underneath.
                  unread > 99 ? '99+' : '$unread',
                  textAlign: TextAlign.center,
                  style: SpdText.labelSmall.copyWith(
                    color: p.textInverse,
                    fontSize: 10,
                    height: 1.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The one control a rider touches most, so it is the loudest thing on screen.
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
    final p = context.spd;
    final count = nearbyCount;

    return AnimatedContainer(
      duration: SpdMotion.resolve(context, SpdMotion.normal),
      curve: SpdMotion.standard,
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        // The card itself carries the state, so it is readable across the room
        // rather than depending on the position of a small switch.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isOnline
              ? [p.primary.withValues(alpha: 0.26), p.surface]
              : [p.surfaceRaised, p.surface],
        ),
        border: Border.all(
          color: isOnline ? p.primary.withValues(alpha: 0.55) : p.border,
        ),
        boxShadow: isOnline ? const [SpdShadows.shadow2] : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StateDot(isOn: isOnline),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                // Shrinks rather than ellipsising: this headline is the whole
                // point of the card, and "You are onl..." says less than
                // smaller type does.
                child: SpdFittedLabel(
                  isOnline ? 'You are online' : 'You are offline',
                  alignment: Alignment.centerLeft,
                  style: SpdText.headlineSmall.copyWith(fontSize: 22),
                ),
              ),
              const SizedBox(width: SpdSpacing.s8),
              Switch(
                value: isOnline,
                onChanged: isBusy ? null : onChanged,
                activeThumbColor: p.background,
                activeTrackColor: p.primary,
                inactiveThumbColor: p.textPrimary,
                inactiveTrackColor: p.borderStrong,
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            isOnline
                ? 'Jobs near you can reach you now.'
                : 'Go online to start receiving pickups.',
            style: SpdText.bodySmall.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: SpdSpacing.s16),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s12,
              vertical: SpdSpacing.s8,
            ),
            decoration: BoxDecoration(
              color: p.background.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(SpdRadius.r12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Icon(
                  Symbols.near_me,
                  size: 18,
                  color: isOnline ? p.primary : p.textTertiary,
                ),
                const SizedBox(width: SpdSpacing.s8),
                Expanded(
                  child: Text(
                    count == null
                        ? 'Counting the jobs near you'
                        : '$count open ${count == 1 ? 'job' : 'jobs'} nearby',
                    style: SpdText.labelMedium.copyWith(color: p.textSecondary),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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

/// On or off, as a shape rather than a word.
class _StateDot extends StatelessWidget {
  const _StateDot({required this.isOn});

  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final tone = isOn ? p.primary : p.textTertiary;

    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: tone,
        shape: BoxShape.circle,
        boxShadow: isOn
            ? [
                BoxShadow(
                  color: tone.withValues(alpha: 0.5),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ]
            : null,
      ),
    );
  }
}

/// The job in hand, in the same shape the customer app shows a live pickup:
/// a status pill, the facts as labelled rows, one action, and the reference
/// last because it is the only line nobody reads until support asks for it.
///
/// Null [job] is the empty state rather than a hidden card. A rider with no
/// work needs to see that there is none and be given the way to find some;
/// a card that disappears reads as a screen that lost it.
class _NextJobCard extends StatelessWidget {
  const _NextJobCard({required this.job});

  final Pickup? job;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final job = this.job;
    final load = job == null
        ? '--'
        : [
            job.wasteTypeName,
            job.binSizeName,
          ].where((part) => part.isNotEmpty).join(', ');

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r24),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Next job',
            style: SpdText.labelMedium.copyWith(color: p.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: SpdSpacing.s8),
          // Aligned rather than placed in a Row: Align hands the pill the
          // width of the card as a maximum, so a long status label ellipsises
          // inside the pill instead of being laid out at a Row's unbounded
          // width and running off the card.
          Align(
            alignment: Alignment.centerLeft,
            child: _StatusPill(
              label: job?.status.label ?? 'Nothing assigned',
              tone: job == null ? p.textTertiary : p.success,
            ),
          ),
          const SizedBox(height: SpdSpacing.s12),
          Text(
            job == null
                ? 'No job in hand'
                : (job.addressSummary.isEmpty
                      ? 'Pickup location'
                      : job.addressSummary),
            style: SpdText.headlineSmall.copyWith(fontSize: 20),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: SpdSpacing.s16),
          _DetailRow(
            label: 'When',
            value: job == null
                ? '--'
                : DateFormat('h:mma, d MMM').format(job.scheduledFor),
          ),
          const SizedBox(height: SpdSpacing.s8),
          _DetailRow(label: 'Load', value: load.isEmpty ? '--' : load),
          const SizedBox(height: SpdSpacing.s8),
          _DetailRow(
            label: 'Pays',
            value: job == null
                ? '--'
                : 'GHS ${job.totalPrice.toStringAsFixed(2)}',
          ),
          const SizedBox(height: SpdSpacing.s20),
          SpdPrimaryButton(
            label: job == null ? 'Find work' : 'Open navigation',
            height: 52,
            onPressed: () => job == null
                ? context.go(Routes.jobs)
                : context.push('${Routes.navigateJob}/${job.id}'),
          ),
          const SizedBox(height: SpdSpacing.s12),
          Text(
            job == null ? 'Jobs you accept appear here' : job.reference,
            style: SpdText.labelSmall.copyWith(color: p.textTertiary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// A tinted capsule holding a short state word.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.tone});

  final String label;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s12,
        vertical: SpdSpacing.s4,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(SpdRadius.r999),
        border: Border.all(color: tone.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: SpdSpacing.s8),
          Flexible(
            child: Text(
              label,
              style: SpdText.labelMedium.copyWith(color: tone),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// One labelled fact. The value is the side that yields, because the labels
/// here are ours and short while an address is neither.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: SpdText.labelMedium.copyWith(color: p.textTertiary)),
        const SizedBox(width: SpdSpacing.s12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: SpdText.bodyMedium.copyWith(color: p.textPrimary),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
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
      color: context.spd.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r24),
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
                        color: context.spd.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    Symbols.chevron_right,
                    size: 18,
                    color: context.spd.textTertiary,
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
      SpdFittedLabel(
        value,
        style: SpdText.headlineLarge.copyWith(fontSize: 22),
      ),
      const SizedBox(height: 2),
      SpdFittedLabel(
        label,
        style: SpdText.labelSmall.copyWith(
          fontSize: 11,
          color: context.spd.textSecondary,
        ),
      ),
    ],
  );
}

class _VerificationState extends StatelessWidget {
  const _VerificationState({this.row});

  final Map<String, dynamic>? row;

  @override
  Widget build(BuildContext context) {
    // Every state except suspension leads somewhere. The card used to be the
    // end of the road: it said to submit vehicle and licence details with
    // nothing anywhere in the app that could accept them.
    if (row == null) {
      return _StatusCard(
        icon: Symbols.assignment,
        accent: context.spd.info,
        title: 'Apply to ride',
        body:
            'Submit your vehicle and licence details to start accepting jobs.',
        action: 'Apply',
        onAction: () => context.push(Routes.apply),
      );
    }

    final documentsMissing =
        row!['id_document_path'] == null ||
        row!['licence_document_path'] == null;

    return switch (row!['status'] as String?) {
      'in_review' => _StatusCard(
        icon: Symbols.hourglass_top,
        accent: context.spd.warning,
        title: 'Under review',
        body: 'We are checking your documents. This usually takes a day.',
        action: 'View',
        onAction: () => context.push(Routes.apply),
      ),
      'rejected' => _StatusCard(
        icon: Symbols.cancel,
        accent: context.spd.danger,
        title: 'Application not approved',
        body:
            (row!['rejection_reason'] as String?) ??
            'Contact support to find out what is needed.',
        action: 'Resubmit',
        onAction: () => context.push(Routes.apply),
      ),
      'suspended' => _StatusCard(
        icon: Symbols.block,
        accent: context.spd.danger,
        title: 'Account suspended',
        body: 'Contact support to restore your account.',
      ),
      _ => _StatusCard(
        icon: Symbols.pending,
        accent: context.spd.warning,
        title: documentsMissing ? 'Documents needed' : 'Awaiting review',
        // An application with no documents is not waiting on us, and saying it
        // is leaves a rider waiting for a decision nobody can make.
        body: documentsMissing
            ? 'Add your identity document and licence so your application can '
                  'be reviewed.'
            : 'Your application is with our team. We will let you know shortly.',
        action: documentsMissing ? 'Add documents' : 'View',
        onAction: () => context.push(Routes.apply),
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
    this.action,
    this.onAction,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String body;

  /// Omitted only where there is genuinely nothing the rider can do here.
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r24),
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
                    color: context.spd.textSecondary,
                    height: 1.4,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: SpdSpacing.s12),
                  SpdPrimaryButton(
                    label: action!,
                    height: 44,
                    onPressed: onAction,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The two closest open jobs, with their Accept buttons.
///
/// Two, not the whole feed. This is the dashboard: enough to decide whether
/// to go out, with the Jobs tab a tap away for the rest. A full list here
/// would make the two screens the same screen.
class _NearestWork extends ConsumerStatefulWidget {
  const _NearestWork({required this.jobs});

  final List<NearbyJob> jobs;

  @override
  ConsumerState<_NearestWork> createState() => _NearestWorkState();
}

class _NearestWorkState extends ConsumerState<_NearestWork> {
  String? _claimingId;

  @override
  Widget build(BuildContext context) {
    if (widget.jobs.isEmpty) return const SizedBox.shrink();
    final shown = widget.jobs.take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Nearest to you',
                style: SpdText.headlineSmall.copyWith(fontSize: 18),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (widget.jobs.length > shown.length)
              TextButton(
                onPressed: () => context.go(Routes.jobs),
                child: Text(
                  'See all ${widget.jobs.length}',
                  style: SpdText.labelLarge.copyWith(
                    color: context.spd.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: SpdSpacing.s8),
        for (final (index, job) in shown.indexed) ...[
          SpdFadeIn(
            delay: SpdMotion.stagger(7 + index),
            child: JobCard(
              job: job,
              isAccepting: _claimingId == job.id,
              onAccept: () => _accept(job),
            ),
          ),
          if (job != shown.last) const SizedBox(height: SpdSpacing.s12),
        ],
      ],
    );
  }

  Future<void> _accept(NearbyJob job) async {
    setState(() => _claimingId = job.id);
    await claimJob(context, ref, job.id);
    if (mounted) setState(() => _claimingId = null);
  }
}
