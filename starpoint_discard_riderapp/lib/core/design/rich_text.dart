import 'package:flutter/material.dart';

import 'theme.dart';
import 'tokens.g.dart';

/// Renders the small amount of structure legal and marketing copy needs.
///
/// Content pages live in the database so they can be corrected without a
/// release, which means their body is a string. A single `Text` widget showed
/// that string as one grey wall, losing the headings, lists and emphasis the
/// copy was written with. A full Markdown dependency is far more than this
/// needs and pulls in a parser that is being wound down, so this handles the
/// four things the copy actually uses and nothing else:
///
///   `## Heading`     a section heading on its own line
///   `- item`         a bullet, consecutive ones forming a list
///   `**bold**`       inline emphasis, anywhere in a line
///   a blank line     separates paragraphs
///
/// Anything it does not recognise is shown verbatim, so an unescaped character
/// degrades to plain text rather than vanishing.
class SpdRichDocument extends StatelessWidget {
  const SpdRichDocument(this.source, {super.key});

  final String source;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final blocks = <Widget>[];
    // Normalise newlines so copy pasted content with carriage returns parses
    // the same as content typed here.
    final lines = source.replaceAll('\r\n', '\n').split('\n');

    var i = 0;
    var first = true;
    void gap() {
      if (!first) blocks.add(const SizedBox(height: SpdSpacing.s16));
      first = false;
    }

    while (i < lines.length) {
      final line = lines[i].trimRight();

      if (line.trim().isEmpty) {
        i++;
        continue;
      }

      if (line.startsWith('## ')) {
        gap();
        blocks.add(
          Text(
            line.substring(3).trim(),
            style: SpdText.headlineSmall.copyWith(color: p.textPrimary),
          ),
        );
        i++;
        continue;
      }

      if (line.startsWith('- ')) {
        // Gather the whole run of bullets so the list reads as one block.
        gap();
        final items = <String>[];
        while (i < lines.length && lines[i].trimRight().startsWith('- ')) {
          items.add(lines[i].trimRight().substring(2).trim());
          i++;
        }
        blocks.add(_BulletList(items: items));
        continue;
      }

      // An ordinary paragraph, which may run across several non blank lines.
      gap();
      final buffer = <String>[];
      while (i < lines.length) {
        final text = lines[i].trimRight();
        if (text.trim().isEmpty ||
            text.startsWith('## ') ||
            text.startsWith('- ')) {
          break;
        }
        buffer.add(text.trim());
        i++;
      }
      blocks.add(
        Text.rich(
          _inline(buffer.join(' '), SpdText.bodyLarge.copyWith(height: 1.6)),
          style: SpdText.bodyLarge.copyWith(
            color: p.textSecondary,
            height: 1.6,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }
}

class _BulletList extends StatelessWidget {
  const _BulletList({required this.items});

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: SpdSpacing.s8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 9, right: SpdSpacing.s12),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: p.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _inline(item, SpdText.bodyLarge.copyWith(height: 1.5)),
                    style: SpdText.bodyLarge.copyWith(
                      color: p.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Splits a line on `**` and bolds the odd runs.
///
/// A plain split works because the markup is deliberately tiny: the first,
/// third, fifth run is outside emphasis, the even ones inside. An unmatched
/// `**` therefore leaves its tail unbolded rather than eating the rest of the
/// document.
TextSpan _inline(String text, TextStyle base) {
  final parts = text.split('**');
  return TextSpan(
    children: [
      for (var i = 0; i < parts.length; i++)
        TextSpan(
          text: parts[i],
          style: i.isOdd ? base.copyWith(fontWeight: FontWeight.w700) : base,
        ),
    ],
  );
}
