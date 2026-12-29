import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/onboarding_store.dart';

/// First run: what the service is, then why it wants your location.
///
/// There was no onboarding at all before this: the app went straight from the
/// splash to a sign in form, which asks someone to create an account before
/// anything has explained what they would be creating it for.
///
/// The last step exists for a specific reason. An operating system permission
/// prompt gives no room to explain itself, and a prompt that arrives with no
/// context is the one people deny. Denial on Android is sticky, and a customer
/// who has denied location has to set their pickup address by dragging a pin
/// with no idea where they are. So the reason comes first, in our own words, and
/// the system prompt is only reached by someone who has already agreed to it.
///
/// The artwork is [SpdOnboardingArt]: drawn, animated and theme aware, rather
/// than the single flat symbol in a circle this used to show. See that file for
/// why it is drawn rather than bundled.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _controller = PageController();

  /// Fractional page position, so every layer can move at its own rate.
  double _page = 0;
  bool _requesting = false;

  /// Set once the walkthrough is over, so a permission call that comes back
  /// afterwards cannot finish it a second time.
  bool _done = false;

  /// How long to wait on a check that should be instant.
  ///
  /// `isLocationServiceEnabled` and `checkPermission` only read state, so a
  /// second is already generous and a wedged location service is a real thing
  /// on these handsets. Without a bound they hang forever, which left this
  /// screen showing a spinner on a button with no way past it.
  ///
  /// Deliberately not applied to `requestPermission`: that one is waiting for a
  /// person to read a dialog and answer it, and cutting that short would
  /// discard their answer.
  static const _checkTimeout = Duration(seconds: 5);

  static const _steps = <_Step>[
    _Step(
      scene: SpdOnboardingScene.pickup,
      title: 'Waste, collected\non demand',
      body:
          'Book a pickup in under a minute. Choose what you are throwing out, '
          'when it suits you, and a rider comes to you.',
    ),
    _Step(
      scene: SpdOnboardingScene.tracking,
      title: 'Watch your rider\narrive',
      body:
          'Follow the collection on a live map, with an arrival time that '
          'reflects the road rather than a guess.',
    ),
    _Step(
      scene: SpdOnboardingScene.payment,
      title: 'Pay the way you\nalready do',
      body:
          'Mobile money on MTN, Telecel and AirtelTigo, or cash when the rider '
          'arrives. Prices are set before you book, never after.',
    ),
    _Step(
      scene: SpdOnboardingScene.location,
      title: 'Where should we\ncollect from?',
      body:
          'Ghana runs on landmarks and digital addresses more than street '
          'names, so starting from where you are makes setting a pickup point '
          'far quicker.',
      reassurance: [
        'Only while you are using the app',
        'Shared with your rider only during a pickup',
        'You can set an address by hand instead',
      ],
    ),
  ];

  int get _count => _steps.length;
  bool get _isLast => _page.round() >= _count - 1;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final page = _controller.page;
      if (page != null && page != _page) setState(() => _page = page);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_done) return;
    _done = true;
    await ref.read(onboardingCompleteProvider.notifier).complete();
    // No navigation here. The router gate watches this flag and decides where
    // it lands, the same way the auth gate does, so two screens never race to
    // push the same destination.
  }

  Future<void> _requestLocation() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      // Whatever the answer, onboarding is over. A denial is a decision, not a
      // reason to hold someone on a walkthrough, and the booking screen already
      // works from a dragged pin without it.
      final enabled = await Geolocator.isLocationServiceEnabled().timeout(
        _checkTimeout,
      );
      if (enabled) {
        final permission = await Geolocator.checkPermission().timeout(
          _checkTimeout,
        );
        if (permission == LocationPermission.denied) {
          // No timeout here: this is the system dialog, and the customer is
          // the one it is waiting for.
          await Geolocator.requestPermission();
        }
      }
    } on TimeoutException {
      // A platform that will not answer must not strand anyone here.
    } catch (_) {
      // Nor must one that answers with an error. The booking screen already
      // works from a dragged pin without a position.
    } finally {
      if (mounted) setState(() => _requesting = false);
      await _finish();
    }
  }

  void _goTo(int index) {
    if (index < 0 || index >= _count) return;
    HapticFeedback.selectionClick();
    _controller.animateToPage(
      index,
      duration: SpdMotion.resolve(context, SpdMotion.deliberate),
      curve: SpdMotion.spring,
    );
  }

  void _next() => _goTo((_controller.page?.round() ?? 0) + 1);
  void _back() => _goTo((_controller.page?.round() ?? 0) - 1);

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Scaffold(
      backgroundColor: p.background,
      body: Stack(
        children: [
          // The background is part of the movement rather than a flat backdrop,
          // so a swipe shifts the whole scene and not just the card on top.
          Positioned(
            top: -150 + _page * -22,
            right: -130 + _page * 34,
            child: _Glow(colour: p.primary),
          ),
          Positioned(
            bottom: -190,
            left: -150 + _page * -28,
            child: _Glow(colour: p.accent, size: 310),
          ),
          SafeArea(
            child: Column(
              children: [
                _TopBar(
                  // Back appears once there is somewhere to go back to, which
                  // is a step this walkthrough simply did not offer before.
                  onBack: _page.round() > 0 ? _back : null,
                  onSkip: _isLast ? null : _finish,
                ),
                _ProgressRail(
                  count: _count,
                  page: _page,
                  // Tappable, so somebody who wants the third screen can reach
                  // it rather than swiping past two they have already read.
                  onTap: _goTo,
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: _count,
                    itemBuilder: (context, index) => _StepView(
                      step: _steps[index],
                      // Distance from this page, which drives every parallax
                      // on the slide, artwork included.
                      offset: index - _page,
                    ),
                  ),
                ),
                _Actions(
                  isLast: _isLast,
                  isBusy: _requesting,
                  onContinue: _next,
                  onAllow: _requestLocation,
                  onDecline: _finish,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.scene,
    required this.title,
    required this.body,
    this.reassurance = const [],
  });

  final SpdOnboardingScene scene;
  final String title;
  final String body;

  /// Shown under the body, for a step that is asking for something.
  final List<String> reassurance;
}

/// Back on the left, skip on the right, both the same height so the row does
/// not change height as one of them appears.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.onBack, required this.onSkip});

  final VoidCallback? onBack;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: SpdSpacing.s8),
          // Kept in the tree when there is nowhere to go back to, so the rail
          // beneath does not shift sideways on the first advance.
          Opacity(
            opacity: onBack == null ? 0 : 1,
            child: IconButton(
              onPressed: onBack,
              icon: const Icon(Symbols.arrow_back, size: 22),
              color: p.textSecondary,
              tooltip: 'Back',
            ),
          ),
          const Spacer(),
          if (onSkip != null)
            TextButton(
              onPressed: onSkip,
              child: Text(
                'Skip',
                style: SpdText.labelLarge.copyWith(color: p.textTertiary),
              ),
            ),
          const SizedBox(width: SpdSpacing.s8),
        ],
      ),
    );
  }
}

/// Segment per step, filling as the page turns.
///
/// Dots said how many steps there were. A rail says that and how far through
/// you are, because each segment fills continuously with the swipe rather than
/// snapping when the page lands.
class _ProgressRail extends StatelessWidget {
  const _ProgressRail({
    required this.count,
    required this.page,
    required this.onTap,
  });

  final int count;
  final double page;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s24),
      child: Row(
        children: [
          for (var i = 0; i < count; i++)
            Expanded(
              child: Semantics(
                button: true,
                label: 'Step ${i + 1} of $count',
                child: GestureDetector(
                  onTap: () => onTap(i),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    // Padding rather than margin: it gives the segment a touch
                    // target taller than the 4dp it looks, without drawing one.
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: SpdSpacing.s8,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SpdRadius.r999),
                      child: SizedBox(
                        height: 4,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: ColoredBox(color: p.surfaceRaised),
                            ),
                            // How much of this segment is behind the swipe.
                            FractionallySizedBox(
                              widthFactor: (page - i + 1).clamp(0.0, 1.0),
                              child: ColoredBox(color: p.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One step: artwork, heading, body, and whatever reassurance it owes.
class _StepView extends StatelessWidget {
  const _StepView({required this.step, required this.offset});

  final _Step step;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    // Everything on the slide fades out as it leaves, so two steps are never
    // both legible at once mid swipe.
    final presence = (1 - offset.abs()).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s24),
      child: _FlexibleBody(
        child: Column(
          children: [
            Opacity(
              opacity: presence,
              child: SpdOnboardingArt(scene: step.scene, offset: offset),
            ),
            const SizedBox(height: SpdSpacing.s32),
            // The words travel at a different rate from the artwork, which is
            // what gives the swipe depth rather than sliding one flat card.
            Transform.translate(
              offset: Offset(offset * 26, 0),
              child: Opacity(
                opacity: presence,
                child: Column(
                  children: [
                    Text(
                      step.title,
                      textAlign: TextAlign.center,
                      style: SpdText.headlineLarge.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: SpdSpacing.s12),
                    Text(
                      step.body,
                      textAlign: TextAlign.center,
                      style: SpdText.bodyMedium.copyWith(
                        color: p.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    if (step.reassurance.isNotEmpty) ...[
                      const SizedBox(height: SpdSpacing.s20),
                      _Reassurance(lines: step.reassurance),
                    ],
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

/// Centres its child when the screen is tall enough and scrolls when it is not.
///
/// The screens this replaces were laid out against a fixed 360x800 canvas, so
/// anything shorter clipped. A short phone, a large text scale and a landscape
/// orientation all produce the same overflow, and a walkthrough that cuts off
/// its own explanation is worse than one that scrolls.
class _FlexibleBody extends StatelessWidget {
  const _FlexibleBody({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [child],
          ),
        ),
      ),
    );
  }
}

class _Reassurance extends StatelessWidget {
  const _Reassurance({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Column(
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: SpdSpacing.s8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Nudged down to the text's own line box, so the tick sits
                // beside the first line rather than above it once the line
                // wraps at a large text scale.
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Symbols.check_circle,
                    size: 18,
                    fill: 1,
                    color: p.success,
                  ),
                ),
                const SizedBox(width: SpdSpacing.s8),
                Expanded(
                  child: Text(
                    line,
                    style: SpdText.labelMedium.copyWith(
                      color: p.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The bottom of the screen, which changes on the last step only.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.isLast,
    required this.isBusy,
    required this.onContinue,
    required this.onAllow,
    required this.onDecline,
  });

  final bool isLast;
  final bool isBusy;
  final VoidCallback onContinue;
  final VoidCallback onAllow;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpdSpacing.s24,
        SpdSpacing.s20,
        SpdSpacing.s24,
        SpdSpacing.s16,
      ),
      // Deliberately not wrapped in an AnimatedSize.
      //
      // Growing this area smoothly looks better for a quarter of a second and
      // costs a tap. AnimatedSize clips to its animating height, so while it
      // grows, "Not now" is laid out, painted and visible but outside the clip
      // and therefore not hittable. Someone who reaches the last step and goes
      // straight for the decline loses that first press. The page transition
      // already carries the motion here, so the row simply arrives.
      child: isLast
          ? Column(
              children: [
                SpdPrimaryButton(
                  label: 'Use my location',
                  isLoading: isBusy,
                  onPressed: onAllow,
                ),
                const SizedBox(height: SpdSpacing.s8),
                TextButton(
                  // Enabled even while the request is in flight. Disabling it
                  // was the second half of the strand: with the platform not
                  // answering and the only other control greyed out, this
                  // screen had no exit at all.
                  onPressed: onDecline,
                  child: Text(
                    'Not now',
                    style: SpdText.labelLarge.copyWith(color: p.textSecondary),
                  ),
                ),
              ],
            )
          : SpdPrimaryButton(label: 'Continue', onPressed: onContinue),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.colour, this.size = 340});

  final Color colour;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              colour.withValues(alpha: 0.18),
              colour.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}
