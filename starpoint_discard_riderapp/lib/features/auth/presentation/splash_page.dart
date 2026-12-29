import 'package:flutter/material.dart';

import '../../../core/core.dart';

/// Splash, shown while the session is restored and the profile is read.
///
/// The logo, the spinner and the "Powered by CreativeDesign" credit sit where
/// the Figma frames put them. What is gone is the pattern photograph that used
/// to fill the frame behind them: this is the one screen the user sees before
/// anything is ready, so paying for a full screen image decode here delays the
/// first paint to show a texture a gradient can draw for free. The backdrop is
/// drawn instead.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  /// Lets a test reach the drawn backdrop without naming a private type.
  static const Key backdropKey = Key('spd-splash-backdrop');

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: SpdMotion.deliberate,
    );
    _fade = CurvedAnimation(parent: _entrance, curve: SpdMotion.enter);
    // Barely a move. The mark is the brand, so it settles into place rather
    // than arriving from somewhere.
    _scale = Tween<double>(
      begin: 0.94,
      end: 1,
    ).animate(CurvedAnimation(parent: _entrance, curve: SpdMotion.spring));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Resolved here and not in initState because reduce motion is read from
    // the MediaQuery, which is not available until dependencies are in place.
    final duration = SpdMotion.resolve(context, SpdMotion.deliberate);
    _entrance.duration = duration;
    if (duration == Duration.zero) {
      _entrance.value = 1;
    } else if (_entrance.status == AnimationStatus.dismissed) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Scaffold(
      backgroundColor: p.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _SplashBackdrop(key: SplashPage.backdropKey, entrance: _entrance),
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Spacer(),
                FadeTransition(
                  opacity: _fade,
                  child: ScaleTransition(
                    scale: _scale,
                    child: Image.asset(
                      SpdAssets.logo,
                      width: 205,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: SpdSpacing.s32),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: p.primary,
                  ),
                ),
                const Spacer(),
                Text(
                  'Powered by',
                  style: SpdText.labelSmall.copyWith(color: p.textTertiary),
                ),
                const SizedBox(height: SpdSpacing.s4),
                Image.asset(
                  SpdAssets.creativeDesignLogo,
                  width: 56,
                  height: 56,
                ),
                const SizedBox(height: SpdSpacing.s24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The drawn backdrop behind the mark.
///
/// Four layers in the order they have to be in: a vertical gradient that lifts
/// the top of the frame and sinks the foot, a wide brand glow centred on the
/// mark, a warm accent glow low on the opposite side so the field is not
/// symmetrical, and the rings last so their lines read over the glows rather
/// than under them. Clipped, because a stroked circle paints happily outside
/// the box it was given.
class _SplashBackdrop extends StatelessWidget {
  const _SplashBackdrop({super.key, required this.entrance});

  final Animation<double> entrance;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.surface, p.background, p.surfaceSunken],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  // Sits on the mark, which the Column places a little above
                  // the middle of the screen.
                  center: const Alignment(0, -0.18),
                  radius: 0.9,
                  colors: [
                    p.primary.withValues(alpha: 0.2),
                    p.primary.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.95, 1),
                  radius: 0.75,
                  colors: [
                    p.accent.withValues(alpha: 0.1),
                    p.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: entrance,
                builder: (context, _) => CustomPaint(
                  painter: _SplashRings(
                    colour: p.primary,
                    progress: entrance.value,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thin concentric rings radiating out from behind the mark.
class _SplashRings extends CustomPainter {
  const _SplashRings({required this.colour, required this.progress});

  final Color colour;

  /// 0 at the start of the entrance, 1 once it has settled. The rings grow
  /// and brighten with it, so reduce motion lands them at full size with no
  /// intermediate frames.
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || progress <= 0) return;

    final centre = Offset(size.width / 2, size.height * 0.42);
    final step = size.shortestSide * 0.16;
    final furthest = size.longestSide;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    for (var radius = step; radius <= furthest; radius += step) {
      // Fading with distance keeps this a glow around the mark. At a flat
      // alpha the outer rings reach the screen edges and it reads as a target
      // drawn over the logo.
      final falloff = 1 - (radius / furthest);
      paint.color = colour.withValues(alpha: 0.13 * falloff * progress);
      canvas.drawCircle(centre, radius * (0.84 + 0.16 * progress), paint);
    }
  }

  @override
  bool shouldRepaint(_SplashRings old) =>
      old.colour != colour || old.progress != progress;
}
