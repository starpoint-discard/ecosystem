/// Photographs for the catalogue.
///
/// Hand authored rather than generated, because these are real product shots
/// the operator supplied, not Figma layers, so `assets.g.dart` never knows
/// about them. Keyed by the catalogue `slug` so the database stays the source
/// of truth for which bins exist: a new bin size without a photo here simply
/// falls back to an icon, it does not break.
abstract final class SpdCatalogueAssets {
  /// The bin photos, trimmed and squared onto a near white tile so they read
  /// as one set. See `SpdColors` for the tile colour the picker draws behind
  /// them, which is chosen to match.
  static const Map<String, String> binBySlug = {
    'small': 'assets/images/bin_small.png',
    'medium': 'assets/images/bin_medium.png',
    'large': 'assets/images/bin_large.png',
    'skip': 'assets/images/bin_skip.png',
  };

  /// The photo for a bin slug, or null when there is not one.
  static String? bin(String slug) => binBySlug[slug];

  /// The tile colour the photos were composited onto, so the card behind them
  /// is seamless. A near white, the same in both themes on purpose: a product
  /// shot reads best on a light ground, and a dark card behind a white studio
  /// background would show a bright rectangle.
  static const int binTile = 0xFFF7F9F8;
}
