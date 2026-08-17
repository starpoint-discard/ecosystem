import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'assets.g.dart';
import 'motion.dart';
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
          style: SpdText.bodyLarge.copyWith(color: SpdColors.textPrimary),
          cursorColor: SpdColors.textPrimary,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: prefix,
            suffixIcon: suffix,
            // The design uses a filled 62 high field with no visible border, so
            // the error state has to be carried by colour rather than an outline.
            filled: true,
            fillColor: SpdColors.neutral850,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
              vertical: SpdSpacing.s16,
            ),
            enabledBorder: _border(
              hasError ? SpdColors.danger : Colors.transparent,
            ),
            focusedBorder: _border(
              hasError ? SpdColors.danger : SpdColors.textPrimary,
              1.5,
            ),
            disabledBorder: _border(Colors.transparent),
            errorBorder: _border(SpdColors.danger),
            focusedErrorBorder: _border(SpdColors.danger, 1.5),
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
              style: SpdText.labelMedium.copyWith(color: SpdColors.danger),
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

    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          // The Figma disabled state is a grey fill with grey text rather than
          // a faded version of the enabled one.
          backgroundColor: SpdColors.textPrimary,
          foregroundColor: SpdColors.background,
          disabledBackgroundColor: SpdColors.neutral350,
          disabledForegroundColor: SpdColors.neutral600,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SpdRadius.r15),
          ),
        ),
        child: AnimatedSwitcher(
          duration: SpdMotion.resolve(context, SpdMotion.fast),
          child: isLoading
              ? const SizedBox(
                  key: ValueKey('loading'),
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: SpdColors.background,
                  ),
                )
              : SpdFittedLabel(
                  label,
                  key: const ValueKey('label'),
                  // 16px, matching the theme's own button style. This was 20px,
                  // which is unusually large for a button and was the single
                  // biggest cause of labels wrapping across both apps.
                  style: SpdText.titleMedium.copyWith(
                    color: enabled
                        ? SpdColors.background
                        : SpdColors.neutral600,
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
        color: SpdColors.textPrimary.withValues(alpha: 0.5),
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
          backgroundColor: SpdColors.background,
          side: BorderSide(
            color: SpdColors.textPrimary.withValues(alpha: 0.25),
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

/// Auth screen shell: full bleed hero photo, dark scrim, logo, then content.
///
/// Sign in, sign up and the code screens all share this frame in the design, so
/// the artwork and the rounded scrim are described once.
class SpdAuthScaffold extends StatelessWidget {
  const SpdAuthScaffold({
    super.key,
    required this.child,
    this.heroHeight = 309,
    this.showBackButton = false,
    this.onBack,
  });

  final Widget child;
  final double heroHeight;
  final bool showBackButton;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SpdColors.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // The photo bleeds past the top of the frame in the design, hence the
          // negative inset rather than a plain top aligned image.
          Positioned(
            top: -38,
            left: -39,
            right: -39,
            height: 890,
            child: Image.asset(
              SpdAssets.authHero,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: heroHeight,
            child: Container(
              decoration: const BoxDecoration(
                color: SpdColors.neutral8002,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(99),
                  bottomRight: Radius.circular(39),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: SafeArea(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: child,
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
        child: const SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            Icons.arrow_back_ios_new,
            color: SpdColors.textPrimary,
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
            cursorColor: SpdColors.textPrimary,
            onChanged: (value) {
              if (value.length == length) onCompleted?.call(value);
            },
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: SpdColors.neutral850,
              contentPadding: EdgeInsets.zero,
              enabledBorder: SpdTextField._border(
                hasError ? SpdColors.danger : Colors.transparent,
              ),
              focusedBorder: SpdTextField._border(
                hasError ? SpdColors.danger : SpdColors.textPrimary,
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
              style: SpdText.labelMedium.copyWith(color: SpdColors.danger),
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
            style: SpdText.labelMedium.copyWith(color: SpdColors.textSecondary),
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
              color: SpdColors.textPrimary,
              decoration: TextDecoration.underline,
              decorationColor: SpdColors.textPrimary,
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
                decorationColor: SpdColors.textPrimary,
              ),
            ),
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: SpdColors.background,
          activeTrackColor: SpdColors.success,
          inactiveThumbColor: SpdColors.textPrimary,
          inactiveTrackColor: SpdColors.neutral700,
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
          style: SpdText.bodyMedium.copyWith(color: SpdColors.textPrimary),
        ),
        backgroundColor: SpdColors.neutral850,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SpdRadius.r12),
        ),
      ),
    );
}
