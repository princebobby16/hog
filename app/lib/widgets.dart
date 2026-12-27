import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'theme.dart';

/// Plain text that can be switched on. Only the selected option has a tint.
class Toggle extends StatelessWidget {
  const Toggle({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? HogColors.selectedToggle : Colors.transparent,
      borderRadius: HogSpace.buttonRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: HogSpace.buttonRadius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: HogText.body.copyWith(
              color: selected ? HogColors.text : HogColors.softText,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A button for the dark base. The coloured one is only for removing things.
class BaseButton extends StatelessWidget {
  const BaseButton.remove(this.label, {super.key, required this.onTap})
    : _background = HogColors.remove,
      _color = HogColors.onRemove;

  const BaseButton.quiet(this.label, {super.key, required this.onTap})
    : _background = Colors.transparent,
      _color = HogColors.quietOnDark;

  final String label;
  final VoidCallback onTap;
  final Color _background;
  final Color _color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: _background,
      borderRadius: HogSpace.buttonRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: HogSpace.buttonRadius,
        hoverColor: Colors.white.withValues(alpha: 0.1),
        focusColor: Colors.white.withValues(alpha: 0.25),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: MixedText(
            label,
            style: HogText.body.copyWith(
              color: _color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    ),
  );
}

class Headline extends StatelessWidget {
  const Headline(this.first, this.second, this.soft, {super.key});
  final String first;
  final String second;
  final String soft;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MixedText(
        first,
        style: HogText.headline.copyWith(color: HogColors.headlineGrey),
      ),
      MixedText(second, style: HogText.headline),
      const SizedBox(height: 10),
      MixedText(soft, style: HogText.body.copyWith(color: HogColors.softText)),
    ],
  );
}

/// A bar made of separate segments. [value] goes from 0 to 1.
class SegmentMeter extends StatelessWidget {
  const SegmentMeter(
    this.value, {
    super.key,
    this.segments = 40,
    this.height = 20,
    this.gap = 4,
    this.color = HogColors.meterOn,
  });
  final double value;
  final int segments;
  final double height;
  final double gap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final lit = (value.clamp(0, 1) * segments).round();
    return SizedBox(
      height: height,
      child: Row(
        spacing: gap,
        children: [
          for (var i = 0; i < segments; i++)
            Expanded(
              child: ColoredBox(
                color: i < lit ? color : HogColors.meterOff,
                child: const SizedBox.expand(),
              ),
            ),
        ],
      ),
    );
  }
}

/// The bottom of the window: a meter, then a message and its buttons.
class DarkBase extends StatelessWidget {
  const DarkBase({
    super.key,
    required this.stats,
    required this.message,
    this.buttons = const [],
    this.disk = false,
  });
  final SystemStats? stats;
  final String message;
  final List<Widget> buttons;

  /// Shows the disk in the meter instead of memory.
  final bool disk;

  static String _gb(int bytes) =>
      (bytes / (1 << 30)).toStringAsFixed(1).replaceFirst('.0', '');

  @override
  Widget build(BuildContext context) {
    final (used, total, text) = switch (stats) {
      null => (0, 0, disk ? '– GB free' : '– / – GB'),
      final s when disk => (
        s.diskTotal - s.diskFree,
        s.diskTotal,
        '${_gb(s.diskFree)} GB free of ${_gb(s.diskTotal)}',
      ),
      final s => (
        s.memoryUsed,
        s.memoryTotal,
        '${_gb(s.memoryUsed)} / ${_gb(s.memoryTotal)} GB',
      ),
    };
    return ColoredBox(
      color: HogColors.dark,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HogSpace.window,
          22,
          HogSpace.window,
          16,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  disk ? 'DISK' : 'MEM',
                  style: HogText.number.copyWith(color: HogColors.meterLabel),
                ),
                const SizedBox(width: 16),
                Expanded(child: SegmentMeter(total == 0 ? 0 : used / total)),
                const SizedBox(width: 16),
                Text(
                  text,
                  style: HogText.number.copyWith(color: HogColors.onDark),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 40, // so the base doesn't jump when buttons appear
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: MixedText(
                        message,
                        style: HogText.body.copyWith(color: HogColors.onDark),
                      ),
                    ),
                  ),
                  ...buttons,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
