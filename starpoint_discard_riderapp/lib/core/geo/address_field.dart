import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/result.dart';
import '../data/paging.dart';
import '../design/theme.dart';
import '../design/tokens.g.dart';
import 'geo_models.dart';
import 'geo_service.dart';

/// An address input that suggests real places as the user types.
///
/// Typing a free text address and hoping it is findable is the wrong shape for
/// this service: a rider has to physically arrive at the place, so the address
/// has to carry coordinates rather than just words. Every suggestion here comes
/// back with a position attached, which is what makes the result
/// routable.
///
/// The behaviour that matters is in the request handling rather than the
/// layout:
///
///   - Keystrokes are debounced, so a ten letter street costs one request
///     rather than ten. A short query costs one request rather than one a
///     second and would otherwise be within its rights to block the app.
///   - Responses are sequenced. Search results arrive out of order often enough
///     that without a guard, "Osu" can overwrite the results for "Osu Oxford
///     Street" and quietly show the user the wrong list.
///   - Fewer than three characters never searches, because the results are
///     meaningless and the request is pure cost.
class SpdAddressField extends ConsumerStatefulWidget {
  const SpdAddressField({
    super.key,
    required this.label,
    required this.onSelected,
    this.hint = 'Search for a place or street',
    this.initialText,
    this.errorText,
    this.enabled = true,
    this.showCurrentLocation = true,
    this.autofocus = false,
  });

  final String label;

  /// Fired when the user commits to a place, never on every keystroke.
  final ValueChanged<GeoPlace> onSelected;

  final String hint;
  final String? initialText;
  final String? errorText;
  final bool enabled;

  /// Offers "Use my current location", which is how most people answer this
  /// question when they are standing at the address.
  final bool showCurrentLocation;
  final bool autofocus;

  @override
  ConsumerState<SpdAddressField> createState() => _SpdAddressFieldState();
}

class _SpdAddressFieldState extends ConsumerState<SpdAddressField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  final _focus = FocusNode();
  final _debouncer = Debouncer(delay: const Duration(milliseconds: 400));

  List<GeoPlace> _suggestions = const [];
  bool _isSearching = false;
  bool _isLocating = false;
  String? _searchError;

  /// Guards against out of order responses. Only the newest query may write to
  /// the list; an older one that arrives late is dropped.
  int _queryId = 0;

  /// Suppresses the search that the controller's own update would otherwise
  /// trigger when a suggestion is written into the field.
  bool _suppressNextSearch = false;

  static const _minQueryLength = 3;

  @override
  void dispose() {
    _debouncer.dispose();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    if (_suppressNextSearch) {
      _suppressNextSearch = false;
      return;
    }
    if (value.trim().length < _minQueryLength) {
      _debouncer.dispose();
      setState(() {
        _suggestions = const [];
        _isSearching = false;
        _searchError = null;
      });
      return;
    }
    setState(() => _isSearching = true);
    _debouncer.run(() => _search(value));
  }

  Future<void> _search(String query) async {
    final id = ++_queryId;
    final result = await ref.read(geoServiceProvider).search(query);
    // A response for a query the user has already typed past is worse than no
    // response, because it silently contradicts what is on screen.
    if (!mounted || id != _queryId) return;

    setState(() {
      _isSearching = false;
      switch (result) {
        case Ok(:final value):
          _suggestions = value;
          _searchError = value.isEmpty ? 'No places match that.' : null;
        case Err(:final failure):
          _suggestions = const [];
          _searchError = failure.message;
      }
    });
  }

  void _select(GeoPlace place) {
    _suppressNextSearch = true;
    _controller.text = place.label;
    _focus.unfocus();
    setState(() {
      _suggestions = const [];
      _searchError = null;
      _isSearching = false;
    });
    widget.onSelected(place);
  }

  /// Resolves the device position into a real address.
  ///
  /// The coordinates alone would be enough to route a rider, but a customer
  /// confirming a pickup needs to read a street name to know it is right, so
  /// this reverse geocodes before reporting anything.
  Future<void> _useCurrentLocation() async {
    setState(() {
      _isLocating = true;
      _searchError = null;
    });

    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() => _searchError = 'Location permission is off.');
        }
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;

      final place = await ref
          .read(geoServiceProvider)
          .reverseGeocode(LatLng(position.latitude, position.longitude));
      if (!mounted) return;

      switch (place) {
        case Ok(:final value):
          _select(value);
        case Err(:final failure):
          setState(() => _searchError = failure.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _searchError = 'Could not read your location.');
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label.isNotEmpty) ...[
          Text(
            widget.label,
            style: SpdText.headlineSmall.copyWith(fontSize: 16),
          ),
          const SizedBox(height: SpdSpacing.s8),
        ],
        TextField(
          controller: _controller,
          focusNode: _focus,
          enabled: widget.enabled,
          autofocus: widget.autofocus,
          onChanged: _onChanged,
          textInputAction: TextInputAction.search,
          style: SpdText.bodyLarge.copyWith(color: context.spd.textPrimary),
          cursorColor: context.spd.textPrimary,
          decoration: InputDecoration(
            hintText: widget.hint,
            prefixIcon: Icon(Symbols.search, color: context.spd.textTertiary),
            suffixIcon: _buildSuffix(),
            filled: true,
            fillColor: context.spd.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
              vertical: SpdSpacing.s16,
            ),
            enabledBorder: _border(
              hasError ? context.spd.danger : Colors.transparent,
            ),
            focusedBorder: _border(
              hasError ? context.spd.danger : context.spd.textPrimary,
              1.5,
            ),
            disabledBorder: _border(Colors.transparent),
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(
              top: SpdSpacing.s4,
              left: SpdSpacing.s4,
            ),
            child: Text(
              widget.errorText!,
              style: SpdText.labelMedium.copyWith(color: context.spd.danger),
            ),
          ),
        if (widget.showCurrentLocation)
          _CurrentLocationButton(
            isLoading: _isLocating,
            onPressed: widget.enabled && !_isLocating
                ? _useCurrentLocation
                : null,
          ),
        _Suggestions(
          places: _suggestions,
          message: _searchError,
          onSelected: _select,
        ),
      ],
    );
  }

  Widget? _buildSuffix() {
    if (_isSearching) {
      return Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: context.spd.textTertiary,
          ),
        ),
      );
    }
    if (_controller.text.isEmpty) return null;
    return IconButton(
      tooltip: 'Clear',
      icon: Icon(Symbols.close, color: context.spd.textTertiary),
      onPressed: () {
        _controller.clear();
        _onChanged('');
      },
    );
  }

  static OutlineInputBorder _border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        borderSide: BorderSide(color: color, width: width),
      );
}

/// The fastest way to answer "where should we collect from?".
///
/// This was a grey `TextButton.icon` in `textSecondary`, tucked between the
/// search field and the suggestions list. It was the least prominent thing on
/// the screen while being, by this widget's own reckoning, how most people
/// answer the question: standing at the address, the honest answer is "here".
/// Styled as a hint it read as a footnote, and people typed instead, which in
/// Ghana means typing a street name that often is not how the place is known.
///
/// So it is now a control: full width, its own surface, a brand coloured glyph
/// and a line saying what it saves you. It deliberately does not use the
/// primary fill, because the primary action on these screens is confirming the
/// address, and two filled buttons competing is how neither gets read.
class _CurrentLocationButton extends StatelessWidget {
  const _CurrentLocationButton({required this.isLoading, this.onPressed});

  final bool isLoading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final enabled = onPressed != null;
    // Disabled still has to be legible rather than invisible, which a faded
    // version of an already muted grey is not.
    final accent = enabled ? p.primary : p.textTertiary;

    return Padding(
      padding: const EdgeInsets.only(top: SpdSpacing.s12),
      child: Semantics(
        button: true,
        container: true,
        excludeSemantics: true,
        enabled: enabled,
        label: isLoading
            ? 'Finding your location'
            : 'Use my current location. The quickest way to set a pickup point.',
        child: Material(
          color: enabled ? p.primaryMuted : p.surface,
          borderRadius: BorderRadius.circular(SpdRadius.r15),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(SpdRadius.r15),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SpdSpacing.s12,
                vertical: SpdSpacing.s12,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(SpdRadius.r15),
                border: Border.all(
                  color: enabled ? p.primary.withValues(alpha: 0.42) : p.border,
                ),
              ),
              child: Row(
                children: [
                  // A chip behind the glyph, the same cue the settings rows
                  // use, so this reads as an action and not as a label.
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: enabled
                          ? p.primary.withValues(alpha: 0.18)
                          : p.surfaceRaised,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: isLoading
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: accent,
                              ),
                            )
                          : Icon(
                              Symbols.my_location,
                              size: 20,
                              fill: 1,
                              color: accent,
                            ),
                    ),
                  ),
                  const SizedBox(width: SpdSpacing.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLoading ? 'Finding you' : 'Use my current location',
                          style: SpdText.titleSmall.copyWith(
                            fontSize: 15,
                            color: enabled ? p.textPrimary : p.textTertiary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        Text(
                          isLoading
                              ? 'Reading your position'
                              : 'The quickest way to set a pickup point',
                          style: SpdText.labelMedium.copyWith(
                            color: p.textSecondary,
                          ),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                  if (!isLoading) ...[
                    const SizedBox(width: SpdSpacing.s8),
                    Icon(Symbols.arrow_forward, size: 18, color: accent),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The results list.
///
/// Rendered inline rather than in a floating overlay so it cannot end up
/// detached from the field on a small screen or behind the keyboard, which is
/// the usual failure of overlay based autocompletes on a 360 wide phone.
class _Suggestions extends StatelessWidget {
  const _Suggestions({
    required this.places,
    required this.message,
    required this.onSelected,
  });

  final List<GeoPlace> places;
  final String? message;
  final ValueChanged<GeoPlace> onSelected;

  @override
  Widget build(BuildContext context) {
    if (places.isEmpty && message == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: SpdSpacing.s8),
      // Material rather than a decorated box: a ListTile paints its background
      // and its tap ripple onto the nearest Material, so a coloured box over
      // the top would swallow the only feedback a tap gives.
      child: Material(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        clipBehavior: Clip.antiAlias,
        child: places.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(SpdSpacing.s16),
                child: Text(
                  message!,
                  style: SpdText.bodyMedium.copyWith(
                    color: context.spd.textSecondary,
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final place in places)
                    ListTile(
                      leading: Icon(
                        Symbols.location_on,
                        color: context.spd.textSecondary,
                      ),
                      title: Text(
                        place.shortLabel,
                        style: SpdText.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        place.label,
                        style: SpdText.bodySmall.copyWith(
                          color: context.spd.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => onSelected(place),
                    ),
                ],
              ),
      ),
    );
  }
}
