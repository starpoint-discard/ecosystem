import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';

/// Manage Pickups, and Request History behind the same screen.
///
/// Follows the Figma "Manage Pickups" frame: a search field at the top and a
/// list of cards each showing location, date and waste type. History is the
/// same list with the filter flipped, which is what the design implies by
/// having both tiles lead to a list of the same shape.
class ManagePickupsPage extends ConsumerStatefulWidget {
  const ManagePickupsPage({super.key, this.historyMode = false});

  /// History shows everything; the default shows only what is still live.
  final bool historyMode;

  @override
  ConsumerState<ManagePickupsPage> createState() => _ManagePickupsPageState();
}

class _ManagePickupsPageState extends ConsumerState<ManagePickupsPage> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Pickup> _filter(List<Pickup> all) {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return all;
    return all
        .where(
          (p) =>
              p.reference.toLowerCase().contains(query) ||
              p.addressSummary.toLowerCase().contains(query) ||
              p.wasteTypeName.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final pickups = ref.watch(myPickupsProvider(!widget.historyMode));

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: Text(widget.historyMode ? 'Request History' : 'Manage Pickups'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SpdSpacing.s20,
              SpdSpacing.s8,
              SpdSpacing.s20,
              SpdSpacing.s16,
            ),
            child: SpdTextField(
              label: '',
              hint: 'Search for pickup request',
              controller: _search,
              prefix: const Icon(Symbols.search, color: SpdColors.textTertiary),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: SpdColors.textPrimary,
              backgroundColor: SpdColors.surface,
              onRefresh: () async => ref.invalidate(myPickupsProvider),
              child: pickups.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    color: SpdColors.textPrimary,
                  ),
                ),
                error: (error, _) => _Empty(
                  icon: Symbols.cloud_off,
                  title: 'Could not load your pickups',
                  body: error is Failure
                      ? error.message
                      : 'Pull down to try again.',
                ),
                data: (all) {
                  final list = _filter(all);
                  if (list.isEmpty) {
                    return _Empty(
                      icon: Symbols.inbox,
                      title: all.isEmpty
                          ? (widget.historyMode
                                ? 'No history yet'
                                : 'No active pickups')
                          : 'Nothing matches that search',
                      body: all.isEmpty
                          ? 'Book a pickup and it will appear here.'
                          : 'Try a different reference or location.',
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      SpdSpacing.s20,
                      0,
                      SpdSpacing.s20,
                      SpdSpacing.s40,
                    ),
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: SpdSpacing.s12),
                    itemBuilder: (context, index) => SpdFadeIn(
                      delay: SpdMotion.stagger(index),
                      child: _PickupCard(
                        pickup: list[index],
                        onTap: () => context.push(
                          '${Routes.trackPickup}/${list[index].id}',
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickupCard extends StatelessWidget {
  const _PickupCard({required this.pickup, required this.onTap});

  final Pickup pickup;
  final VoidCallback onTap;

  Color get _statusColor => switch (pickup.status) {
    PickupStatus.completed => SpdColors.success,
    PickupStatus.cancelled || PickupStatus.failed => SpdColors.danger,
    PickupStatus.pending => SpdColors.warning,
    _ => SpdColors.info,
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        child: Padding(
          padding: const EdgeInsets.all(SpdSpacing.s16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pickup.addressSummary.isEmpty
                          ? pickup.reference
                          : pickup.addressSummary,
                      style: SpdText.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: SpdSpacing.s4),
                    Text(
                      DateFormat('dd/MM/yyyy').format(pickup.scheduledFor),
                      style: SpdText.bodySmall.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                    ),
                    Text(
                      pickup.wasteTypeName,
                      style: SpdText.bodySmall.copyWith(
                        color: SpdColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SpdSpacing.s8,
                      vertical: SpdSpacing.s4,
                    ),
                    decoration: BoxDecoration(
                      color: _statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(SpdRadius.r9),
                    ),
                    child: Text(
                      pickup.status.label,
                      style: SpdText.labelSmall.copyWith(color: _statusColor),
                    ),
                  ),
                  const SizedBox(height: SpdSpacing.s8),
                  Text(
                    'GHc${pickup.totalPrice.toStringAsFixed(2)}',
                    style: SpdText.titleMedium.copyWith(fontSize: 16),
                  ),
                ],
              ),
            ],
          ),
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
    // Scrollable so pull to refresh still works when the list is empty.
    return ListView(
      padding: const EdgeInsets.all(SpdSpacing.s32),
      children: [
        const SizedBox(height: SpdSpacing.s48),
        Icon(icon, size: 56, color: SpdColors.textTertiary),
        const SizedBox(height: SpdSpacing.s16),
        Text(title, textAlign: TextAlign.center, style: SpdText.headlineSmall),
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
    );
  }
}
