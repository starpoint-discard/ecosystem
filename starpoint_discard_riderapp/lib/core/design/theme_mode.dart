import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local_cache.dart';
import 'motion.dart';
import 'theme.dart';
import 'tokens.g.dart';

/// Which theme the person has chosen, if any.
///
/// Stored outside [LocalCache] on purpose, for the same reason the onboarding
/// flag is: everything in that cache is wiped on sign out so one person's data
/// cannot wait on a shared handset for the next. An appearance preference is a
/// fact about the handset rather than about anyone signed in, and a theme that
/// reset itself to system every time somebody signed out would read as a bug.
class SpdThemeStore {
  const SpdThemeStore(this._preferences);

  final SharedPreferences _preferences;

  static const _key = 'spd.theme.mode';

  /// The stored choice, defaulting to [ThemeMode.system].
  ///
  /// An unrecognised stored value also means system. The set of modes could
  /// change across an app update, and falling back to the platform is always a
  /// defensible answer, where throwing on a bad string would be a crash on
  /// launch that no amount of reinstalling explains.
  ThemeMode get mode => switch (_preferences.getString(_key)) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> write(ThemeMode mode) => switch (mode) {
    // System is the absence of a choice, so it is stored as one. Writing the
    // word "system" would work too, but removing the key means a later change
    // of default is picked up by everyone who never expressed a preference.
    ThemeMode.system => _preferences.remove(_key),
    ThemeMode.light => _preferences.setString(_key, 'light'),
    ThemeMode.dark => _preferences.setString(_key, 'dark'),
  };
}

final spdThemeStoreProvider = Provider<SpdThemeStore>(
  (ref) => SpdThemeStore(ref.watch(sharedPreferencesProvider)),
);

/// The active theme mode, read by `MaterialApp.themeMode`.
///
/// Seeded synchronously from the store so the first frame is already in the
/// right theme. Resolving it asynchronously would paint one frame of the
/// default and then flip, which is the flash every theme implementation has to
/// avoid and most do not.
class SpdThemeController extends StateNotifier<ThemeMode> {
  SpdThemeController(this._store) : super(_store.mode);

  final SpdThemeStore _store;

  Future<void> set(ThemeMode mode) async {
    if (mode == state) return;
    // State first: the switch is the whole point of the interaction, so it
    // should not wait on a disk write to appear.
    state = mode;
    await _store.write(mode);
  }

  /// System, then light, then dark, then back. For a single-control toggle.
  Future<void> cycle() => set(switch (state) {
    ThemeMode.system => ThemeMode.light,
    ThemeMode.light => ThemeMode.dark,
    ThemeMode.dark => ThemeMode.system,
  });
}

final spdThemeModeProvider =
    StateNotifierProvider<SpdThemeController, ThemeMode>(
      (ref) => SpdThemeController(ref.watch(spdThemeStoreProvider)),
    );

/// What a [ThemeMode] is called, and the glyph that stands for it.
extension SpdThemeModeLabel on ThemeMode {
  String get spdLabel => switch (this) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  /// The longer form, for a subtitle that has room to explain itself.
  String get spdDescription => switch (this) {
    ThemeMode.system => 'Follows your phone settings',
    ThemeMode.light => 'Always light',
    ThemeMode.dark => 'Always dark',
  };

  IconData get spdIcon => switch (this) {
    ThemeMode.system => Symbols.contrast,
    ThemeMode.light => Symbols.light_mode,
    ThemeMode.dark => Symbols.dark_mode,
  };
}

/// Keeps the status and navigation bars in step with the active theme.
///
/// Worth its own widget rather than a line in `main`. The overlay style was set
/// once at startup from the dark palette, so switching to light would leave
/// white status bar icons on a near white background: the clock and the battery
/// would simply disappear. It cannot be set from `build` either, because that
/// is a platform side effect, so it is applied from [didChangeDependencies],
/// which is exactly when the inherited theme has changed.
class SpdSystemBars extends StatefulWidget {
  const SpdSystemBars({super.key, required this.child});

  final Widget child;

  @override
  State<SpdSystemBars> createState() => _SpdSystemBarsState();
}

class _SpdSystemBarsState extends State<SpdSystemBars> {
  Brightness? _applied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _applied) return;
    _applied = brightness;
    SystemChrome.setSystemUIOverlayStyle(SpdTheme.overlayStyle(brightness));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The appearance control: system, light or dark, as three segments with a pill
/// that slides between them.
///
/// Three segments rather than a switch because a switch has two positions and
/// there are three answers. "Follow the system" is not a midpoint between light
/// and dark, it is a different kind of answer, and the usual workaround of a
/// switch plus a separate "automatic" row makes somebody operate two controls
/// to express one preference.
///
/// Collapses to icons alone when there is not room for the labels, which on the
/// narrowest phone at the largest text scale there is not.
class SpdThemeToggle extends ConsumerWidget {
  const SpdThemeToggle({super.key});

  /// Width below which the labels are dropped.
  ///
  /// Three segments of a 19dp glyph, an 8dp gap and "System" at the 1.3 text
  /// scale ceiling need about this much before the longest label starts to
  /// clip. Below it the glyphs carry the meaning, with the name in the tooltip
  /// and in the semantics label.
  static const double labelBreakpoint = 272;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.spd;
    const modes = ThemeMode.values;
    final selected = ref.watch(spdThemeModeProvider);
    final index = modes.indexOf(selected);

    return LayoutBuilder(
      builder: (context, constraints) {
        // An unbounded width cannot be measured, so assume there is room
        // rather than collapsing a control that may well be on a tablet.
        final width = constraints.maxWidth;
        final showLabels = !width.isFinite || width >= labelBreakpoint;

        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.surfaceSunken,
            borderRadius: BorderRadius.circular(SpdRadius.r16),
            border: Border.all(color: p.border),
          ),
          // The pill and the labels are one animation on one curve, driven by
          // a single builder, for the reason the navigation bar learned the
          // hard way: separate builders on separate curves drift apart in
          // flight and the control stops feeling like one object.
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: index.toDouble()),
            duration: SpdMotion.resolve(context, SpdMotion.navGlide),
            curve: SpdMotion.navCurve,
            builder: (context, position, _) => Stack(
              children: [
                // Positioned by fraction, so no segment has to be measured and
                // nothing relayouts as the pill travels.
                Positioned.fill(
                  child: Align(
                    // Alignment runs -1 to 1 across the row, so the middle
                    // segment sits at 0.
                    alignment: Alignment(
                      (position / (modes.length - 1)) * 2 - 1,
                      0,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: 1 / modes.length,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: BorderRadius.circular(SpdRadius.r12),
                          boxShadow: [
                            BoxShadow(
                              color: p.primary.withValues(alpha: 0.28),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < modes.length; i++)
                      Expanded(
                        child: _Segment(
                          mode: modes[i],
                          // How much of the pill this segment is under, which
                          // is what tints its glyph and label, so the colour
                          // hands over mid glide instead of snapping.
                          weight: (1 - (i - position).abs()).clamp(0.0, 1.0),
                          showLabel: showLabels,
                          onTap: () => ref
                              .read(spdThemeModeProvider.notifier)
                              .set(modes[i]),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.mode,
    required this.weight,
    required this.showLabel,
    required this.onTap,
  });

  final ThemeMode mode;
  final double weight;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.spd;
    final foreground =
        Color.lerp(p.textSecondary, p.primaryText, weight) ?? p.textSecondary;

    return Tooltip(
      message: mode.spdDescription,
      child: Semantics(
        // A node of its own, with the children left out of it. Without
        // `container` the label is merged with whatever the row renders, so a
        // screen reader announced "System theme System"; and when the label is
        // dropped at a narrow width there would be no node to find at all.
        container: true,
        excludeSemantics: true,
        button: true,
        selected: weight > 0.5,
        label: '${mode.spdLabel} theme',
        // A scale squeeze rather than an ink ripple. The pill is already the
        // selection, and a ripple spreading over it reads as a second,
        // competing highlight. It also has no Material of its own to spread
        // on: the ink would land on the Scaffold behind the container.
        child: SpdScaleTap(
          onTap: onTap,
          scale: 0.95,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // The glyph fills as it is selected, the same cue the
                // navigation bar uses, so selection means one thing everywhere.
                Icon(mode.spdIcon, size: 19, fill: weight, color: foreground),
                if (showLabel) ...[
                  const SizedBox(width: SpdSpacing.s8),
                  // Flexible, not Expanded: at the tightest width the label
                  // should give up its space rather than force the row wider.
                  Flexible(
                    child: Text(
                      mode.spdLabel,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: SpdText.labelLarge.copyWith(color: foreground),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A settings card that shows the current appearance and the control for it.
///
/// Packaged together because every screen that offers this wants the same
/// arrangement, and because the subtitle has to say which theme the system is
/// actually resolving to. "System" on its own does not tell somebody why their
/// app is dark at night.
class SpdAppearanceCard extends ConsumerWidget {
  const SpdAppearanceCard({super.key, this.title = 'Appearance'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.spd;
    final mode = ref.watch(spdThemeModeProvider);
    final resolved = Theme.of(context).brightness == Brightness.dark
        ? 'dark'
        : 'light';

    return Container(
      padding: const EdgeInsets.all(SpdSpacing.s16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: SpdText.bodyLarge.copyWith(fontSize: 16),
                ),
              ),
              const SizedBox(width: SpdSpacing.s8),
              Icon(mode.spdIcon, size: 20, fill: 1, color: p.primary),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            mode == ThemeMode.system
                ? 'Following your phone, which is $resolved right now'
                : mode.spdDescription,
            style: SpdText.labelMedium.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: SpdSpacing.s12),
          const SpdThemeToggle(),
        ],
      ),
    );
  }
}
