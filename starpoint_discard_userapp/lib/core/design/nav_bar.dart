import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'motion.dart';
import 'tokens.g.dart';
import 'widgets.dart';

/// One destination in [SpdNavBar].
///
/// A slot is either a branch of the shell or a standalone action. The centre
/// Book button is an action: it pushes a full screen flow rather than switching
/// tabs, so it must not participate in the selected index at all. Modelling
/// that difference here is what keeps the two from being confused, which is the
/// classic way a five slot bar over four branches selects the wrong tab.
class SpdNavSlot {
  const SpdNavSlot({
    required this.icon,
    required this.label,
    this.badgeCount = 0,
  }) : isAction = false;

  /// A raised centre action. Not a destination, so it is never "selected".
  const SpdNavSlot.action({required this.icon, required this.label})
    : badgeCount = 0,
      isAction = true;

  final IconData icon;
  final String label;
  final int badgeCount;
  final bool isAction;
}

/// The bottom navigation bar for both apps.
///
/// Hand rolled rather than a Material `NavigationBar` because the theme has no
/// `navigationBarTheme` and the stock component fights this palette: it wants a
/// light surface tint, its own indicator shape and its own type scale.
///
/// The interaction is doing three things at once, all of them cheap:
///
///   - a pill slides between slots on an overshooting curve, so selection has
///     a direction rather than just a new colour
///   - the selected icon fills in, animating the Material Symbols `FILL` axis
///     from 0 to 1. That is a real variable font axis, so the glyph thickens
///     continuously instead of being swapped for a different icon
///   - the label of the selected slot brightens and rises slightly
///
/// Everything routes through [SpdMotion.resolve], so with reduce motion turned
/// on the bar simply arrives in its final state.
class SpdNavBar extends StatelessWidget {
  const SpdNavBar({
    super.key,
    required this.slots,
    required this.currentIndex,
    required this.onSelected,
    this.onAction,
  });

  /// Every slot, in the order they are drawn, including any action.
  final List<SpdNavSlot> slots;

  /// The selected **destination** index, counted over destinations only, so an
  /// action in the middle does not shift the numbering the caller passes.
  final int currentIndex;

  /// Called with a destination index, never with an action.
  final ValueChanged<int> onSelected;

  /// Called when the raised action is tapped.
  final VoidCallback? onAction;

  /// Maps a slot position to its destination index, skipping actions.
  ///
  /// With a centre action at slot 2 over four destinations this gives
  /// `{0:0, 1:1, 3:2, 4:3}`. Deriving it from [slots] rather than hardcoding it
  /// means adding or moving a slot cannot silently misalign the selection.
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

    final bar = DecoratedBox(
      decoration: const BoxDecoration(
        color: SpdColors.neutral850,
        border: Border(
          top: BorderSide(color: SpdColors.divider, width: 1),
        ),
        boxShadow: [SpdShadows.shadow3],
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SizedBox(
          height: 64,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slotWidth = constraints.maxWidth / slots.length;

              return Stack(
                children: [
                  // The pill, drawn under the slots so the icons stay crisp.
                  AnimatedPositioned(
                    duration: SpdMotion.resolve(context, SpdMotion.normal),
                    curve: SpdMotion.emphasised,
                    left: slotWidth * selectedSlot,
                    top: 0,
                    width: slotWidth,
                    height: 64,
                    child: Center(
                      child: Container(
                        width: slotWidth - SpdSpacing.s20,
                        height: 34,
                        decoration: BoxDecoration(
                          color: SpdColors.textPrimary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(SpdRadius.r20),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (index, slot) in slots.indexed)
                        Expanded(
                          child: slot.isAction
                              ? _ActionSlot(slot: slot, onTap: onAction)
                              : _DestinationSlot(
                                  slot: slot,
                                  isSelected: index == selectedSlot,
                                  onTap: () {
                                    final destination = destinationIndexOf(
                                      index,
                                    );
                                    if (destination == null) return;
                                    // Confirms the tap even when the screen
                                    // behind is still loading.
                                    HapticFeedback.selectionClick();
                                    onSelected(destination);
                                  },
                                ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    if (!hasAction) return bar;

    // The raised action overhangs the bar, so the stack has to be allowed to
    // paint outside it. Without unbounded clip behaviour the top of the button
    // is cut off.
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [bar],
    );
  }
}

/// One tab: icon, label, optional badge.
class _DestinationSlot extends StatelessWidget {
  const _DestinationSlot({
    required this.slot,
    required this.isSelected,
    required this.onTap,
  });

  final SpdNavSlot slot;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = SpdMotion.resolve(context, SpdMotion.normal);

    return Semantics(
      button: true,
      selected: isSelected,
      label: slot.badgeCount > 0
          ? '${slot.label}, ${slot.badgeCount} unread'
          : slot.label,
      child: InkResponse(
        onTap: onTap,
        radius: 44,
        containedInkWell: false,
        child: TweenAnimationBuilder<double>(
          // One value drives fill, colour, scale and the label together, so
          // they cannot drift out of step with each other.
          tween: Tween(begin: 0, end: isSelected ? 1 : 0),
          duration: duration,
          curve: SpdMotion.standard,
          builder: (context, t, _) {
            final colour = Color.lerp(
              SpdColors.textTertiary,
              SpdColors.textPrimary,
              t,
            )!;

            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Transform.scale(
                  // A small lift, not a bounce. Anything larger reads as a
                  // glitch when tabs are switched quickly.
                  scale: 1 + (0.12 * t),
                  child: _BadgedIcon(
                    icon: slot.icon,
                    // The variable font axis. This is why the glyph thickens
                    // rather than swapping to a different icon.
                    fill: t,
                    colour: colour,
                    count: slot.badgeCount,
                  ),
                ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: SpdFittedLabel(
                    slot.label,
                    style: SpdText.labelSmall.copyWith(
                      fontSize: 10,
                      color: colour,
                      fontWeight: FontWeight.lerp(
                        FontWeight.w500,
                        FontWeight.w700,
                        t,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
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
    final glyph = Icon(icon, fill: fill, size: 24, color: colour);
    if (count <= 0) return glyph;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        glyph,
        Positioned(
          right: -6,
          top: -4,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: SpdMotion.resolve(context, SpdMotion.normal),
            curve: SpdMotion.emphasised,
            builder: (context, t, child) =>
                Transform.scale(scale: t, child: child),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(minWidth: 16),
              decoration: BoxDecoration(
                color: SpdColors.danger,
                borderRadius: BorderRadius.circular(SpdRadius.r20),
                border: Border.all(color: SpdColors.neutral850, width: 1.5),
              ),
              child: Text(
                // Past 99 the exact number stops mattering and the pill would
                // widen enough to cover the icon beside it.
                count > 99 ? '99+' : '$count',
                textAlign: TextAlign.center,
                style: SpdText.labelSmall.copyWith(
                  fontSize: 9,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: SpdColors.background,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The raised centre action.
///
/// Booking is the thing this app exists to do, so it is given the one control
/// that is impossible to miss: a circle that breaks the line of the bar. It is
/// deliberately not a tab, because it opens a flow the user finishes and leaves
/// rather than a place they come back to.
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
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.slot.label,
      child: GestureDetector(
        onTapDown: (_) => _setPressed(true),
        onTapCancel: () => _setPressed(false),
        onTapUp: (_) => _setPressed(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onTap!();
              },
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: SpdMotion.resolve(context, SpdMotion.instant),
            curve: SpdMotion.standard,
            child: Transform.translate(
              // Lifts clear of the bar so it reads as sitting on top of it.
              offset: const Offset(0, -14),
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: SpdColors.textPrimary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: SpdColors.textPrimary.withValues(alpha: 0.22),
                      blurRadius: 16,
                      spreadRadius: 1,
                    ),
                    SpdShadows.shadow1,
                  ],
                ),
                child: Icon(
                  widget.slot.icon,
                  fill: 1,
                  size: 28,
                  color: SpdColors.background,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A frosted header that keeps content readable as it scrolls underneath.
///
/// Used by both dashboards. Kept here beside the bar because the two share the
/// same job: a fixed edge of the screen that has to stay legible over whatever
/// is behind it.
class SpdGlassBar extends StatelessWidget {
  const SpdGlassBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: SpdColors.background.withValues(alpha: 0.72),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Icons used by the bars, named once so both apps agree.
abstract final class SpdNavIcons {
  static const home = Symbols.home;
  static const pickups = Symbols.local_shipping;
  static const book = Symbols.add;
  static const alerts = Symbols.notifications;
  static const profile = Symbols.person;
  static const jobs = Symbols.list_alt;
  static const earnings = Symbols.payments;
}
