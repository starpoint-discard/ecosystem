import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';
import 'auth_controller.dart';

/// Confirmation code entry.
///
/// Matches the Figma "code" frame: back arrow at 38,73, the heading at 48,107
/// in 24/700, the explanation at 48,171, the code field at 38,216 and the
/// countdown beneath it. The design says four digits delivered by SMS; Supabase
/// will not issue a code shorter than six, and the code arrives by email, so
/// the copy says email and the field is six wide.
class ConfirmCodePage extends ConsumerStatefulWidget {
  const ConfirmCodePage({super.key, required this.email});

  final String email;

  @override
  ConsumerState<ConfirmCodePage> createState() => _ConfirmCodePageState();
}

class _ConfirmCodePageState extends ConsumerState<ConfirmCodePage> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(authControllerProvider.notifier)
        .verifySignUpCode(email: widget.email, code: _code.text);
    if (!mounted) return;
    if (ok) {
      // Verifying signs the account in, so the router's gate takes over from
      // here and decides where a confirmed user belongs.
      showSpdError(
        context,
        'Your account is confirmed. Welcome to Starpoint Discard.',
      );
    } else {
      final error = ref.read(authControllerProvider).error;
      if (error != null) showSpdError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final complete = _code.text.length == AuthRepository.codeLength;

    return Scaffold(
      backgroundColor: SpdColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 38),
          child: ListView(
            children: [
              const SizedBox(height: SpdSpacing.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () => context.pop(),
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    color: SpdColors.textPrimary,
                  ),
                  tooltip: 'Back',
                ),
              ),
              const SizedBox(height: SpdSpacing.s16),
              Text(
                'Confirmation Email\nAddress',
                style: SpdText.headlineLarge.copyWith(fontSize: 24),
              ),
              const SizedBox(height: SpdSpacing.s16),
              Text(
                'We sent a ${AuthRepository.codeLength} digit code to ${widget.email}.\n'
                'Enter it below:',
                style: SpdText.labelSmall.copyWith(fontSize: 12, height: 1.5),
              ),
              const SizedBox(height: SpdSpacing.s24),
              SpdCodeField(
                controller: _code,
                length: AuthRepository.codeLength,
                enabled: !state.isSubmitting,
                errorText: state.fieldErrors['code'],
                onCompleted: (_) => _submit(),
              ),
              const SizedBox(height: SpdSpacing.s12),
              SpdResendTimer(
                seconds: 49,
                restartKey: state.justSent,
                onResend: () async {
                  final ok = await ref
                      .read(authControllerProvider.notifier)
                      .resendSignUpCode(widget.email);
                  if (!context.mounted) return;
                  showSpdError(
                    context,
                    ok
                        ? 'We sent another code to ${widget.email}.'
                        : ref.read(authControllerProvider).error ??
                              'Could not resend the code.',
                  );
                },
              ),
              const SizedBox(height: SpdSpacing.s48),
              SpdPrimaryButton(
                label: 'Continue',
                height: 54,
                isLoading: state.isSubmitting,
                onPressed: state.isSubmitting || !complete ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Rebuild as the code is typed so Continue enables at the right moment.
    _code.addListener(() => setState(() {}));
  }
}
