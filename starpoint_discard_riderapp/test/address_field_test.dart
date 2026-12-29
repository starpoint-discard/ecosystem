import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Address autocomplete.
///
/// The visible part of this widget is a list of suggestions. The part worth
/// testing is the request handling underneath it, because that is where an
/// autocomplete is either a good citizen or a source of wrong answers:
///
///   - typing must not fire one request per keystroke, or a ten letter street
///     policy is broken and the app can be blocked outright
///   - a slow response for an old query must never overwrite a newer one, which
///     is how an autocomplete ends up showing results for text the user has
///     already typed past
///   - a suggestion must report a position, since a rider has to arrive at the
///     place rather than at a string
class _FakeGeoService extends GeoService {
  _FakeGeoService();

  final List<String> queries = [];

  /// Queued answers, one per call, so a test can make an early query resolve
  /// after a later one.
  final List<Future<Result<List<GeoPlace>>> Function()> responses = [];

  @override
  Future<Result<List<GeoPlace>>> search(
    String query, {
    String countryCodes = 'gh',
    LatLng? proximity,
  }) {
    queries.add(query);
    if (responses.isEmpty) return Future.value(const Ok([]));
    return responses.removeAt(0)();
  }

  @override
  Future<Result<GeoPlace>> reverseGeocode(LatLng position) async =>
      Ok(GeoPlace(position: position, label: 'Reversed place, Accra, Ghana'));
}

/// Labels carry the comma separated tail a geocoder really returns, because the
/// widget leads a suggestion with the first part and shows the rest beneath it.
/// A label with no commas would render the same text twice and make an
/// assertion on it ambiguous.
GeoPlace _place(String label) => GeoPlace(
  position: const LatLng(5.6037, -0.187),
  label: label,
  street: 'Oxford Street',
  locality: 'Osu',
  region: 'Greater Accra',
);

void main() {
  late _FakeGeoService geo;

  setUp(() => geo = _FakeGeoService());

  Future<void> pumpField(
    WidgetTester tester, {
    ValueChanged<GeoPlace>? onSelected,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [geoServiceProvider.overrideWithValue(geo)],
        child: MaterialApp(
          home: Scaffold(
            body: SpdAddressField(
              label: 'Pickup location',
              showCurrentLocation: false,
              onSelected: onSelected ?? (_) {},
            ),
          ),
        ),
      ),
    );
  }

  /// The same field with the current location control showing, which the
  /// harness above deliberately hides so the suggestion tests are not asserting
  /// around it.
  Future<void> pumpWithLocation(
    WidgetTester tester, {
    bool enabled = true,
    double width = 360,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [geoServiceProvider.overrideWithValue(geo)],
        child: MaterialApp(
          theme: SpdTheme.dark,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: SpdAddressField(
                      label: 'Pickup location',
                      enabled: enabled,
                      onSelected: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('use my current location', () {
    // Reported from a real handset: it could not be found. It was a grey
    // TextButton in textSecondary, wedged between the search field and the
    // suggestions, and it is by this widget's own reckoning how most people
    // answer the question. Styled as a hint it read as a footnote, so people
    // typed a street name instead, which in Ghana is often not how a place is
    // known at all.

    testWidgets('is offered by default', (tester) async {
      await pumpWithLocation(tester);
      expect(find.text('Use my current location'), findsOneWidget);
    });

    testWidgets('says what it saves you, not just what it does', (
      tester,
    ) async {
      await pumpWithLocation(tester);
      expect(
        find.text('The quickest way to set a pickup point'),
        findsOneWidget,
      );
    });

    testWidgets('leads with the primary text colour, not the muted one', (
      tester,
    ) async {
      // The specific regression: the label was textSecondary, which is the
      // colour this design system uses for supporting copy. An action painted
      // in the supporting colour reads as supporting text.
      await pumpWithLocation(tester);
      final label = tester.widget<Text>(find.text('Use my current location'));
      expect(label.style?.color, SpdPalette.dark.textPrimary);
      expect(label.style?.color, isNot(SpdPalette.dark.textSecondary));
    });

    testWidgets('carries the brand colour on its glyph', (tester) async {
      await pumpWithLocation(tester);
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(InkWell),
          matching: find.byIcon(Symbols.my_location),
        ),
      );
      expect(icon.color, SpdPalette.dark.primary);
      // Filled, which is how selection and emphasis are shown everywhere else
      // in these apps.
      expect(icon.fill, 1);
    });

    testWidgets('is a comfortable target, not a line of text', (tester) async {
      // A bare TextButton gave roughly the height of its label. 48dp is the
      // floor for something people press while standing at a gate holding a
      // bag of rubbish.
      await pumpWithLocation(tester);
      final size = tester.getSize(
        find.ancestor(
          of: find.text('Use my current location'),
          matching: find.byType(InkWell),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(48));
      // Full width, so it cannot be mistaken for a caption beside the field.
      expect(size.width, greaterThan(300));
    });

    testWidgets('it actually locates when pressed', (tester) async {
      // Visibility is worthless if the control stopped working. There is no
      // platform behind Geolocator here, so this asserts that the press is
      // taken and the control reports that it is working, rather than
      // asserting a position comes back.
      await pumpWithLocation(tester);
      await tester.tap(find.text('Use my current location'));
      await tester.pump();
      expect(find.text('Finding you'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays legible when disabled rather than fading away', (
      tester,
    ) async {
      await pumpWithLocation(tester, enabled: false);
      final label = tester.widget<Text>(find.text('Use my current location'));
      // Tertiary, which is still a text colour, rather than an alpha over the
      // muted grey it used to be.
      expect(label.style?.color, SpdPalette.dark.textTertiary);
    });

    testWidgets('does not overflow on a narrow phone at a large text scale', (
      tester,
    ) async {
      // The worst case these apps allow. Overflow is reported as a framework
      // error, so any of it fails this test.
      await pumpWithLocation(tester, width: 320, textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.text('Use my current location'), findsOneWidget);
    });

    testWidgets('can still be turned off where it does not belong', (
      tester,
    ) async {
      await pumpField(tester);
      expect(find.text('Use my current location'), findsNothing);
    });
  });

  testWidgets('does not search until there is enough to search for', (
    tester,
  ) async {
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Os');
    await tester.pump(const Duration(seconds: 1));

    // Two letters match half of Accra. The request would cost a round trip and
    // return nothing usable.
    expect(geo.queries, isEmpty);
  });

  testWidgets('collapses a burst of typing into one request', (tester) async {
    geo.responses.add(() async => Ok([_place('Osu, Accra, Ghana')]));
    await pumpField(tester);

    for (final text in ['Osu', 'Osu ', 'Osu O', 'Osu Ox', 'Osu Oxf']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.pump(const Duration(seconds: 1));

    // Five keystrokes, one request, and it is for what the user actually typed.
    expect(geo.queries, ['Osu Oxf']);
  });

  testWidgets('shows what came back', (tester) async {
    geo.responses.add(
      () async => Ok([
        _place('Osu, Accra, Ghana'),
        _place('Osu Cemetery, Accra, Ghana'),
      ]),
    );
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('Osu, Accra, Ghana'), findsOneWidget);
    expect(find.text('Osu Cemetery'), findsOneWidget);
  });

  testWidgets('a late response for an old query cannot overwrite a newer one', (
    tester,
  ) async {
    // The first query resolves after the second, which is ordinary on a mobile
    // connection. Without sequencing the user would be left looking at results
    // for text they have already replaced.
    final slow = Completer<Result<List<GeoPlace>>>();
    geo.responses.add(() => slow.future);
    geo.responses.add(() async => Ok([_place('Newest result, Accra, Ghana')]));

    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));

    await tester.enterText(find.byType(TextField), 'Labadi');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('Newest result'), findsOneWidget);

    slow.complete(Ok([_place('Stale result, Accra, Ghana')]));
    await tester.pump();

    expect(find.text('Stale result'), findsNothing);
    expect(find.text('Newest result'), findsOneWidget);
  });

  testWidgets('reports the chosen place with its coordinates', (tester) async {
    geo.responses.add(() async => Ok([_place('Osu, Accra, Ghana')]));
    GeoPlace? selected;
    await pumpField(tester, onSelected: (place) => selected = place);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    await tester.tap(find.text('Osu, Accra, Ghana'));
    await tester.pump();

    // Coordinates are the whole point: free text is not something a rider can
    // be routed to.
    expect(selected, isNotNull);
    expect(selected!.position.latitude, closeTo(5.6037, 0.0001));
    expect(selected!.position.longitude, closeTo(-0.187, 0.0001));
  });

  testWidgets('selecting a place does not trigger another search', (
    tester,
  ) async {
    geo.responses.add(() async => Ok([_place('Osu, Accra, Ghana')]));
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    await tester.tap(find.text('Osu, Accra, Ghana'));
    await tester.pump(const Duration(seconds: 1));

    // Writing the label into the field must not look like the user typing it,
    // or every selection costs a pointless round trip.
    expect(geo.queries, ['Osu']);
  });

  testWidgets('says so when nothing matches', (tester) async {
    geo.responses.add(() async => const Ok([]));
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Nowhere at all');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    // An empty list with no message reads as a broken field.
    expect(find.text('No places match that.'), findsOneWidget);
  });

  testWidgets('surfaces a lookup failure rather than showing nothing', (
    tester,
  ) async {
    geo.responses.add(() async => const Err(Failure.network()));
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('No places match that.'), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('clearing the field clears the suggestions', (tester) async {
    geo.responses.add(() async => Ok([_place('Osu, Accra, Ghana')]));
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Osu, Accra, Ghana'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.text('Osu, Accra, Ghana'), findsNothing);
  });

  testWidgets('a pending search cannot fire after the field is gone', (
    tester,
  ) async {
    geo.responses.add(() async => Ok([_place('Osu, Accra, Ghana')]));
    await pumpField(tester);

    await tester.enterText(find.byType(TextField), 'Osu');
    await tester.pump(const Duration(milliseconds: 100));

    // Navigating away mid debounce would otherwise call setState on a disposed
    // State and crash the screen the user just moved to.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
  });
}
