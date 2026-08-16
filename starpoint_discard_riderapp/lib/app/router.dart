import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/design_system/presentation/design_system_page.dart';

/// Route names, referenced by constant so a rename is a compile error rather
/// than a broken link discovered at runtime.
abstract final class Routes {
  static const designSystem = '/design-system';
}

/// Application router.
///
/// Slice 0 boots straight into the design system page, which proves the Figma
/// tokens, bundled fonts, Material Symbols and motion all resolve on device.
/// Slice 2 adds the auth gate and the real start destination in front of it.
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: Routes.designSystem,
    routes: [
      GoRoute(
        path: Routes.designSystem,
        name: 'designSystem',
        builder: (context, state) => const DesignSystemPage(app: 'Rider app'),
      ),
    ],
  );
});
