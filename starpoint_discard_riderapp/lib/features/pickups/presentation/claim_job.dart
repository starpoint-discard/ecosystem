import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import 'available_jobs_page.dart';

/// Taking a job, from wherever the rider was when they decided to.
///
/// There are three places a rider can accept: the jobs feed, the offer that
/// arrives on its own, and the nearest work on the dashboard. All three have
/// to do the same four things afterwards, and three copies of that is three
/// chances for one of them to forget to refresh the feed and leave a job on
/// screen that somebody else already has.
Future<void> claimJob(
  BuildContext context,
  WidgetRef ref,
  String pickupId,
) async {
  final result = await ref.read(pickupRepositoryProvider).claimJob(pickupId);
  if (!context.mounted) return;

  switch (result) {
    case Ok(:final value):
      // The job has left the open pool, so both lists are stale.
      ref
        ..invalidate(nearbyJobsProvider)
        ..invalidate(myJobsProvider);
      // Straight into navigation: a rider who has just accepted wants
      // directions, not a list to find the job in again.
      context.push('${Routes.navigateJob}/${value.id}');
    case Err(:final failure):
      // Losing a race is ordinary, not an error worth alarming anyone about.
      // Somebody nearer was quicker.
      showSpdError(context, failure.message);
      ref.invalidate(nearbyJobsProvider);
  }
}
