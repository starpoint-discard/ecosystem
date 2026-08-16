import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';
import '../data/pickup_repository.dart';
import '../domain/pickup_models.dart';

/// The state of the request form.
class RequestPickupState {
  const RequestPickupState({
    this.address,
    this.wasteType,
    this.binSize,
    this.scheduledFor,
    this.paymentMethod = PaymentMethod.cashOnPickup,
    this.selectedAddonIds = const {},
    this.notes,
    this.quote = PickupQuote.zero,
    this.isQuoting = false,
    this.isSubmitting = false,
    this.error,
  });

  final Address? address;
  final WasteType? wasteType;
  final BinSize? binSize;
  final DateTime? scheduledFor;
  final PaymentMethod paymentMethod;
  final Set<String> selectedAddonIds;
  final String? notes;
  final PickupQuote quote;
  final bool isQuoting;
  final bool isSubmitting;
  final String? error;

  /// The Request button stays inert until every required choice is made, which
  /// matches the greyed state in the Figma frame.
  bool get canSubmit =>
      address != null &&
      wasteType != null &&
      binSize != null &&
      scheduledFor != null &&
      !isSubmitting;

  /// Enough is chosen to ask the database what this costs.
  bool get canQuote => wasteType != null && binSize != null;

  RequestPickupState copyWith({
    Address? address,
    WasteType? wasteType,
    BinSize? binSize,
    DateTime? scheduledFor,
    PaymentMethod? paymentMethod,
    Set<String>? selectedAddonIds,
    String? notes,
    PickupQuote? quote,
    bool? isQuoting,
    bool? isSubmitting,
    String? error,
    bool clearError = false,
  }) => RequestPickupState(
    address: address ?? this.address,
    wasteType: wasteType ?? this.wasteType,
    binSize: binSize ?? this.binSize,
    scheduledFor: scheduledFor ?? this.scheduledFor,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    selectedAddonIds: selectedAddonIds ?? this.selectedAddonIds,
    notes: notes ?? this.notes,
    quote: quote ?? this.quote,
    isQuoting: isQuoting ?? this.isQuoting,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    error: clearError ? null : (error ?? this.error),
  );
}

class RequestPickupController extends StateNotifier<RequestPickupState> {
  RequestPickupController(this._repository) : super(const RequestPickupState());

  final PickupRepository _repository;
  Timer? _quoteDebounce;

  @override
  void dispose() {
    _quoteDebounce?.cancel();
    super.dispose();
  }

  void selectAddress(Address address) {
    state = state.copyWith(address: address, clearError: true);
  }

  void selectWasteType(WasteType type) {
    state = state.copyWith(wasteType: type, clearError: true);
    _scheduleQuote();
  }

  void selectBinSize(BinSize size) {
    state = state.copyWith(binSize: size, clearError: true);
    _scheduleQuote();
  }

  void selectSchedule(DateTime when) {
    state = state.copyWith(scheduledFor: when, clearError: true);
  }

  void selectPaymentMethod(PaymentMethod method) {
    state = state.copyWith(paymentMethod: method);
  }

  void toggleAddon(String addonId) {
    final next = Set<String>.from(state.selectedAddonIds);
    next.contains(addonId) ? next.remove(addonId) : next.add(addonId);
    state = state.copyWith(selectedAddonIds: next);
    _scheduleQuote();
  }

  void setNotes(String value) {
    state = state.copyWith(notes: value.trim().isEmpty ? null : value.trim());
  }

  /// Debounced so rapidly changing a dropdown does not fire a request per tap.
  void _scheduleQuote() {
    _quoteDebounce?.cancel();
    if (!state.canQuote) {
      state = state.copyWith(quote: PickupQuote.zero);
      return;
    }
    _quoteDebounce = Timer(const Duration(milliseconds: 250), refreshQuote);
  }

  Future<void> refreshQuote() async {
    if (!state.canQuote) return;
    state = state.copyWith(isQuoting: true);

    final result = await _repository.quote(
      wasteTypeId: state.wasteType!.id,
      binSizeId: state.binSize!.id,
      addonIds: state.selectedAddonIds.toList(),
    );
    if (!mounted) return;

    state = switch (result) {
      Ok(:final value) => state.copyWith(
        quote: value,
        isQuoting: false,
        clearError: true,
      ),
      // A failed quote must not block the form: the database prices the booking
      // again on submit, so the worst case is the total showing as unknown.
      Err(:final failure) => state.copyWith(
        isQuoting: false,
        error: failure.message,
      ),
    };
  }

  /// Books the pickup. Returns the created record, or null on failure.
  Future<Pickup?> submit() async {
    if (!state.canSubmit) return null;
    state = state.copyWith(isSubmitting: true, clearError: true);

    final result = await _repository.createPickup(
      addressId: state.address!.id,
      wasteTypeId: state.wasteType!.id,
      binSizeId: state.binSize!.id,
      scheduledFor: state.scheduledFor!,
      paymentMethod: state.paymentMethod,
      addonIds: state.selectedAddonIds.toList(),
      notes: state.notes,
    );
    if (!mounted) return null;

    return switch (result) {
      Ok(:final value) => _finish(value),
      Err(:final failure) => _failWith(failure),
    };
  }

  Pickup _finish(Pickup pickup) {
    state = state.copyWith(isSubmitting: false, clearError: true);
    return pickup;
  }

  Pickup? _failWith(Failure failure) {
    state = state.copyWith(isSubmitting: false, error: failure.message);
    return null;
  }
}

final requestPickupControllerProvider =
    StateNotifierProvider.autoDispose<
      RequestPickupController,
      RequestPickupState
    >((ref) => RequestPickupController(ref.watch(pickupRepositoryProvider)));
