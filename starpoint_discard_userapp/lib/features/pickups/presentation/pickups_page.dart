import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/core.dart';
import '../../shell/presentation/app_shell.dart';
import 'manage_pickups_page.dart';

/// The Pickups tab: what is live now, and everything that came before.
///
/// These used to be two routes rendering the same widget with a flag flipped,
/// reached from two separate tiles on the home grid. They were always one
/// screen, so they are now one screen with a segmented control, which also
/// makes the relationship between them visible rather than something you had to
/// already know.
class PickupsPage extends ConsumerStatefulWidget {
  const PickupsPage({super.key, this.showHistory = false});

  /// Opens straight onto history, which is what the old separate route did.
  final bool showHistory;

  @override
  ConsumerState<PickupsPage> createState() => _PickupsPageState();
}

class _PickupsPageState extends ConsumerState<PickupsPage> {
  late bool _history = widget.showHistory;

  @override
  void didUpdateWidget(PickupsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A deep link arriving while the tab is already open should still move it.
    if (widget.showHistory != oldWidget.showHistory) {
      setState(() => _history = widget.showHistory);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.spd.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SpdSpacing.s20,
                SpdSpacing.s16,
                SpdSpacing.s20,
                SpdSpacing.s8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Pickups', style: SpdText.headlineLarge),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SpdSpacing.s20,
                vertical: SpdSpacing.s8,
              ),
              child: _Segmented(
                labels: const ['Active', 'History'],
                selected: _history ? 1 : 0,
                onChanged: (index) => setState(() => _history = index == 1),
              ),
            ),
            Expanded(
              // The list, its search field and its paging already exist and are
              // tested. Only the chrome around them changed.
              child: ManagePickupsPage(
                key: ValueKey(_history),
                historyMode: _history,
                embedded: true,
                scrollPadding: spdShellScrollPadding(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Two-up switch with a sliding indicator.
///
/// Built here rather than using `SegmentedButton` because the Material one
/// brings its own light surface colours and outline, which fight this palette
/// and cannot be tuned into it without more overrides than the widget is worth.
class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.spd.surface,
        borderRadius: BorderRadius.circular(SpdRadius.r15),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / labels.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: SpdMotion.resolve(context, SpdMotion.fast),
                curve: SpdMotion.standard,
                left: segment * selected,
                width: segment,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.spd.textPrimary,
                    borderRadius: BorderRadius.circular(SpdRadius.r12),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (index, label) in labels.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: index == selected,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(index),
                          child: Center(
                            child: SpdFittedLabel(
                              label,
                              style: SpdText.titleSmall.copyWith(
                                color: index == selected
                                    ? context.spd.background
                                    : context.spd.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
