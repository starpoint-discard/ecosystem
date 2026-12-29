import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/router.dart';
import '../../../core/core.dart';
import '../domain/pickup_models.dart';
import 'manage_pickups_controller.dart';

/// Manage Pickups, and Request History behind the same screen.
///
/// Follows the Figma "Manage Pickups" frame: a search field at the top and a
/// list of cards each showing location, date and waste type. History is the
/// same list with the filter flipped, which is what the design implies by
/// having both tiles lead to a list of the same shape.
class ManagePickupsPage extends ConsumerStatefulWidget {
  const ManagePickupsPage({
    super.key,
    this.historyMode = false,
    this.embedded = false,
    this.scrollPadding,
  });

  /// History shows everything; the default shows only what is still live.
  final bool historyMode;

  /// Rendered inside the Pickups tab, which supplies its own heading and the
  /// Active / History switch. Without this the screen draws a second title and
  /// a back button that would pop the whole tab.
  final bool embedded;

  /// Keeps the last card clear of the floating navigation bar.
  final EdgeInsets? scrollPadding;

  @override
  ConsumerState<ManagePickupsPage> createState() => _ManagePickupsPageState();
}

class _ManagePickupsPageState extends ConsumerState<ManagePickupsPage> {
  final _search = TextEditingController();

  /// Filtering runs against loaded pages, but it still rebuilds a long list on
  /// every keystroke. Debouncing means one rebuild after typing stops rather
  /// than one per character, and keeps the shape ready for a server side search.
  final _debouncer = Debouncer();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      _debouncer.run(() {
        if (!mounted) return;
        setState(() => _query = _search.text.trim().toLowerCase());
      });
    });
  }

  @override
  void dispose() {
    // Cancelling first: a timer that fires into a disposed widget crashes.
    _debouncer.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Pickup> _filter(List<Pickup> all) {
    final query = _query;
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
    final paged = ref.watch(managePickupsProvider(!widget.historyMode));
    final controller = ref.read(
      managePickupsProvider(!widget.historyMode).notifier,
    );
    final list = _filter(paged.items);

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: IconButton(
                onPressed: () => context.pop(),
                icon: const Icon(Icons.arrow_back_ios_new),
                tooltip: 'Back',
              ),
              title: Text(
                widget.historyMode ? 'Request History' : 'Manage Pickups',
              ),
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
              prefix: Icon(Symbols.search, color: context.spd.textTertiary),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: context.spd.textPrimary,
              backgroundColor: context.spd.surface,
              onRefresh: controller.loadFirst,
              child: paged.isLoadingFirst
                  ? Center(
                      child: CircularProgressIndicator(
                        color: context.spd.textPrimary,
                      ),
                    )
                  : InfiniteScroll(
                      onLoadMore: controller.loadMore,
                      child: list.isEmpty
                          ? _Empty(
                              icon: paged.error != null
                                  ? Symbols.cloud_off
                                  : Symbols.inbox,
                              title: paged.error != null
                                  ? 'Could not load your pickups'
                                  : paged.items.isEmpty
                                  ? (widget.historyMode
                                        ? 'No history yet'
                                        : 'No active pickups')
                                  : 'Nothing matches that search',
                              body:
                                  paged.error ??
                                  (paged.items.isEmpty
                                      ? 'Book a pickup and it will appear here.'
                                      : 'Try a different reference or location.'),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.symmetric(
                                    horizontal: SpdSpacing.s20,
                                  ).add(
                                    widget.scrollPadding ??
                                        const EdgeInsets.only(
                                          bottom: SpdSpacing.s40,
                                        ),
                                  ),
                              // One extra row carries the paging footer.
                              itemCount: list.length + 1,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: SpdSpacing.s12),
                              itemBuilder: (context, index) {
                                if (index == list.length) {
                                  return _PagingFooter(state: paged);
                                }
                                return SpdFadeIn(
                                  delay: SpdMotion.stagger(index),
                                  child: _PickupCard(
                                    pickup: list[index],
                                    onTap: () => context.push(
                                      '${Routes.trackPickup}/${list[index].id}',
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Foot of the list: a spinner while a page loads, and nothing once the end is
/// reached, so the customer is never left wondering whether more is coming.
class _PagingFooter extends StatelessWidget {
  const _PagingFooter({required this.state});

  final PagedState<Pickup> state;

  @override
  Widget build(BuildContext context) {
    if (state.isLoadingMore) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: SpdSpacing.s20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: context.spd.textPrimary,
            ),
          ),
        ),
      );
    }
    if (state.error != null && state.items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SpdSpacing.s16),
        child: Text(
          state.error!,
          textAlign: TextAlign.center,
          style: SpdText.labelMedium.copyWith(color: context.spd.danger),
        ),
      );
    }
    return const SizedBox(height: SpdSpacing.s8);
  }
}

class _PickupCard extends StatelessWidget {
  const _PickupCard({required this.pickup, required this.onTap});

  final Pickup pickup;
  final VoidCallback onTap;

  // Takes the palette rather than reading a context, because a getter on a
  // widget has none of its own.
  Color _statusColour(SpdPalette p) => switch (pickup.status) {
    PickupStatus.completed => p.success,
    PickupStatus.cancelled || PickupStatus.failed => p.danger,
    PickupStatus.pending => p.warning,
    _ => p.info,
  };

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.spd.surface,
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
                        color: context.spd.textSecondary,
                      ),
                    ),
                    Text(
                      pickup.wasteTypeName,
                      style: SpdText.bodySmall.copyWith(
                        color: context.spd.textSecondary,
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
                      color: _statusColour(context.spd).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(SpdRadius.r9),
                    ),
                    child: Text(
                      pickup.status.label,
                      style: SpdText.labelSmall.copyWith(
                        color: _statusColour(context.spd),
                      ),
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
        Icon(icon, size: 56, color: context.spd.textTertiary),
        const SizedBox(height: SpdSpacing.s16),
        Text(title, textAlign: TextAlign.center, style: SpdText.headlineSmall),
        const SizedBox(height: SpdSpacing.s8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: SpdText.bodyMedium.copyWith(
            color: context.spd.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}
