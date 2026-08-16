import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import 'auth_controller.dart';

/// Sign in.
///
/// Geometry follows the Figma "SignIn" frame: hero photo behind a rounded
/// scrim, the wordmark at 78,41 sized 205x169, the title at 35,233 in 48/900,
/// and a 284 wide column of controls. The designed field is a phone number;
/// it is an email here because sign in is email and password, with SMS deferred
/// until an SMS provider exists.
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

    return SpdAuthScaffold(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 38),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 41),
            Center(
              child: Image.asset(
                SpdAssets.logoWordmark,
                width: 205,
                height: 169,
              ),
            ),
            const SizedBox(height: 23),
            Text(
              'Sign in',
              style: SpdText.headlineLarge.copyWith(fontSize: 48),
            ),
            const SizedBox(height: 42),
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
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: SpdColors.textTertiary,
                ),
                tooltip: _obscure ? 'Show password' : 'Hide password',
              ),
            ),
            const SizedBox(height: SpdSpacing.s12),
            Row(
              children: [
                Text(
                  "Don't have an account?",
                  style: SpdText.bodySmall.copyWith(fontSize: 14),
                ),
                const SizedBox(width: SpdSpacing.s8),
                GestureDetector(
                  onTap: state.isSubmitting
                      ? null
                      : () => context.push(Routes.signUp),
                  child: Text(
                    'Sign Up',
                    style: SpdText.bodyMedium.copyWith(
                      fontSize: 16,
                      decoration: TextDecoration.underline,
                      decorationColor: SpdColors.textPrimary,
                    ),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: state.isSubmitting
                      ? null
                      : () => context.push(Routes.forgotPassword),
                  child: Text(
                    'Forgot?',
                    style: SpdText.bodyMedium.copyWith(
                      fontSize: 16,
                      color: SpdColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 46),
            SpdPrimaryButton(
              label: 'Sign In',
              isLoading: state.isSubmitting,
              onPressed: state.isSubmitting ? null : _submit,
            ),
            const SizedBox(height: 31),
            const SpdOrDivider(label: 'Or continue with'),
            const SizedBox(height: 22),
            const Center(child: _GoogleButtonPlaceholder()),
            const SizedBox(height: SpdSpacing.s40),
          ],
        ),
      ),
    );
  }
}

/// The design shows a Google button. OAuth needs a configured provider and
/// redirect, which is Slice 8 work, so rather than render a button that does
/// nothing when tapped this states plainly that it is not wired yet.
class _GoogleButtonPlaceholder extends StatelessWidget {
  const _GoogleButtonPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Google sign in is configured in a later slice',
      child: Opacity(
        opacity: 0.45,
        child: SpdSocialButton(
          label: 'Google',
          iconAsset: SpdAssets.iconGoogle,
          onPressed: () => showSpdError(
            context,
            'Google sign in is not enabled yet. Use your email and password.',
          ),
        ),
      ),
    );
  }
}
