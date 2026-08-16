/// Build time configuration.
///
/// Values arrive through `--dart-define`, so no secret is ever committed and the
/// same binary can be pointed at another project by rebuilding. Only the Supabase
/// URL and anon key are needed: both are public by design, and every privileged
/// operation is guarded by row level security rather than by a hidden key.
///
/// Run with:
///   flutter run --dart-define-from-file=env.json
class SpdEnv {
  const SpdEnv._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase's publishable key. Safe to ship: it grants nothing on its own, and
  /// every table is gated by row level security.
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// Tile source for every map in both apps. OpenFreeMap serves OpenStreetMap
  /// data with no API key, no quota and no billing, and can be self-hosted if
  /// the project ever wants to stop depending on a third party.
  static const tileUrlTemplate = String.fromEnvironment(
    'SPD_TILE_URL',
    defaultValue: 'https://tiles.openfreemap.org/planet/{z}/{x}/{y}.png',
  );

  /// Forward and reverse geocoding. Nominatim is the OpenStreetMap service and
  /// is free to use within its usage policy, which requires a real identifying
  /// user agent on every request.
  static const nominatimBaseUrl = String.fromEnvironment(
    'SPD_NOMINATIM_URL',
    defaultValue: 'https://nominatim.openstreetmap.org',
  );

  /// Road routing for rider navigation. OSRM is open source and the FOSSGIS
  /// instance is free to use; self-hosting is a drop in replacement.
  static const osrmBaseUrl = String.fromEnvironment(
    'SPD_OSRM_URL',
    defaultValue: 'https://routing.openstreetmap.de/routed-car',
  );

  /// Sent to Nominatim and OSRM so operators can identify this traffic, which
  /// their usage policies require.
  static const userAgent = String.fromEnvironment(
    'SPD_USER_AGENT',
    defaultValue: 'StarpointDiscard/1.0 (support@starpointdiscard.com)',
  );

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// Fails loudly at startup rather than surfacing confusing auth errors later.
  static void assertConfigured() {
    if (isConfigured) return;
    throw StateError(
      'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY are not set. Run with '
      '--dart-define-from-file=env.json (see env.example.json).',
    );
  }
}
