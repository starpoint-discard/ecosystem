import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One motion vocabulary for both apps.
///
/// Durations and curves live here rather than at call sites so timing stays
/// coherent across screens, and so honouring "reduce motion" is a single change
/// instead of an audit of every animation.
abstract final class SpdMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 420);

  /// Entering elements: quick to start, settles gently.
  static const Curve enter = Curves.easeOutCubic;

  /// Leaving elements: no need to linger.
  static const Curve exit = Curves.easeInCubic;

  /// Both directions, for things that move rather than appear.
  static const Curve standard = Curves.easeInOutCubic;

  /// For an element that should feel physical, such as a sheet snapping.
  static const Curve emphasised = Curves.easeOutBack;

  /// Long enough to be noticed, for onboarding and hero moments only. Anything
  /// the user triggers repeatedly should not use this.
  static const Duration deliberate = Duration(milliseconds: 620);

  /// Overshoots and settles, without the heavy bounce of [emphasised]. This is
  /// the curve for the selection pill and for anything that slides into place.
  static const Curve spring = Cubic(0.2, 0.9, 0.2, 1.08);

  /// Decisive arrival with no overshoot, for things that must not wobble, such
  /// as a value counting up or a progress track filling.
  static const Curve snap = Cubic(0.3, 0, 0.1, 1);

  /// The bottom bar's selection glide.
  ///
  /// Slightly longer than [normal] because the pill travels a real distance
  /// across the screen, and a short duration over a long distance is what
  /// makes a slide look snatched rather than smooth.
  static const Duration navGlide = Duration(milliseconds: 320);

  /// Leaves quickly, arrives with a hint of overshoot and settles.
  ///
  /// The bar's pill, icon fill, colour and lift all run on this one curve, so
  /// they cannot drift apart mid flight the way two different curves did.
  static const Curve navCurve = Cubic(0.2, 0.85, 0.25, 1.03);

  /// Per-item delay for staggered lists. Capped so long lists do not crawl.
  static Duration stagger(int index, {int max = 8}) =>
      Duration(milliseconds: 40 * (index.clamp(0, max)));

  /// Resolves a duration against the platform's reduce-motion setting.
  /// Animations become instant rather than being removed, so layout and any
  /// completion callbacks still behave identically.
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Fade plus a short vertical rise, used for list and card entry.
class SpdFadeIn extends StatelessWidget {
  const SpdFadeIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = 12,
  });

  final Widget child;
  final Duration delay;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final duration = SpdMotion.resolve(context, SpdMotion.normal);
    if (duration == Duration.zero) return child;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration + delay,
      curve: Interval(
        // Expressing the delay as a curve interval avoids a Timer per item,
        // which matters on long lists.
        (delay.inMilliseconds / (duration + delay).inMilliseconds).clamp(
          0.0,
          0.95,
        ),
        1,
        curve: SpdMotion.enter,
      ),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Scales its child down slightly while pressed.
///
/// Touch feedback that a container cannot express through ink alone, which is the
/// case for anything drawn over a map or over glass, where a Material ripple has
/// no surface to spread on.
class SpdScaleTap extends StatefulWidget {
  const SpdScaleTap({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.94,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool haptic;

  @override
  State<SpdScaleTap> createState() => _SpdScaleTapState();
}

class _SpdScaleTapState extends State<SpdScaleTap> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      // Both cancel paths matter: without onTapCancel a drag off the control
      // leaves it stuck in the pressed state.
      onTapCancel: enabled ? () => _set(false) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTap: enabled
          ? () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down && enabled ? widget.scale : 1,
        duration: SpdMotion.resolve(context, SpdMotion.instant),
        curve: SpdMotion.standard,
        child: widget.child,
      ),
    );
  }
}

/// A slow, repeating opacity and scale pulse, for a live indicator.
///
/// Repeating animation is the one kind reduce motion must actually stop rather
/// than shorten: a looping animation has no final state to collapse to, so under
/// reduce motion this renders a plain static child.
class SpdPulse extends StatefulWidget {
  const SpdPulse({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 1600),
    this.minOpacity = 0.35,
    this.maxScale = 1.25,
  });

  final Widget child;
  final Duration period;
  final double minOpacity;
  final double maxScale;

  @override
  State<SpdPulse> createState() => _SpdPulseState();
}

class _SpdPulseState extends State<SpdPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      return widget.child;
    }
    if (!_controller.isAnimating) _controller.repeat(reverse: true);

    return AnimatedBuilder(
      animation: CurvedAnimation(
        parent: _controller,
        curve: SpdMotion.standard,
      ),
      builder: (context, child) {
        final t = _controller.value;
        return Opacity(
          opacity: widget.minOpacity + (1 - widget.minOpacity) * (1 - t),
          child: Transform.scale(
            scale: 1 + (widget.maxScale - 1) * t,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
