import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_userapp/core/core.dart';

/// The bin photos exist, are declared, and are reachable by slug.
///
/// The booking screen shows a product photo for each bin size, keyed by the
/// catalogue `slug`. A mapping that names a file the bundle does not carry
/// throws at runtime the moment the picker builds, which is exactly the kind
/// of break a test should catch before a device does. `rootBundle.load`
/// succeeds only for an asset that is both declared in pubspec and present on
/// disk, so it proves both at once.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The four sizes the seed ships. A fifth added later without a photo is fine
  // by design (the picker falls back to an icon), but these four must resolve.
  const seeded = ['small', 'medium', 'large', 'skip'];

  test('every seeded bin size has a photo', () {
    for (final slug in seeded) {
      expect(
        SpdCatalogueAssets.bin(slug),
        isNotNull,
        reason: 'no photo mapped for "$slug"',
      );
    }
  });

  test('each mapped photo is a bundled, loadable asset', () async {
    for (final entry in SpdCatalogueAssets.binBySlug.entries) {
      final bytes = await rootBundle.load(entry.value);
      expect(
        bytes.lengthInBytes,
        greaterThan(0),
        reason: '${entry.value} for "${entry.key}" is empty or missing',
      );
    }
  });

  test('an unknown slug falls back rather than throwing', () {
    expect(SpdCatalogueAssets.bin('there_is_no_such_bin'), isNull);
  });
}
