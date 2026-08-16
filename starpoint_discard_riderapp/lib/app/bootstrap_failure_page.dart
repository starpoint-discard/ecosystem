import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core.dart';

/// Shown when the app could not start.
///
/// The app must always render something. Previously a failure during startup
/// meant `runApp` was never reached, so the native splash stayed on screen
/// forever with no explanation and no way out. An infinite splash is the worst
/// possible failure mode: it looks like a hang, gives the user nothing to act
/// on, and gives support nothing to go on either.
class BootstrapFailurePage extends StatelessWidget {
  const BootstrapFailurePage({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final VoidCallback onRetry;

  /// Configuration problems are a developer mistake, not something a user can
  /// fix, so they are named explicitly rather than dressed up as a network
  /// blip that retrying might clear.
  bool get _isConfigurationError =>
      error is StateError && '$error'.contains('SUPABASE_');

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: SpdTheme.dark,
      home: Scaffold(
        backgroundColor: SpdColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(SpdSpacing.s32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isConfigurationError
                        ? Icons.build_outlined
                        : Icons.cloud_off,
                    size: 56,
                    color: SpdColors.textTertiary,
                  ),
                  const SizedBox(height: SpdSpacing.s24),
                  Text(
                    _isConfigurationError
                        ? 'This build is not configured'
                        : 'Could not start',
                    textAlign: TextAlign.center,
                    style: SpdText.headlineMedium.copyWith(fontSize: 24),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  Text(
                    _isConfigurationError
                        ? 'Run the app with its configuration file:\n\n'
                              'flutter run --dart-define-from-file=env.json\n\n'
                              'Copy env.example.json to env.json first.'
                        : 'Check your connection and try again.',
                    textAlign: TextAlign.center,
                    style: SpdText.bodyMedium.copyWith(
                      color: SpdColors.textSecondary,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s24),
                  // The raw message is kept, quietly. It is what makes a
                  // support conversation short.
                  Container(
                    padding: const EdgeInsets.all(SpdSpacing.s12),
                    decoration: BoxDecoration(
                      color: SpdColors.surface,
                      borderRadius: BorderRadius.circular(SpdRadius.r12),
                    ),
                    child: SelectableText(
                      '$error',
                      style: SpdText.labelSmall.copyWith(
                        color: SpdColors.textTertiary,
                      ),
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s24),
                  SpdPrimaryButton(label: 'Try again', onPressed: onRetry),
                  if (_isConfigurationError) ...[
                    const SizedBox(height: SpdSpacing.s12),
                    TextButton(
                      onPressed: () => Clipboard.setData(
                        const ClipboardData(
                          text: 'flutter run --dart-define-from-file=env.json',
                        ),
                      ),
                      child: const Text('Copy the command'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
