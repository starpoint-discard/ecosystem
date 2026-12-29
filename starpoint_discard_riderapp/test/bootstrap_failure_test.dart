import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/app/bootstrap_failure_page.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Startup must always put a frame on screen.
///
/// The app previously called `initSupabase()` before `runApp`, so any failure
/// there meant `runApp` was never reached and the native splash stayed up
/// forever. On device that looked like a hang: no message, no retry, and
/// nothing for support to work from. These tests pin the replacement behaviour.
void main() {
  testWidgets('renders rather than leaving a blank splash', (tester) async {
    await tester.pumpWidget(
      BootstrapFailurePage(error: Exception('boom'), onRetry: () {}),
    );
    await tester.pump();

    // The specific text matters less than the fact that something rendered.
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('names a configuration mistake instead of blaming the network', (
    tester,
  ) async {
    await tester.pumpWidget(
      BootstrapFailurePage(
        error: StateError(
          'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY are not set.',
        ),
        onRetry: () {},
      ),
    );
    await tester.pump();

    expect(find.text('This build is not configured'), findsOneWidget);
    // Telling a developer to check their connection when the build has no
    // configuration sends them looking in the wrong place entirely.
    expect(find.textContaining('dart-define-from-file'), findsWidgets);
  });

  testWidgets('treats anything else as a connection problem', (tester) async {
    await tester.pumpWidget(
      BootstrapFailurePage(
        error: Exception('Failed host lookup'),
        onRetry: () {},
      ),
    );
    await tester.pump();

    expect(find.text('Could not start'), findsOneWidget);
    expect(find.textContaining('Check your connection'), findsOneWidget);
  });

  testWidgets('shows the raw error so support has something to go on', (
    tester,
  ) async {
    await tester.pumpWidget(
      BootstrapFailurePage(
        error: Exception('Connection refused on port 443'),
        onRetry: () {},
      ),
    );
    await tester.pump();

    expect(
      find.textContaining('Connection refused on port 443'),
      findsOneWidget,
    );
  });

  testWidgets('retry actually re-runs the bootstrap', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      BootstrapFailurePage(
        error: Exception('offline'),
        onRetry: () => retries++,
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(retries, 1);
  });

  // The page installs its own MaterialApp, so it cannot read the theme from a
  // context above it, and it is reached on a bootstrap failure, which includes
  // the case where SharedPreferences never loaded and the stored preference
  // cannot be read at all. The platform's brightness is the one signal
  // available, and this used to be pinned to dark instead, which put a near
  // black failure screen in front of a light-mode phone.
  for (final brightness in Brightness.values) {
    testWidgets('uses the app theme, following a $brightness platform', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(
        BootstrapFailurePage(error: Exception('x'), onRetry: () {}),
      );
      await tester.pump();

      final context = tester.element(find.byType(Scaffold));
      // A failure screen that looks like a different app reads as a crash, so
      // it has to be one of our two themes and not a Material default.
      expect(Theme.of(context).brightness, brightness);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        SpdTheme.paletteFor(brightness).background,
      );
      // Which also has to be a palette we authored, rather than whatever
      // Material would have picked.
      expect(
        Theme.of(context).scaffoldBackgroundColor,
        SpdTheme.paletteFor(brightness).background,
      );
    });
  }
}
