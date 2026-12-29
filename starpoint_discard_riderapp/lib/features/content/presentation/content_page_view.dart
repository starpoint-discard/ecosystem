import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/core.dart';

/// One editable content page: terms, privacy, About Us or Learn More.
///
/// The body comes from `content_pages` in the database rather than being
/// compiled in, so legal copy can be corrected without shipping a release. The
/// Figma legal screens are a title, an effective date and a long body, which is
/// exactly this shape.
final contentPageProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, slug) async {
      final client = ref.watch(supabaseClientProvider);
      return client
          .from('content_pages')
          .select('slug, title, body, version, updated_at')
          .eq('slug', slug)
          .maybeSingle();
    });

class ContentPageView extends ConsumerWidget {
  const ContentPageView({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(contentPageProvider(slug));

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: Text(page.valueOrNull?['title'] as String? ?? ''),
      ),
      body: page.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.spd.textPrimary),
        ),
        error: (error, _) => _Message(
          text: error is Failure ? error.message : 'Could not load this page.',
          onRetry: () => ref.invalidate(contentPageProvider(slug)),
        ),
        data: (row) {
          if (row == null) {
            return const _Message(text: 'That page is not available yet.');
          }
          final updated = row['updated_at'] as String?;
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              SpdSpacing.s24,
              SpdSpacing.s8,
              SpdSpacing.s24,
              SpdSpacing.s48,
            ),
            children: [
              Text(row['title'] as String, style: SpdText.headlineMedium),
              if (updated != null) ...[
                const SizedBox(height: SpdSpacing.s4),
                Text(
                  'Last updated ${_shortDate(updated)}',
                  style: SpdText.labelMedium.copyWith(
                    color: context.spd.textTertiary,
                  ),
                ),
              ],
              const SizedBox(height: SpdSpacing.s20),
              // The body is stored with a little structure (headings, bullets,
              // emphasis) so legal and marketing copy reads as a document
              // rather than one grey wall of text.
              SpdRichDocument(row['body'] as String),
            ],
          );
        },
      ),
    );
  }
}

/// A plain "14 Nov 2026" from an ISO timestamp, so a reader can see how current
/// the copy is. Parse failures fall back to the raw date rather than crashing a
/// legal screen over a formatting detail.
String _shortDate(String iso) {
  final when = DateTime.tryParse(iso);
  if (when == null) return iso;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = when.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SpdSpacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: SpdSpacing.s16),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
