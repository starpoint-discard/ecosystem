import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import 'auth_controller.dart';

/// Sign up.
///
/// Follows the Figma "SignUp" frame: a shorter 233 high scrim, the wordmark at
/// 95,57 sized 141x86, the title in 36/900, then Username, Email and Phone in a
/// 284 wide column, the two legal toggles, and the primary action. A password
/// field is added because the flow is password based rather than SMS.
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

    return SpdAuthScaffold(
      heroHeight: 233,
      showBackButton: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 38),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 57),
            Center(
              child: Image.asset(
                SpdAssets.logoWordmark,
                width: 141,
                height: 86,
              ),
            ),
            const SizedBox(height: 21),
            Text(
              'Sign up',
              style: SpdText.headlineMedium.copyWith(fontSize: 36),
            ),
            const SizedBox(height: 40),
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
              hint: '+233XXXXXXXXX',
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumber],
              errorText: state.fieldErrors['phone'],
              enabled: !state.isSubmitting,
            ),
            const SizedBox(height: SpdSpacing.s12),
            SpdTextField(
              label: 'Password',
              hint: 'At least 8 characters',
              controller: _password,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.newPassword],
              errorText: state.fieldErrors['password'],
              enabled: !state.isSubmitting,
              onSubmitted: (_) => _submit(),
              suffix: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: SpdColors.textTertiary,
                ),
                tooltip: _obscure ? 'Show password' : 'Hide password',
              ),
            ),
            const SizedBox(height: SpdSpacing.s24),
            SpdToggleRow(
              label: 'Accept Legal and Terms',
              value: _acceptedTerms,
              onChanged: (v) => setState(() => _acceptedTerms = v),
              onLabelTap: () => context.push('${Routes.legal}?slug=terms'),
            ),
            SpdToggleRow(
              label: 'Security and Privacy Policy',
              value: _acceptedPrivacy,
              onChanged: (v) => setState(() => _acceptedPrivacy = v),
              onLabelTap: () => context.push('${Routes.legal}?slug=privacy'),
            ),
            const SizedBox(height: SpdSpacing.s24),
            SpdPrimaryButton(
              label: 'Sign Up',
              isLoading: state.isSubmitting,
              // The design renders this greyed until the form is complete, so
              // the toggles genuinely gate the action rather than only warning.
              onPressed:
                  state.isSubmitting || !_acceptedTerms || !_acceptedPrivacy
                  ? null
                  : _submit,
            ),
            const SizedBox(height: SpdSpacing.s24),
            const SpdOrDivider(label: 'Sign up with'),
            const SizedBox(height: SpdSpacing.s20),
            Center(
              child: Opacity(
                opacity: 0.45,
                child: SpdSocialButton(
                  label: 'Google',
                  iconAsset: SpdAssets.iconGoogle,
                  onPressed: () => showSpdError(
                    context,
                    'Google sign up is not enabled yet. Use your email and password.',
                  ),
                ),
              ),
            ),
            const SizedBox(height: SpdSpacing.s40),
          ],
        ),
      ),
    );
  }
}
