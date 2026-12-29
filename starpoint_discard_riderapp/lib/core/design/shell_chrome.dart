import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'assets.g.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// The chrome a home screen is built from: a branded header band, a row of
/// quick actions, and a rules card.
///
/// These used to be a photograph plus whatever each dashboard invented around
/// it. The photograph is gone because it fought the type over it and cost a
/// full screen decode on every cold start, and the inventing is gone because
/// the two apps had drifted into two different headers with two different
/// safe area bugs. Everything here is drawn from gradients, shapes and icons,
/// so it costs nothing to ship and cannot be wrong at one screen size only.
///
/// Both apps consume these from lib/core, so nothing in this file may know
/// which app it is in.

/// The branded band at the top of a home screen.
///
/// Runs full bleed to the screen edges with only its bottom corners rounded, on
/// a gradient that lands on the page background: there is no edge to line up,
/// so the band cannot develop a seam against the content below it at any screen
/// size.
class SpdHeaderBand extends StatelessWidget {
  const SpdHeaderBand({
    super.key,
    required this.greeting,
    required this.name,
    this.status,
    this.actions = const [],
    this.leading,
  });

  /// The time of day line above the name, for example 'Good morning'.
  final String greeting;

  /// Display name. May be empty while the profile is still loading.
  final String name;

  /// Short line on the right of the name row. Null hides it entirely.
  final String? status;

  /// Round icon buttons, laid out to the right of the mark.
  final List<Widget> actions;

  /// Defaults to the app mark tile.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    const radius = BorderRadius.vertical(
      bottom: Radius.circular(SpdRadius.r28),
    );

    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.surfaceRaised, p.surface, p.background],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.9, -0.9),
                    radius: 1.1,
                    colors: [
                      p.primary.withValues(alpha: 0.16),
                      p.primary.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            // Painted rather than given to the decoration above: a bottom only
            // border and a border radius cannot live on the same BoxDecoration,
            // and a straight 1dp strip would cut across the rounded corners.
            Positioned.fill(
              child: CustomPaint(
                painter: _BandEdge(colour: p.border, radius: SpdRadius.r28),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SpdSpacing.s20,
                  SpdSpacing.s12,
                  SpdSpacing.s20,
                  SpdSpacing.s24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        leading ?? _AppMark(palette: p),
                        const Spacer(),
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: SpdSpacing.s8),
                          actions[i],
                        ],
                      ],
                    ),
                    const SizedBox(height: SpdSpacing.s20),
                    _NameRow(greeting: greeting, name: name, status: status),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The greeting, name and status line.
///
/// Split out of [SpdHeaderBand] so the [LayoutBuilder] measures the row rather
/// than the whole band, which would make the band's own padding part of the
/// status cap.
class _NameRow extends StatelessWidget {
  const _NameRow({required this.greeting, required this.name, this.status});

  final String greeting;
  final String name;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final hasStatus = status != null && status!.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        // A Row hands a non-flex child unbounded width, so without this cap a
        // long status line would lay out at its natural width and push the name
        // off the screen instead of the other way round.
        final cap = constraints.maxWidth.isFinite
            ? constraints.maxWidth * 0.42
            : double.infinity;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    greeting,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.labelMedium.copyWith(color: p.textSecondary),
                  ),
                  const SizedBox(height: SpdSpacing.s2),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.headlineMedium.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (hasStatus) ...[
              const SizedBox(width: SpdSpacing.s12),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: cap),
                child: Text(
                  status!,
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SpdText.labelSmall.copyWith(color: p.textTertiary),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The app mark in a tile, which is what the band leads with by default.
class _AppMark extends StatelessWidget {
  const _AppMark({required this.palette});

  final SpdPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(SpdSpacing.s8),
      decoration: BoxDecoration(
        color: palette.surfaceRaised,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        border: Border.all(color: palette.border),
      ),
      child: Image.asset(
        SpdAssets.logo,
        fit: BoxFit.contain,
        // A failed decode must not take the whole home screen with it.
        errorBuilder: (context, _, _) =>
            Icon(Symbols.recycling, size: 22, color: palette.primary),
      ),
    );
  }
}

/// Strokes a hairline along the band's bottom edge, following its corners.
class _BandEdge extends CustomPainter {
  const _BandEdge({required this.colour, required this.radius});

  final Color colour;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(radius, size.shortestSide / 2);
    if (size.isEmpty) return;

    final path = Path()
      ..moveTo(0, math.max(0, size.height - r - SpdSpacing.s16))
      ..lineTo(0, size.height - r)
      ..arcToPoint(
        Offset(r, size.height),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(size.width - r, size.height)
      ..arcToPoint(
        Offset(size.width, size.height - r),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(size.width, math.max(0, size.height - r - SpdSpacing.s16));

    canvas.drawPath(
      path,
      Paint()
        ..color = colour
        // Strokes are centred on the path, and the band clips its own bounds,
        // so half of this lands outside the clip and what survives is a
        // hairline.
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_BandEdge old) =>
      old.colour != colour || old.radius != radius;
}

/// One quick action: an icon chip over a short label, in a tappable tile.
///
/// Feedback is a squeeze rather than an ink ripple, matching the navigation
/// bar: a ripple crossing a tinted chip and a hairline border reads as a smear
/// instead of a press.
class SpdQuickTile extends StatefulWidget {
  const SpdQuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent,
    this.badgeCount = 0,
  });

  final IconData icon;

  /// Up to two lines. Longer labels ellipsise rather than growing the tile.
  final String label;

  /// Null disables the tile.
  final VoidCallback? onTap;

  /// Defaults to the palette's primary.
  final Color? accent;
  final int badgeCount;

  @override
  State<SpdQuickTile> createState() => _SpdQuickTileState();
}

class _SpdQuickTileState extends State<SpdQuickTile> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final enabled = widget.onTap != null;
    final accent = widget.accent ?? p.primary;

    final tile = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SpdSpacing.s8,
        vertical: SpdSpacing.s12,
      ),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _IconChip(
            icon: widget.icon,
            accent: accent,
            badgeCount: widget.badgeCount,
          ),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            widget.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: SpdText.labelMedium.copyWith(
              color: enabled ? p.textPrimary : p.textTertiary,
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        // Both cancel paths matter: without onTapCancel a drag off the tile
        // leaves it stuck looking pressed.
        onTapCancel: enabled ? () => _set(false) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.95 : 1,
          duration: SpdMotion.resolve(context, SpdMotion.instant),
          curve: SpdMotion.standard,
          // Dimmed rather than hidden: a disabled action the user cannot see is
          // an action they will go looking for.
          child: Opacity(opacity: enabled ? 1 : 0.45, child: tile),
        ),
      ),
    );
  }
}

/// A tinted round chip holding an icon, with an optional count on its shoulder.
class _IconChip extends StatelessWidget {
  const _IconChip({
    required this.icon,
    required this.accent,
    this.badgeCount = 0,
    this.size = 40,
  });

  final IconData icon;
  final Color accent;
  final int badgeCount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final chip = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.5, color: accent),
    );
    if (badgeCount <= 0) return chip;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        chip,
        Positioned(
          right: -2,
          top: -2,
          child: Semantics(
            // Read out, because a number drawn on a chip is invisible to a
            // screen reader otherwise.
            label: '$badgeCount waiting',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              constraints: const BoxConstraints(minWidth: 16),
              decoration: BoxDecoration(
                color: p.danger,
                borderRadius: BorderRadius.circular(SpdRadius.r999),
                border: Border.all(color: p.surface, width: 1.5),
              ),
              child: Text(
                // Three digits would be wider than the chip underneath.
                badgeCount > 99 ? '99+' : '$badgeCount',
                textAlign: TextAlign.center,
                style: SpdText.labelSmall.copyWith(
                  color: p.textInverse,
                  fontSize: 9,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The quick action row, wrapped to fit whatever width it is given.
///
/// Four across is the intent, but four columns of a 320dp screen at the 1.3
/// text scale this app clamps to leaves roughly 66dp each, which is not enough
/// for a two line label. So the breakpoint is measured rather than guessed: it
/// drops to two across when a column would be narrower than [_minColumn].
class SpdQuickTileRow extends StatelessWidget {
  const SpdQuickTileRow({super.key, required this.tiles});

  final List<SpdQuickTile> tiles;

  static const double _minColumn = 72;
  static const double _gap = SpdSpacing.s8;

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : _minColumn * 4 + _gap * 3;
        final columns = (width - _gap * 3) / 4 >= _minColumn ? 4 : 2;

        final rows = <Widget>[];
        for (var start = 0; start < tiles.length; start += columns) {
          final slice = tiles.sublist(
            start,
            math.min(start + columns, tiles.length),
          );
          rows.add(
            // Every tile in a row ends up as tall as the tallest label in it,
            // so a one line label beside a two line one does not read as a
            // shorter button.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: _gap),
                    // A short final row keeps empty columns, so its tiles stay
                    // the same width as the row above rather than stretching.
                    Expanded(
                      child: column < slice.length
                          ? slice[column]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: _gap),
              rows[i],
            ],
          ],
        );
      },
    );
  }
}

/// A card of rules or tips: a titled header over a bulleted list.
class SpdInfoCard extends StatelessWidget {
  const SpdInfoCard({
    super.key,
    required this.icon,
    required this.title,
    required this.points,
    this.accent,
  });

  final IconData icon;
  final String title;
  final List<String> points;

  /// Defaults to the palette's primary.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final tone = accent ?? p.primary;
    final body = SpdText.bodyMedium;

    // The bullet has to sit on the first line of its point, and the first line
    // moves down as the text scale grows, so the offset is derived from the
    // scaled line box instead of being a fixed pad that drifts off it.
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(body.fontSize!) * body.height!;
    const dotSize = 6.0;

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
          Row(
            children: [
              _IconChip(icon: icon, accent: tone, size: 36),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                child: Text(
                  title,
                  style: SpdText.titleMedium.copyWith(color: p.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s16),
          for (var i = 0; i < points.length; i++) ...[
            if (i > 0) const SizedBox(height: SpdSpacing.s12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(
                    top: math.max(0, (lineHeight - dotSize) / 2),
                  ),
                  child: Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: tone,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: SpdSpacing.s12),
                Expanded(
                  child: Text(
                    points[i],
                    style: body.copyWith(color: p.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
