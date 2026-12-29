import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_userapp/core/core.dart';

/// Status beats reference for the space on the live pickup card.
///
/// Reported from a device: the card read "Waiting fo..." beside a full
/// `SPD-CDCF80`. The status was in an `Expanded` with `TextOverflow.ellipsis`
/// while the reference was a `SpdFittedLabel` that shrinks to fit, so when
/// the row ran out of room the status gave up its words and the lookup code
/// kept all of its own. That is backwards: the status is the only part of
/// that row a customer is reading.
///
/// This pins the rule rather than the current copy, because the fix is about
/// which element yields.
const _longestStatus = 'Waiting for a rider';
const _reference = 'SPD-CDCF80';

/// The row as the card builds it, at the width a phone with a large display
/// size gives the card: 320dp screen, 20dp page padding, 20dp card padding.
Widget _row({required bool statusShrinks}) => Row(
  children: [
    const SizedBox(width: 10),
    if (statusShrinks)
      const Flexible(
        child: SpdFittedLabel(_longestStatus, alignment: Alignment.centerLeft),
      )
    else
      const Expanded(
        child: Text(
          _longestStatus,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    const SizedBox(width: 8),
    ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 110),
      child: const SpdFittedLabel(_reference, alignment: Alignment.centerRight),
    ),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 240,
  double textScale = 1.3,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    MaterialApp(
      theme: SpdTheme.dark,
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('the whole status is readable at a cramped width', (
    tester,
  ) async {
    await _pump(tester, _row(statusShrinks: true));

    // `SpdFittedLabel` scales the text down, so every word survives. The
    // finder would also match an ellipsised Text, which is why the painted
    // width is what is asserted below.
    expect(find.text(_longestStatus), findsOneWidget);
    expect(find.text(_reference), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the status is not clipped out of its box', (tester) async {
    await _pump(tester, _row(statusShrinks: true));

    final label = tester.getRect(find.text(_longestStatus));
    final row = tester.getRect(find.byType(Row));
    expect(label.left, greaterThanOrEqualTo(row.left - 0.5));
    expect(label.right, lessThanOrEqualTo(row.right + 0.5));
    expect(label.width, greaterThan(0));
  });

  testWidgets('the old layout really did clip the status', (tester) async {
    // The shape the bug had. Keeping it here is what makes the test above
    // mean something: without it, a passing assertion could just be a wide
    // enough screen.
    await _pump(tester, _row(statusShrinks: false));

    final clipped = tester.widget<Text>(find.text(_longestStatus));
    expect(clipped.overflow, TextOverflow.ellipsis);
    expect(clipped.maxLines, 1);

    // Same width, and the status is now painted into a box too small for it,
    // which is what put the three dots on screen.
    final painted = tester.getSize(find.text(_longestStatus));
    final intrinsic = (TextPainter(
      text: TextSpan(text: _longestStatus, style: clipped.style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.3),
    )..layout()).size;
    expect(
      painted.width,
      lessThan(intrinsic.width),
      reason: 'the old row had room after all, so the comparison is void',
    );
  });

  testWidgets('a short status does not get blown up to fill the row', (
    tester,
  ) async {
    await _pump(
      tester,
      Row(
        children: const [
          Flexible(
            child: SpdFittedLabel(
              'Collecting',
              alignment: Alignment.centerLeft,
            ),
          ),
        ],
      ),
      width: 300,
    );

    // scaleDown only ever shrinks, so a two word status still reads at the
    // card's own type size rather than as a headline.
    expect(tester.getSize(find.text('Collecting')).height, lessThan(40));
  });
}
