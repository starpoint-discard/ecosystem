import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../support/data/support_repository.dart';

/// Rider home.
///
/// The Figma rider home frames carry only "Welcome" and the "Hello, kojo kay"
/// greeting; the rest of that screen is unfinished in the design. So the
/// greeting is copied exactly and the surrounding shell is extended in the same
/// visual language as the customer app: the same card, the same radius, the
/// same type ramp. Listed in PROGRESS.md as an extrapolated screen.
///
/// Verification status drives what a rider sees. Someone still pending review
/// is told where they stand rather than shown an online switch that would be
/// refused by the database anyway.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    final rider = ref.watch(riderProfileProvider);
    final user = profile.valueOrNull;

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(riderProfileProvider),
          color: SpdColors.textPrimary,
          backgroundColor: SpdColors.surface,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              SpdSpacing.s32,
              SpdSpacing.s24,
              SpdSpacing.s32,
              SpdSpacing.s40,
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Welcome',
                      style: SpdText.headlineLarge.copyWith(fontSize: 24),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => context.push(Routes.notifications),
                    tooltip: 'Notifications',
                    icon: Badge(
                      isLabelVisible: ref.watch(unreadCountProvider) > 0,
                      label: Text('${ref.watch(unreadCountProvider)}'),
                      backgroundColor: SpdColors.danger,
                      child: const Icon(Symbols.notifications),
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                  IconButton.filledTonal(
                    onPressed: () => context.push(Routes.settings),
                    tooltip: 'Settings',
                    icon: const Icon(Symbols.settings),
                  ),
                ],
              ),
              const SizedBox(height: SpdSpacing.s24),
              SpdFadeIn(
                child: Container(
                  height: 98,
                  padding: const EdgeInsets.symmetric(
                    horizontal: SpdSpacing.s24,
                  ),
                  decoration: BoxDecoration(
                    color: SpdColors.neutral850,
                    borderRadius: BorderRadius.circular(SpdRadius.r15),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hello,',
                              style: SpdText.headlineLarge.copyWith(
                                fontSize: 20,
                              ),
                            ),
                            const SizedBox(height: SpdSpacing.s4),
                            Text(
                              profile.isLoading && user == null
                                  ? ' '
                                  : (user?.displayName ?? 'rider'),
                              style: SpdText.headlineLarge.copyWith(
                                fontSize: 24,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 70,
                        height: 70,
                        decoration: const BoxDecoration(
                          color: SpdColors.textPrimary,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Symbols.local_shipping,
                          color: SpdColors.background,
                          size: 32,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: SpdSpacing.s32),
              rider.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(SpdSpacing.s24),
                    child: CircularProgressIndicator(
                      color: SpdColors.textPrimary,
                    ),
                  ),
                ),
                error: (error, _) => _StatusCard(
                  icon: Symbols.error,
                  accent: SpdColors.danger,
                  title: 'Could not load your rider status',
                  body: error is Failure
                      ? error.message
                      : 'Pull down to try again.',
                ),
                data: (row) => _VerificationState(row: row),
              ),
              const SizedBox(height: SpdSpacing.s24),
              SpdPrimaryButton(
                label: 'Available Pickups',
                onPressed: () => context.push(Routes.availableJobs),
              ),
              const SizedBox(height: SpdSpacing.s24),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rider's own verification row, or null when they have not applied yet.
final riderProfileProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((
  ref,
) async {
  // Depending on the profile means this refetches after a sign in rather than
  // holding a previous rider's row.
  final user = await ref.watch(currentProfileProvider.future);
  if (user == null) return null;

  final client = ref.watch(supabaseClientProvider);
  return client
      .from('rider_profiles')
      .select(
        'id, status, vehicle_type, is_online, rating_average, completed_pickups, rejection_reason',
      )
      .eq('id', user.id)
      .maybeSingle();
});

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
      'approved' => _StatusCard(
        icon: Symbols.verified,
        accent: SpdColors.success,
        title: 'You are approved',
        body:
            'Completed jobs: ${row!['completed_pickups'] ?? 0}. '
            'Go online to start seeing pickups near you.',
      ),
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
