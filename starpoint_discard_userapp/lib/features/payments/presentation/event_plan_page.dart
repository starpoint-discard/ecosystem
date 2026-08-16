import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/core.dart';
import '../data/payment_repository.dart';

/// Event Plan.
///
/// Follows the Figma "Event plan" frame: the title in 20/700, "Please provide
/// details below" in 16/600, then four 283x50 fields at radius 13 on `#212121`
/// with 14/600 labels above them, and the Book button at 253x52 radius 19.
/// The design has one Contact Info. field; it is split into name and phone here
/// because the database validates the number and cannot do that on a blob of
/// free text.
class EventPlanPage extends ConsumerStatefulWidget {
  const EventPlanPage({super.key});

  @override
  ConsumerState<EventPlanPage> createState() => _EventPlanPageState();
}

class _EventPlanPageState extends ConsumerState<EventPlanPage> {
  final _eventType = TextEditingController();
  final _location = TextEditingController();
  final _contactName = TextEditingController();
  final _contactPhone = TextEditingController();
  final _attendees = TextEditingController();

  DateTime? _startsAt;
  bool _isSubmitting = false;
  Map<String, String> _errors = const {};

  /// Coordinates for the venue, when the user picked it from a suggestion.
  ///
  /// `book_event_plan` has always accepted a latitude and longitude, but the
  /// screen only ever sent free text, so every event was stored with a null
  /// location and nobody could route a crew to it from the record alone.
  GeoPlace? _place;

  @override
  void initState() {
    super.initState();
    for (final controller in [
      _eventType,
      _location,
      _contactName,
      _contactPhone,
    ]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _eventType,
      _location,
      _contactName,
      _contactPhone,
      _attendees,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _canBook =>
      _eventType.text.trim().isNotEmpty &&
      _location.text.trim().isNotEmpty &&
      _contactName.text.trim().isNotEmpty &&
      _contactPhone.text.trim().isNotEmpty &&
      _startsAt != null &&
      !_isSubmitting;

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (time == null) return;

    setState(() {
      _startsAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _book() async {
    FocusScope.of(context).unfocus();

    final errors = <String, String>{};
    final phoneError = AuthValidators.phone(_contactPhone.text);
    if (phoneError != null) errors['phone'] = phoneError;
    if (_startsAt != null && _startsAt!.isBefore(DateTime.now())) {
      errors['schedule'] = 'Choose a time in the future';
    }
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errors = const {};
    });

    final result = await ref
        .read(paymentRepositoryProvider)
        .bookEventPlan(
          eventType: _eventType.text,
          locationText: _location.text,
          startsAt: _startsAt!,
          contactName: _contactName.text,
          contactPhone: _contactPhone.text,
          attendees: int.tryParse(_attendees.text.trim()),
          latitude: _place?.position.latitude,
          longitude: _place?.position.longitude,
        );
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    switch (result) {
      case Ok(:final value):
        ref.invalidate(eventPlansProvider);
        showSpdError(
          context,
          'Event ${value.reference} received. We will send a quote shortly.',
        );
        context.pop();
      case Err(:final failure):
        showSpdError(context, failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = ref.watch(eventPlansProvider);

    return Scaffold(
      backgroundColor: SpdColors.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Event Plan'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          39,
          SpdSpacing.s8,
          39,
          SpdSpacing.s40,
        ),
        children: [
          Text(
            'Please provide details below',
            style: SpdText.titleSmall.copyWith(fontSize: 16),
          ),
          const SizedBox(height: SpdSpacing.s24),
          _Field(
            label: 'Specify event type',
            hint: 'Wedding, funeral, festival, conference',
            controller: _eventType,
            enabled: !_isSubmitting,
          ),
          const SizedBox(height: SpdSpacing.s20),
          SpdAddressField(
            label: 'Input location',
            hint: 'Where is it being held?',
            initialText: _location.text,
            enabled: !_isSubmitting,
            onSelected: (place) => setState(() {
              _place = place;
              _location.text = place.label;
            }),
          ),
          const SizedBox(height: SpdSpacing.s20),
          _ScheduleField(
            value: _startsAt,
            error: _errors['schedule'],
            onTap: _isSubmitting ? null : _pickSchedule,
          ),
          const SizedBox(height: SpdSpacing.s20),
          _Field(
            label: 'Contact Info.',
            hint: 'Who should we call?',
            controller: _contactName,
            enabled: !_isSubmitting,
          ),
          const SizedBox(height: SpdSpacing.s12),
          _Field(
            label: '',
            hint: '+233XXXXXXXXX',
            controller: _contactPhone,
            keyboardType: TextInputType.phone,
            error: _errors['phone'],
            enabled: !_isSubmitting,
          ),
          const SizedBox(height: SpdSpacing.s20),
          _Field(
            label: 'Expected attendees (optional)',
            hint: 'eg. 250',
            controller: _attendees,
            keyboardType: TextInputType.number,
            enabled: !_isSubmitting,
          ),
          const SizedBox(height: SpdSpacing.s32),
          SpdPrimaryButton(
            label: 'Book',
            height: 52,
            isLoading: _isSubmitting,
            onPressed: _canBook ? _book : null,
          ),
          const SizedBox(height: SpdSpacing.s12),
          Text(
            'We will review your event and send a quote. Nothing is charged now.',
            textAlign: TextAlign.center,
            style: SpdText.labelMedium.copyWith(color: SpdColors.textTertiary),
          ),
          if ((existing.valueOrNull ?? const []).isNotEmpty) ...[
            const SizedBox(height: SpdSpacing.s32),
            Text(
              'Your event plans',
              style: SpdText.headlineSmall.copyWith(fontSize: 20),
            ),
            const SizedBox(height: SpdSpacing.s12),
            for (final plan in existing.value!)
              Padding(
                padding: const EdgeInsets.only(bottom: SpdSpacing.s12),
                child: Container(
                  padding: const EdgeInsets.all(SpdSpacing.s16),
                  decoration: BoxDecoration(
                    color: SpdColors.surface,
                    borderRadius: BorderRadius.circular(SpdRadius.r13),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(plan.eventType, style: SpdText.titleSmall),
                            Text(
                              '${DateFormat('d MMM yyyy').format(plan.startsAt)}  ·  '
                              '${plan.locationText}',
                              style: SpdText.labelMedium.copyWith(
                                color: SpdColors.textSecondary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            plan.statusLabel,
                            style: SpdText.labelMedium.copyWith(
                              color: SpdColors.info,
                            ),
                          ),
                          if (plan.quotedPrice != null)
                            Text(
                              'GHS ${plan.quotedPrice!.toStringAsFixed(2)}',
                              style: SpdText.titleSmall,
                            ),
                        ],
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

/// A 283x50 field at radius 13 with its label above, as the design draws it.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.hint,
    required this.controller,
    this.keyboardType,
    this.error,
    this.enabled = true,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty) ...[
          Text(label, style: SpdText.labelLarge.copyWith(fontSize: 14)),
          const SizedBox(height: SpdSpacing.s8),
        ],
        SizedBox(
          height: 50,
          child: TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: keyboardType,
            style: SpdText.bodyMedium.copyWith(color: SpdColors.textPrimary),
            cursorColor: SpdColors.textPrimary,
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: SpdColors.neutral850,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: SpdSpacing.s16,
              ),
              enabledBorder: _border(
                error == null ? Colors.transparent : SpdColors.danger,
              ),
              focusedBorder: _border(
                error == null ? SpdColors.textPrimary : SpdColors.danger,
              ),
              disabledBorder: _border(Colors.transparent),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: SpdSpacing.s4),
            child: Text(
              error!,
              style: SpdText.labelMedium.copyWith(color: SpdColors.danger),
            ),
          ),
      ],
    );
  }

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(SpdRadius.r13),
    borderSide: BorderSide(color: color),
  );
}

class _ScheduleField extends StatelessWidget {
  const _ScheduleField({required this.value, required this.onTap, this.error});

  final DateTime? value;
  final VoidCallback? onTap;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Schedule pickup time',
          style: SpdText.labelLarge.copyWith(fontSize: 14),
        ),
        const SizedBox(height: SpdSpacing.s8),
        Material(
          color: SpdColors.neutral850,
          borderRadius: BorderRadius.circular(SpdRadius.r13),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(SpdRadius.r13),
            child: SizedBox(
              height: 50,
              child: Row(
                children: [
                  const SizedBox(width: SpdSpacing.s16),
                  Expanded(
                    child: Text(
                      value == null
                          ? 'Select a date and time'
                          : DateFormat(
                              'h:mma - dd/MM/yyyy',
                            ).format(value!).toLowerCase(),
                      style: SpdText.bodyMedium.copyWith(
                        color: value == null
                            ? SpdColors.textTertiary
                            : SpdColors.textPrimary,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.calendar_today,
                    size: 18,
                    color: SpdColors.textTertiary,
                  ),
                  const SizedBox(width: SpdSpacing.s16),
                ],
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: SpdSpacing.s4),
            child: Text(
              error!,
              style: SpdText.labelMedium.copyWith(color: SpdColors.danger),
            ),
          ),
      ],
    );
  }
}
