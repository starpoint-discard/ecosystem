import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../../pickups/presentation/job_offer_host.dart';
import '../data/onboarding_store.dart';

/// First run for a rider: what the work is, then the two permissions it needs.
///
/// The rider app had no walkthrough at all. It went from the splash straight to
/// a sign in form, which is a worse opening here than in the customer app: a
/// rider is being asked to sign up to work, and nothing had told them what the
/// work pays, how jobs reach them or what the app would need from their phone.
///
/// Two permission steps rather than one, and both are asked for in our own
/// words before the system asks. The reason is the same in both cases and it is
/// not politeness: a prompt that arrives with no context is the one people deny,
/// denial on Android is sticky, and either denial breaks a part of the job.
///
///  * Location. Without it the jobs feed cannot sort by distance, so a rider in
///    Dansoman is offered work in Tema.
///  * Notifications. Without them an offer arrives silently and a rider learns
///    about a job by taking the phone out and looking, which is how the work
///    gets taken by somebody else first.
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
  /// afterwards cannot advance a page or finish it a second time.
  bool _done = false;

  /// Which permission request is the current one.
  ///
  /// A request outlives the step that started it. Without this, declining the
  /// location step while its call was still in flight carried the spinner onto
  /// the notifications step, where the primary control shows a spinner instead
  /// of its label and refuses presses: the rider arrived at a step whose only
  /// button was already dead. Moving on invalidates the request, so a late
  /// answer is dropped rather than applied to a step it was not about.
  int _requestId = 0;

  /// How long to wait on a check that should be instant.
  ///
  /// `isLocationServiceEnabled` and `checkPermission` only read state, so a
  /// second is already generous and a wedged location service is a real thing
  /// on these handsets. Without a bound they hang forever, which left the
  /// walkthrough showing a spinner with no way past it.
  ///
  /// Deliberately not applied to `requestPermission`: that one is waiting for a
  /// person to read a dialog and answer it, and cutting that short would
  /// discard their answer.
  static const _checkTimeout = Duration(seconds: 5);

  static const _steps = <_Step>[
    _Step(
      scene: SpdOnboardingScene.jobs,
      title: 'Work comes\nto you',
      body:
          'Go online and nearby pickups are offered to you as they come in, '
          'with the address, the distance and the fee before you accept.',
    ),
    _Step(
      scene: SpdOnboardingScene.navigate,
      title: 'Turn by turn\nto the door',
      body:
          'Accept a job and the route is already there, read out as you ride, '
          'with the customer reachable in a tap if the address is unclear.',
    ),
    _Step(
      scene: SpdOnboardingScene.earnings,
      title: 'See what the\nday came to',
      body:
          'Every completed pickup lands in your earnings the moment it is '
          'done, with payouts to the mobile money wallet you choose.',
    ),
    _Step(
      scene: SpdOnboardingScene.location,
      title: 'Jobs near you,\nnot near Accra',
      body:
          'Your position is what sorts the feed, so the work you are offered is '
          'work you can actually reach.',
      reassurance: [
        'Shared with the customer only during a pickup',
        'Only while you are online and working',
        'Going offline stops it immediately',
      ],
      action: _StepAction.location,
    ),
    _Step(
      scene: SpdOnboardingScene.jobs,
      title: 'Hear a job\narrive',
      body:
          'An offer rings and shows over whatever is on screen, so you are not '
          'checking the app to find out whether there is work.',
      reassurance: [
        'Only for job offers, nothing else',
        'Silent while you are offline',
      ],
      action: _StepAction.notifications,
    ),
  ];

  int get _count => _steps.length;
  _Step get _current => _steps[_page.round().clamp(0, _count - 1)];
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

  /// Asks for whatever this step is about, then moves on regardless.
  ///
  /// A refusal is an answer, not a reason to hold someone on a walkthrough.
  /// Both of these degrade rather than break: the feed still lists jobs without
  /// a position, and offers still appear in the app without a notification.
  Future<void> _grant(_StepAction action) async {
    if (_requesting) return;
    final id = ++_requestId;
    setState(() => _requesting = true);
    try {
      switch (action) {
        case _StepAction.location:
          final enabled = await Geolocator.isLocationServiceEnabled().timeout(
            _checkTimeout,
          );
          if (enabled) {
            final permission = await Geolocator.checkPermission().timeout(
              _checkTimeout,
            );
            if (permission == LocationPermission.denied) {
              // No timeout here: this is the system dialog, and the rider is
              // the one it is waiting for.
              await Geolocator.requestPermission();
            }
          }
        case _StepAction.notifications:
          // The same call the offer host makes, so a rider who agrees here is
          // not asked again the first time they go online.
          await ref.read(jobAlertsProvider).start();
        case _StepAction.none:
          break;
      }
    } on TimeoutException {
      // A platform that will not answer must not strand anyone here.
    } catch (_) {
      // Nor must one that answers with an error. Both of these degrade rather
      // than break: the feed still lists jobs without a position, and offers
      // still appear in the app without a notification.
    } finally {
      // Abandoned if the rider has moved on since. A decline, another request
      // or the end of the walkthrough all make this answer about a step that
      // is no longer on screen.
      if (id == _requestId && !_done) {
        if (mounted) setState(() => _requesting = false);
        if (_isLast) {
          await _finish();
        } else {
          _next();
        }
      }
    }
  }

  void _goTo(int index) {
    if (index < 0 || index >= _count) return;
    HapticFeedback.selectionClick();
    // Leaving a step abandons whatever it was waiting on, so the next step
    // starts with its own controls live rather than inheriting a spinner.
    _requestId++;
    if (_requesting) setState(() => _requesting = false);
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
                  onBack: _page.round() > 0 ? _back : null,
                  onSkip: _isLast ? null : _finish,
                ),
                _ProgressRail(count: _count, page: _page, onTap: _goTo),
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
                  step: _current,
                  isLast: _isLast,
                  isBusy: _requesting,
                  onContinue: _next,
                  onGrant: () => _grant(_current.action),
                  onDecline: _isLast ? _finish : _next,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What a step asks the phone for, if anything.
enum _StepAction {
  none,
  location,
  notifications;

  /// The wording on the accept control. Specific to what is being granted,
  /// because "Allow" on its own does not say what is being allowed.
  String get label => switch (this) {
    _StepAction.none => 'Continue',
    _StepAction.location => 'Use my location',
    _StepAction.notifications => 'Turn on job alerts',
  };
}

class _Step {
  const _Step({
    required this.scene,
    required this.title,
    required this.body,
    this.reassurance = const [],
    this.action = _StepAction.none,
  });

  final SpdOnboardingScene scene;
  final String title;
  final String body;

  /// Shown under the body, for a step that is asking for something.
  final List<String> reassurance;
  final _StepAction action;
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
/// A short phone, a large text scale and a landscape orientation all produce
/// the same overflow, and a walkthrough that cuts off its own explanation is
/// worse than one that scrolls.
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

/// The bottom of the screen: one button, plus a way past on a step that asks
/// for something.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.step,
    required this.isLast,
    required this.isBusy,
    required this.onContinue,
    required this.onGrant,
    required this.onDecline,
  });

  final _Step step;
  final bool isLast;
  final bool isBusy;
  final VoidCallback onContinue;
  final VoidCallback onGrant;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final asks = step.action != _StepAction.none;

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
      // grows, the decline is laid out, painted and visible but outside the
      // clip and therefore not hittable. Someone who reaches a permission step
      // and goes straight for the decline loses that first press. The page
      // transition already carries the motion here, so the row simply arrives.
      child: Column(
        children: [
          SpdPrimaryButton(
            label: asks ? step.action.label : 'Continue',
            isLoading: isBusy,
            onPressed: asks ? onGrant : onContinue,
          ),
          if (asks) ...[
            const SizedBox(height: SpdSpacing.s8),
            TextButton(
              // Enabled even while a request is in flight. Disabling it was
              // the second half of the strand: with the platform not answering
              // and the only other control greyed out, the walkthrough had no
              // exit at all.
              onPressed: onDecline,
              child: Text(
                // On the last step this ends the walkthrough; before it, it
                // moves on. The wording says which.
                isLast ? 'Not now' : 'Skip this',
                style: SpdText.labelLarge.copyWith(color: p.textSecondary),
              ),
            ),
          ],
        ],
      ),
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
