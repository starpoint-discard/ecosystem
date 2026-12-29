import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Living style guide for the tokens generated from Figma.
///
/// This is not scaffolding to delete later. It is how a change to
/// `design/tokens.json` gets reviewed on a real device, and it is the Slice 0
/// proof that the bundled Inter and Poppins faces, the Material Symbols font,
/// the colour tokens and the motion system all resolve correctly.
class DesignSystemPage extends StatelessWidget {
  const DesignSystemPage({super.key, required this.app});

  /// Which app is being previewed, shown in the header.
  final String app;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            SpdSpacing.s20,
            SpdSpacing.s24,
            SpdSpacing.s20,
            SpdSpacing.s48,
          ),
          children: [
            _Header(app: app),
            const SizedBox(height: SpdSpacing.s32),
            const _Section(title: 'Waste streams', child: _WasteStreams()),
            const SizedBox(height: SpdSpacing.s32),
            const _Section(title: 'Type ramp', child: _TypeRamp()),
            const SizedBox(height: SpdSpacing.s32),
            const _Section(title: 'Surfaces and text', child: _Surfaces()),
            const SizedBox(height: SpdSpacing.s32),
            const _Section(title: 'Controls', child: _Controls()),
            const SizedBox(height: SpdSpacing.s32),
            const _Section(title: 'Material Symbols', child: _Symbols()),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.app});
  final String app;

  @override
  Widget build(BuildContext context) {
    return SpdFadeIn(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Starpoint Discard', style: SpdText.headlineMedium),
          const SizedBox(height: SpdSpacing.s4),
          Text(
            '$app  ·  design tokens generated from Figma',
            style: SpdText.bodySmall.copyWith(color: context.spd.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title.toUpperCase(),
          style: SpdText.labelMedium.copyWith(
            color: context.spd.textTertiary,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: SpdSpacing.s12),
        child,
      ],
    );
  }
}

class _WasteStreams extends StatelessWidget {
  const _WasteStreams();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (index, stream) in WasteStream.values.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: SpdSpacing.s12),
            child: SpdFadeIn(
              delay: SpdMotion.stagger(index),
              child: Container(
                padding: const EdgeInsets.all(SpdSpacing.s16),
                decoration: BoxDecoration(
                  color: context.spd.surface,
                  borderRadius: BorderRadius.circular(SpdRadius.r15),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: stream.accent,
                        borderRadius: BorderRadius.circular(SpdRadius.r12),
                      ),
                      child: Icon(
                        Symbols.delete_forever,
                        color: context.spd.background,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: SpdSpacing.s16),
                    Expanded(
                      child: Text(stream.label, style: SpdText.titleSmall),
                    ),
                    Text(
                      // Rendering the token value makes a bad colour obvious.
                      '#${(stream.accent.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                      style: SpdText.labelSmall.copyWith(
                        color: context.spd.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TypeRamp extends StatelessWidget {
  const _TypeRamp();

  static const _samples = <(String, TextStyle)>[
    ('display', SpdText.display),
    ('headlineLarge', SpdText.headlineLarge),
    ('headlineMedium', SpdText.headlineMedium),
    ('titleMedium', SpdText.titleMedium),
    ('bodyLarge', SpdText.bodyLarge),
    ('bodySmall', SpdText.bodySmall),
    ('labelLarge (Poppins)', SpdText.labelLarge),
    ('labelSmall', SpdText.labelSmall),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (name, style) in _samples)
          Padding(
            padding: const EdgeInsets.only(bottom: SpdSpacing.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name  ${style.fontSize?.round()}/${style.fontWeight?.value}',
                  style: SpdText.labelSmall.copyWith(
                    color: context.spd.textTertiary,
                  ),
                ),
                Text('Smart waste disposal', style: style),
              ],
            ),
          ),
      ],
    );
  }
}

class _Surfaces extends StatelessWidget {
  const _Surfaces();

  @override
  Widget build(BuildContext context) {
    final swatches = <(String, Color, Color)>[
      ('background', context.spd.background, context.spd.textPrimary),
      ('surface', context.spd.surface, context.spd.textPrimary),
      ('textSecondary', context.spd.background, context.spd.textSecondary),
      ('textTertiary', context.spd.background, context.spd.textTertiary),
      ('success', context.spd.background, context.spd.success),
      ('warning', context.spd.background, context.spd.warning),
      ('danger', context.spd.background, context.spd.danger),
      ('info', context.spd.background, context.spd.info),
    ];

    return Wrap(
      spacing: SpdSpacing.s12,
      runSpacing: SpdSpacing.s12,
      children: [
        for (final (name, bg, fg) in swatches)
          Container(
            width: 150,
            padding: const EdgeInsets.all(SpdSpacing.s12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(SpdRadius.r12),
              border: Border.all(
                color: context.spd.textTertiary.withValues(alpha: 0.3),
              ),
            ),
            child: Text(name, style: SpdText.bodySmall.copyWith(color: fg)),
          ),
      ],
    );
  }
}

class _Controls extends StatefulWidget {
  const _Controls();

  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: () => setState(() => _taps++),
          child: Text(_taps == 0 ? 'Request Pickup' : 'Tapped $_taps times'),
        ),
        const SizedBox(height: SpdSpacing.s12),
        OutlinedButton(onPressed: () {}, child: const Text('Manage Pickups')),
        const SizedBox(height: SpdSpacing.s12),
        const FilledButton(onPressed: null, child: Text('Disabled')),
        const SizedBox(height: SpdSpacing.s16),
        const TextField(
          decoration: InputDecoration(
            hintText: 'Digital address, for example GA-183-9425',
            prefixIcon: Icon(Symbols.location_on),
          ),
        ),
      ],
    );
  }
}

class _Symbols extends StatelessWidget {
  const _Symbols();

  /// The symbols the Figma file actually uses, so a missing glyph shows up here.
  static const _icons = <IconData>[
    Symbols.home,
    Symbols.settings,
    Symbols.notifications,
    Symbols.search,
    Symbols.delete_forever,
    Symbols.more_vert,
    Symbols.arrow_drop_down,
    Symbols.location_on,
    Symbols.my_location,
    Symbols.navigation,
    Symbols.add_a_photo,
    Symbols.add_task,
    Symbols.check_circle,
    Symbols.task_alt,
    Symbols.history,
    Symbols.info,
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SpdSpacing.s16,
      runSpacing: SpdSpacing.s16,
      children: [
        for (final icon in _icons)
          Icon(icon, size: 28, color: context.spd.textSecondary),
      ],
    );
  }
}
