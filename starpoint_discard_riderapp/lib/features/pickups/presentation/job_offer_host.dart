import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../../support/data/support_repository.dart';
import '../data/job_alerts.dart';
import '../domain/job_offer.dart';
import 'claim_job.dart';
import 'job_card.dart';

final jobAlertsProvider = Provider<JobAlerts>(
  (ref) => JobAlerts(FlutterLocalNotificationsPlugin()),
);

/// The offers waiting for this rider, newest first.
///
/// Derived from the notification stream the app already holds open, rather
/// than a second subscription. One socket, one source of truth.
final jobOffersProvider = Provider.autoDispose<List<JobOffer>>((ref) {
  final notifications =
      ref.watch(notificationsProvider).valueOrNull ?? const [];
  return notifications
      .where((n) => !n.isRead)
      .map(JobOffer.fromNotification)
      .nonNulls
      .toList();
});

/// Watches for job offers and puts them in front of the rider.
///
/// Wrapped around the tab shell rather than placed on a screen, because an
/// offer must arrive wherever the rider happens to be. The previous behaviour
/// was that it arrived nowhere: offers did not exist, and the only way to find
/// work was to open the Jobs tab and pull to refresh.
///
/// One offer is shown at a time. Two sheets of competing jobs on top of each
/// other is how a rider accepts the wrong one.
class JobOfferHost extends ConsumerStatefulWidget {
  const JobOfferHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<JobOfferHost> createState() => _JobOfferHostState();
}

class _JobOfferHostState extends ConsumerState<JobOfferHost> {
  /// Offers already rung and shown, so a rebuild does not alert twice.
  final _seen = <String>{};
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    ref.read(jobAlertsProvider).start();
  }

  Future<void> _present(JobOffer offer) async {
    if (_showing || !mounted) return;
    _showing = true;

    HapticFeedback.heavyImpact();
    await ref
        .read(jobAlertsProvider)
        .ring(
          offerId: offer.notificationId,
          title: 'New pickup nearby',
          body:
              '${offer.job.wasteType} in ${offer.job.locality}, '
              'GHS ${offer.job.totalPrice.toStringAsFixed(2)}',
        );

    if (!mounted) {
      _showing = false;
      return;
    }

    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // Dismissible by swipe, which is how a rider says no quickly, and the
      // same as tapping Not now.
      builder: (_) => _OfferSheet(offer: offer),
    );

    await ref.read(jobAlertsProvider).clear(offer.notificationId);
    // Either way it has been dealt with, so it stops being an unread offer and
    // cannot come back on the next rebuild.
    await ref.read(supportRepositoryProvider).markRead();

    if (!mounted) {
      _showing = false;
      return;
    }
    _showing = false;

    if (accepted == true) {
      await claimJob(context, ref, offer.job.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offers = ref.watch(jobOffersProvider);

    final next = offers
        .where((o) => !_seen.contains(o.notificationId))
        .toList();
    if (next.isNotEmpty && !_showing) {
      final offer = next.first;
      _seen.add(offer.notificationId);
      // After this frame: a modal route cannot be pushed from inside build.
      WidgetsBinding.instance.addPostFrameCallback((_) => _present(offer));
    }

    return widget.child;
  }
}

/// The offer, with the clock running.
class _OfferSheet extends StatefulWidget {
  const _OfferSheet({required this.offer});

  final JobOffer offer;

  /// How long a rider has before the sheet closes itself.
  ///
  /// Long enough to read and decide, short enough that an offer nobody
  /// answered stops blocking the next one. It does not expire the job: it just
  /// stops holding the screen.
  static const window = Duration(seconds: 25);

  @override
  State<_OfferSheet> createState() => _OfferSheetState();
}

class _OfferSheetState extends State<_OfferSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: _OfferSheet.window,
  )..forward();

  @override
  void initState() {
    super.initState();
    _clock.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        Navigator.of(context).pop(false);
      }
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(SpdSpacing.s16),
        child: SpdGlassPanel(
          borderRadius: BorderRadius.circular(SpdRadius.r28),
          child: Padding(
            padding: const EdgeInsets.all(SpdSpacing.s20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Symbols.bolt, color: palette.primary, size: 24),
                    const SizedBox(width: SpdSpacing.s8),
                    Expanded(
                      child: Text(
                        'New pickup nearby',
                        style: SpdText.headlineSmall.copyWith(fontSize: 20),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _Countdown(clock: _clock),
                  ],
                ),
                const SizedBox(height: SpdSpacing.s16),
                JobCard(
                  job: widget.offer.job,
                  acceptLabel: 'Accept job',
                  onAccept: () => Navigator.of(context).pop(true),
                ),
                const SizedBox(height: SpdSpacing.s12),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    'Not now',
                    style: SpdText.labelLarge.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Seconds left, as a ring that empties.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.clock});

  final Animation<double> clock;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;

    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final left = _OfferSheet.window.inSeconds * (1 - clock.value);
        return SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: 1 - clock.value,
                strokeWidth: 3,
                backgroundColor: palette.border,
                // Turns from brand green to the warning colour as it runs out,
                // so urgency is visible without reading the number.
                color: Color.lerp(
                  palette.warning,
                  palette.primary,
                  1 - clock.value,
                ),
              ),
              Text(
                '${left.ceil()}',
                style: SpdText.labelMedium.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
