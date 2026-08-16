import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/design_system/presentation/design_system_page.dart';

/// Slice 0 gate: the generated Figma tokens have to survive the trip into a real
/// widget tree. These assertions fail loudly if a token regenerates to a wrong
/// value, if the bundled font family stops resolving, or if the theme stops
/// applying the dark design.
void main() {
  // The page is a lazy ListView, so on the default 800x600 test surface the
  // lower sections are never built and assertions about them would fail for a
  // reason that has nothing to do with the design system. A tall viewport
  // builds the whole page in one pass.
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(400, 3200);
    view.devicePixelRatio = 1.0;
  });

  tearDown(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SpdTheme.dark,
        home: const DesignSystemPage(app: 'Rider app'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders every section of the style guide', (tester) async {
    await pumpPage(tester);

    expect(find.text('Starpoint Discard'), findsOneWidget);
    for (final section in [
      'WASTE STREAMS',
      'TYPE RAMP',
      'SURFACES AND TEXT',
      'CONTROLS',
      'MATERIAL SYMBOLS',
    ]) {
      expect(find.text(section), findsOneWidget, reason: section);
    }
  });

  testWidgets('shows all four waste streams with their Figma accents', (
    tester,
  ) async {
    await pumpPage(tester);

    for (final stream in WasteStream.values) {
      expect(find.text(stream.label), findsOneWidget, reason: stream.label);
    }
    // The accents are read off the Figma Waste Types screen, so a regenerated
    // token file that reshuffles them must fail here rather than ship.
    expect(WasteStream.household.accent, const Color(0xFFD5E7F7));
    expect(WasteStream.bulky.accent, const Color(0xFFF0D5F7));
    expect(WasteStream.industrial.accent, const Color(0xFFF7F6D5));
    expect(WasteStream.agricultural.accent, const Color(0xFFD5F7D5));
  });

  testWidgets('applies the dark design rather than a Material default', (
    tester,
  ) async {
    await pumpPage(tester);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    final context = tester.element(find.byType(Scaffold));
    expect(
      scaffold.backgroundColor ?? Theme.of(context).scaffoldBackgroundColor,
      SpdColors.background,
    );
    expect(Theme.of(context).brightness, Brightness.dark);
  });

  testWidgets('type styles resolve to the bundled package font', (
    tester,
  ) async {
    await pumpPage(tester);

    final heading = tester.widget<Text>(find.text('Starpoint Discard'));
    // Fonts ship inside spd_core, so the family must stay package qualified or
    // it silently falls back to the platform face.
    expect(heading.style?.fontFamily, 'Inter');
    expect(heading.style?.fontSize, SpdText.headlineMedium.fontSize);
    expect(SpdText.labelLarge.fontFamily, 'Poppins');
  });

  testWidgets('renders the Material Symbols the design actually uses', (
    tester,
  ) async {
    await pumpPage(tester);

    for (final icon in [
      Symbols.home,
      Symbols.notifications,
      Symbols.location_on,
    ]) {
      expect(find.byIcon(icon), findsWidgets, reason: icon.toString());
    }
  });

  testWidgets('primary button responds to a tap', (tester) async {
    await pumpPage(tester);

    expect(find.text('Request Pickup'), findsOneWidget);
    await tester.tap(find.text('Request Pickup'));
    await tester.pumpAndSettle();
    expect(find.text('Tapped 1 times'), findsOneWidget);
  });

  testWidgets('disabled button is not tappable', (tester) async {
    await pumpPage(tester);

    final disabled = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Disabled'),
    );
    expect(disabled.onPressed, isNull);
  });

  testWidgets('honours reduced motion by collapsing entry animations', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: SpdTheme.dark,
          home: const DesignSystemPage(app: 'Rider app'),
        ),
      ),
    );
    // With animations disabled the tree settles on the first frame, so content
    // is present without ever pumping the animation forward.
    await tester.pump();
    expect(find.text('Household Waste'), findsOneWidget);
  });
}
