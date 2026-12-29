import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'theme.dart';
import 'tokens.g.dart';

/// A translucent, blurred surface: the treatment used by the floating navigation
/// bar, bottom sheets and the controls that sit over a map.
///
/// Three details are what make this read as glass rather than as a flat
/// semi-transparent box, and all three are easy to leave out:
///
/// 1. **The blur is clipped to the same shape as the fill.** A [BackdropFilter]
///    is unbounded, so without a clip it blurs the whole ancestor and the corners
///    leak a blurred rectangle past the rounded edge.
/// 2. **A hairline border.** Glass needs an edge to separate it from whatever it
///    floats over, otherwise it dissolves into a busy background such as a map.
/// 3. **An inner highlight along the top.** Real glass catches light at its top
///    edge. Without it the surface looks like a dimmed panel.
///
/// The blur is also genuinely expensive: it rasterises everything behind it every
/// frame. [enabled] exists so a caller can drop to an opaque fill where that cost
/// is not worth paying, and the fill stays legible either way.
class SpdGlassPanel extends StatelessWidget {
  const SpdGlassPanel({
    super.key,
    required this.child,
    this.borderRadius,
    this.blur = SpdGlass.blurMedium,
    this.padding,
    this.shadows,
    this.enabled = true,
    this.highlight = true,
  });

  final Widget child;
  final BorderRadius? borderRadius;

  /// Gaussian sigma, not a radius.
  final double blur;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? shadows;

  /// When false the surface renders as an opaque fill with no backdrop blur.
  final bool enabled;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? BorderRadius.circular(SpdRadius.r28);
    final tint = isDark ? SpdGlass.tintDark : SpdGlass.tintLight;
    final edge = isDark ? SpdGlass.borderDark : SpdGlass.borderLight;
    final glint = isDark ? SpdGlass.highlightDark : SpdGlass.highlightLight;

    // Opaque fallback: the tint alone is translucent, so without the blur behind
    // it the content underneath would show through unblurred and unreadable.
    final fill = enabled ? tint : context.spd.surfaceRaised;

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: edge),
        gradient: highlight
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [glint, const Color(0x00000000)],
                stops: const [0, 0.45],
              )
            : null,
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    if (enabled) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: surface,
      );
    }

    // The clip has to wrap the filter, not sit inside it.
    surface = ClipRRect(borderRadius: radius, child: surface);

    if (shadows != null && shadows!.isNotEmpty) {
      // The shadow cannot be painted by the same DecoratedBox as the translucent
      // fill: it would be drawn behind a see-through surface and show through it.
      surface = DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
        child: surface,
      );
    }
    return surface;
  }
}
