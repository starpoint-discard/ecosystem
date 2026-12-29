import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart'
    show MapboxOptions;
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
    // There is no BuildContext this early and the stored preference has not
    // been read yet, so the platform's own brightness is the best guess
    // available. It is the right answer for the default mode, which follows the
    // system, and SpdSystemBars corrects it on the first frame for anyone who
    // has chosen otherwise. Guessing dark unconditionally, as this did, left a
    // light-mode phone with invisible status bar icons until the first route
    // with an app bar happened to fix them.
    SystemChrome.setSystemUIOverlayStyle(
      SpdTheme.overlayStyle(PlatformDispatcher.instance.platformBrightness),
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
    // surfaced rather than swallowed. This also asserts the whole build
    // configuration, the Mapbox token included.
    await initSupabase();

    // Set before the first MapWidget can be built. The SDK reads the token when
    // a map is created, so setting it later gives an empty map rather than an
    // error, and an empty map reads as "nothing here" rather than as broken.
    MapboxOptions.setAccessToken(SpdEnv.mapboxToken);

    // Resolved before the first frame so consumers read the cache
    // synchronously rather than awaiting it in the middle of a build.
    final preferences = await SharedPreferences.getInstance();

    runApp(
      ProviderScope(
        overrides: [
          localCacheProvider.overrideWithValue(LocalCache(preferences)),
          sharedPreferencesProvider.overrideWithValue(preferences),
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
