import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import 'auth_controller.dart';

/// Sign in.
///
/// The credential is an email rather than the phone number the original design
/// showed, because SMS has no free option in Ghana and sign in is email and
/// password until an SMS provider exists. The phone is still collected at sign
/// up as profile data.
///
/// The layout is a front desk: the wordmark, a greeting, then one card that
/// holds the whole transaction. Everything required to sign in lives inside
/// that card, so nothing below it can be mistaken for a step.
class SignInPage extends ConsumerStatefulWidget {
  const SignInPage({super.key});

  @override
  ConsumerState<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends ConsumerState<SignInPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .signIn(email: _email.text, password: _password.text);
    if (!ok && mounted) {
      final error = ref.read(authControllerProvider).error;
      if (error != null) showSpdError(context, error);
    }
    // On success the router's auth gate redirects; this page does not navigate
    // itself, so there is one place that decides where a signed in user lands.
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final p = context.spd;

    return SpdAuthScaffold(
      heroFraction: 0.30,
      contentOffsetFactor: 0.34,
      child: Padding(
        // No top pad: contentOffsetFactor already drops the content clear of
        // the hero's brightest part, and adding to it only costs scroll.
        padding: const EdgeInsets.fromLTRB(
          SpdSpacing.s24,
          0,
          SpdSpacing.s24,
          SpdSpacing.s40,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpdFadeIn(
              delay: SpdMotion.stagger(0),
              child: Center(
                child: Image.asset(
                  SpdAssets.logoWordmark,
                  // Driven by height, not width. A width of half the screen
                  // resolved to 160dp on a small phone, which on the traced
                  // 141x86 art costs about 98dp of vertical space before the
                  // greeting even starts.
                  height: 48,
                  fit: BoxFit.contain,
                  errorBuilder: (context, _, _) => Text(
                    'Starpoint Discard',
                    style: SpdText.headlineMedium.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: SpdSpacing.s20),
            SpdFadeIn(
              delay: SpdMotion.stagger(1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // headlineLarge rather than display: at the 1.3 scale the
                    // app clamps to, display's 40px glyphs need about 310dp and
                    // the usable width on a 320dp screen is 272dp, so the
                    // greeting wrapped to two lines on exactly the phones this
                    // service sells to.
                    'Welcome back',
                    style: SpdText.headlineLarge.copyWith(color: p.textPrimary),
                  ),
                  const SizedBox(height: SpdSpacing.s4),
                  Text(
                    'Sign in to start collecting.',
                    style: SpdText.bodyMedium.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SpdSpacing.s20),
            SpdFadeIn(
              delay: SpdMotion.stagger(2),
              // enabled is false on purpose: this panel is opaque
              // surfaceRaised, not glass. A BackdropFilter here would
              // rasterise the drawn hero behind it on every scroll frame, and
              // the opaque fill is also the more visible step against the
              // #0a0d0c page on a cheap LCD in daylight. Do not flip it for
              // consistency with the glass used over the map.
              child: SpdGlassPanel(
                enabled: false,
                borderRadius: BorderRadius.circular(SpdRadius.r24),
                padding: const EdgeInsets.all(SpdSpacing.s20),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SpdTextField(
                        label: 'Email',
                        hint: 'example@gmail.com',
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        errorText: state.fieldErrors['email'],
                        enabled: !state.isSubmitting,
                      ),
                      const SizedBox(height: SpdSpacing.s16),
                      SpdTextField(
                        label: 'Password',
                        hint: 'Your password',
                        controller: _password,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        errorText: state.fieldErrors['password'],
                        enabled: !state.isSubmitting,
                        onSubmitted: (_) => _submit(),
                        suffix: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: AnimatedSwitcher(
                            duration: SpdMotion.resolve(
                              context,
                              SpdMotion.fast,
                            ),
                            child: Icon(
                              _obscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              key: ValueKey(_obscure),
                              color: p.textTertiary,
                            ),
                          ),
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                        ),
                      ),
                      const SizedBox(height: SpdSpacing.s8),
                      Align(
                        alignment: Alignment.centerRight,
                        // Inside the card because it belongs to the field above
                        // it. Stays textSecondary: one thing on this screen is
                        // brand green, and it is the button.
                        child: TextButton(
                          onPressed: state.isSubmitting
                              ? null
                              : () => context.push(Routes.forgotPassword),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: SpdSpacing.s8,
                            ),
                            // 44 keeps the target reachable; the theme's 48
                            // block would leave dead space under the field and
                            // push the action further down.
                            minimumSize: const Size(0, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Forgot password?',
                            style: SpdText.labelMedium.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: SpdSpacing.s16),
                      // Infinite width, not the button's natural width: a
                      // start-aligned Column hands its children loose
                      // constraints, and FilledButton has no minimum width, so
                      // without this the primary action shrinks to its label.
                      SizedBox(
                        width: double.infinity,
                        child: SpdPrimaryButton(
                          label: 'Sign In',
                          isLoading: state.isSubmitting,
                          onPressed: state.isSubmitting ? null : _submit,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SpdFadeIn(
              delay: SpdMotion.stagger(3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: SpdSpacing.s12),
                  // Above the Google block, because creating an account is the
                  // second most likely thing to want here and it used to sit
                  // below a control that does not work.
                  Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          "Don't have an account?",
                          style: SpdText.bodySmall.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                        TextButton(
                          onPressed: state.isSubmitting
                              ? null
                              : () => context.push(Routes.signUp),
                          child: Text(
                            'Sign Up',
                            style: SpdText.titleSmall.copyWith(
                              color: p.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SpdFadeIn(
              delay: SpdMotion.stagger(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: SpdSpacing.s24),
                  const _LockReassurance(),
                  const SizedBox(height: SpdSpacing.s24),
                  const _GoogleBlock(
                    label: 'Or continue with',
                    message:
                        'Google sign in is not enabled yet. Use your email and password.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Says where the credentials go, next to the fields that collect them.
class _LockReassurance extends StatelessWidget {
  const _LockReassurance();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    const style = SpdText.bodySmall;
    // The icon has to sit on the first line of the sentence, and that line
    // moves down as the text scale grows, so the offset comes from the scaled
    // line box rather than a fixed pad that drifts off it.
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: math.max(0, (lineHeight - 16) / 2)),
          child: Icon(Icons.lock_outline, size: 16, color: p.textTertiary),
        ),
        const SizedBox(width: SpdSpacing.s8),
        Expanded(
          child: Text(
            'Your email and password are sent over an encrypted connection.',
            style: style.copyWith(color: p.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// The divider, the Google button and the one line that admits it does nothing.
///
/// OAuth needs a configured provider and redirect, which is Slice 8 work. The
/// button was already dimmed and tooltipped, but a tooltip is invisible to a
/// touch user, so the honesty that dimming implies reached nobody. The caption
/// is the part that actually tells them.
class _GoogleBlock extends StatelessWidget {
  const _GoogleBlock({required this.label, required this.message});

  final String label;
  final String message;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpdOrDivider(label: label),
        const SizedBox(height: SpdSpacing.s20),
        Center(
          child: Tooltip(
            message: 'Google sign in is not configured on this project yet',
            child: Opacity(
              opacity: 0.45,
              child: SpdSocialButton(
                label: 'Google',
                iconAsset: SpdAssets.iconGoogle,
                onPressed: () => showSpdError(context, message),
              ),
            ),
          ),
        ),
        const SizedBox(height: SpdSpacing.s8),
        Center(
          child: Text(
            'Not available yet. Use your email and password.',
            style: SpdText.bodySmall.copyWith(color: p.textTertiary),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
