import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:starpoint_discard_userapp/core/core.dart';

import 'router.dart';

/// Root of the customer app.
///
/// Theme mode comes from [spdThemeModeProvider], which defaults to following
/// the system and remembers an explicit choice on the handset. The Figma design
/// is dark, and dark is still what most of this product looks like, but a phone
/// set to light at midday is a stated preference and overriding it is not ours
/// to do.
class StarpointUserApp extends ConsumerWidget {
  const StarpointUserApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Starpoint Discard',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: SpdTheme.light,
      darkTheme: SpdTheme.dark,
      themeMode: ref.watch(spdThemeModeProvider),
      builder: (context, child) {
        // Clamp text scaling so a very large system setting cannot break the
        // fixed 360x800 layouts the design is built on, while still honouring
        // the user's preference within a usable range.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(
              minScaleFactor: 0.85,
              maxScaleFactor: 1.3,
            ),
          ),
          // Inside the builder, so it reads the theme MaterialApp resolved
          // rather than the one above it. Outside, `Theme.of` would return the
          // default and the status bar would never change.
          child: SpdSystemBars(child: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}
