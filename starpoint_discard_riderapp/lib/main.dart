import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

import 'app/app.dart';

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

    await initSupabase();

    // Resolved before the first frame so every consumer reads the cache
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
  }, (error, stack) => _report(error, stack));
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
