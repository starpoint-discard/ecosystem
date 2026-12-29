import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'catalogue_assets.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// Artwork for the first run walkthrough.
///
/// Drawn rather than bundled, and the reason is not purity. A walkthrough frame
/// has to do four things at once in this product, and a raster or an animated
/// GIF can only do the first:
///
/// 1. Look like something, rather than a flat glyph in a circle, which is what
///    this replaces.
/// 2. Follow the theme. A GIF carries its own baked background, so on a light
///    phone it is a dark rectangle in the middle of a light screen. The app now
///    follows the system, so every frame here has to as well.
/// 3. Weigh nothing. This service runs on patchy connections in Ghana and the
///    walkthrough is the first thing a new customer waits for. Seven animated
///    frames as GIFs is several megabytes in the APK; this is a few kilobytes
///    of code and nothing to download.
/// 4. Stay sharp at any size, from a 320dp phone to a tablet, with no second
///    asset and no cropping decisions.
///
/// The one real photograph in here is the operator's own bin photography, in
/// [SpdOnboardingScene.pickup], where a product shot says more than a drawing
/// can and the licence is not in question.
///
/// Every scene is drawn in a 300 by 300 space and scaled to fit, so the
/// coordinates below read as a layout rather than as arithmetic.
enum SpdOnboardingScene {
  /// Customer: choose what is going out, and book it.
  pickup,

  /// Customer: follow the collection on a live map.
  tracking,

  /// Customer: pay with mobile money or cash.
  payment,

  /// Rider: work arrives, with a ping.
  jobs,

  /// Rider: turn by turn to the address.
  navigate,

  /// Rider: what the day came to.
  earnings,

  /// Both: why the app is asking for a location.
  location;

  /// The frame to hold still on when animation is switched off.
  ///
  /// Picked per scene rather than zero, because at zero most of these have not
  /// started: the route is undrawn, the bars are flat and the card has not
  /// arrived. A reduced-motion user should see the scene composed, not empty.
  double get restingFrame => switch (this) {
    SpdOnboardingScene.pickup => 0.12,
    SpdOnboardingScene.tracking => 0.62,
    SpdOnboardingScene.payment => 0.55,
    SpdOnboardingScene.jobs => 0.45,
    SpdOnboardingScene.navigate => 0.5,
    SpdOnboardingScene.earnings => 0.75,
    SpdOnboardingScene.location => 0.3,
  };
}

/// One walkthrough illustration, alive and following the theme.
///
/// [offset] is this scene's distance from the page being looked at, in pages, as
/// a PageView reports it. It drives the parallax: the layers inside the frame
/// move at different rates, which is what gives a swipe depth rather than
/// sliding one flat card past another.
class SpdOnboardingArt extends StatefulWidget {
  const SpdOnboardingArt({
    super.key,
    required this.scene,
    this.offset = 0,
    this.period = const Duration(milliseconds: 7200),
  });

  final SpdOnboardingScene scene;
  final double offset;
  final Duration period;

  @override
  State<SpdOnboardingArt> createState() => _SpdOnboardingArtState();
}

class _SpdOnboardingArtState extends State<SpdOnboardingArt>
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
    final palette = context.spd;
    // A looping animation has no final state to collapse to, so reduce motion
    // has to stop it rather than shorten it. The scene then holds on a frame
    // where it reads as finished.
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }

    // Proportional, so the art does not crowd a short screen, and bounded so it
    // does not become the whole page on a tablet.
    final extent = (MediaQuery.sizeOf(context).shortestSide * 0.74).clamp(
      168.0,
      300.0,
    );

    return SizedBox(
      width: extent,
      height: extent,
      // The scene repaints every frame. Without this the whole slide, its
      // heading and body text included, is repainted with it.
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = reduced ? widget.scene.restingFrame : _controller.value;
            return CustomPaint(
              painter: _ScenePainter(
                scene: widget.scene,
                t: t,
                offset: widget.offset,
                palette: palette,
              ),
              // The bin photographs are real images, so they are composed as a
              // widget layer rather than decoded and drawn by the painter.
              child: widget.scene == SpdOnboardingScene.pickup
                  ? _BinFan(t: t, offset: widget.offset)
                  : null,
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The painter
// ---------------------------------------------------------------------------

/// Everything is laid out in this square and scaled to whatever it is given.
const double _canvas = 300;

class _ScenePainter extends CustomPainter {
  const _ScenePainter({
    required this.scene,
    required this.t,
    required this.offset,
    required this.palette,
  });

  final SpdOnboardingScene scene;

  /// The loop position, 0 to 1.
  final double t;

  /// Pages away from the one in view.
  final double offset;

  final SpdPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _canvas, size.height / _canvas);

    _backdrop(canvas);
    switch (scene) {
      case SpdOnboardingScene.pickup:
        _pickup(canvas);
      case SpdOnboardingScene.tracking:
        _tracking(canvas);
      case SpdOnboardingScene.payment:
        _payment(canvas);
      case SpdOnboardingScene.jobs:
        _jobs(canvas);
      case SpdOnboardingScene.navigate:
        _navigate(canvas);
      case SpdOnboardingScene.earnings:
        _earnings(canvas);
      case SpdOnboardingScene.location:
        _location(canvas);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.t != t ||
      old.offset != offset ||
      old.scene != scene ||
      old.palette != palette;

  // -- shared helpers -------------------------------------------------------

  /// A sine wave over the loop, in 0 to 1, for anything that breathes.
  double _wave([double phase = 0]) =>
      (math.sin((t + phase) * 2 * math.pi) + 1) / 2;

  /// The same, signed, for anything that drifts either side of a centre.
  double _swing([double phase = 0]) => math.sin((t + phase) * 2 * math.pi);

  /// A value that runs 0 to 1 once per loop within [from]..[to] and holds at
  /// the ends, for a gesture that happens and then rests.
  double _phase(double from, double to, {Curve curve = Curves.easeOutCubic}) {
    if (t <= from) return 0;
    if (t >= to) return 1;
    return curve.transform((t - from) / (to - from));
  }

  /// How far this layer slides, given how deep it is meant to sit.
  ///
  /// Nearer layers travel further, which is the whole trick: identical travel
  /// on every layer is a flat card sliding, not depth.
  double _parallax(double depth) => offset * depth * 42;

  Paint _fill(Color colour) => Paint()
    ..color = colour
    ..isAntiAlias = true;

  Paint _stroke(
    Color colour,
    double width, {
    StrokeCap cap = StrokeCap.round,
  }) => Paint()
    ..color = colour
    ..strokeWidth = width
    ..strokeCap = cap
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  RRect _card(Rect rect, double radius) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius));

  /// A stand-in for a line of text.
  ///
  /// Deliberately not real text. Text in an illustration does not follow the
  /// text scale, cannot be translated, and goes wrong at both ends of the size
  /// range. The slide's actual words live beneath the frame as real widgets.
  void _textLine(
    Canvas canvas,
    double x,
    double y,
    double width, {
    double height = 5,
    double alpha = 0.55,
    Color? colour,
  }) {
    canvas.drawRRect(
      _card(Rect.fromLTWH(x, y, width, height), height / 2),
      _fill((colour ?? palette.textSecondary).withValues(alpha: alpha)),
    );
  }

  /// The soft wash every scene sits on, so no frame is a shape on a void.
  void _backdrop(Canvas canvas) {
    final glow = _wave() * 0.04;
    for (final spec in [
      (Offset(96 + _parallax(0.1), 86), 118.0, palette.primary, 0.17 + glow),
      (Offset(214 - _parallax(0.14), 206), 96.0, palette.accent, 0.11 + glow),
    ]) {
      final (centre, radius, colour, alpha) = spec;
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(centre, radius, [
            colour.withValues(alpha: alpha),
            colour.withValues(alpha: 0),
          ]),
      );
    }

    // Two arcs, cropped by the frame, which give the square a horizon.
    final arc = _stroke(palette.border.withValues(alpha: 0.7), 1.4);
    for (final radius in [132.0, 108.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(150, 150), radius: radius),
        -math.pi * 0.86,
        math.pi * 0.72,
        false,
        arc,
      );
    }
  }

  /// A rounded panel used as the body of several scenes.
  void _panel(Canvas canvas, Rect rect, {double radius = 20, double lift = 1}) {
    final shape = _card(rect, radius);
    canvas.drawRRect(
      shape.shift(Offset(0, 6 * lift)),
      _fill(palette.scrim.withValues(alpha: 0.22 * lift))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
    canvas.drawRRect(shape, _fill(palette.surface));
    canvas.drawRRect(shape, _stroke(palette.border, 1.2));
  }

  // -- scene: pickup --------------------------------------------------------

  /// Behind the bin photographs: a kerb, a truck arriving, and a booked tick.
  ///
  /// The photographs themselves are the widget layer on top, so this draws only
  /// what sits behind and around them.
  void _pickup(Canvas canvas) {
    final kerbY = 236.0;
    canvas.drawLine(
      Offset(16, kerbY),
      Offset(284, kerbY),
      _stroke(palette.border, 2.4),
    );
    // A dashed centre line, drifting, so the road reads as a road.
    final dash = _stroke(palette.borderStrong.withValues(alpha: 0.8), 2);
    for (var x = -18 + (t * 36); x < 300; x += 36) {
      canvas.drawLine(Offset(x, kerbY + 12), Offset(x + 16, kerbY + 12), dash);
    }

    // The truck comes in from the left, settles, and waits.
    final arrive = _phase(0.05, 0.45);
    final truckX = -70 + arrive * 108 + _parallax(0.5);
    _truck(canvas, Offset(truckX, kerbY - 30), bob: _swing(0.1) * 1.4);

    // A tick that pops once the truck is in place.
    final pop = _phase(0.5, 0.64, curve: Curves.easeOutBack);
    if (pop > 0) {
      final centre = Offset(236 - _parallax(0.3), 86);
      final radius = 20 * pop;
      canvas.drawCircle(centre, radius, _fill(palette.primary));
      final tick = Path()
        ..moveTo(centre.dx - 8, centre.dy)
        ..lineTo(centre.dx - 2.5, centre.dy + 6)
        ..lineTo(centre.dx + 8.5, centre.dy - 5.5);
      canvas.save();
      canvas.clipRect(Rect.fromCircle(center: centre, radius: radius));
      canvas.drawPath(tick, _stroke(palette.primaryText, 3.4));
      canvas.restore();
    }
  }

  /// A tricycle-and-bed silhouette, which is what actually collects here.
  void _truck(Canvas canvas, Offset at, {double bob = 0}) {
    canvas.save();
    canvas.translate(at.dx, at.dy + bob);

    final body = Path()
      ..moveTo(0, 0)
      ..lineTo(0, -34)
      ..lineTo(46, -34)
      ..lineTo(46, -20)
      ..lineTo(62, -20)
      ..lineTo(72, -4)
      ..lineTo(72, 0)
      ..close();
    canvas.drawPath(body, _fill(palette.primary));
    // The cab window, so the shape reads as a vehicle rather than a block.
    canvas.drawRRect(
      _card(const Rect.fromLTWH(50, -17, 14, 11), 3),
      _fill(palette.primaryText.withValues(alpha: 0.5)),
    );
    // The load, hinting at what it is for.
    canvas.drawRRect(
      _card(const Rect.fromLTWH(7, -46, 30, 14), 3),
      _fill(palette.accent),
    );

    for (final wheel in [const Offset(16, 2), const Offset(60, 2)]) {
      canvas.drawCircle(wheel, 8, _fill(palette.textPrimary));
      canvas.drawCircle(wheel, 3.2, _fill(palette.surface));
    }
    canvas.restore();
  }

  // -- scene: tracking ------------------------------------------------------

  /// A live map: the basemap's own palette, a route drawing itself, a rider
  /// travelling it and a pickup pin waiting at the end.
  void _tracking(Canvas canvas) {
    final frame = Rect.fromLTWH(26 + _parallax(0.18), 40, 248, 196);
    final shape = _card(frame, 22);

    canvas.drawRRect(
      shape.shift(const Offset(0, 8)),
      _fill(palette.scrim.withValues(alpha: 0.26))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );
    canvas.save();
    canvas.clipRRect(shape);
    // The map roles, not the interface greys. A map that is tinted from card
    // surfaces comes out as one flat sheet that says nothing about the city.
    canvas.drawRect(frame, _fill(palette.mapLand));

    // Water, bottom left, the way the lagoon sits against Accra.
    final water = Path()
      ..moveTo(frame.left, frame.bottom - 54)
      ..quadraticBezierTo(
        frame.left + 70,
        frame.bottom - 76,
        frame.left + 128,
        frame.bottom,
      )
      ..lineTo(frame.left, frame.bottom)
      ..close();
    canvas.drawPath(water, _fill(palette.mapWater));

    // A greenspace, so there is something that is not road or ground.
    canvas.drawRRect(
      _card(Rect.fromLTWH(frame.left + 150, frame.top + 22, 74, 48), 10),
      _fill(palette.mapGreenspace),
    );

    // Streets.
    final road = _stroke(palette.mapRoad, 7, cap: StrokeCap.square);
    for (final y in [78.0, 148.0]) {
      canvas.drawLine(
        Offset(frame.left, frame.top + y),
        Offset(frame.right, frame.top + y),
        road,
      );
    }
    for (final x in [66.0, 170.0]) {
      canvas.drawLine(
        Offset(frame.left + x, frame.top),
        Offset(frame.left + x, frame.bottom),
        road,
      );
    }
    canvas.drawLine(
      Offset(frame.left + 18, frame.top),
      Offset(frame.right, frame.bottom - 24),
      _stroke(palette.mapMotorway, 9, cap: StrokeCap.square),
    );

    // The route, which draws itself and then holds.
    final route = Path()
      ..moveTo(frame.left + 42, frame.bottom - 34)
      ..cubicTo(
        frame.left + 70,
        frame.bottom - 96,
        frame.left + 130,
        frame.top + 112,
        frame.left + 168,
        frame.top + 78,
      )
      ..cubicTo(
        frame.left + 196,
        frame.top + 52,
        frame.left + 200,
        frame.top + 46,
        frame.left + 212,
        frame.top + 44,
      );

    final metric = route.computeMetrics().first;
    final drawn = _phase(0.04, 0.52);
    final trail = metric.extractPath(0, metric.length * drawn);
    canvas.drawPath(
      trail,
      _stroke(palette.routeCasing.withValues(alpha: 0.6), 10),
    );
    canvas.drawPath(trail, _stroke(palette.routeLine, 5.5));

    // The rider, at the head of the line while it draws, then running on.
    final travel = drawn < 1 ? drawn : 1.0;
    final tangent = metric.getTangentForOffset(metric.length * travel);
    if (tangent != null) {
      final pulse = _phase(0.5, 1, curve: Curves.easeOut);
      canvas.drawCircle(
        tangent.position,
        10 + pulse * 20,
        _fill(palette.primary.withValues(alpha: 0.3 * (1 - pulse))),
      );
      canvas.drawCircle(tangent.position, 9, _fill(palette.primary));
      canvas.drawCircle(tangent.position, 9, _stroke(palette.routeCasing, 2));
    }

    // The destination pin, dropped in and then held.
    _pin(
      canvas,
      Offset(frame.left + 212, frame.top + 44),
      palette.accent,
      drop: _phase(0, 0.14, curve: Curves.easeOutBack),
    );
    canvas.restore();
    canvas.drawRRect(shape, _stroke(palette.border, 1.2));

    // An arrival chip over the map, because an ETA is the thing being promised.
    final chip = Rect.fromLTWH(frame.left + 14, frame.bottom - 44, 104, 30);
    canvas.drawRRect(_card(chip, 15), _fill(palette.surfaceRaised));
    canvas.drawRRect(_card(chip, 15), _stroke(palette.border, 1));
    canvas.drawCircle(
      Offset(chip.left + 17, chip.center.dy),
      6,
      _fill(palette.primary),
    );
    _textLine(canvas, chip.left + 30, chip.center.dy - 6, 56, alpha: 0.75);
    _textLine(
      canvas,
      chip.left + 30,
      chip.center.dy + 2,
      // Counts down over the loop, which is the one number worth animating.
      34 - 12 * _phase(0.1, 0.9, curve: Curves.linear),
      height: 4,
      alpha: 0.4,
    );
  }

  void _pin(Canvas canvas, Offset at, Color colour, {double drop = 1}) {
    if (drop <= 0) return;
    canvas.save();
    canvas.translate(at.dx, at.dy - (1 - drop) * 42);
    canvas.scale(drop.clamp(0.0, 1.2));
    final body = Path()
      ..moveTo(0, 0)
      ..cubicTo(-13, -16, -11, -32, 0, -32)
      ..cubicTo(11, -32, 13, -16, 0, 0)
      ..close();
    canvas.drawPath(body, _fill(colour));
    canvas.drawCircle(const Offset(0, -21), 5, _fill(palette.textInverse));
    canvas.restore();
  }

  // -- scene: payment -------------------------------------------------------

  /// A handset with a payment sheet, the three networks, and a coin that lands.
  void _payment(Canvas canvas) {
    final phone = Rect.fromLTWH(84 + _parallax(0.2), 34, 132, 212);
    _panel(canvas, phone, radius: 24);

    // The sheet inside it.
    final sheet = Rect.fromLTWH(
      phone.left + 12,
      phone.top + 56,
      phone.width - 24,
      phone.height - 76,
    );
    canvas.drawRRect(_card(sheet, 16), _fill(palette.surfaceSunken));

    // The amount, as a heavier bar, since it is the thing being confirmed.
    _textLine(
      canvas,
      sheet.left + 14,
      sheet.top + 18,
      62,
      height: 10,
      alpha: 0.9,
      colour: palette.textPrimary,
    );
    _textLine(canvas, sheet.left + 14, sheet.top + 36, 40, height: 4);

    // The three networks. A selection sweeps across them, because the point of
    // the screen is that the customer pays the way they already do.
    final selected = (t * 3).floor() % 3;
    final networks = [palette.warning, palette.danger, palette.info];
    for (var i = 0; i < 3; i++) {
      final row = Rect.fromLTWH(
        sheet.left + 12,
        sheet.top + 54 + i * 30,
        sheet.width - 24,
        24,
      );
      final isOn = i == selected;
      canvas.drawRRect(
        _card(row, 12),
        _fill(isOn ? palette.primaryMuted : palette.surface),
      );
      if (isOn) {
        canvas.drawRRect(_card(row, 12), _stroke(palette.primary, 1.4));
      }
      canvas.drawCircle(
        Offset(row.left + 15, row.center.dy),
        7,
        _fill(networks[i]),
      );
      _textLine(canvas, row.left + 29, row.center.dy - 2.5, 40, alpha: 0.6);
      if (isOn) {
        canvas.drawCircle(
          Offset(row.right - 14, row.center.dy),
          5,
          _fill(palette.primary),
        );
      }
    }

    // A coin arcs out of the handset and lands on a tick, once per loop.
    final send = _phase(0.58, 0.9, curve: Curves.easeInOut);
    if (send > 0 && send < 1) {
      final from = Offset(phone.right - 20, phone.bottom - 40);
      final to = const Offset(258, 96);
      final position = Offset(
        from.dx + (to.dx - from.dx) * send,
        from.dy + (to.dy - from.dy) * send - math.sin(send * math.pi) * 54,
      );
      canvas.drawCircle(position, 11, _fill(palette.accent));
      canvas.drawCircle(
        position,
        11,
        _stroke(palette.accentText.withValues(alpha: 0.45), 2),
      );
      _textLine(
        canvas,
        position.dx - 5,
        position.dy - 1.5,
        10,
        height: 3,
        alpha: 0.7,
        colour: palette.accentText,
      );
    }

    // Cash, kept in the picture, because it is still how many people pay.
    final notes = Rect.fromLTWH(18 - _parallax(0.34), 170, 62, 40);
    canvas.save();
    canvas.translate(notes.center.dx, notes.center.dy);
    canvas.rotate(-0.22 + _swing(0.3) * 0.03);
    canvas.translate(-notes.center.dx, -notes.center.dy);
    for (var i = 2; i >= 0; i--) {
      final leaf = notes.shift(Offset(i * -3, i * -4));
      canvas.drawRRect(_card(leaf, 6), _fill(palette.surfaceRaised));
      canvas.drawRRect(_card(leaf, 6), _stroke(palette.border, 1));
    }
    canvas.drawCircle(
      notes.center,
      8,
      _fill(palette.accent.withValues(alpha: 0.5)),
    );
    canvas.restore();
  }

  // -- scene: jobs ----------------------------------------------------------

  /// Offers arriving: a card rises into a stack while a ping expands behind it.
  void _jobs(Canvas canvas) {
    // The ping, behind everything, so an offer feels like it was announced.
    final ping = _phase(0.0, 0.46, curve: Curves.easeOut);
    if (ping > 0 && ping < 1) {
      for (final delay in [0.0, 0.18]) {
        final wave = (ping - delay).clamp(0.0, 1.0);
        if (wave <= 0) continue;
        canvas.drawCircle(
          const Offset(150, 150),
          34 + wave * 112,
          _stroke(palette.primary.withValues(alpha: 0.42 * (1 - wave)), 2.6),
        );
      }
    }

    // Two settled cards behind, and one arriving.
    for (var i = 2; i >= 0; i--) {
      final arriving = i == 0;
      final rise = arriving
          ? _phase(0.1, 0.5, curve: Curves.easeOutCubic)
          : 1.0;
      if (rise <= 0) continue;

      final card = Rect.fromLTWH(
        44 + i * 9 + _parallax(arriving ? 0.5 : 0.22),
        96 + i * 26 - (1 - rise) * 56,
        212 - i * 18,
        64,
      );
      // The arriving card fades as it rises, so it does not simply appear at
      // full strength halfway up. A layer is the only way to fade a group of
      // draws together; the settled cards behind it do not need one.
      if (arriving) {
        canvas.saveLayer(
          null,
          Paint()..color = Color.fromARGB((255 * rise).round(), 0, 0, 0),
        );
      } else {
        canvas.save();
      }
      _panel(canvas, card, radius: 16, lift: arriving ? 1 : 0.4);

      // An accent stripe, the same cue the real job card uses.
      canvas.drawRRect(
        _card(
          Rect.fromLTWH(card.left + 1, card.top + 12, 4, card.height - 24),
          2,
        ),
        _fill(arriving ? palette.primary : palette.borderStrong),
      );
      _textLine(
        canvas,
        card.left + 16,
        card.top + 16,
        84,
        height: 7,
        alpha: 0.9,
        colour: palette.textPrimary,
      );
      _textLine(canvas, card.left + 16, card.top + 31, 56);
      // The fee, right aligned, which is what a rider reads first.
      _textLine(
        canvas,
        card.right - 56,
        card.top + 16,
        40,
        height: 8,
        alpha: 1,
        colour: palette.primary,
      );
      _textLine(canvas, card.right - 40, card.top + 32, 24, height: 4);

      if (arriving) {
        // The accept control, so the card is plainly actionable.
        final button = Rect.fromLTWH(card.left + 16, card.top + 42, 72, 14);
        canvas.drawRRect(_card(button, 7), _fill(palette.primary));
      }
      canvas.restore();
    }
  }

  // -- scene: navigate ------------------------------------------------------

  /// Turn by turn: a banner, and chevrons marching up the route.
  void _navigate(Canvas canvas) {
    final banner = Rect.fromLTWH(32 + _parallax(0.16), 30, 236, 54);
    _panel(canvas, banner, radius: 16);

    // The manoeuvre arrow, which is the one thing a rider glances at.
    canvas.save();
    canvas.translate(banner.left + 32, banner.center.dy);
    final arrow = Path()
      ..moveTo(0, 12)
      ..lineTo(0, -2)
      ..quadraticBezierTo(0, -12, 10, -12)
      ..lineTo(16, -12);
    canvas.drawPath(arrow, _stroke(palette.primary, 4));
    canvas.drawPath(
      Path()
        ..moveTo(12, -18)
        ..lineTo(20, -12)
        ..lineTo(12, -6)
        ..close(),
      _fill(palette.primary),
    );
    canvas.restore();
    _textLine(
      canvas,
      banner.left + 62,
      banner.top + 16,
      64,
      height: 9,
      alpha: 1,
      colour: palette.textPrimary,
    );
    _textLine(canvas, banner.left + 62, banner.top + 32, 110);

    // The road, and the route on it.
    final route = Path()
      ..moveTo(150, 290)
      ..cubicTo(150, 236, 96, 214, 96, 168)
      ..cubicTo(96, 128, 196, 136, 196, 104);

    canvas.drawPath(route, _stroke(palette.mapRoad, 30, cap: StrokeCap.round));
    canvas.drawPath(route, _stroke(palette.routeLine, 7));

    // Chevrons, marching, which is how direction is shown without words.
    final metric = route.computeMetrics().first;
    const count = 5;
    for (var i = 0; i < count; i++) {
      final along = ((i / count) + t) % 1;
      final tangent = metric.getTangentForOffset(metric.length * along);
      if (tangent == null) continue;
      // Fades in and out at the ends so a chevron never pops into being.
      final fade = math.sin(along * math.pi).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(tangent.position.dx, tangent.position.dy);
      canvas.rotate(math.atan2(tangent.vector.dy, tangent.vector.dx));
      canvas.drawPath(
        Path()
          ..moveTo(-5, -6)
          ..lineTo(4, 0)
          ..lineTo(-5, 6),
        _stroke(palette.routeCasing.withValues(alpha: 0.85 * fade), 3),
      );
      canvas.restore();
    }

    // Where it ends.
    _pin(
      canvas,
      const Offset(196, 104),
      palette.accent,
      drop: _phase(0.02, 0.2, curve: Curves.easeOutBack),
    );
  }

  // -- scene: earnings ------------------------------------------------------

  /// What the day came to: bars growing, a total, and a trend over them.
  void _earnings(Canvas canvas) {
    final panel = Rect.fromLTWH(34 + _parallax(0.18), 54, 232, 172);
    _panel(canvas, panel, radius: 20);

    // The total, as the heaviest thing in the frame.
    _textLine(canvas, panel.left + 18, panel.top + 20, 46, height: 5);
    _textLine(
      canvas,
      panel.left + 18,
      panel.top + 32,
      92,
      height: 14,
      alpha: 1,
      colour: palette.textPrimary,
    );

    final base = panel.bottom - 26;
    const heights = [26.0, 44.0, 34.0, 58.0, 48.0, 72.0];
    final width = 18.0;
    final gap =
        (panel.width - 36 - heights.length * width) / (heights.length - 1);

    for (var i = 0; i < heights.length; i++) {
      // Staggered, so the row builds rather than appearing all at once.
      final grow = _phase(0.06 + i * 0.055, 0.42 + i * 0.055);
      final height = heights[i] * grow;
      if (height <= 0.5) continue;
      final x = panel.left + 18 + i * (width + gap);
      final isLast = i == heights.length - 1;
      canvas.drawRRect(
        _card(Rect.fromLTWH(x, base - height, width, height), 5),
        _fill(isLast ? palette.primary : palette.primaryMuted),
      );
    }
    canvas.drawLine(
      Offset(panel.left + 14, base + 6),
      Offset(panel.right - 14, base + 6),
      _stroke(palette.divider, 1.4),
    );

    // A payout badge, arriving after the bars have settled.
    final paid = _phase(0.56, 0.74, curve: Curves.easeOutBack);
    if (paid > 0) {
      final centre = Offset(248 - _parallax(0.3), 62);
      canvas.drawCircle(centre, 21 * paid, _fill(palette.accent));
      canvas.save();
      canvas.clipRect(Rect.fromCircle(center: centre, radius: 21 * paid));
      _textLine(
        canvas,
        centre.dx - 9,
        centre.dy - 2,
        18,
        height: 4,
        alpha: 0.85,
        colour: palette.accentText,
      );
      canvas.restore();
    }
  }

  // -- scene: location ------------------------------------------------------

  /// Why the app wants a location: a pin, and the ground it is finding.
  void _location(Canvas canvas) {
    const centre = Offset(150, 156);

    // A faint street grid, so the pin is somewhere rather than nowhere.
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: centre, radius: 112)),
    );
    final grid = _stroke(palette.border.withValues(alpha: 0.75), 1.6);
    for (var i = -3; i <= 3; i++) {
      canvas.drawLine(
        Offset(centre.dx + i * 34, centre.dy - 112),
        Offset(centre.dx + i * 34, centre.dy + 112),
        grid,
      );
      canvas.drawLine(
        Offset(centre.dx - 112, centre.dy + i * 34),
        Offset(centre.dx + 112, centre.dy + i * 34),
        grid,
      );
    }
    canvas.restore();

    // Rings going out, two of them, offset so there is always one travelling.
    for (final phase in [0.0, 0.5]) {
      final wave = ((t + phase) % 1);
      canvas.drawCircle(
        centre,
        28 + wave * 84,
        _stroke(palette.primary.withValues(alpha: 0.45 * (1 - wave)), 2.4),
      );
    }

    // A sweep, which is what makes it read as looking rather than waiting.
    final sweep = t * 2 * math.pi;
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: 104),
      sweep,
      math.pi / 3,
      true,
      Paint()
        ..shader = ui.Gradient.sweep(
          centre,
          [
            palette.primary.withValues(alpha: 0),
            palette.primary.withValues(alpha: 0.2),
          ],
          [0, 1],
          TileMode.clamp,
          sweep,
          sweep + math.pi / 3,
        ),
    );

    canvas.drawCircle(centre, 30, _fill(palette.surface));
    canvas.drawCircle(centre, 30, _stroke(palette.primary, 2));
    _pin(canvas, centre.translate(0, 14), palette.primary);
  }
}

// ---------------------------------------------------------------------------
// The one real photograph
// ---------------------------------------------------------------------------

/// The operator's bin photography, fanned out, with the front one cycling.
///
/// These are real product shots rather than drawings because a customer picking
/// a bin size is matching what they can see against what is in their yard, and
/// a drawing of a bin is a worse answer to that than a photograph of one. They
/// were supplied composited onto a near white tile, so the tile is drawn here
/// too: a dark card behind a white studio background shows as a bright
/// rectangle with a bin floating in it.
class _BinFan extends StatelessWidget {
  const _BinFan({required this.t, required this.offset});

  final double t;
  final double offset;

  /// Smallest first, so the fan reads as a range of sizes.
  static const _order = ['small', 'medium', 'large'];

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    // Which one is at the front. Changes once per third of the loop, so the
    // range is shown rather than described.
    final front = (t * _order.length).floor() % _order.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxWidth / _canvas;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < _order.length; i++)
              _tile(context, p, i, front, scale),
          ],
        );
      },
    );
  }

  Widget _tile(
    BuildContext context,
    SpdPalette p,
    int index,
    int front,
    double scale,
  ) {
    final isFront = index == front;
    // Fanned around the centre, with the front one brought forward and up.
    final slot = index - (_order.length - 1) / 2;
    final side = 104.0 * (isFront ? 1 : 0.78);

    return Positioned(
      left: (150 + slot * 62 - side / 2 + offset * (isFront ? 34 : 14)) * scale,
      top: (120 - (isFront ? 14 : 0)) * scale,
      child: IgnorePointer(
        child: AnimatedScale(
          scale: isFront ? 1 : 0.94,
          duration: SpdMotion.resolve(context, SpdMotion.normal),
          curve: SpdMotion.spring,
          child: AnimatedOpacity(
            opacity: isFront ? 1 : 0.62,
            duration: SpdMotion.resolve(context, SpdMotion.normal),
            child: Container(
              width: side * scale,
              height: side * scale,
              decoration: BoxDecoration(
                // The tile the photographs were composited onto, so the card
                // is seamless with the image inside it.
                color: const Color(SpdCatalogueAssets.binTile),
                borderRadius: BorderRadius.circular(16 * scale),
                border: Border.all(
                  color: isFront ? p.primary : p.border,
                  width: isFront ? 2 : 1,
                ),
                boxShadow: isFront
                    ? [
                        BoxShadow(
                          color: p.scrim.withValues(alpha: 0.3),
                          blurRadius: 16 * scale,
                          offset: Offset(0, 6 * scale),
                        ),
                      ]
                    : null,
              ),
              padding: EdgeInsets.all(6 * scale),
              child: Image.asset(
                SpdCatalogueAssets.bin(_order[index])!,
                fit: BoxFit.contain,
                // A missing photograph must not take the walkthrough down with
                // it, so the frame degrades to its tile.
                errorBuilder: (context, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
