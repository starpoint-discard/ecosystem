import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';
import 'pin_picker_page.dart';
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
  final _mapController = SpdMapController();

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
      backgroundColor: context.spd.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Request Pickup'),
      ),
      body: catalogue.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.spd.textPrimary),
        ),
        error: (error, _) => _ErrorView(
          message: error is Failure
              ? error.message
              : 'Could not load the catalogue.',
          onRetry: () => ref.invalidate(catalogueProvider),
        ),
        data: (data) => ListView(
          // Side padding was a hardcoded 38, left over from the fixed 360x800
          // Figma canvas the screens were traced against. The token keeps it in
          // step with every other screen and with the text scale.
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s24,
            SpdSpacing.s8,
            SpdSpacing.s24,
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
            _WasteTypeSelector(
              items: data.wasteTypes,
              selected: state.wasteType,
              onSelected: (w) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectWasteType(w),
            ),
            const SizedBox(height: SpdSpacing.s24),
            _ScheduleField(
              value: state.scheduledFor,
              onSelected: (when) => ref
                  .read(requestPickupControllerProvider.notifier)
                  .selectSchedule(when),
            ),
            const SizedBox(height: SpdSpacing.s24),
            _BinSizeSelector(
              items: data.binSizes,
              selected: state.binSize,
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
  final SpdMapController mapController;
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
                  markers: selected == null
                      ? const []
                      : [SpdMapMarker(position: centre)],
                  interactive: true,
                ),
                Positioned(
                  right: SpdSpacing.s16,
                  bottom: SpdSpacing.s24,
                  child: SpdMapControls(
                    controller: mapController,
                    onRecentre: selected == null
                        ? null
                        : () => mapController.move(centre, zoom: 16),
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
            style: SpdText.bodySmall.copyWith(color: context.spd.textTertiary),
          ),
          error: (error, _) => Text(
            error is Failure ? error.message : 'Could not load your addresses.',
            style: SpdText.bodySmall.copyWith(color: context.spd.danger),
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
                        color: context.spd.textSecondary,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _showAddressSheet(BuildContext context, WidgetRef ref) async {
    final saved = addresses.valueOrNull ?? const <Address>[];

    // With nothing saved there is nothing to choose between, so go straight to
    // the map rather than opening a sheet whose only option is "set one".
    if (saved.isEmpty) {
      await _openPinPicker(context, isFirst: true);
      return;
    }

    final chosen = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: context.spd.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) =>
          _AddressSheet(saved: saved, selectedId: selected?.id),
    );
    if (!context.mounted || chosen == null) return;

    if (chosen is Address) {
      onSelect(chosen);
    } else {
      await _openPinPicker(context, isFirst: false);
    }
  }

  Future<void> _openPinPicker(
    BuildContext context, {
    required bool isFirst,
  }) async {
    final created = await Navigator.of(context).push<Address>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            PinPickerPage(initial: selected?.position, isFirstAddress: isFirst),
      ),
    );
    if (created != null) onSelect(created);
  }
}

/// Choose where to collect from: search anywhere, or reuse a saved address.
///
/// This replaces a list that could only ever show addresses the user already
/// had, with no way to add one. A new account therefore had no route to its
/// first address and so could not book at all: the "Add an address" button
/// opened the same list and reported that it was empty.
/// Chooses between the addresses already saved and setting a new one.
///
/// The search field and the save form that used to live here moved into
/// [PinPickerPage]. Everything about placing a point belongs on a map, and
/// keeping half of it in a sheet meant a customer could save an address they
/// had never actually seen on one.
class _AddressSheet extends StatelessWidget {
  const _AddressSheet({required this.saved, required this.selectedId});

  final List<Address> saved;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          SpdSpacing.s24,
          0,
          SpdSpacing.s24,
          SpdSpacing.s24,
        ),
        children: [
          Text(
            'Pickup location',
            style: SpdText.headlineSmall.copyWith(color: p.textPrimary),
          ),
          const SizedBox(height: SpdSpacing.s16),
          for (final address in saved)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                address.isDefault ? Symbols.home : Symbols.location_on,
                fill: 1,
                color: selectedId == address.id ? p.primary : p.textSecondary,
              ),
              title: Text(
                address.label,
                style: SpdText.titleSmall.copyWith(color: p.textPrimary),
              ),
              subtitle: Text(
                address.summary,
                style: SpdText.bodySmall.copyWith(color: p.textSecondary),
              ),
              trailing: selectedId == address.id
                  ? Icon(Symbols.check_circle, fill: 1, color: p.primary)
                  : null,
              onTap: () => Navigator.of(context).pop(address),
            ),
          const SizedBox(height: SpdSpacing.s8),
          // Popping something that is not an Address is the signal to open the
          // map. A nullable result alone could not tell "set a new one" apart
          // from "dismissed the sheet".
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(_setOnMap),
            icon: const Icon(Symbols.add_location_alt, size: 20),
            label: const Text('Set a new location on the map'),
          ),
        ],
      ),
    );
  }
}

/// Sentinel returned by the sheet when the map should be opened.
const Object _setOnMap = Object();

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.spd.surface,
      borderRadius: BorderRadius.circular(SpdRadius.r15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: SpdSpacing.s12),
              Icon(Symbols.search, color: context.spd.textTertiary, size: 24),
              const SizedBox(width: SpdSpacing.s16),
              Expanded(
                child: Text(
                  text,
                  style: SpdText.labelLarge.copyWith(
                    color: context.spd.textTertiary,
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
            color: context.spd.textSecondary,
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
/// A section heading above a selector.
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: SpdSpacing.s12),
    child: Text(text, style: SpdText.headlineSmall.copyWith(fontSize: 18)),
  );
}

/// Waste type, as a row of cards rather than a dropdown.
///
/// The stream decides the price and the kind of rider, so it is the first real
/// decision on the screen. A dropdown hid every option but one behind a tap; a
/// row shows them all at once, each in its own colour, which is also how the
/// rest of the app refers to a stream.
class _WasteTypeSelector extends StatelessWidget {
  const _WasteTypeSelector({
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<WasteType> items;
  final WasteType? selected;
  final ValueChanged<WasteType> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _FieldLabel('Waste type'),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: SpdSpacing.s12),
            itemBuilder: (context, i) {
              final item = items[i];
              final accent = _parseHex(item.accentColor);
              final isSelected = selected?.id == item.id;
              return _SelectCard(
                width: 132,
                isSelected: isSelected,
                onTap: () => onSelected(item),
                child: Padding(
                  padding: const EdgeInsets.all(SpdSpacing.s12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        item.name,
                        style: SpdText.titleSmall.copyWith(
                          color: isSelected ? p.textPrimary : p.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Bin size, shown with the real product photo for each.
///
/// The operator supplied a photograph of every bin, so a customer can match
/// what is on the screen to what is by their gate rather than guessing from a
/// litre figure. The relative price, which the capacity drives, is shown as a
/// plain multiplier so the jump from one size to the next is legible before the
/// quote is computed.
class _BinSizeSelector extends StatelessWidget {
  const _BinSizeSelector({
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<BinSize> items;
  final BinSize? selected;
  final ValueChanged<BinSize> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _FieldLabel('Bin size'),
        SizedBox(
          height: 188,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: SpdSpacing.s12),
            itemBuilder: (context, i) {
              final item = items[i];
              final isSelected = selected?.id == item.id;
              final photo = SpdCatalogueAssets.bin(item.slug);
              return _SelectCard(
                width: 148,
                isSelected: isSelected,
                onTap: () => onSelected(item),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The photo tile. Fixed near white ground, the same colour
                    // the images were composited onto, so there is no seam.
                    AspectRatio(
                      aspectRatio: 1,
                      child: ColoredBox(
                        color: const Color(SpdCatalogueAssets.binTile),
                        child: photo == null
                            ? Icon(
                                Symbols.delete,
                                color: p.textTertiary,
                                size: 40,
                              )
                            : Padding(
                                padding: const EdgeInsets.all(SpdSpacing.s8),
                                child: Image.asset(photo, fit: BoxFit.contain),
                              ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(SpdSpacing.s12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item.name,
                              style: SpdText.titleSmall.copyWith(
                                color: isSelected
                                    ? p.textPrimary
                                    : p.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _priceHint(item),
                              style: SpdText.labelMedium.copyWith(
                                color: p.textTertiary,
                              ),
                              maxLines: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// The smallest bin is the baseline. Everything else is shown relative to it,
  /// because a bare multiplier means nothing without something to multiply.
  String _priceHint(BinSize item) {
    if (item.priceMultiplier <= 1.0001) return 'Base price';
    final x = item.priceMultiplier;
    final text = x == x.roundToDouble()
        ? x.toStringAsFixed(0)
        : x.toStringAsFixed(1);
    return '${text}x base price';
  }
}

/// A selectable card with the one selected-state treatment used by both
/// catalogue pickers: a primary border and a check, over the surface.
class _SelectCard extends StatelessWidget {
  const _SelectCard({
    required this.width,
    required this.isSelected,
    required this.onTap,
    required this.child,
  });

  final double width;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final radius = BorderRadius.circular(SpdRadius.r16);

    return SizedBox(
      width: width,
      child: Material(
        color: p.surface,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(child: child),
              // The border is drawn on top so it is never clipped by the photo
              // tile beneath it.
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: SpdMotion.resolve(context, SpdMotion.fast),
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: isSelected ? p.primary : p.border,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              ),
              if (isSelected)
                Positioned(
                  top: SpdSpacing.s8,
                  right: SpdSpacing.s8,
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.primary,
                      shape: BoxShape.circle,
                    ),
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Symbols.check,
                      size: 16,
                      color: p.primaryText,
                      fill: 1,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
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
          color: context.spd.surface,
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
                            ? context.spd.textTertiary
                            : context.spd.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Symbols.arrow_drop_down,
                    color: context.spd.textPrimary,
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
                  border: Border.all(color: context.spd.textPrimary, width: 2),
                  color: selected
                      ? context.spd.textPrimary
                      : Colors.transparent,
                ),
                child: selected
                    ? Icon(
                        Symbols.check,
                        size: 13,
                        color: context.spd.background,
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: SpdText.labelMedium.copyWith(
                          color: context.spd.textSecondary,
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
                        color: context.spd.textSecondary,
                      ),
              ),
              Text(
                'GHS ${amount.toStringAsFixed(2)}',
                style: emphasise
                    ? SpdText.titleMedium.copyWith(fontSize: 16)
                    : SpdText.bodyMedium.copyWith(
                        fontSize: 15,
                        color: context.spd.textSecondary,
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
          color: context.spd.surface,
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
            Icon(Symbols.cloud_off, size: 48, color: context.spd.textTertiary),
            const SizedBox(height: SpdSpacing.s16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: SpdText.bodyLarge.copyWith(
                color: context.spd.textSecondary,
              ),
            ),
            const SizedBox(height: SpdSpacing.s16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
