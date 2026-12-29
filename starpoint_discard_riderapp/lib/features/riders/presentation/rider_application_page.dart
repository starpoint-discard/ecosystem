import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/rider_application_repository.dart';
import '../domain/rider_application.dart';

/// Applying to ride.
///
/// The screen the rider app never had. The dashboard said "Apply to ride.
/// Submit your vehicle and licence details to start accepting jobs" and there
/// was nowhere to submit them: `register_as_rider` existed from the first
/// migration, the private documents bucket existed with its policies, and
/// nothing called either. A rider could only be created by hand.
///
/// Documents upload as they are chosen rather than all at the end. A rider on
/// a Ghanaian mobile connection photographing two documents is the exact case
/// where one upload fails, and losing the other one with it, along with the
/// form, is what makes people give up.
class RiderApplicationPage extends ConsumerStatefulWidget {
  const RiderApplicationPage({super.key});

  @override
  ConsumerState<RiderApplicationPage> createState() =>
      _RiderApplicationPageState();
}

class _RiderApplicationPageState extends ConsumerState<RiderApplicationPage> {
  final _registration = TextEditingController();
  final _licence = TextEditingController();

  RiderVehicle? _vehicle;
  bool _submitting = false;
  String? _error;
  String? _submitted;

  /// Which document is uploading, so only its own tile shows a spinner.
  RiderDocument? _uploading;

  /// Prefilled from the existing application once it arrives, and only once, so
  /// typing is never overwritten by a refresh.
  bool _prefilled = false;

  @override
  void dispose() {
    _registration.dispose();
    _licence.dispose();
    super.dispose();
  }

  void _prefill(RiderApplication? application) {
    if (_prefilled || application == null) return;
    _prefilled = true;
    _vehicle = application.vehicle;
    _registration.text = application.vehicleRegistration ?? '';
    _licence.text = application.licenceNumber ?? '';
  }

  Future<void> _pick(RiderDocument document) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      // Big enough to read an ID number from, small enough to upload on a
      // mobile connection. The bucket caps objects at 10 MB.
      maxWidth: 2000,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    setState(() {
      _uploading = document;
      _error = null;
    });

    final bytes = await picked.readAsBytes();
    final result = await ref
        .read(riderApplicationRepositoryProvider)
        .uploadDocument(
          kind: document,
          filePath: picked.path,
          bytes: bytes,
          contentType: picked.mimeType ?? 'image/jpeg',
        );
    if (!mounted) return;

    setState(() => _uploading = null);
    switch (result) {
      case Ok():
        // Reread rather than patching local state, so the tile reflects what is
        // actually stored and reviewable.
        ref.invalidate(riderApplicationProvider);
      case Err(:final failure):
        setState(() => _error = failure.message);
    }
  }

  Future<void> _submit() async {
    final vehicle = _vehicle;
    if (vehicle == null) {
      setState(() => _error = 'Choose what you collect with.');
      return;
    }
    if (_licence.text.trim().isEmpty) {
      setState(
        () => _error = 'Your licence number is needed to verify your licence.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _submitted = null;
    });

    final result = await ref
        .read(riderApplicationRepositoryProvider)
        .submit(
          vehicle: vehicle,
          vehicleRegistration: _registration.text,
          licenceNumber: _licence.text,
        );
    if (!mounted) return;

    setState(() => _submitting = false);
    switch (result) {
      case Ok(:final value):
        ref.invalidate(riderApplicationProvider);
        // The role changed to `rider` inside the same call, so the dashboard
        // behind this screen needs to know too.
        ref.invalidate(currentProfileProvider);
        setState(
          () => _submitted = value.isComplete
              ? 'Application sent. We will review your documents and let you know.'
              : 'Details saved. Add both documents below to complete your application.',
        );
      case Err(:final failure):
        setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final application = ref.watch(riderApplicationProvider);
    _prefill(application.valueOrNull);

    final existing = application.valueOrNull;
    final locked = existing != null && !existing.status.isEditable;

    return Scaffold(
      backgroundColor: context.spd.background,
      appBar: AppBar(title: const Text('Apply to ride')),
      body: ListView(
        padding: const EdgeInsets.all(SpdSpacing.s20),
        children: [
          if (existing != null)
            SpdFadeIn(child: _Decision(application: existing)),
          if (existing != null) const SizedBox(height: SpdSpacing.s20),

          if (locked)
            Text(
              'Your details are fixed while your account is '
              '${existing.status.label.toLowerCase()}. Contact support if '
              'something needs changing.',
              style: SpdText.bodyMedium.copyWith(
                color: context.spd.textSecondary,
                height: 1.5,
              ),
            )
          else ...[
            SpdFadeIn(
              delay: SpdMotion.stagger(1),
              child: _VehiclePicker(
                selected: _vehicle,
                onSelect: (vehicle) => setState(() {
                  _vehicle = vehicle;
                  _error = null;
                }),
              ),
            ),
            const SizedBox(height: SpdSpacing.s20),
            SpdFadeIn(
              delay: SpdMotion.stagger(2),
              child: SpdTextField(
                label: 'Vehicle registration',
                hint: 'As shown on your plate',
                controller: _registration,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
              ),
            ),
            const SizedBox(height: SpdSpacing.s16),
            SpdFadeIn(
              delay: SpdMotion.stagger(3),
              child: SpdTextField(
                label: 'Licence number',
                hint: 'As printed on your licence',
                controller: _licence,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ),
            const SizedBox(height: SpdSpacing.s24),
          ],

          SpdFadeIn(
            delay: SpdMotion.stagger(4),
            child: Text('Documents', style: SpdText.headlineSmall),
          ),
          const SizedBox(height: SpdSpacing.s8),
          Text(
            'Only you and our verification team can see these.',
            style: SpdText.bodySmall.copyWith(color: context.spd.textSecondary),
          ),
          const SizedBox(height: SpdSpacing.s16),

          for (final (index, document) in RiderDocument.values.indexed) ...[
            SpdFadeIn(
              delay: SpdMotion.stagger(5 + index),
              child: _DocumentTile(
                document: document,
                uploadedPath: existing?.pathFor(document),
                busy: _uploading == document,
                onPick: _uploading != null ? null : () => _pick(document),
              ),
            ),
            const SizedBox(height: SpdSpacing.s12),
          ],

          if (_error != null) ...[
            const SizedBox(height: SpdSpacing.s8),
            Text(
              _error!,
              style: SpdText.bodySmall.copyWith(color: context.spd.danger),
            ),
          ],
          if (_submitted != null) ...[
            const SizedBox(height: SpdSpacing.s8),
            Text(
              _submitted!,
              style: SpdText.bodySmall.copyWith(color: context.spd.success),
            ),
          ],

          if (!locked) ...[
            const SizedBox(height: SpdSpacing.s24),
            SpdPrimaryButton(
              label: existing == null
                  ? 'Send application'
                  : 'Save and resubmit',
              isLoading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ],
          const SizedBox(height: SpdSpacing.s24),
        ],
      ),
    );
  }
}

/// Where the application stands, read from the row rather than guessed.
class _Decision extends StatelessWidget {
  const _Decision({required this.application});

  final RiderApplication application;

  @override
  Widget build(BuildContext context) {
    final (icon, accent) = switch (application.status) {
      RiderApplicationStatus.approved => (
        Symbols.verified,
        context.spd.success,
      ),
      RiderApplicationStatus.rejected => (Symbols.cancel, context.spd.danger),
      RiderApplicationStatus.suspended => (Symbols.block, context.spd.danger),
      RiderApplicationStatus.inReview => (
        Symbols.hourglass_top,
        context.spd.warning,
      ),
      RiderApplicationStatus.pending => (Symbols.pending, context.spd.warning),
    };

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 24),
          const SizedBox(width: SpdSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(application.status.label, style: SpdText.titleSmall),
                if (application.rejectionReason != null) ...[
                  const SizedBox(height: SpdSpacing.s4),
                  Text(
                    application.rejectionReason!,
                    style: SpdText.bodySmall.copyWith(
                      color: context.spd.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ] else if (!application.isComplete) ...[
                  const SizedBox(height: SpdSpacing.s4),
                  Text(
                    'Your application is not complete yet, so it is not in the '
                    'review queue.',
                    style: SpdText.bodySmall.copyWith(
                      color: context.spd.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VehiclePicker extends StatelessWidget {
  const _VehiclePicker({required this.selected, required this.onSelect});

  final RiderVehicle? selected;
  final ValueChanged<RiderVehicle> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What do you collect with?',
          style: SpdText.headlineSmall.copyWith(fontSize: 16),
        ),
        const SizedBox(height: SpdSpacing.s12),
        for (final vehicle in RiderVehicle.values) ...[
          _VehicleOption(
            vehicle: vehicle,
            isSelected: vehicle == selected,
            onTap: () => onSelect(vehicle),
          ),
          const SizedBox(height: SpdSpacing.s8),
        ],
      ],
    );
  }
}

class _VehicleOption extends StatelessWidget {
  const _VehicleOption({
    required this.vehicle,
    required this.isSelected,
    required this.onTap,
  });

  final RiderVehicle vehicle;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;

    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? palette.primaryMuted : palette.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        child: InkWell(
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          onTap: onTap,
          child: AnimatedContainer(
            duration: SpdMotion.resolve(context, SpdMotion.fast),
            padding: const EdgeInsets.all(SpdSpacing.s16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SpdRadius.r15),
              border: Border.all(
                color: isSelected ? palette.primary : palette.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isSelected
                      ? Symbols.radio_button_checked
                      : Symbols.radio_button_unchecked,
                  color: isSelected ? palette.primary : palette.textTertiary,
                  size: 20,
                ),
                const SizedBox(width: SpdSpacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(vehicle.label, style: SpdText.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        vehicle.description,
                        style: SpdText.bodySmall.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One document, with the three states it can be in.
class _DocumentTile extends StatelessWidget {
  const _DocumentTile({
    required this.document,
    required this.uploadedPath,
    required this.busy,
    required this.onPick,
  });

  final RiderDocument document;
  final String? uploadedPath;
  final bool busy;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final palette = context.spd;
    final uploaded = uploadedPath != null;

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        border: Border.all(
          color: uploaded
              ? palette.success.withValues(alpha: 0.5)
              : palette.border,
        ),
      ),
      child: Row(
        children: [
          Icon(
            uploaded ? Symbols.task_alt : Symbols.upload_file,
            color: uploaded ? palette.success : palette.textTertiary,
            size: 24,
          ),
          const SizedBox(width: SpdSpacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(document.label, style: SpdText.titleSmall),
                const SizedBox(height: 2),
                Text(
                  uploaded ? 'Uploaded' : document.hint,
                  style: SpdText.bodySmall.copyWith(
                    color: uploaded ? palette.success : palette.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SpdSpacing.s8),
          if (busy)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: palette.textPrimary,
              ),
            )
          else
            TextButton(
              onPressed: onPick,
              child: Text(
                uploaded ? 'Replace' : 'Upload',
                style: SpdText.labelLarge.copyWith(color: palette.primary),
              ),
            ),
        ],
      ),
    );
  }
}
