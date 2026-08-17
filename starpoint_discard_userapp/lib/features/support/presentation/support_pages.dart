import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../../shell/presentation/app_shell.dart';
import '../data/support_repository.dart';
import '../domain/support_models.dart';

/// Notifications.
///
/// Rows arrive over Realtime, so the list updates while it is open. Everything
/// is marked read on open, which is what a notification centre is for; there is
/// no separate "mark all read" to hunt for.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    // After the first frame so the unread styling is visible for a moment
    // rather than clearing before the list has even been drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(supportRepositoryProvider).markRead();
    });
  }

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationsProvider);

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        // No back button: this is a tab root, so there is nothing beneath it
        // to return to. go_router hides its automatic one for the same reason.
        automaticallyImplyLeading: false,
        title: const Text('Notifications'),
      ),
      body: notifications.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => _Empty(
          icon: Symbols.cloud_off,
          title: 'Could not load notifications',
          body: error is Failure ? error.message : 'Try again in a moment.',
        ),
        data: (list) => list.isEmpty
            ? const _Empty(
                icon: Symbols.notifications,
                title: 'Nothing yet',
                body:
                    'Updates about your pickups and payments will appear here.',
              )
            : ListView.separated(
                // Clears the floating navigation bar.
                padding: const EdgeInsets.symmetric(
                  horizontal: SpdSpacing.s20,
                  vertical: SpdSpacing.s20,
                ).add(spdShellScrollPadding(context)),
                itemCount: list.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: SpdSpacing.s12),
                itemBuilder: (context, index) => SpdFadeIn(
                  delay: SpdMotion.stagger(index),
                  child: _NotificationCard(notification: list[index]),
                ),
              ),
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification});

  final AppNotification notification;

  (IconData, Color) get _mark => switch (notification.category) {
    NotificationCategory.pickup => (Symbols.local_shipping, SpdColors.info),
    NotificationCategory.payment => (Symbols.payments, SpdColors.success),
    NotificationCategory.subscription => (
      Symbols.workspace_premium,
      SpdColors.warning,
    ),
    NotificationCategory.account => (Symbols.person, SpdColors.textSecondary),
    NotificationCategory.promo => (Symbols.campaign, SpdColors.categoryBulky),
    NotificationCategory.general => (Symbols.info, SpdColors.textSecondary),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, colour) = _mark;
    final pickupId = notification.pickupId;

    return Material(
      color: SpdColors.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r15),
      child: InkWell(
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        onTap: pickupId == null
            ? null
            : () => context.push('${Routes.trackPickup}/$pickupId'),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: colour, size: 24),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notification.title,
                            style: SpdText.titleSmall.copyWith(
                              // Unread is carried by weight rather than a dot,
                              // which stays legible at any text scale.
                              fontWeight: notification.isRead
                                  ? FontWeight.w500
                                  : FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          notification.ageLabel,
                          style: SpdText.labelSmall.copyWith(
                            color: SpdColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    if (notification.body.isNotEmpty) ...[
                      const SizedBox(height: SpdSpacing.s4),
                      Text(
                        notification.body,
                        style: SpdText.bodySmall.copyWith(
                          color: SpdColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Report an Issue Form.
///
/// Follows the Figma "RIF" frame: the title, the explanation, the prompt
/// "Please describe the issue you are experiencing:" and a Send action.
class ReportIssuePage extends ConsumerStatefulWidget {
  const ReportIssuePage({super.key, this.pickupId});

  /// Set when reporting from a specific pickup, so support has the context.
  final String? pickupId;

  @override
  ConsumerState<ReportIssuePage> createState() => _ReportIssuePageState();
}

class _ReportIssuePageState extends ConsumerState<ReportIssuePage> {
  final _subject = TextEditingController();
  final _body = TextEditingController();
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    setState(() => _isSending = true);

    final result = await ref
        .read(supportRepositoryProvider)
        .reportIssue(
          subject: _subject.text,
          body: _body.text,
          pickupId: widget.pickupId,
        );
    if (!mounted) return;
    setState(() => _isSending = false);

    switch (result) {
      case Ok(:final value):
        ref.invalidate(issuesProvider);
        showSpdError(context, 'Thanks. Your report is ${value.reference}.');
        context.pop();
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final issues = ref.watch(issuesProvider);

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Report an Issue Form'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          SpdSpacing.s24,
          SpdSpacing.s8,
          SpdSpacing.s24,
          SpdSpacing.s40,
        ),
        children: [
          Text(
            'Please use this form to report any issues you are experiencing',
            style: SpdText.bodyMedium.copyWith(
              fontSize: 15,
              color: SpdColors.textSecondary,
            ),
          ),
          const SizedBox(height: SpdSpacing.s24),
          SpdTextField(
            label: 'Subject',
            hint: 'What is this about?',
            controller: _subject,
            enabled: !_isSending,
          ),
          const SizedBox(height: SpdSpacing.s20),
          Text(
            'Please describe the issue you are experiencing:',
            style: SpdText.titleSmall.copyWith(fontSize: 16),
          ),
          const SizedBox(height: SpdSpacing.s8),
          TextField(
            controller: _body,
            enabled: !_isSending,
            maxLines: 8,
            style: SpdText.bodyLarge.copyWith(color: SpdColors.textPrimary),
            cursorColor: SpdColors.textPrimary,
            decoration: InputDecoration(
              hintText: 'Tell us what happened',
              filled: true,
              fillColor: SpdColors.neutral850,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SpdRadius.r15),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SpdRadius.r15),
                borderSide: const BorderSide(color: SpdColors.textPrimary),
              ),
            ),
          ),
          const SizedBox(height: SpdSpacing.s24),
          SpdPrimaryButton(
            label: 'Send',
            isLoading: _isSending,
            onPressed: _body.text.trim().isEmpty || _isSending ? null : _send,
          ),
          if ((issues.valueOrNull ?? const []).isNotEmpty) ...[
            const SizedBox(height: SpdSpacing.s32),
            Text(
              'Your reports',
              style: SpdText.headlineSmall.copyWith(fontSize: 20),
            ),
            const SizedBox(height: SpdSpacing.s12),
            for (final issue in issues.value!)
              Padding(
                padding: const EdgeInsets.only(bottom: SpdSpacing.s12),
                child: Container(
                  padding: const EdgeInsets.all(SpdSpacing.s16),
                  decoration: BoxDecoration(
                    color: SpdColors.surface,
                    borderRadius: BorderRadius.circular(SpdRadius.r15),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              issue.subject.isEmpty
                                  ? issue.reference
                                  : issue.subject,
                              style: SpdText.titleSmall,
                            ),
                          ),
                          Text(
                            issue.status.label,
                            style: SpdText.labelMedium.copyWith(
                              color: issue.status == IssueStatus.resolved
                                  ? SpdColors.success
                                  : SpdColors.warning,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SpdSpacing.s4),
                      Text(
                        issue.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: SpdText.bodySmall.copyWith(
                          color: SpdColors.textSecondary,
                        ),
                      ),
                      if (issue.resolution != null) ...[
                        const SizedBox(height: SpdSpacing.s8),
                        Text(
                          issue.resolution!,
                          style: SpdText.bodySmall.copyWith(
                            color: SpdColors.success,
                          ),
                        ),
                      ],
                      const SizedBox(height: SpdSpacing.s4),
                      Text(
                        DateFormat('d MMM yyyy').format(issue.createdAt),
                        style: SpdText.labelSmall.copyWith(
                          color: SpdColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Waste Types reference.
///
/// Follows the Figma frame: one card per stream with its tint swatch above the
/// name and the explanatory copy beneath. Both the copy and the tint come from
/// `waste_types`, so the reference screen and the booking screen can never
/// disagree about what a stream is or what colour it uses.
class WasteTypesPage extends ConsumerWidget {
  const WasteTypesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = ref.watch(wasteTypeInfoProvider);

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Waste Types'),
      ),
      body: types.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => _Empty(
          icon: Symbols.cloud_off,
          title: 'Could not load waste types',
          body: error is Failure ? error.message : 'Try again in a moment.',
        ),
        data: (list) => ListView.separated(
          padding: const EdgeInsets.all(SpdSpacing.s20),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: SpdSpacing.s20),
          itemBuilder: (context, index) {
            final type = list[index];
            final accent = Color(
              int.parse(type.accentColor.replaceFirst('#', 'ff'), radix: 16),
            );
            return SpdFadeIn(
              delay: SpdMotion.stagger(index),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(SpdRadius.r15),
                    ),
                    child: Icon(
                      Symbols.delete_forever,
                      size: 56,
                      color: SpdColors.background.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s12),
                  Text(
                    type.name,
                    style: SpdText.headlineSmall.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: SpdSpacing.s4),
                  Text(
                    type.description,
                    style: SpdText.bodySmall.copyWith(
                      color: SpdColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SpdSpacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: SpdColors.textTertiary),
            const SizedBox(height: SpdSpacing.s16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: SpdText.headlineSmall,
            ),
            const SizedBox(height: SpdSpacing.s8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: SpdText.bodyMedium.copyWith(
                color: SpdColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
