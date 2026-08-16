import 'package:flutter/material.dart';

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
