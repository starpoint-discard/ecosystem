import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Text must not wrap or clip inside controls that cannot grow.
///
/// Labels were breaking mid phrase and then clipping: "Complete Request" became
/// "Complete" over "Request" inside a fixed height button, and only the first
/// line survived. The cause was `SpdPrimaryButton` rendering at 20px, which is
/// unusually large for a button, with no `maxLines` and no overflow rule, so
/// the theme's own 16px was the outlier rather than the norm.
///
/// These tests pin the rule rather than individual screens: a short label stays
/// on one line and gives up size instead of shape. They run at the worst case
/// this app allows, which is a 320dp wide screen at the 1.3 text scale the app
/// clamps to, because that is where the wrapping actually showed up.
const _narrow = Size(320, 640);

/// A label longer than anything currently in either app, so the rule is tested
/// rather than the current copy. If someone adds a longer button label later,
/// the widget still has to cope.
const _longLabel = 'Save and use this address';

Widget _host(Widget child, {double width = 320}) => MediaQuery(
  data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
  child: MaterialApp(
    theme: SpdTheme.dark,
    home: Scaffold(
      body: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  ),
);

void main() {
  setUp(() {
    // Overflow is reported as a framework error, so any test below that trips
    // one fails loudly rather than quietly painting a clipped label.
  });

  Future<void> pumpAt(
    WidgetTester tester,
    Widget widget, {
    double? width,
  }) async {
    tester.view.physicalSize = _narrow;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(widget, width: width ?? 320));
    await tester.pump();
  }

  group('SpdFittedLabel', () {
    testWidgets('keeps a long label on one line', (tester) async {
      await pumpAt(tester, const SpdFittedLabel(_longLabel));

      final text = tester.widget<Text>(find.text(_longLabel));
      expect(text.maxLines, 1);
      expect(text.softWrap, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays inside a width far too small for it', (tester) async {
      // 90dp cannot fit this string at any sensible size, so if the label were
      // allowed to wrap or to keep its width this would overflow.
      await pumpAt(tester, const SpdFittedLabel(_longLabel), width: 90);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(SpdFittedLabel)).width, lessThan(91));
    });

    testWidgets('does not blow up a short label to fill the space', (
      tester,
    ) async {
      // scaleDown only ever shrinks. A stat value that grew to fill its card
      // would look like a different type ramp on every screen.
      await pumpAt(tester, const SpdFittedLabel('OK'), width: 300);

      final size = tester.getSize(find.text('OK'));
      expect(size.width, lessThan(100));
    });
  });

  group('SpdPrimaryButton', () {
    testWidgets('a long label neither wraps nor overflows', (tester) async {
      // The exact regression. This label is the longest in the user app and
      // used to break onto a second line inside a fixed height button.
      await pumpAt(
        tester,
        const SpdPrimaryButton(label: _longLabel, onPressed: _noop),
      );

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.text(_longLabel)).maxLines,
        1,
        reason: 'a button label that wraps is a button label that clips',
      );
    });

    testWidgets('survives the short 48dp button used on plan cards', (
      tester,
    ) async {
      await pumpAt(
        tester,
        const SpdPrimaryButton(
          label: 'Selected, not paid',
          height: 48,
          onPressed: _noop,
        ),
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders its label at the theme button size, not larger', (
      tester,
    ) async {
      await pumpAt(
        tester,
        const SpdPrimaryButton(label: 'Request', onPressed: _noop),
      );

      // 20px was the root cause. The theme's own button style is 16.
      final style = tester.widget<Text>(find.text('Request')).style;
      expect(style?.fontSize, SpdText.titleMedium.fontSize);
    });

    testWidgets('still shows the spinner rather than the label when loading', (
      tester,
    ) async {
      await pumpAt(
        tester,
        const SpdPrimaryButton(
          label: 'Request',
          isLoading: true,
          onPressed: _noop,
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('SpdToggleRow', () {
    testWidgets('a long label fits beside the switch', (tester) async {
      // This row gives the label about 224dp next to a Switch, and
      // "Security and Privacy Policy" broke to a second line inside it.
      await pumpAt(
        tester,
        SpdToggleRow(
          label: 'Security and Privacy Policy',
          value: true,
          onChanged: (_) {},
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Text>(find.text('Security and Privacy Policy')).maxLines,
        1,
      );
    });

    testWidgets('the label stays left aligned once it has shrunk', (
      tester,
    ) async {
      // scaleDown centres by default, which would drift the label away from
      // the edge it lines up with everywhere else on the form.
      await pumpAt(
        tester,
        SpdToggleRow(label: 'Short', value: false, onChanged: (_) {}),
      );

      final label = tester.getTopLeft(find.text('Short'));
      final row = tester.getTopLeft(find.byType(SpdToggleRow));
      expect(label.dx - row.dx, lessThan(2));
    });
  });

  group('SpdSocialButton', () {
    testWidgets('a longer provider name does not overflow the fixed width', (
      tester,
    ) async {
      // The button is a hard 190dp with an unflexed row, so this used to be a
      // straight RenderFlex overflow rather than a wrap.
      await pumpAt(
        tester,
        SpdSocialButton(
          label: 'Continue with Google',
          iconAsset: SpdAssets.iconGoogle,
          onPressed: () {},
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}

void _noop() {}
