import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/core.dart';
import '../data/pickup_repository.dart';

/// Sets a pickup point by moving the map under a fixed pin.
///
/// This replaces a search-first sheet, and the reason is the market rather than
/// taste. Ghana runs on landmarks and Ghana Post GPS codes because street
/// addressing is sparse, and the geocoder reflects that: a query for a well
/// known Accra landmark can return the surrounding suburb, and some return
/// nothing at all. A flow that depends on search finding your street is a flow
/// that fails here.
///
/// So the pin is the primary instrument and search is an assist. The pin never
/// moves: the map moves under it, which is what makes a precise point reachable
/// with one thumb and removes any need to tap an exact pixel.
///
/// Three fields come out of it, and they do different jobs. The **coordinate**
/// is what the rider is routed to. The **label** is a coarse confirmation that
/// the pin is in the right area. The **landmark** is what the rider actually
/// looks for on arrival, and it is the one a customer here is best placed to
/// give. `saveAddress` has always accepted a landmark; nothing ever collected
/// one.
class PinPickerPage extends ConsumerStatefulWidget {
  const PinPickerPage({super.key, this.initial, this.isFirstAddress = false});

  final LatLng? initial;
  final bool isFirstAddress;

  @override
  ConsumerState<PinPickerPage> createState() => _PinPickerPageState();
}

class _PinPickerPageState extends ConsumerState<PinPickerPage> {
  /// Height of the confirm card, measured rather than assumed.
  double _cardHeight = 0;

  static const _accra = LatLng(5.556, -0.1969);

  final _mapController = SpdMapController();
  final _landmark = TextEditingController();
  final _digitalAddress = TextEditingController();

  /// Reverse geocoding on every camera frame would be one request per pixel of
  /// pan. This waits for the map to settle.
  final _settle = Debouncer(delay: const Duration(milliseconds: 450));

  late LatLng _centre = widget.initial ?? _accra;
  GeoPlace? _resolved;
  bool _resolving = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resolve(_centre);
      if (widget.initial == null) unawaited(_useMyLocation(silent: true));
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    _landmark.dispose();
    _digitalAddress.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _resolve(LatLng point) async {
    setState(() => _resolving = true);
    final result = await ref.read(geoServiceProvider).reverseGeocode(point);
    if (!mounted) return;
    setState(() {
      _resolving = false;
      // A failed lookup is not a failed pin. The coordinate is already what
      // matters, so the point stays usable with a plain label.
      _resolved = result.valueOrNull;
    });
  }

  Future<void> _useMyLocation({bool silent = false}) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!silent && mounted) {
          showSpdError(context, 'Location is off. Drag the map to your spot.');
        }
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      setState(() => _centre = point);
      await _mapController.move(point, zoom: 17);
      await _resolve(point);
    } catch (_) {
      if (!silent && mounted) {
        showSpdError(context, 'Could not find you. Drag the map instead.');
      }
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    final place = _resolved;
    final landmark = _landmark.text.trim();
    final result = await ref
        .read(pickupRepositoryProvider)
        .saveAddress(
          // A landmark names the place better than a geocoder's locality does,
          // so it wins when the customer has given one.
          label: landmark.isNotEmpty
              ? landmark
              : (place?.shortLabel ?? 'Pickup point'),
          position: _centre,
          digitalAddress: _digitalAddress.text,
          street: place?.street ?? '',
          locality: place?.locality ?? '',
          region: place?.region ?? '',
          landmark: landmark.isEmpty ? null : landmark,
          isDefault: widget.isFirstAddress,
        );
    if (!mounted) return;

    switch (result) {
      case Ok(:final value):
        ref.invalidate(addressesProvider);
        Navigator.of(context).pop(value);
      case Err(:final failure):
        setState(() {
          _saving = false;
          _error = failure.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.spd;

    return Scaffold(
      backgroundColor: p.background,
      body: Stack(
        children: [
          Positioned.fill(
            child: SpdMap(
              centre: _centre,
              controller: _mapController,
              zoom: 17,
              // Keeps the camera's centre in the strip of map the confirm card
              // does not cover. Without it the centre, and so the pin marking
              // the exact point being chosen, sat behind the card asking about
              // it, which is how a customer confirms a location they never saw.
              padding: EdgeInsets.only(bottom: _cardHeight),
              // No marker: the pin is drawn over the map and never moves.
              onCameraChanged: (centre) {
                _centre = centre;
                if (!_resolving) setState(() {});
                _settle.run(() => _resolve(centre));
              },
            ),
          ),

          // The fixed pin, centred in the same free strip the camera is, so
          // what it points at is what gets reported. Offset by half its own
          // height so the point of the glyph sits on the centre rather than
          // its middle.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: _cardHeight,
            child: IgnorePointer(
              child: Center(
                child: Transform.translate(
                  offset: const Offset(0, -22),
                  child: Icon(
                    Symbols.location_on,
                    size: 48,
                    fill: 1,
                    color: p.primary,
                    shadows: const [SpdShadows.shadow3],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(SpdSpacing.s12),
                  child: Row(
                    children: [
                      _RoundButton(
                        icon: Symbols.arrow_back,
                        label: 'Back',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: SpdSpacing.s8),
                      Expanded(
                        child: SpdAddressField(
                          label: '',
                          hint: 'Search, or drag the map',
                          enabled: !_saving,
                          onSelected: (place) async {
                            setState(() {
                              _centre = place.position;
                              _resolved = place;
                            });
                            await _mapController.move(place.position, zoom: 17);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(
                    right: SpdSpacing.s12,
                    bottom: SpdSpacing.s12,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _RoundButton(
                      icon: Symbols.my_location,
                      label: 'Use my location',
                      onTap: _useMyLocation,
                    ),
                  ),
                ),
                _Measured(
                  onHeight: (height) {
                    if ((height - _cardHeight).abs() < 0.5) return;
                    // After the frame: this arrives during layout.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _cardHeight = height);
                    });
                  },
                  child: _ConfirmCard(
                    resolving: _resolving,
                    label: _resolved?.shortLabel,
                    landmark: _landmark,
                    digitalAddress: _digitalAddress,
                    error: _error,
                    saving: _saving,
                    onSave: _save,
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

/// Reports its child's height as it changes.
///
/// The confirm card grows with the text scale, with a long reverse geocoded
/// label and with an error message. A fixed guess for its height is what put
/// the pin back underneath it on the phones that have a large display size,
/// which are the ones this was reported on.
class _Measured extends StatelessWidget {
  const _Measured({required this.child, required this.onHeight});

  final Widget child;
  final ValueChanged<double> onHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return _HeightReporter(onHeight: onHeight, child: child);
      },
    );
  }
}

class _HeightReporter extends SingleChildRenderObjectWidget {
  const _HeightReporter({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeightReporter(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeightReporter renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderHeightReporter extends RenderProxyBox {
  _RenderHeightReporter(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Semantics(
      button: true,
      label: label,
      child: SpdScaleTap(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: p.surface,
            shape: BoxShape.circle,
            border: Border.all(color: p.border),
            boxShadow: const [SpdShadows.shadow2],
          ),
          child: Icon(icon, size: 20, color: p.textPrimary),
        ),
      ),
    );
  }
}

/// What the pin resolved to, and the two things only the customer can add.
class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard({
    required this.resolving,
    required this.label,
    required this.landmark,
    required this.digitalAddress,
    required this.error,
    required this.saving,
    required this.onSave,
  });

  final bool resolving;
  final String? label;
  final TextEditingController landmark;
  final TextEditingController digitalAddress;
  final String? error;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(SpdRadius.r28),
        ),
        border: Border.all(color: p.border),
        boxShadow: const [SpdShadows.shadow5],
      ),
      padding: EdgeInsets.fromLTRB(
        SpdSpacing.s20,
        SpdSpacing.s16,
        SpdSpacing.s20,
        SpdSpacing.s20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Symbols.location_on, size: 18, fill: 1, color: p.primary),
                const SizedBox(width: SpdSpacing.s8),
                Expanded(
                  child: Text(
                    resolving
                        ? 'Finding this place...'
                        : (label ?? 'Dropped pin'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpdText.titleMedium.copyWith(color: p.textPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SpdSpacing.s12),
            SpdTextField(
              label: 'Landmark',
              hint: 'Opposite the blue kiosk, second gate',
              controller: landmark,
              enabled: !saving,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: SpdSpacing.s8),
            Text(
              'This is what your rider looks for when they arrive.',
              style: SpdText.labelMedium.copyWith(color: p.textTertiary),
            ),
            const SizedBox(height: SpdSpacing.s16),
            SpdTextField(
              label: 'Ghana Post GPS (optional)',
              hint: 'GA-183-9425',
              controller: digitalAddress,
              enabled: !saving,
              errorText: error,
              textCapitalization: TextCapitalization.characters,
            ),
            const SizedBox(height: SpdSpacing.s16),
            SpdPrimaryButton(
              label: 'Use this location',
              isLoading: saving,
              onPressed: saving ? null : onSave,
            ),
          ],
        ),
      ),
    );
  }
}
