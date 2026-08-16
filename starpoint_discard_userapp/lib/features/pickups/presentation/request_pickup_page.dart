import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';
import 'manage_pickups_controller.dart';
import 'request_pickup_controller.dart';

/// Request a pickup.
///
/// Follows the Figma "Request for Pickup" frame (node 21:104, 360x1574): a
/// search bar at 38,73 sized 280x52, the map at 38,148 sized 280x392 with a
/// radius of 43, the resolved address beneath it, then Waste type, Pickup
/// Time/Date and Bin Size as 284 wide dropdowns, the Pick and Wash option, the
/// payment choices, and the Request button at the foot.
class RequestPickupPage extends ConsumerStatefulWidget {
  const RequestPickupPage({super.key});

  @override
  ConsumerState<RequestPickupPage> createState() => _RequestPickupPageState();
}

class _RequestPickupPageState extends ConsumerState<RequestPickupPage> {
  final _mapController = MapController();

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(requestPickupControllerProvider);
    final catalogue = ref.watch(catalogueProvider);
    final addresses = ref.watch(addressesProvider);

    // Preselecting the default address means the common case needs no taps.
    ref.listen(addressesProvider, (_, next) {
      final list = next.valueOrNull;
      if (list == null || list.isEmpty) return;
      if (ref.read(requestPickupControllerProvider).address != null) return;
      ref
          .read(requestPickupControllerProvider.notifier)
          .selectAddress(list.first);
    });

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Request Pickup'),
      ),
      body: catalogue.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: SpdColors.textPrimary),
        ),
        error: (error, _) => _ErrorView(
          message: error is Failure
              ? error.message
              : 'Could not load the catalogue.',
          onRetry: () => ref.invalidate(catalogueProvider),
        ),
        data: (data) => ListView(
          padding: const EdgeInsets.fromLTRB(
            38,
            SpdSpacing.s8,
            38,
            SpdSpacing.s40,
          ),
          children: [
            _AddressPicker(
              addresses: addresses,
              selected: state.address,
              mapController: _mapController,
              onSelect: (a) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectAddress(a),
            ),
            const SizedBox(height: SpdSpacing.s24),
            _Dropdown<WasteType>(
              label: 'Waste type',
              hint: 'Select waste type',
              value: state.wasteType,
              items: data.wasteTypes,
              labelOf: (w) => w.name,
              leadingOf: (w) => _StreamDot(color: _parseHex(w.accentColor)),
              onSelected: (w) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectWasteType(w),
            ),
            const SizedBox(height: SpdSpacing.s16),
            _ScheduleField(
              value: state.scheduledFor,
              onSelected: (when) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectSchedule(when),
            ),
            const SizedBox(height: SpdSpacing.s16),
            _Dropdown<BinSize>(
              label: 'Bin Size',
              hint: 'Select bin size',
              value: state.binSize,
              items: data.binSizes,
              labelOf: (b) => b.name,
              onSelected: (b) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectBinSize(b),
            ),
            const SizedBox(height: SpdSpacing.s24),
            for (final addon in data.addons)
              _RadioRow(
                label: addon.name,
                subtitle: 'GHS ${addon.price.toStringAsFixed(2)}',
                selected: state.selectedAddonIds.contains(addon.id),
                isCheckbox: true,
                onTap: () => ref
                    .read(requestPickupControllerProvider.notifier)
                    .toggleAddon(addon.id),
              ),
            const SizedBox(height: SpdSpacing.s24),
            Text(
              'Select payment method',
              style: SpdText.headlineSmall.copyWith(fontSize: 20),
            ),
            const SizedBox(height: SpdSpacing.s8),
            for (final method in PaymentMethod.values)
              _RadioRow(
                label: method.label,
                selected: state.paymentMethod == method,
                onTap: () => ref
                    .read(requestPickupControllerProvider.notifier)
                    .selectPaymentMethod(method),
              ),
            const SizedBox(height: SpdSpacing.s24),
            _QuoteSummary(state: state),
            const SizedBox(height: SpdSpacing.s24),
            SpdPrimaryButton(
              label: 'Request',
              isLoading: state.isSubmitting,
              onPressed: state.canSubmit ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final pickup = await ref
        .read(requestPickupControllerProvider.notifier)
        .submit();
    if (!mounted) return;

    if (pickup == null) {
      final error = ref.read(requestPickupControllerProvider).error;
      if (error != null) showSpdError(context, error);
      return;
    }
    // Refresh the lists the home and manage screens read so the new booking is
    // there when the user arrives rather than one pull-to-refresh later.
    ref.invalidate(managePickupsProvider);
    showSpdError(context, 'Pickup ${pickup.reference} booked.');
    context.pop(pickup);
  }
}

Color _parseHex(String hex) =>
    Color(int.parse(hex.replaceFirst('#', 'ff'), radix: 16));

class _StreamDot extends StatelessWidget {
  const _StreamDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 19,
    height: 19,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Search bar, map and the resolved address, as one block.
class _AddressPicker extends ConsumerWidget {
  const _AddressPicker({
    required this.addresses,
    required this.selected,
    required this.mapController,
    required this.onSelect,
  });

  final AsyncValue<List<Address>> addresses;
  final Address? selected;
  final MapController mapController;
  final ValueChanged<Address> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final centre = selected?.position ?? const LatLng(5.556, -0.1969);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SearchBar(
          text: selected?.label ?? 'Select pickup location',
          onTap: () => _showAddressSheet(context, ref),
        ),
        const SizedBox(height: SpdSpacing.s24),
        SizedBox(
          height: 392,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(43),
            child: Stack(
              children: [
                SpdMap(
                  centre: centre,
                  controller: mapController,
                  markers: selected == null ? const [] : [spdPinMarker(centre)],
                  interactive: true,
                ),
                Positioned(
                  right: SpdSpacing.s16,
                  bottom: SpdSpacing.s24,
                  child: SpdMapControls(
                    controller: mapController,
                    onRecentre: selected == null
                        ? null
                        : () => mapController.move(centre, 16),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: SpdSpacing.s16),
        addresses.when(
          loading: () => Text(
            'Loading your addresses...',
            style: SpdText.bodySmall.copyWith(color: SpdColors.textTertiary),
          ),
          error: (error, _) => Text(
            error is Failure ? error.message : 'Could not load your addresses.',
            style: SpdText.bodySmall.copyWith(color: SpdColors.danger),
          ),
          data: (list) => list.isEmpty
              ? _AddFirstAddress(onAdd: () => _showAddressSheet(context, ref))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected?.summary ?? 'Choose where to collect from',
                      style: SpdText.titleMedium.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: SpdSpacing.s4),
                    Text(
                      selected?.digitalAddress ?? 'Digital Address',
                      style: SpdText.bodyMedium.copyWith(
                        fontSize: 15,
                        color: SpdColors.textSecondary,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _showAddressSheet(BuildContext context, WidgetRef ref) async {
    final list = addresses.valueOrNull ?? const <Address>[];
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: SpdColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s24,
            0,
            SpdSpacing.s24,
            SpdSpacing.s24,
          ),
          children: [
            Text('Pickup location', style: SpdText.headlineSmall),
            const SizedBox(height: SpdSpacing.s16),
            for (final address in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  address.isDefault ? Symbols.home : Symbols.location_on,
                  color: SpdColors.textPrimary,
                ),
                title: Text(address.label, style: SpdText.titleSmall),
                subtitle: Text(
                  address.summary,
                  style: SpdText.bodySmall.copyWith(
                    color: SpdColors.textSecondary,
                  ),
                ),
                trailing: selected?.id == address.id
                    ? const Icon(
                        Symbols.check_circle,
                        fill: 1,
                        color: SpdColors.success,
                      )
                    : null,
                onTap: () {
                  onSelect(address);
                  Navigator.of(sheetContext).pop();
                },
              ),
            if (list.isEmpty)
              Text(
                'You have no saved addresses yet.',
                style: SpdText.bodyMedium.copyWith(
                  color: SpdColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SpdColors.neutral850,
      borderRadius: BorderRadius.circular(SpdRadius.r15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: SpdSpacing.s12),
              const Icon(
                Symbols.search,
                color: SpdColors.textTertiary,
                size: 24,
              ),
              const SizedBox(width: SpdSpacing.s16),
              Expanded(
                child: Text(
                  text,
                  style: SpdText.labelLarge.copyWith(
                    color: SpdColors.textTertiary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: SpdSpacing.s12),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddFirstAddress extends StatelessWidget {
  const _AddFirstAddress({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No saved addresses',
          style: SpdText.titleMedium.copyWith(fontSize: 16),
        ),
        const SizedBox(height: SpdSpacing.s4),
        Text(
          'Add where we should collect from to continue.',
          style: SpdText.bodyMedium.copyWith(
            fontSize: 15,
            color: SpdColors.textSecondary,
          ),
        ),
        const SizedBox(height: SpdSpacing.s12),
        OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Symbols.add_location_alt, size: 20),
          label: const Text('Add an address'),
        ),
      ],
    );
  }
}

/// Label above a 284 wide tappable field, matching the Figma dropdown.
class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.hint,
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onSelected,
    this.leadingOf,
  });

  final String label;
  final String hint;
  final T? value;
  final List<T> items;
  final String Function(T) labelOf;
  final Widget Function(T)? leadingOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: SpdText.headlineSmall.copyWith(fontSize: 20)),
        const SizedBox(height: SpdSpacing.s8),
        Material(
          color: SpdColors.neutral850,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          child: InkWell(
            borderRadius: BorderRadius.circular(SpdRadius.r15),
            onTap: items.isEmpty ? null : () => _open(context),
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: SpdSpacing.s20),
                  if (value != null && leadingOf != null) ...[
                    leadingOf!(value as T),
                    const SizedBox(width: SpdSpacing.s12),
                  ],
                  Expanded(
                    child: Text(
                      value == null ? hint : labelOf(value as T),
                      style: SpdText.titleLarge.copyWith(
                        fontSize: 20,
                        color: value == null
                            ? SpdColors.textTertiary
                            : SpdColors.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(
                    Symbols.arrow_drop_down,
                    color: SpdColors.textPrimary,
                    size: 32,
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _open(BuildContext context) async {
    final chosen = await showModalBottomSheet<T>(
      context: context,
      backgroundColor: SpdColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s24,
            0,
            SpdSpacing.s24,
            SpdSpacing.s24,
          ),
          children: [
            Text(label, style: SpdText.headlineSmall),
            const SizedBox(height: SpdSpacing.s8),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: leadingOf?.call(item),
                title: Text(labelOf(item), style: SpdText.titleSmall),
                onTap: () => Navigator.of(sheetContext).pop(item),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) onSelected(chosen);
  }
}

class _ScheduleField extends StatelessWidget {
  const _ScheduleField({required this.value, required this.onSelected});

  final DateTime? value;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final formatted = value == null
        ? '00:00am -dd/mm/yyyy'
        : DateFormat('h:mma - dd/MM/yyyy').format(value!).toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pickup Time/Date',
          style: SpdText.headlineSmall.copyWith(fontSize: 20),
        ),
        const SizedBox(height: SpdSpacing.s8),
        Material(
          color: SpdColors.neutral850,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          child: InkWell(
            borderRadius: BorderRadius.circular(SpdRadius.r15),
            onTap: () => _pick(context),
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: SpdSpacing.s20),
                  Expanded(
                    child: Text(
                      formatted,
                      style: SpdText.titleLarge.copyWith(
                        fontSize: 20,
                        color: value == null
                            ? SpdColors.textTertiary
                            : SpdColors.textPrimary,
                      ),
                    ),
                  ),
                  const Icon(
                    Symbols.arrow_drop_down,
                    color: SpdColors.textPrimary,
                    size: 32,
                  ),
                  const SizedBox(width: SpdSpacing.s8),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    // Half an hour of notice matches min_pickup_notice_minutes in app_settings.
    final earliest = now.add(const Duration(minutes: 30));

    final date = await showDatePicker(
      context: context,
      initialDate: earliest,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (date == null || !context.mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(earliest),
    );
    if (time == null) return;

    final chosen = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    // The database refuses a time in the past, so catch it here with a clearer
    // message than a constraint violation.
    if (chosen.isBefore(now)) {
      if (context.mounted) {
        showSpdError(context, 'Choose a time in the future.');
      }
      return;
    }
    onSelected(chosen);
  }
}

/// Circular selector matching the 19px ellipses in the Figma frame.
class _RadioRow extends StatelessWidget {
  const _RadioRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.isCheckbox = false,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool isCheckbox;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SpdRadius.r12),
        child: Padding(
          // Vertical padding brings the row to a 48 target even though the
          // marker in the design is only 19 across.
          padding: const EdgeInsets.symmetric(
            vertical: SpdSpacing.s12,
            horizontal: SpdSpacing.s8,
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: SpdMotion.resolve(context, SpdMotion.fast),
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  shape: isCheckbox ? BoxShape.rectangle : BoxShape.circle,
                  borderRadius: isCheckbox ? BorderRadius.circular(4) : null,
                  border: Border.all(color: SpdColors.textPrimary, width: 2),
                  color: selected ? SpdColors.textPrimary : Colors.transparent,
                ),
                child: selected
                    ? const Icon(
                        Symbols.check,
                        size: 13,
                        color: SpdColors.background,
                      )
                    : null,
              ),
              const SizedBox(width: SpdSpacing.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: SpdText.headlineSmall.copyWith(fontSize: 20),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: SpdText.labelMedium.copyWith(
                          color: SpdColors.textSecondary,
                        ),
                      ),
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

/// The running total, straight from the database.
class _QuoteSummary extends StatelessWidget {
  const _QuoteSummary({required this.state});
  final RequestPickupState state;

  @override
  Widget build(BuildContext context) {
    if (!state.canQuote) return const SizedBox.shrink();

    Widget row(String label, double amount, {bool emphasise = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: SpdSpacing.s4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: emphasise
                    ? SpdText.titleMedium.copyWith(fontSize: 16)
                    : SpdText.bodyMedium.copyWith(
                        fontSize: 15,
                        color: SpdColors.textSecondary,
                      ),
              ),
              Text(
                'GHS ${amount.toStringAsFixed(2)}',
                style: emphasise
                    ? SpdText.titleMedium.copyWith(fontSize: 16)
                    : SpdText.bodyMedium.copyWith(
                        fontSize: 15,
                        color: SpdColors.textSecondary,
                      ),
              ),
            ],
          ),
        );

    return AnimatedOpacity(
      duration: SpdMotion.resolve(context, SpdMotion.fast),
      opacity: state.isQuoting ? 0.5 : 1,
      child: Container(
        padding: const EdgeInsets.all(SpdSpacing.s16),
        decoration: BoxDecoration(
          color: SpdColors.surface,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
        ),
        child: Column(
          children: [
            row('Collection', state.quote.basePrice),
            if (state.quote.addonsPrice > 0)
              row('Extras', state.quote.addonsPrice),
            const Divider(height: SpdSpacing.s20),
            row('Total', state.quote.totalPrice, emphasise: true),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SpdSpacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Symbols.cloud_off,
              size: 48,
              color: SpdColors.textTertiary,
            ),
            const SizedBox(height: SpdSpacing.s16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(color: SpdColors.textSecondary),
            ),
            const SizedBox(height: SpdSpacing.s16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
