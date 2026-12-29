import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../../rider/data/rider_repository.dart';
import '../../shell/presentation/app_shell.dart';

/// What the rider has earned, and how they are performing.
///
/// `rider_performance` has been in the database since the navigation slice,
/// granted to `authenticated` and covered by the backend suite. Nothing ever
/// called it, so a rider could not see a single figure about their own work,
/// including what they had been paid. This screen is the missing caller: the
/// query needed no changes at all.
class EarningsPage extends ConsumerStatefulWidget {
  const EarningsPage({super.key});

  @override
  ConsumerState<EarningsPage> createState() => _EarningsPageState();
}

class _EarningsPageState extends ConsumerState<EarningsPage> {
  /// Windows the function already supports. Seven days is "this week", thirty
  /// is the pay cycle, ninety is enough to see a trend.
  static const _windows = [7, 30, 90];
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final performance = ref.watch(riderPerformanceProvider(_days));

    return Scaffold(
      backgroundColor: context.spd.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: context.spd.textPrimary,
          backgroundColor: context.spd.surface,
          onRefresh: () async => ref.invalidate(riderPerformanceProvider),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
            ).add(spdShellScrollPadding(context)),
            children: [
              const SizedBox(height: SpdSpacing.s16),
              Text('Earnings', style: SpdText.headlineLarge),
              const SizedBox(height: SpdSpacing.s16),
              _WindowPicker(
                windows: _windows,
                selected: _days,
                onChanged: (days) => setState(() => _days = days),
              ),
              const SizedBox(height: SpdSpacing.s20),
              performance.when(
                loading: () => Padding(
                  padding: EdgeInsets.only(top: SpdSpacing.s48),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: context.spd.textPrimary,
                    ),
                  ),
                ),
                error: (error, _) => _Error(
                  message: error is Failure
                      ? error.message
                      : 'Could not load your earnings.',
                  onRetry: () => ref.invalidate(riderPerformanceProvider),
                ),
                data: (data) => _Body(data: data, days: _days),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.data, required this.days});

  final RiderPerformance data;
  final int days;

  @override
  Widget build(BuildContext context) {
    if (data.completed == 0 && data.gross == 0) {
      return const Padding(
        padding: EdgeInsets.only(top: SpdSpacing.s40),
        child: _Empty(),
      );
    }

    final commission = data.gross - data.net;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpdFadeIn(
          child: _NetCard(net: data.net, days: days),
        ),
        const SizedBox(height: SpdSpacing.s16),
        SpdFadeIn(
          delay: SpdMotion.stagger(1),
          child: _Breakdown(
            rows: [
              ('Gross', 'GHS ${data.gross.toStringAsFixed(2)}'),
              // Shown rather than hidden: a rider seeing only the net figure
              // has no way to check it against what the customer paid.
              ('Commission', '- GHS ${commission.toStringAsFixed(2)}'),
              ('Net', 'GHS ${data.net.toStringAsFixed(2)}'),
            ],
          ),
        ),
        const SizedBox(height: SpdSpacing.s24),
        SpdFadeIn(
          delay: SpdMotion.stagger(2),
          child: Text(
            'Performance',
            style: SpdText.headlineSmall.copyWith(fontSize: 18),
          ),
        ),
        const SizedBox(height: SpdSpacing.s12),
        SpdFadeIn(
          delay: SpdMotion.stagger(3),
          child: Row(
            children: [
              Expanded(
                child: _Tile(
                  icon: Symbols.check_circle,
                  label: 'Completed',
                  value: '${data.completed}',
                ),
              ),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                child: _Tile(
                  icon: Symbols.star,
                  label: data.ratingCount == 0
                      ? 'No ratings'
                      : '${data.ratingCount} ratings',
                  value: data.ratingCount == 0
                      ? '--'
                      : data.rating.toStringAsFixed(1),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: SpdSpacing.s12),
        SpdFadeIn(
          delay: SpdMotion.stagger(4),
          child: Row(
            children: [
              Expanded(
                child: _Tile(
                  icon: Symbols.thumb_up,
                  label: 'Acceptance',
                  value: '${(data.acceptanceRate * 100).round()}%',
                ),
              ),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                child: _Tile(
                  icon: Symbols.route,
                  label: 'Distance',
                  value: formatDistance(data.distanceMetres),
                ),
              ),
            ],
          ),
        ),
        if (data.cancelled > 0) ...[
          const SizedBox(height: SpdSpacing.s16),
          SpdFadeIn(
            delay: SpdMotion.stagger(5),
            child: Text(
              '${data.cancelled} cancelled in this period.',
              style: SpdText.labelMedium.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The number a rider actually opens this screen for.
class _NetCard extends StatelessWidget {
  const _NetCard({required this.net, required this.days});

  final double net;
  final int days;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SpdSpacing.s24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.spd.surface, context.spd.surface],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Earned in the last $days days',
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textSecondary,
            ),
          ),
          const SizedBox(height: SpdSpacing.s8),
          // Counts up from zero, so the figure is noticed rather than simply
          // being present. Instant when reduce motion is on.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: net),
            duration: SpdMotion.resolve(context, SpdMotion.slow),
            curve: SpdMotion.enter,
            builder: (context, value, _) => SpdFittedLabel(
              'GHS ${value.toStringAsFixed(2)}',
              alignment: Alignment.centerLeft,
              style: SpdText.display.copyWith(fontSize: 34),
            ),
          ),
        ],
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s20,
        vertical: SpdSpacing.s8,
      ),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Column(
        children: [
          for (final (index, (label, value)) in rows.indexed) ...[
            if (index > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: SpdSpacing.s12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: SpdText.bodySmall.copyWith(
                        color: context.spd.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                  Flexible(
                    child: SpdFittedLabel(
                      value,
                      alignment: Alignment.centerRight,
                      style: SpdText.titleSmall.copyWith(
                        color: index == rows.length - 1
                            ? context.spd.success
                            : context.spd.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: context.spd.textTertiary),
          const SizedBox(height: SpdSpacing.s12),
          SpdFittedLabel(
            value,
            alignment: Alignment.centerLeft,
            style: SpdText.headlineLarge.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 2),
          SpdFittedLabel(
            label,
            alignment: Alignment.centerLeft,
            style: SpdText.labelSmall.copyWith(
              fontSize: 11,
              color: context.spd.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _WindowPicker extends StatelessWidget {
  const _WindowPicker({
    required this.windows,
    required this.selected,
    required this.onChanged,
  });

  final List<int> windows;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / windows.length;
          final index = windows.indexOf(selected);

          return Stack(
            children: [
              AnimatedPositioned(
                duration: SpdMotion.resolve(context, SpdMotion.fast),
                curve: SpdMotion.standard,
                left: segment * (index < 0 ? 0 : index),
                width: segment,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.spd.textPrimary,
                    borderRadius: BorderRadius.circular(SpdRadius.r12),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final days in windows)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: days == selected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(days),
                          child: Center(
                            child: SpdFittedLabel(
                              '$days days',
                              style: SpdText.titleSmall.copyWith(
                                color: days == selected
                                    ? context.spd.background
                                    : context.spd.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(Symbols.payments, size: 48, color: context.spd.textTertiary),
      const SizedBox(height: SpdSpacing.s16),
      Text('Nothing earned yet', style: SpdText.titleSmall),
      const SizedBox(height: SpdSpacing.s4),
      Text(
        'Complete a pickup and it will show up here.',
        textAlign: TextAlign.center,
        style: SpdText.bodySmall.copyWith(color: context.spd.textSecondary),
      ),
    ],
  );
}

class _Error extends StatelessWidget {
  const _Error({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: SpdSpacing.s40),
    child: Column(
      children: [
        Icon(Symbols.cloud_off, size: 48, color: context.spd.textTertiary),
        const SizedBox(height: SpdSpacing.s16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: SpdText.bodyLarge.copyWith(color: context.spd.textSecondary),
        ),
        const SizedBox(height: SpdSpacing.s16),
        OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
