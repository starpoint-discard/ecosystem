import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_userapp/core/core.dart';

/// The content renderer turns the small markup legal copy uses into widgets.
///
/// Content pages are stored as a string in the database so they can be edited
/// without a release. A single `Text` widget showed that string as one grey
/// wall; this renderer gives back the headings, bullets and emphasis the copy
/// was written with. The cases below pin the four constructs it supports and,
/// as much, that unrecognised input degrades to plain text rather than being
/// dropped.
Future<void> _pump(WidgetTester tester, String source) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: SpdTheme.dark,
      home: Scaffold(body: SpdRichDocument(source)),
    ),
  );
  await tester.pump();
}

/// The text of every Text widget the document produced, flattened.
List<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .toList();

void main() {
  testWidgets('a heading is rendered larger than body copy', (tester) async {
    await _pump(tester, '## Key Features\n\nSome ordinary copy here.');

    final heading = tester.renderObject<RenderParagraph>(
      find.text('Key Features'),
    );
    final body = tester.renderObject<RenderParagraph>(
      find.text('Some ordinary copy here.'),
    );
    expect(
      heading.text.style!.fontSize,
      greaterThan(body.text.style!.fontSize!),
    );
  });

  testWidgets('each bullet becomes its own line', (tester) async {
    await _pump(
      tester,
      '- Convenient Waste Scheduling\n- Smart Sorting\n- Eco-Friendly Disposal',
    );

    expect(find.text('Convenient Waste Scheduling'), findsOneWidget);
    expect(find.text('Smart Sorting'), findsOneWidget);
    expect(find.text('Eco-Friendly Disposal'), findsOneWidget);
  });

  testWidgets('bold runs inside a paragraph are weighted up', (tester) async {
    await _pump(tester, 'Introducing **Star Point Discard**, the app.');

    final paragraph = tester.renderObject<RenderParagraph>(
      find.textContaining('Introducing'),
    );
    final weights = <FontWeight?>[];
    paragraph.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').isNotEmpty) {
        weights.add(span.style?.fontWeight);
      }
      return true;
    });
    // The emphasised run is heavier than the surrounding text.
    expect(weights, contains(FontWeight.w700));
    expect(weights.any((w) => w != FontWeight.w700), isTrue);
  });

  testWidgets('a blank line separates paragraphs', (tester) async {
    await _pump(tester, 'First paragraph.\n\nSecond paragraph.');

    expect(find.text('First paragraph.'), findsOneWidget);
    expect(find.text('Second paragraph.'), findsOneWidget);
  });

  testWidgets('lines of one paragraph are joined, not stacked', (tester) async {
    await _pump(tester, 'a line\nand its continuation');

    // One paragraph, so the two source lines become one run of text.
    expect(find.text('a line and its continuation'), findsOneWidget);
  });

  testWidgets('an unmatched marker does not eat the rest of the text', (
    tester,
  ) async {
    await _pump(tester, 'this has one **marker only and keeps going');

    final joined = _texts(tester).join(' ');
    expect(joined, contains('marker only and keeps going'));
  });

  testWidgets('plain text with no markup still renders', (tester) async {
    await _pump(tester, 'Just a sentence, nothing special.');
    expect(find.text('Just a sentence, nothing special.'), findsOneWidget);
  });
}
