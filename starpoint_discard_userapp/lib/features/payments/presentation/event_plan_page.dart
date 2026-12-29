import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:material_symbols_icons/symbols.dart';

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
      backgroundColor: context.spd.background,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_ios_new),
          tooltip: 'Back',
        ),
        title: const Text('Event Plan'),
      ),
      body: ListView(
        // Side padding was a hardcoded 39 from the fixed Figma canvas; the token
        // matches every other screen and the text scale.
        padding: const EdgeInsets.fromLTRB(
          SpdSpacing.s24,
          SpdSpacing.s8,
          SpdSpacing.s24,
          SpdSpacing.s40,
        ),
        children: [
          const _EventIntro(),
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
            style: SpdText.labelMedium.copyWith(
              color: context.spd.textTertiary,
            ),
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
                    color: context.spd.surface,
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
                                color: context.spd.textSecondary,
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
                              color: context.spd.info,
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
/// A gradient banner that frames what an event plan is, so the form does not
/// open cold on a bare "Please provide details below".
class _EventIntro extends StatelessWidget {
  const _EventIntro();

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SpdRadius.r20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            p.accent.withValues(alpha: 0.20),
            p.primaryMuted.withValues(alpha: 0.08),
          ],
        ),
        border: Border.all(color: p.accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.22),
              shape: BoxShape.circle,
            ),
            child: Icon(Symbols.celebration, fill: 1, color: p.accent),
          ),
          const SizedBox(width: SpdSpacing.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Waste cover for your event',
                  style: SpdText.titleMedium.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 2),
                Text(
                  'Weddings, funerals, festivals and conferences. Tell us the '
                  'details and we will send a quote.',
                  style: SpdText.bodySmall.copyWith(
                    color: p.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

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
            style: SpdText.bodyMedium.copyWith(color: context.spd.textPrimary),
            cursorColor: context.spd.textPrimary,
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: context.spd.surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: SpdSpacing.s16,
              ),
              enabledBorder: _border(
                error == null ? Colors.transparent : context.spd.danger,
              ),
              focusedBorder: _border(
                error == null ? context.spd.textPrimary : context.spd.danger,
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
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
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
          color: context.spd.surface,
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
                            ? context.spd.textTertiary
                            : context.spd.textPrimary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.calendar_today,
                    size: 18,
                    color: context.spd.textTertiary,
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
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
            ),
          ),
      ],
    );
  }
}
