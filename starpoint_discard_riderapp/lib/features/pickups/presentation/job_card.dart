import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../domain/pickup_models.dart';

/// One open job, and the button that takes it.
///
/// Pulled out of the feed and made public for two reasons. It is the card a
/// rider decides on, so it is worth testing on its own at the size a real
/// phone gives it. And the incoming job offer shows the same thing, so there
/// should be one of these rather than two that drift.
///
/// The previous version put `SizedBox(height: 44, child: FilledButton(...))`
/// in a `Row`. A `Row` lays its non flexible children out with an unbounded
/// width, and a `SizedBox` with only a height passes that straight through, so
/// the button was asked to lay out at infinite width. Debug builds assert;
/// release builds strip the assert, lay the button out at infinity, paint
/// nothing, and leave `Expanded` with no room, which is why the price came out
/// one character per line with no Accept button anywhere. On every device,
/// since the card was written, because nothing ever rendered this screen in a
/// test.
///
/// So the footer here is a `LayoutBuilder` that gives the button a real width
/// and drops it onto its own full width row when there is not enough space to
/// sit beside the price. Nothing in this file is allowed to lay out against an
/// unbounded width.
class JobCard extends StatelessWidget {
  const JobCard({
    super.key,
    required this.job,
    required this.onAccept,
    this.isAccepting = false,
    this.acceptLabel = 'Accept',
  });

  final NearbyJob job;
  final VoidCallback? onAccept;
  final bool isAccepting;
  final String acceptLabel;

  /// Below this, the price and the button stop sharing a line.
  ///
  /// Measured against the worst case the app allows, which is a 320dp screen
  /// at the 1.3 text scale it clamps to.
  static const _sideBySideMinimum = 260.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;
    final stream = WasteStream.values.firstWhere(
      (s) => s.label.toLowerCase() == job.wasteType.toLowerCase(),
      orElse: () => WasteStream.household,
    );
    final accent = stream.accentIn(palette);

    return ClipRRect(
      borderRadius: BorderRadius.circular(SpdRadius.r20),
      child: ColoredBox(
        color: palette.surface,
        child: Stack(
          children: [
            // A stripe in the waste stream's colour, so the kind of job reads
            // before any of the words do. Positioned rather than inside an
            // IntrinsicHeight, because the footer below is a LayoutBuilder and
            // intrinsics cannot be measured through one.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: ColoredBox(color: accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SpdSpacing.s16 + 4,
                SpdSpacing.s16,
                SpdSpacing.s16,
                SpdSpacing.s16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Header(job: job, accent: accent),
                  const SizedBox(height: SpdSpacing.s12),
                  _Detail(icon: Symbols.location_on, text: job.locality),
                  _Detail(icon: Symbols.delete, text: job.binSize),
                  _Detail(
                    icon: Symbols.schedule,
                    text: DateFormat('h:mma, d MMM').format(job.scheduledFor),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  Divider(height: 1, color: palette.border),
                  const SizedBox(height: SpdSpacing.s12),
                  _Footer(
                    job: job,
                    isAccepting: isAccepting,
                    acceptLabel: acceptLabel,
                    onAccept: onAccept,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.job, required this.accent});

  final NearbyJob job;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            job.wasteType,
            style: SpdText.titleSmall,
            maxLines: 2,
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
            color: accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(SpdRadius.r9),
          ),
          child: Text(
            job.distanceLabel,
            style: SpdText.labelMedium.copyWith(color: accent),
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: SpdSpacing.s4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: context.spd.textTertiary),
          const SizedBox(width: SpdSpacing.s8),
          Expanded(
            child: Text(
              text,
              style: SpdText.bodySmall.copyWith(
                color: context.spd.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// The price and the button, which must both survive a narrow screen.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.job,
    required this.isAccepting,
    required this.acceptLabel,
    required this.onAccept,
  });

  final NearbyJob job;
  final bool isAccepting;
  final String acceptLabel;
  final VoidCallback? onAccept;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;

    final price = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'You earn',
          style: SpdText.labelMedium.copyWith(color: palette.textTertiary),
          maxLines: 1,
        ),
        // Shrinks to fit rather than wrapping. A price broken over two lines
        // is a price nobody can read at a glance, which is the only way this
        // number is ever read.
        SpdFittedLabel(
          'GHS ${job.totalPrice.toStringAsFixed(2)}',
          style: SpdText.headlineSmall.copyWith(fontSize: 20),
        ),
      ],
    );

    final button = SizedBox(
      // A real width, not an unbounded one. This is the line the old card got
      // wrong and it cost the rider the whole screen.
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: isAccepting ? null : onAccept,
        child: isAccepting
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.background,
                ),
              )
            : SpdFittedLabel(
                acceptLabel,
                style: SpdText.labelLarge.copyWith(color: palette.background),
              ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < JobCard._sideBySideMinimum) {
          // Narrow: the button goes full width underneath, which is a bigger
          // target anyway.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              price,
              const SizedBox(height: SpdSpacing.s12),
              button,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: price),
            const SizedBox(width: SpdSpacing.s12),
            SizedBox(width: 132, child: button),
          ],
        );
      },
    );
  }
}
