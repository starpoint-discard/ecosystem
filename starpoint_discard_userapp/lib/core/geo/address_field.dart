import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/result.dart';
import '../data/paging.dart';
import '../design/tokens.g.dart';
import 'geo_models.dart';
import 'geo_service.dart';

/// An address input that suggests real places as the user types.
///
/// Typing a free text address and hoping it is findable is the wrong shape for
/// this service: a rider has to physically arrive at the place, so the address
/// has to carry coordinates rather than just words. Every suggestion here comes
/// back from Nominatim with a position attached, which is what makes the result
/// routable.
///
/// The behaviour that matters is in the request handling rather than the
/// layout:
///
///   - Keystrokes are debounced, so a ten letter street costs one request
///     rather than ten. Nominatim's usage policy asks for at most one request a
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
    final hasError =
        widget.errorText != null && widget.errorText!.isNotEmpty;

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
          style: SpdText.bodyLarge.copyWith(color: SpdColors.textPrimary),
          cursorColor: SpdColors.textPrimary,
          decoration: InputDecoration(
            hintText: widget.hint,
            prefixIcon: const Icon(
              Symbols.search,
              color: SpdColors.textTertiary,
            ),
            suffixIcon: _buildSuffix(),
            filled: true,
            fillColor: SpdColors.neutral850,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SpdSpacing.s20,
              vertical: SpdSpacing.s16,
            ),
            enabledBorder: _border(
              hasError ? SpdColors.danger : Colors.transparent,
            ),
            focusedBorder: _border(
              hasError ? SpdColors.danger : SpdColors.textPrimary,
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
              style: SpdText.labelMedium.copyWith(color: SpdColors.danger),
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
      return const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: SpdColors.textTertiary,
          ),
        ),
      );
    }
    if (_controller.text.isEmpty) return null;
    return IconButton(
      tooltip: 'Clear',
      icon: const Icon(Symbols.close, color: SpdColors.textTertiary),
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

class _CurrentLocationButton extends StatelessWidget {
  const _CurrentLocationButton({required this.isLoading, this.onPressed});

  final bool isLoading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SpdSpacing.s8),
      child: TextButton.icon(
        onPressed: onPressed,
        icon: isLoading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: SpdColors.textSecondary,
                ),
              )
            : const Icon(Symbols.my_location, size: 18),
        label: Text(
          isLoading ? 'Finding you...' : 'Use my current location',
          style: SpdText.labelLarge.copyWith(color: SpdColors.textSecondary),
        ),
        style: TextButton.styleFrom(
          foregroundColor: SpdColors.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: SpdSpacing.s8),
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
        color: SpdColors.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
        clipBehavior: Clip.antiAlias,
        child: places.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(SpdSpacing.s16),
                child: Text(
                  message!,
                  style: SpdText.bodyMedium.copyWith(
                    color: SpdColors.textSecondary,
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final place in places)
                    ListTile(
                      leading: const Icon(
                        Symbols.location_on,
                        color: SpdColors.textSecondary,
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
                          color: SpdColors.textSecondary,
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
