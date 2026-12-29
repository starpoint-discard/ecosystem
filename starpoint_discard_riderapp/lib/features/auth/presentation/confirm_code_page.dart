import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import 'auth_controller.dart';

/// Confirmation code entry.
///
/// Follows the Figma "code" frame: the heading in 24/700, the explanation
/// beneath it, the code field and then the countdown. The design says four
/// digits delivered by SMS; Supabase will not issue a code shorter than six,
/// and the code arrives by email, so the copy says email and the field is six
/// wide.
///
/// The help block under the field is not decoration. Somebody reported having
/// to try several times before a code reached them, and this screen gave them
/// nothing to do about it: the address they had typed was in 12px grey, there
/// was no mention of a spam folder, and the only control was a resend that
/// pushes another message into the same queue. Of the three things that
/// actually explain a missing code, two are answerable right here.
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
      backgroundColor: context.spd.background,
      body: SafeArea(
        child: Padding(
          // Side padding was a hardcoded 38 traced from the fixed Figma
          // canvas; the token matches every other screen and the text scale.
          padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s24),
          child: ListView(
            children: [
              const SizedBox(height: SpdSpacing.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () => context.pop(),
                  icon: Icon(
                    Icons.arrow_back_ios_new,
                    color: context.spd.textPrimary,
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
                'We sent a ${AuthRepository.codeLength} digit code to',
                style: SpdText.bodyMedium.copyWith(
                  color: context.spd.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              // The address, legibly. It was set in 12px grey inside a longer
              // sentence, which is the worst place to put the one thing on
              // this screen the person needs to check: a typo in it is a
              // perfectly good reason for a code never to arrive, and it is
              // the reason they can fix themselves.
              Text(
                widget.email,
                style: SpdText.titleMedium.copyWith(
                  color: context.spd.textPrimary,
                ),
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
                // A cooldown, not a formality. Tapping resend repeatedly is
                // the first thing anyone does when a code does not arrive, and
                // every tap adds another message to the same queue, which with
                // a throttling relay is what makes the wait longer rather than
                // shorter.
                seconds: 45,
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
              const SizedBox(height: SpdSpacing.s32),
              SpdPrimaryButton(
                label: 'Continue',
                height: 54,
                isLoading: state.isSubmitting,
                onPressed: state.isSubmitting || !complete ? null : _submit,
              ),
              // Below the primary action, not above it. Most people have the
              // code in front of them and only need to type it, and a help
              // block placed first pushed Continue off the bottom of a 640
              // tall screen. Help that costs everybody else the main button is
              // not help.
              const SizedBox(height: SpdSpacing.s20),
              _NotArrived(
                email: widget.email,
                onChangeEmail: () => context.pop(),
              ),
              const SizedBox(height: SpdSpacing.s24),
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

/// What to do when the code has not come.
///
/// Three lines, in the order they are worth trying. The spam line is first
/// because it is the likeliest answer and the one nobody thinks of, and the
/// address is last because changing it means going back and starting again,
/// which is the most expensive of the three.
class _NotArrived extends StatelessWidget {
  const _NotArrived({required this.email, required this.onChangeEmail});

  final String email;
  final VoidCallback onChangeEmail;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Symbols.help, size: 18, fill: 1, color: p.info),
              const SizedBox(width: SpdSpacing.s8),
              Expanded(
                child: Text(
                  'Code not arrived?',
                  style: SpdText.titleSmall.copyWith(fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpdSpacing.s12),
          for (final line in const [
            'Check your spam or junk folder. It often lands there the first '
                'time we email you.',
            'It can take a minute. Resending too often makes it slower, not '
                'faster.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: SpdSpacing.s8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Nudged to the text's own line box, so the dot sits beside
                  // the first line rather than above it once the line wraps.
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.textTertiary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                  Expanded(
                    child: Text(
                      line,
                      style: SpdText.labelMedium.copyWith(
                        color: p.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: SpdSpacing.s4),
          // A real way out, rather than a line of advice. Someone who mistyped
          // their address can wait for a code forever.
          TextButton(
            onPressed: onChangeEmail,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 40),
              alignment: Alignment.centerLeft,
            ),
            child: Text(
              'Is $email wrong? Go back and change it',
              style: SpdText.labelLarge.copyWith(color: p.primary),
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}
