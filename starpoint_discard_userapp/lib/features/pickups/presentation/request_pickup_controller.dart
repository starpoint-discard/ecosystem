import 'dart:async';
import 'dart:math';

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

  /// Identifies this booking attempt to the database.
  ///
  /// Held for the life of the form and reused across retries, so a double tap
  /// or a retry after a timeout resolves to the same booking rather than a
  /// second collection the customer pays for. Regenerated only after a booking
  /// actually succeeds, since the next one is genuinely a new request.
  String _requestId = _newRequestId();

  static String _newRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    // Version 4 UUID: the database column is a uuid, so the shape matters.
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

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
      clientRequestId: _requestId,
    );
    if (!mounted) return null;

    return switch (result) {
      Ok(:final value) => _finish(value),
      Err(:final failure) => _failWith(failure),
    };
  }

  Pickup _finish(Pickup pickup) {
    state = state.copyWith(isSubmitting: false, clearError: true);
    // The booking landed, so the next submission is a genuinely new request.
    _requestId = _newRequestId();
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
