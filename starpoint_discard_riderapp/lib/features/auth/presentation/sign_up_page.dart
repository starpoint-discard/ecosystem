import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import 'auth_controller.dart';

/// Sign up.
///
/// One card, divided: the details the account needs, then the two things the
/// user has to agree to before it can be created. A password field is here
/// because the flow is password based rather than SMS.
///
/// The form tells the user what the server will accept before they submit. The
/// password policy has four rules and the field used to name only one of them,
/// so a user on a slow connection learned the rest one failed round trip at a
/// time.
class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key});

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> {
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _acceptedTerms = false;
  bool _acceptedPrivacy = false;

  @override
  void dispose() {
    _fullName.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .signUp(
          fullName: _fullName.text,
          email: email,
          password: _password.text,
          phone: _phone.text,
          acceptedTerms: _acceptedTerms,
          acceptedPrivacy: _acceptedPrivacy,
        );

    if (!mounted) return;
    if (ok) {
      context.push('${Routes.confirmCode}?email=${Uri.encodeComponent(email)}');
    } else {
      final error = ref.read(authControllerProvider).error;
      if (error != null) showSpdError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final p = context.spd;
    final password = _password.text;
    final accepted = _acceptedTerms && _acceptedPrivacy;

    return SpdAuthScaffold(
      heroFraction: 0.26,
      // The photograph this used to have to clear is gone, so the heading can
      // sit over the gradient's faded tail instead of starting below the hero
      // entirely. 0.62 of a 200dp hero is 124dp, which clears the back button.
      contentOffsetFactor: 0.62,
      showBackButton: true,
      child: Padding(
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // headlineLarge rather than display: display's 40px glyphs
                    // at the 1.3 scale the app clamps to need more than the
                    // 272dp a 320dp screen has, so this heading wrapped.
                    'Create your account',
                    style: SpdText.headlineLarge.copyWith(color: p.textPrimary),
                  ),
                  const SizedBox(height: SpdSpacing.s8),
                  Text(
                    'One account for your jobs, your route and your earnings.',
                    style: SpdText.bodyMedium.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: SpdSpacing.s20),
            SpdFadeIn(
              delay: SpdMotion.stagger(1),
              // enabled is false on purpose: this panel is opaque
              // surfaceRaised, not glass. A BackdropFilter here would
              // rasterise the drawn hero behind it on every scroll frame of a
              // form that is taller than two screens, and the opaque fill is
              // also the more visible step against the #0a0d0c page on a cheap
              // LCD in daylight. Do not flip it for consistency with the glass
              // used over the map.
              child: SpdGlassPanel(
                enabled: false,
                borderRadius: BorderRadius.circular(SpdRadius.r24),
                padding: const EdgeInsets.all(SpdSpacing.s20),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your details',
                        style: SpdText.titleSmall.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: SpdSpacing.s16),
                      SpdTextField(
                        label: 'Username',
                        hint: 'eg. mike',
                        controller: _fullName,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        errorText: state.fieldErrors['fullName'],
                        enabled: !state.isSubmitting,
                      ),
                      const SizedBox(height: SpdSpacing.s12),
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
                      const SizedBox(height: SpdSpacing.s12),
                      SpdTextField(
                        label: 'Phone Number',
                        // The format the validator's own error message quotes,
                        // rather than a +233 mask the user then has to type
                        // around. GhanaPhone.normalise strips the leading zero
                        // and accepts a bare nine digits, so what is submitted
                        // is unchanged and no validator moves.
                        hint: '054 749 9601',
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        errorText: state.fieldErrors['phone'],
                        enabled: !state.isSubmitting,
                        // Digits only, and the national number alone: the
                        // prefix already supplies the country code.
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          const _GhanaNationalNumber(),
                        ],
                        prefix: Padding(
                          padding: const EdgeInsets.only(
                            left: SpdSpacing.s20,
                            right: SpdSpacing.s12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '+233',
                                style: SpdText.bodyLarge.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(width: SpdSpacing.s12),
                              Container(width: 1, height: 22, color: p.border),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: SpdSpacing.s12),
                      SpdTextField(
                        label: 'Password',
                        // Shortened because the field's hint shares its row
                        // with a 48dp suffix box: at the 1.3 scale "At least 8
                        // characters" was clipped by the input itself.
                        hint: 'Min 8 characters',
                        controller: _password,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.newPassword],
                        errorText: state.fieldErrors['password'],
                        enabled: !state.isSubmitting,
                        // Drives the requirement strip below.
                        onChanged: (_) => setState(() {}),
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
                      const SizedBox(height: SpdSpacing.s12),
                      _PasswordRequirements(password: password),
                      const SizedBox(height: SpdSpacing.s20),
                      Container(height: 1, color: p.border),
                      const SizedBox(height: SpdSpacing.s20),
                      Text(
                        'Before you continue',
                        style: SpdText.titleSmall.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: SpdSpacing.s12),
                      SpdToggleRow(
                        label: 'Accept Legal and Terms',
                        value: _acceptedTerms,
                        onChanged: (v) => setState(() => _acceptedTerms = v),
                        onLabelTap: () =>
                            context.push('${Routes.legal}?slug=terms'),
                      ),
                      const SizedBox(height: SpdSpacing.s4),
                      SpdToggleRow(
                        label: 'Security and Privacy Policy',
                        value: _acceptedPrivacy,
                        onChanged: (v) => setState(() => _acceptedPrivacy = v),
                        onLabelTap: () =>
                            context.push('${Routes.legal}?slug=privacy'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SpdFadeIn(
              delay: SpdMotion.stagger(2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: SpdSpacing.s16),
                  // A precondition belongs above the control it blocks. The
                  // button going grey and saying nothing was the most confusing
                  // moment in the flow. Plain conditional rendering, not an
                  // AnimatedSize: an animated height change between two states
                  // at a large text scale is exactly what overflows on one
                  // device and not another.
                  if (!state.isSubmitting && !accepted) ...[
                    Center(
                      child: Text(
                        'Accept both to continue.',
                        style: SpdText.bodySmall.copyWith(
                          color: p.textTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(height: SpdSpacing.s8),
                  ],
                  // Infinite width, not the button's natural width: a Column
                  // hands its children loose constraints and FilledButton has
                  // no minimum width, so without this the primary action
                  // shrinks to its label.
                  SizedBox(
                    width: double.infinity,
                    child: SpdPrimaryButton(
                      label: 'Sign Up',
                      isLoading: state.isSubmitting,
                      // The toggles genuinely gate the action rather than only
                      // warning about it.
                      onPressed:
                          state.isSubmitting ||
                              !_acceptedTerms ||
                              !_acceptedPrivacy
                          ? null
                          : _submit,
                    ),
                  ),
                ],
              ),
            ),
            SpdFadeIn(
              delay: SpdMotion.stagger(3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: const [
                  SizedBox(height: SpdSpacing.s24),
                  _GoogleBlock(
                    label: 'Sign up with',
                    message:
                        'Google sign up is not enabled yet. Use your email and password.',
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

/// Reduces whatever arrives in the phone field to the national number that sits
/// beside the +233 prefix.
///
/// A flat LengthLimitingTextInputFormatter(10) after digitsOnly turned a pasted
/// or autofilled "+233 54 749 9601" into "2335474996": the plus was dropped,
/// and the limit then cut the last two digits off the end. GhanaPhone.normalise
/// accepts the international form and AuthValidators.phone is tested against
/// it, so the field was breaking a number the rest of the app considers valid
/// and then telling the user to enter a Ghana number while they were looking at
/// one. Autofill is the common path into this field, and the profile stores
/// E.164, so it was the common case too.
class _GhanaNationalNumber extends TextInputFormatter {
  const _GhanaNationalNumber();

  /// Nine digits, or ten with the leading zero people write locally.
  static const _maxNational = 10;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text;
    // Length is checked before the prefix, not after: 0233XXXXXX is a real
    // local number that begins with 233, so only a string too long to be a
    // national number can be carrying a country code.
    if (digits.length > _maxNational && digits.startsWith('00233')) {
      digits = digits.substring(5);
    }
    if (digits.length > _maxNational && digits.startsWith('233')) {
      digits = digits.substring(3);
    }
    if (digits.length > _maxNational) {
      digits = digits.substring(0, _maxNational);
    }
    if (digits == newValue.text) return newValue;
    // Only reached when a country code was stripped or an over long paste was
    // cut, where the caret belongs at the end of what survived.
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

/// The four rules AuthValidators.password actually enforces, live.
///
/// The validator can return four distinct messages and the field's hint named
/// one of them, so this mirrors all four and marks each off as it is met. No
/// transition on the tick or the colour: a 160ms tint on something that changes
/// every keystroke lags behind the typing.
class _PasswordRequirements extends StatelessWidget {
  const _PasswordRequirements({required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    // The same four checks the validator runs, in the same order, so what is
    // ticked here and what the server accepts cannot disagree.
    final rules = <String, bool>{
      '8 characters': password.length >= 8,
      'lower case': RegExp(r'[a-z]').hasMatch(password),
      'UPPER CASE': RegExp(r'[A-Z]').hasMatch(password),
      'a number': RegExp(r'\d').hasMatch(password),
    };

    return Wrap(
      spacing: SpdSpacing.s8,
      runSpacing: SpdSpacing.s8,
      // A Wrap, so a large text scale reflows these onto up to four rows
      // instead of overflowing a 232dp card.
      children: [
        for (final rule in rules.entries)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                rule.value ? Icons.check_rounded : Icons.circle_outlined,
                size: 14,
                color: rule.value ? p.success : p.textTertiary,
              ),
              const SizedBox(width: SpdSpacing.s4),
              Text(
                rule.key,
                style: SpdText.labelMedium.copyWith(
                  color: rule.value ? p.success : p.textTertiary,
                ),
              ),
            ],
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
