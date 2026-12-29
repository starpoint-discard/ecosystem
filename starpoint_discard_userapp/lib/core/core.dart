/// This app's foundation: design system, Supabase wiring, geo stack and auth.
///
/// Each app owns a complete copy of this rather than sharing a package, so the
/// folder can be built, released or handed over on its own with no sibling
/// checkout. The generated files (tokens.g.dart, assets.g.dart) are written into
/// both apps by tools/figma-sync, so the design layer cannot drift; only the
/// hand written files below are genuinely duplicated.
library;

export 'auth/auth_models.dart';
export 'auth/auth_repository.dart';
export 'core/env.dart';
export 'core/result.dart';
export 'data/local_cache.dart';
export 'data/paging.dart';
export 'data/supabase_bootstrap.dart';
export 'design/assets.g.dart';
export 'design/catalogue_assets.dart';
export 'design/rich_text.dart';
export 'design/glass.dart';
export 'design/maneuver.dart';
export 'design/map.dart';
export 'design/motion.dart';
export 'design/onboarding_art.dart';
export 'design/nav_bar.dart';
export 'design/shell_chrome.dart';
export 'design/theme.dart';
export 'design/theme_mode.dart';
export 'design/tokens.g.dart';
export 'design/widgets.dart';
export 'geo/address_field.dart';
export 'geo/geo_models.dart';
export 'geo/geo_service.dart';
export 'geo/navigation_engine.dart';
