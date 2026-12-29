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

  /// Mapbox public access token, used by the Maps SDK and the Directions API.
  ///
  /// A `pk.*` token is safe to ship: it is scoped to public read of Mapbox
  /// services and is what the SDK expects. Note that it must NOT be used as
  /// Maven credentials for the Android SDK download: the artifacts are public,
  /// and supplying a public token there is rejected with HTTP 403 and breaks the
  /// build. Many guides still tell you to set MAPBOX_DOWNLOADS_TOKEN or
  /// SDK_REGISTRY_TOKEN. Do not.
  static const mapboxToken = String.fromEnvironment('MAPBOX_PUBLIC_TOKEN');

  /// Base style. Mapbox Standard carries the 3D basemap and accepts the
  /// configuration that tints it to the brand palette, which is what stops the
  /// map looking like stock Mapbox.
  static const mapboxStyle = String.fromEnvironment(
    'SPD_MAPBOX_STYLE',
    defaultValue: 'mapbox://styles/mapbox/standard',
  );

  /// Identifies this client to the services it calls. Mapbox authenticates by
  /// token, so this is courtesy rather than a requirement now.
  static const userAgent = String.fromEnvironment(
    'SPD_USER_AGENT',
    defaultValue: 'StarpointDiscard/1.0 (support@starpointdiscard.com)',
  );

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty &&
      supabasePublishableKey.isNotEmpty &&
      mapboxToken.isNotEmpty;

  /// Fails loudly at startup rather than surfacing confusing errors later.
  ///
  /// The map token is checked here, not lazily at the first map, because a
  /// missing one does not throw: it renders an empty map, and an empty map reads
  /// as "no data here" rather than as a broken build.
  static void assertConfigured() {
    if (isConfigured) return;
    final missing = <String>[
      if (supabaseUrl.isEmpty) 'SUPABASE_URL',
      if (supabasePublishableKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
      if (mapboxToken.isEmpty) 'MAPBOX_PUBLIC_TOKEN',
    ];
    throw StateError(
      '${missing.join(', ')} not set. Run with '
      '--dart-define-from-file=env.json (see env.example.json).',
    );
  }
}
