/// Shared foundation for the Starpoint Discard user and rider apps.
///
/// Holds everything both apps must agree on: the design system generated from
/// Figma, Supabase wiring and error mapping, the geo stack, and the domain
/// primitives. Keeping these here is what stops the two apps drifting apart.
library;

export 'src/core/env.dart';
export 'src/core/result.dart';
export 'src/data/supabase_bootstrap.dart';
export 'src/design/motion.dart';
export 'src/design/theme.dart';
export 'src/design/tokens.g.dart';
export 'src/geo/geo_models.dart';
export 'src/geo/geo_service.dart';
