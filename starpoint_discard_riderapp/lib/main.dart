import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

import 'app/app.dart';
import 'app/bootstrap_failure_page.dart';

Future<void> main() async {
  // runZonedGuarded must own the binding it reports for, so initialisation and
  // runApp both happen inside the zone. Otherwise async errors escape unlogged.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      _report(details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _report(error, stack);
      return true;
    };

    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: SpdColors.background,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );

    await _start();
  }, (error, stack) => _report(error, stack));
}

/// Boots the app, and renders a screen whichever way it goes.
///
/// Nothing here may leave the process without a frame on screen. A startup
/// failure used to skip runApp entirely, which left the native splash up
/// indefinitely: it looked like a hang, told the user nothing, and told support
/// nothing either.
Future<void> _start() async {
  try {
    // Supabase is required, so a failure here ends the session and has to be
    // surfaced rather than swallowed.
    await initSupabase();

    // Resolved before the first frame so consumers read the cache
    // synchronously rather than awaiting it in the middle of a build.
    final preferences = await SharedPreferences.getInstance();

    runApp(
      ProviderScope(
        overrides: [
          localCacheProvider.overrideWithValue(LocalCache(preferences)),
        ],
        child: const StarpointRiderApp(),
      ),
    );
  } catch (error, stack) {
    _report(error, stack);
    runApp(
      BootstrapFailurePage(
        error: error,
        // Retrying re-runs the whole bootstrap, which is what a user wants
        // after connectivity comes back.
        onRetry: _start,
      ),
    );
  }
}

/// Single funnel for uncaught errors.
///
/// Slice 8 points this at a self hosted GlitchTip instance, which is Sentry
/// compatible and open source. Until then it logs, so nothing is silently lost.
void _report(Object error, StackTrace? stack) {
  if (kDebugMode) {
    debugPrint('Uncaught: $error\n$stack');
  }
}
