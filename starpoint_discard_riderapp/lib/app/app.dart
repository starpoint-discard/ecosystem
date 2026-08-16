import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

import 'router.dart';

/// Root of the rider app.
///
/// Theme mode follows the system while defaulting to dark, because the Figma
/// design is dark: 126 of its 134 screens sit on [SpdColors.background].
class StarpointRiderApp extends ConsumerWidget {
  const StarpointRiderApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Starpoint Discard Rider',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: SpdTheme.light,
      darkTheme: SpdTheme.dark,
      themeMode: ThemeMode.dark,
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
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
