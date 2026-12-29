import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// Shared UI primitives, built to the geometry in the Figma file.
///
/// Both apps draw the same auth and form screens, so these live here rather than
/// being written twice and drifting. Measurements are taken from the extracted
/// screen specs: a field is 62 high with a 15 radius on `#212121`, a primary
/// button is 62 high on white, and both sit in a 284 wide column.

/// A short label that never wraps and never truncates.
///
/// Buttons, tabs, chips and stat values all hold text that is meaningless once
/// it breaks: "Complete Request" wrapping to "Complete" over "Request" inside a
/// fixed height button clips the second line, and ellipsising it to "Complete
/// Requ..." is barely better. Both were happening.
///
/// So the text stays on one line and shrinks only when it has to. At normal
/// sizes nothing changes; at a long label, a narrow screen, or a large system
/// font it gives up a little size instead of its shape. Real prose is not this
/// widget's job and should wrap as normal.
class SpdFittedLabel extends StatelessWidget {
  const SpdFittedLabel(
    this.text, {
    super.key,
    this.style,
    this.alignment = Alignment.center,
  });

  final String text;
  final TextStyle? style;

  /// Where the text sits once it is smaller than the space it was given.
  /// Centre suits a button; a row of label and value wants [Alignment.centerLeft]
  /// or it drifts away from the edge it is supposed to line up with.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(text, style: style, maxLines: 1, softWrap: false),
    );
  }
}

/// Labelled text field matching the "Text box and place holder" component.
class SpdTextField extends StatelessWidget {
  const SpdTextField({
    super.key,
    required this.label,
    this.hint,
    this.controller,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.enabled = true,
    this.autofillHints,
    this.inputFormatters,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.prefix,
    this.suffix,
  });

  final String label;
  final String? hint;
  final TextEditingController? controller;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;

  /// Used by the digital address field, which is always written in capitals.
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final bool enabled;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final Widget? prefix;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null && errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: SpdText.headlineSmall.copyWith(fontSize: 16)),
        const SizedBox(height: SpdSpacing.s8),
        TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          obscureText: obscureText,
          enabled: enabled,
          autofillHints: autofillHints,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: SpdText.bodyLarge.copyWith(color: context.spd.textPrimary),
          cursorColor: context.spd.textPrimary,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: prefix,
            suffixIcon: suffix,
            // The design uses a filled 62 high field with no visible border, so
            // the error state has to be carried by colour rather than an outline.
            filled: true,
            fillColor: context.spd.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
              vertical: SpdSpacing.s16,
            ),
            enabledBorder: _border(
              hasError ? context.spd.danger : Colors.transparent,
            ),
            focusedBorder: _border(
              hasError ? context.spd.danger : context.spd.textPrimary,
              1.5,
            ),
            disabledBorder: _border(Colors.transparent),
            errorBorder: _border(context.spd.danger),
            focusedErrorBorder: _border(context.spd.danger, 1.5),
          ),
        ),
        // Reserving the error row would push the 284 wide column off the design,
        // so it only takes space when there is something to say.
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(
              top: SpdSpacing.s4,
              left: SpdSpacing.s4,
            ),
            child: Text(
              errorText!,
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
            ),
          ),
      ],
    );
  }

  static OutlineInputBorder _border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        borderSide: BorderSide(color: color, width: width),
      );
}

/// Primary action button: white on dark, 62 high, radius 15.
class SpdPrimaryButton extends StatelessWidget {
  const SpdPrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.isLoading = false,
    this.height = 62,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;
    final p = context.spd;

    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          // The primary action carries the brand colour. This used to be a
          // near-white fill taken from the Figma trace, which overrode the
          // theme's own button style and left the most important control on
          // every screen looking like a neutral chip.
          backgroundColor: p.primary,
          foregroundColor: p.primaryText,
          // Disabled is a flat muted fill rather than a faded version of the
          // enabled one, so it never reads as "brand colour, slightly broken".
          disabledBackgroundColor: p.surfaceRaised,
          disabledForegroundColor: p.textTertiary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SpdRadius.r16),
          ),
        ),
        child: AnimatedSwitcher(
          duration: SpdMotion.resolve(context, SpdMotion.fast),
          child: isLoading
              ? SizedBox(
                  key: const ValueKey('loading'),
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: p.primaryText,
                  ),
                )
              : SpdFittedLabel(
                  label,
                  key: const ValueKey('label'),
                  // 16px, matching the theme's own button style. This was 20px,
                  // which is unusually large for a button and was the single
                  // biggest cause of labels wrapping across both apps.
                  style: SpdText.titleMedium.copyWith(
                    color: enabled ? p.primaryText : p.textTertiary,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The "Or continue with" divider, drawn as two rules around a caption.
class SpdOrDivider extends StatelessWidget {
  const SpdOrDivider({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    Widget rule() => Expanded(
      child: Container(
        height: 1,
        color: context.spd.textPrimary.withValues(alpha: 0.5),
      ),
    );

    return Row(
      children: [
        rule(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s12),
          child: Text(label, style: SpdText.bodyLarge.copyWith(fontSize: 16)),
        ),
        rule(),
      ],
    );
  }
}

/// Social sign in button, 190x42 with the provider mark beside its name.
class SpdSocialButton extends StatelessWidget {
  const SpdSocialButton({
    super.key,
    required this.label,
    required this.iconAsset,
    this.onPressed,
  });

  final String label;
  final String iconAsset;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      height: 42,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: context.spd.background,
          side: BorderSide(
            color: context.spd.textPrimary.withValues(alpha: 0.25),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SpdRadius.r12),
          ),
          padding: EdgeInsets.zero,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(iconAsset, width: 26, height: 26),
            const SizedBox(width: SpdSpacing.s12),
            // The button is a hard 190 wide, so an unflexed label overflows the
            // row outright rather than wrapping. Flexible plus scale down keeps
            // any provider name inside it.
            Flexible(
              child: SpdFittedLabel(
                label,
                style: SpdText.headlineSmall.copyWith(fontSize: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The frame every pre-auth screen sits in: a drawn hero, and the form rising
/// over the point where it fades into the page.
///
/// The hero was a photograph with a heavy gradient scrim over it. Both are
/// gone. The photograph was light and busy, so the scrim had to be strong
/// enough to bury it, at which point the app was decoding a full screen image
/// on every cold start in order to show a dark rectangle. What replaced it is
/// drawn: a gradient onto the page background, two soft brand glows, and a
/// sparse field of thin arcs. Nothing to decode, nothing to scrim, and it is
/// quiet enough that the form on top of it still leads.
///
/// It is proportional rather than positioned. An earlier version was traced
/// from a 360x800 Figma frame and carried its numbers literally, down to
/// `top: -38, left: -39, height: 890` and a 99dp corner on one side only, which
/// renders correctly on exactly one screen size. The hero is now a fraction of
/// the screen with a floor and a ceiling, so it is neither a stripe on a short
/// phone nor half a tablet, and the content is width capped and centred,
/// because a login form stretched across a tablet is a form nobody can read.
class SpdAuthScaffold extends StatelessWidget {
  const SpdAuthScaffold({
    super.key,
    required this.child,
    this.showBackButton = false,
    this.onBack,
    this.heroFraction = 0.32,
    this.contentOffsetFactor = 0.46,
  });

  final Widget child;
  final bool showBackButton;
  final VoidCallback? onBack;

  /// Share of the screen height given to the photograph, before clamping.
  final double heroFraction;

  /// Where the content starts, as a share of the hero's height.
  ///
  /// Below 1 the content overlaps the artwork, which suits a page that leads
  /// with a wordmark sitting over it. A page that leads with form fields wants
  /// 1 or more, or the first field is drawn across somebody's face.
  final double contentOffsetFactor;

  /// Forms stop growing here. Beyond it the eye has to travel too far between
  /// a label and its field.
  static const double maxContentWidth = 460;

  /// Lets a test measure the drawn hero without reaching for a private type.
  static const Key heroKey = Key('spd-auth-hero');

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final size = MediaQuery.sizeOf(context);
    final heroHeight = (size.height * heroFraction).clamp(200.0, 380.0);

    return Scaffold(
      backgroundColor: p.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        // Without this the Stack sizes itself to its largest non-positioned
        // child, which was the hero. The scroll view then filled only the hero's
        // height and every control below it was clipped away: the form was in
        // the tree, and simply not on screen.
        fit: StackFit.expand,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: heroHeight + 40,
            child: const _AuthHero(key: heroKey),
          ),
          Positioned.fill(
            child: SafeArea(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: maxContentWidth,
                    ),
                    // Starts the content over the faded lower half of the hero
                    // rather than at the very top, so the headline sits where
                    // the glows have already thinned out.
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: heroHeight * contentOffsetFactor,
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (showBackButton)
            Positioned(
              top: MediaQuery.paddingOf(context).top + SpdSpacing.s8,
              left: SpdSpacing.s16,
              child: _BackButton(onPressed: onBack),
            ),
        ],
      ),
    );
  }
}

/// The drawn backdrop behind the auth form.
///
/// Three layers, in the order they have to be in: a vertical gradient that
/// ends on the page background so the hero has no bottom edge to misalign,
/// two radial brand glows for depth, and the arc field last so its lines read
/// over the glows rather than under them. Everything is clipped, because a
/// stroked circle happily paints outside the box it was given.
class _AuthHero extends StatelessWidget {
  const _AuthHero({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return ClipRect(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.surfaceRaised, p.surface, p.background],
            stops: const [0, 0.5, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.7, -0.8),
                  radius: 1.1,
                  colors: [
                    p.primary.withValues(alpha: 0.22),
                    p.primary.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(1, 0.1),
                  radius: 0.9,
                  colors: [
                    p.accent.withValues(alpha: 0.12),
                    p.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            CustomPaint(
              painter: _HeroArcs(colour: p.primary.withValues(alpha: 0.1)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sparse field of thin concentric arcs sweeping across the hero.
class _HeroArcs extends CustomPainter {
  const _HeroArcs({required this.colour});

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // The centre sits beyond the top right corner, so only the far side of
    // each ring crosses the hero. Centring it inside the box would draw a
    // bullseye, which is a logo, not a texture.
    final centre = Offset(size.width * 1.05, -size.height * 0.35);
    final step = size.shortestSide * 0.17;
    final furthest = (centre - Offset(0, size.height)).distance;
    final paint = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (var radius = step; radius <= furthest; radius += step) {
      canvas.drawCircle(centre, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_HeroArcs old) => old.colour != colour;
}

class _BackButton extends StatelessWidget {
  const _BackButton({this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Back',
      button: true,
      child: InkWell(
        onTap: onPressed ?? () => Navigator.of(context).maybePop(),
        borderRadius: BorderRadius.circular(24),
        // 48 keeps the target accessible even though the glyph is 19 in Figma.
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            Icons.arrow_back_ios_new,
            color: context.spd.textPrimary,
            size: 20,
          ),
        ),
      ),
    );
  }
}

/// Four digit confirmation code entry.
///
/// The design shows one field holding the whole code rather than four boxes, so
/// this stays a single input, centred and letter spaced, with the digits
/// constrained at the source.
class SpdCodeField extends StatelessWidget {
  const SpdCodeField({
    super.key,
    required this.controller,
    this.length = 4,
    this.onCompleted,
    this.errorText,
    this.enabled = true,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final int length;
  final ValueChanged<String>? onCompleted;
  final String? errorText;
  final bool enabled;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null && errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 62,
          child: TextField(
            controller: controller,
            enabled: enabled,
            autofocus: autofocus,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: length,
            // Lets the platform fill the code straight from the SMS.
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(length),
            ],
            style: SpdText.headlineLarge.copyWith(letterSpacing: 12),
            cursorColor: context.spd.textPrimary,
            onChanged: (value) {
              if (value.length == length) onCompleted?.call(value);
            },
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: context.spd.surface,
              contentPadding: EdgeInsets.zero,
              enabledBorder: SpdTextField._border(
                hasError ? context.spd.danger : Colors.transparent,
              ),
              focusedBorder: SpdTextField._border(
                hasError ? context.spd.danger : context.spd.textPrimary,
                1.5,
              ),
              disabledBorder: SpdTextField._border(Colors.transparent),
            ),
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: SpdSpacing.s8),
            child: Text(
              errorText!,
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
            ),
          ),
      ],
    );
  }
}

/// Countdown that turns into a resend action, as on the code screen.
class SpdResendTimer extends StatefulWidget {
  const SpdResendTimer({
    super.key,
    required this.seconds,
    required this.onResend,
    this.restartKey,
  });

  final int seconds;
  final VoidCallback onResend;

  /// Change this to restart the countdown after a successful resend.
  final Object? restartKey;

  @override
  State<SpdResendTimer> createState() => _SpdResendTimerState();
}

class _SpdResendTimerState extends State<SpdResendTimer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // An AnimationController rather than a Timer, so the countdown pauses with
    // the app instead of drifting while backgrounded.
    _controller = AnimationController(
      vsync: this,
      duration: Duration(seconds: widget.seconds),
    )..reverse(from: 1);
  }

  @override
  void didUpdateWidget(SpdResendTimer old) {
    super.didUpdateWidget(old);
    if (widget.restartKey != old.restartKey) _controller.reverse(from: 1);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final remaining = (_controller.value * widget.seconds).ceil();
        if (remaining > 0) {
          return Text(
            'Resend code in $remaining seconds',
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textSecondary,
            ),
          );
        }
        return GestureDetector(
          onTap: () {
            widget.onResend();
            _controller.reverse(from: 1);
          },
          child: Text(
            'Resend code',
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textPrimary,
              decoration: TextDecoration.underline,
              decorationColor: context.spd.textPrimary,
            ),
          ),
        );
      },
    );
  }
}

/// Row with a label and a switch, used for the legal acceptance toggles.
class SpdToggleRow extends StatelessWidget {
  const SpdToggleRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onLabelTap,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onLabelTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: onLabelTap,
            // "Security and Privacy Policy" shares this row with a Switch, so
            // it had roughly 224dp and broke onto a second line mid phrase.
            child: SpdFittedLabel(
              label,
              alignment: Alignment.centerLeft,
              style: SpdText.bodyMedium.copyWith(
                fontSize: 15,
                decoration: onLabelTap == null
                    ? null
                    : TextDecoration.underline,
                decorationColor: context.spd.textPrimary,
              ),
            ),
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: context.spd.background,
          activeTrackColor: context.spd.success,
          inactiveThumbColor: context.spd.textPrimary,
          inactiveTrackColor: context.spd.borderStrong,
        ),
      ],
    );
  }
}

/// Shows a failure without dressing it up as anything else.
void showSpdError(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: SpdText.bodyMedium.copyWith(color: context.spd.textPrimary),
        ),
        backgroundColor: context.spd.surface,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r12),
        ),
      ),
    );
}
