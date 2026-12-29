import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// One slot in the bar: a destination, or the raised centre action.
class SpdNavSlot {
  const SpdNavSlot({
    required this.icon,
    required this.label,
    this.badgeCount = 0,
  }) : isAction = false;

  const SpdNavSlot.action({required this.icon, required this.label})
    : badgeCount = 0,
      isAction = true;

  final IconData icon;
  final String label;
  final int badgeCount;
  final bool isAction;
}

/// The bottom navigation bar for both apps: a floating pill of liquid glass.
///
/// Hand rolled rather than a Material `NavigationBar`, because that component
/// is docked to the bottom edge by design and wants its own surface tint,
/// indicator shape and type scale, all of which fight this palette.
///
/// It floats rather than sitting on the bottom edge, which is the whole point:
/// the map, the hero image and the list behind it run to the bottom of the
/// screen and the bar is clearly a layer above the app rather than a border
/// around it.
///
/// Four things happen on selection, all of them cheap:
///
///   - a pill slides between slots on an overshooting curve, so the change has
///     a direction rather than only a new colour
///   - the selected icon fills in by animating the Material Symbols `FILL`
///     variable font axis from 0 to 1, so the glyph thickens continuously
///     rather than being swapped for a different icon
///   - the label brightens
///   - the tap is confirmed with haptics, which matters because the screen
///     behind may still be loading
///
/// Everything routes through [SpdMotion.resolve], so with reduce motion on the
/// bar simply arrives in its final state.
class SpdNavBar extends StatelessWidget {
  const SpdNavBar({
    super.key,
    required this.slots,
    required this.currentIndex,
    required this.onSelected,
    this.onAction,
  });

  final List<SpdNavSlot> slots;

  /// Counts destinations only, so an action slot never shifts it.
  final int currentIndex;

  final ValueChanged<int> onSelected;
  final VoidCallback? onAction;

  /// Height of the glass pill itself.
  static const double barHeight = 64;

  /// Gap between the pill and the bottom safe area.
  static const double floatGap = 12;

  /// Inset from the left and right screen edges.
  static const double sideInset = SpdSpacing.s16;

  /// How far the raised action rises above the top of the pill.
  static const double actionOverhang = 18;

  /// Maps a slot position to its destination index, skipping actions.
  ///
  /// With a centre action at slot 2 over four destinations this gives
  /// `{0:0, 1:1, 3:2, 4:3}`. Deriving it from [slots] rather than hardcoding it
  /// means adding or moving a slot cannot silently misalign the selection,
  /// which would not crash: it would quietly select the neighbouring tab.
  int? destinationIndexOf(int slot) {
    if (slots[slot].isAction) return null;
    var index = 0;
    for (var i = 0; i < slot; i++) {
      if (!slots[i].isAction) index++;
    }
    return index;
  }

  /// The inverse: which slot is currently highlighted.
  int slotIndexOf(int destination) {
    var seen = 0;
    for (var i = 0; i < slots.length; i++) {
      if (slots[i].isAction) continue;
      if (seen == destination) return i;
      seen++;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    // Sits above the gesture bar on a modern phone and above nothing on a
    // device with hardware keys, rather than guessing a fixed inset.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final selectedSlot = slotIndexOf(currentIndex);
    final hasAction = slots.any((s) => s.isAction);
    final radius = BorderRadius.circular(SpdRadius.r28);

    // The box is tall enough to contain the raised action, so the overhang is
    // painted inside the navigation bar's own area. Relying on clipBehavior
    // alone would leave the Scaffold free to clip the top of the button.
    final totalHeight =
        (hasAction ? actionOverhang : 0) + barHeight + floatGap + bottomInset;

    return SizedBox(
      height: totalHeight,
      child: Padding(
        padding: EdgeInsets.only(
          left: sideInset,
          right: sideInset,
          bottom: floatGap + bottomInset,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The glass pill, aligned to the bottom so the action can rise out
            // of its top edge.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barHeight,
              child: _GlassPill(radius: radius),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barHeight,
              // One animated value drives the whole bar: the pill's position,
              // every icon's fill, every colour and the selected icon's lift.
              //
              // It used to be an AnimatedPositioned for the pill plus a
              // separate TweenAnimationBuilder inside each slot, on a
              // different curve. Four or five independent animations started
              // on every tap, they drifted apart because easeInOutCubic and an
              // overshooting spring do not agree about where they are halfway
              // through, and the pill moved by changing `left`, which relayouts
              // the row on every frame directly above a BackdropFilter. That
              // combination is what made the bar feel loose.
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: selectedSlot.toDouble()),
                duration: SpdMotion.resolve(context, SpdMotion.navGlide),
                curve: SpdMotion.navCurve,
                builder: (context, position, _) => _Slots(
                  slots: slots,
                  position: position,
                  onTapSlot: (index) {
                    final destination = destinationIndexOf(index);
                    if (destination == null) return;
                    HapticFeedback.selectionClick();
                    onSelected(destination);
                  },
                ),
              ),
            ),
            // The action is positioned over the pill rather than inside the
            // Row, so it can overhang the top edge without the Row having to
            // reserve the extra height.
            //
            // Positioned over its own slot rather than aligned: Align insets by
            // the child's own width, which lands a 56dp disc several pixels off
            // the slot centre. Placing it from the slot geometry is exact, and
            // it keeps working when the action is not the middle slot.
            if (hasAction)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final slotWidth = constraints.maxWidth / slots.length;
                    final slot = slots.indexWhere((s) => s.isAction);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          top: 0,
                          left: slotWidth * slot,
                          width: slotWidth,
                          child: Center(
                            child: _ActionSlot(
                              slot: slots[slot],
                              onTap: onAction,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The translucent, blurred surface the bar floats on.
class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.radius});

  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = isDark ? SpdGlass.tintDark : SpdGlass.tintLight;
    final edge = isDark ? SpdGlass.borderDark : SpdGlass.borderLight;
    final glint = isDark ? SpdGlass.highlightDark : SpdGlass.highlightLight;

    // The shadow is painted by an outer box: drawn by the same box as the
    // translucent fill it would show through the surface it is meant to lift.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [SpdShadows.shadow5],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: SpdGlass.blurStrong,
            sigmaY: SpdGlass.blurStrong,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tint,
              borderRadius: radius,
              border: Border.all(color: edge),
              // Glass catches light along its top edge. Without this the bar
              // reads as a dimmed panel rather than as a surface.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [glint, const Color(0x00000000)],
                stops: const [0, 0.5],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The row of slots, and the pill that travels between them.
///
/// Everything here is a pure function of [position], the animated slot index.
/// A slot a third of the way from selected is a third selected, in colour, in
/// icon fill and in lift, all at the same instant, because they are all read
/// off the same number.
class _Slots extends StatelessWidget {
  const _Slots({
    required this.slots,
    required this.position,
    required this.onTapSlot,
  });

  final List<SpdNavSlot> slots;

  /// The selected slot, mid flight. 1.4 means between slots 1 and 2.
  final double position;

  final ValueChanged<int> onTapSlot;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return LayoutBuilder(
      builder: (context, constraints) {
        final slotWidth = constraints.maxWidth / slots.length;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Translated rather than positioned, so moving the pill is a paint
            // and not a relayout of the row sitting above a blur.
            RepaintBoundary(
              child: Transform.translate(
                offset: Offset(slotWidth * position, 0),
                child: SizedBox(
                  width: slotWidth,
                  height: SpdNavBar.barHeight,
                  child: Center(
                    child: Container(
                      width: (slotWidth - SpdSpacing.s12).clamp(
                        0.0,
                        double.infinity,
                      ),
                      height: 40,
                      decoration: BoxDecoration(
                        color: p.primaryMuted,
                        borderRadius: BorderRadius.circular(SpdRadius.r20),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final (index, slot) in slots.indexed)
                  Expanded(
                    child: slot.isAction
                        ? const SizedBox.shrink()
                        : _DestinationSlot(
                            slot: slot,
                            // 1 when the pill is here, 0 once it is a whole
                            // slot away, and in between while it travels.
                            weight: (1 - (index - position).abs()).clamp(
                              0.0,
                              1.0,
                            ),
                            onTap: () => onTapSlot(index),
                          ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// One tab: icon, label, optional badge.
class _DestinationSlot extends StatelessWidget {
  const _DestinationSlot({
    required this.slot,
    required this.weight,
    required this.onTap,
  });

  final SpdNavSlot slot;

  /// How selected this slot is, from 0 to 1. Not a bool, so the handover
  /// between two slots is continuous instead of both of them snapping.
  final double weight;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final colour = Color.lerp(p.textTertiary, p.primary, weight)!;

    return Semantics(
      button: true,
      selected: weight > 0.5,
      label: slot.label,
      child: _PressFeedback(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // A small lift and swell as the slot takes the selection. Both are
            // transforms, so neither disturbs the row's layout.
            Transform.translate(
              offset: Offset(0, -2 * weight),
              child: Transform.scale(
                scale: 1 + 0.06 * weight,
                child: _BadgedIcon(
                  icon: slot.icon,
                  // A real variable font axis, so the glyph thickens rather
                  // than being swapped for a filled variant.
                  fill: weight,
                  colour: colour,
                  count: slot.badgeCount,
                ),
              ),
            ),
            const SizedBox(height: 2),
            // The label must not wrap: five slots on a 320dp screen leaves
            // each one about 57dp wide, and a second line would push the icon
            // out of the pill.
            Text(
              slot.label,
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
              textAlign: TextAlign.center,
              style: SpdText.labelSmall.copyWith(color: colour),
            ),
          ],
        ),
      ),
    );
  }
}

/// A quick squeeze on press, in place of an ink ripple.
///
/// A Material ripple spreading across a translucent pill reads as a smear
/// rather than as a press, and it adds a second animation arguing with the one
/// that matters.
class _PressFeedback extends StatefulWidget {
  const _PressFeedback({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  State<_PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<_PressFeedback> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: SpdMotion.resolve(context, SpdMotion.instant),
        curve: SpdMotion.standard,
        child: widget.child,
      ),
    );
  }
}

class _BadgedIcon extends StatelessWidget {
  const _BadgedIcon({
    required this.icon,
    required this.fill,
    required this.colour,
    required this.count,
  });

  final IconData icon;
  final double fill;
  final Color colour;
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final glyph = Icon(icon, size: 22, color: colour, fill: fill);
    if (count <= 0) return glyph;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        glyph,
        Positioned(
          right: -6,
          top: -4,
          child: Semantics(
            // Read out, because a number drawn on an icon is invisible to a
            // screen reader otherwise.
            label: '$count unread',
            child: AnimatedScale(
              scale: 1,
              duration: SpdMotion.resolve(context, SpdMotion.fast),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                constraints: const BoxConstraints(minWidth: 16),
                decoration: BoxDecoration(
                  color: p.danger,
                  borderRadius: BorderRadius.circular(SpdRadius.r999),
                  // A ring in the bar's own tone, so the badge reads as
                  // separate from the icon underneath it.
                  border: Border.all(color: p.surfaceSunken, width: 1.5),
                ),
                child: Text(
                  // Three digits would be wider than the icon it sits on.
                  count > 99 ? '99+' : '$count',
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
        ),
      ],
    );
  }
}

/// The raised centre action: a brand coloured disc breaking the line of the bar.
class _ActionSlot extends StatefulWidget {
  const _ActionSlot({required this.slot, required this.onTap});

  final SpdNavSlot slot;
  final VoidCallback? onTap;

  @override
  State<_ActionSlot> createState() => _ActionSlotState();
}

class _ActionSlotState extends State<_ActionSlot> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final enabled = widget.onTap != null;

    return Semantics(
      button: true,
      label: widget.slot.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        // Both cancel paths matter: without onTapCancel a drag off the button
        // leaves it stuck looking pressed.
        onTapCancel: enabled ? () => _setPressed(false) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.mediumImpact();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _pressed ? 0.92 : 1,
          duration: SpdMotion.resolve(context, SpdMotion.instant),
          curve: SpdMotion.standard,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: p.primary,
              shape: BoxShape.circle,
              boxShadow: const [SpdShadows.shadow3],
              // A ring separates the disc from the glass it overlaps.
              border: Border.all(color: p.background, width: 3),
            ),
            child: Icon(
              widget.slot.icon,
              size: 26,
              fill: 1,
              color: p.primaryText,
            ),
          ),
        ),
      ),
    );
  }
}

/// The Material Symbols used by the bar, named by role.
abstract final class SpdNavIcons {
  static const home = Symbols.home;
  static const pickups = Symbols.local_shipping;
  static const book = Symbols.add;
  static const alerts = Symbols.notifications;
  static const profile = Symbols.person;
  static const jobs = Symbols.list_alt;
  static const earnings = Symbols.payments;
}
