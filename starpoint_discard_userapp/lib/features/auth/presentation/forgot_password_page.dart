import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import 'auth_controller.dart';

/// Password reset, in two steps on one screen.
///
/// There is no reset screen in the Figma file, so this is built from the same
/// pieces as the designed auth screens rather than invented separately: the
/// same scaffold, field, code entry and primary button. Listed in PROGRESS.md
/// as an extrapolated screen.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();

  /// False while asking for the address, true once a code has been sent.
  bool _codeSent = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .sendPasswordReset(_email.text);
    if (!mounted) return;
    if (ok) {
      setState(() => _codeSent = true);
      showSpdError(context, 'We sent a reset code to ${_email.text.trim()}.');
    } else {
      final error = ref.read(authControllerProvider).error;
      if (error != null) showSpdError(context, error);
    }
  }

  Future<void> _resetPassword() async {
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .completePasswordReset(
          email: _email.text,
          code: _code.text,
          newPassword: _password.text,
        );
    if (!mounted) return;
    if (ok) {
      showSpdError(context, 'Your password is updated.');
      context.pop();
    } else {
      final error = ref.read(authControllerProvider).error;
      if (error != null) showSpdError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final canReset =
        _code.text.length == AuthRepository.codeLength &&
        _password.text.isNotEmpty;

    return SpdAuthScaffold(
      heroFraction: 0.26,
      contentOffsetFactor: 1.05,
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
              'Reset password',
              style: SpdText.headlineMedium.copyWith(fontSize: 30),
            ),
            const SizedBox(height: SpdSpacing.s12),
            Text(
              _codeSent
                  ? 'Enter the code we emailed you and choose a new password.'
                  : 'Tell us the email on your account and we will send a code.',
              style: SpdText.bodySmall.copyWith(
                fontSize: 14,
                color: context.spd.textSecondary,
              ),
            ),
            const SizedBox(height: SpdSpacing.s24),
            SpdTextField(
              label: 'Email',
              hint: 'example@gmail.com',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              errorText: state.fieldErrors['email'],
              // Locking the address after sending keeps the code and the
              // account it belongs to from drifting apart.
              enabled: !state.isSubmitting && !_codeSent,
            ),
            if (_codeSent) ...[
              const SizedBox(height: SpdSpacing.s20),
              SpdCodeField(
                controller: _code,
                length: AuthRepository.codeLength,
                enabled: !state.isSubmitting,
                errorText: state.fieldErrors['code'],
              ),
              const SizedBox(height: SpdSpacing.s16),
              SpdTextField(
                label: 'New password',
                hint: 'At least 8 characters',
                controller: _password,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                errorText: state.fieldErrors['password'],
                enabled: !state.isSubmitting,
                suffix: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: context.spd.textTertiary,
                  ),
                  tooltip: _obscure ? 'Show password' : 'Hide password',
                ),
              ),
            ],
            const SizedBox(height: SpdSpacing.s32),
            SpdPrimaryButton(
              label: _codeSent ? 'Update password' : 'Send code',
              isLoading: state.isSubmitting,
              onPressed: state.isSubmitting || (_codeSent && !canReset)
                  ? null
                  : (_codeSent ? _resetPassword : _sendCode),
            ),
            if (_codeSent) ...[
              const SizedBox(height: SpdSpacing.s16),
              Center(
                child: TextButton(
                  onPressed: state.isSubmitting
                      ? null
                      : () => setState(() => _codeSent = false),
                  child: Text(
                    'Use a different email',
                    style: SpdText.bodySmall.copyWith(
                      color: context.spd.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: SpdSpacing.s40),
          ],
        ),
      ),
    );
  }
}
