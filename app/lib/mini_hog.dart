import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_group.dart';
import 'models.dart';
import 'mood.dart';
import 'theme.dart';
import 'widgets.dart';

/// Talks to the Windows part of the app, in windows/runner/flutter_window.cpp.
abstract final class HogWindow {
  static const _channel = MethodChannel('hog/window');

  static Future<void> float() => _channel.invokeMethod('float');
  static Future<void> open() => _channel.invokeMethod('open');
  static Future<void> quit() => _channel.invokeMethod('quit');
  static Future<void> drag() => _channel.invokeMethod('drag');

  /// Whether hog starts with Windows. Pass [on] to change it first.
  static Future<bool> startup([bool? on]) async =>
      await _channel.invokeMethod<bool>('startup', on) ?? false;
  static Future<void> roam(bool on) => _channel.invokeMethod('roam', on);
}

/// The small hog that floats around the desktop. Pointing at it shows its
/// buttons, and it can be dragged anywhere. Double-clicking the pig opens hog.
class MiniHog extends StatefulWidget {
  const MiniHog({
    super.key,
    required this.stats,
    required this.failed,
    this.hungriest,
  });
  final SystemStats? stats;

  /// Named when memory is getting full.
  final AppGroup? hungriest;
  final bool failed;

  /// The Windows part uses the same size.
  static const size = Size(280, 88);

  /// The normal window can't be this narrow.
  static bool fits(double width) => width < 500;

  @override
  State<MiniHog> createState() => _MiniHogState();
}

class _MiniHogState extends State<MiniHog> {
  bool _pointing = false;

  Mood get _mood =>
      widget.failed ? Mood.calm : moodFor(widget.stats?.memoryShare ?? 0);

  /// Null while calm.
  Color? get _alarm => switch (_mood) {
    Mood.calm => null,
    Mood.sweaty => HogColors.sweaty,
    Mood.panicked => HogColors.panicked,
  };

  @override
  Widget build(BuildContext context) => Material(
    color: HogColors.dark,
    // An outline that shows from the corner of your eye.
    shape: RoundedRectangleBorder(
      borderRadius: HogSpace.buttonRadius,
      side: _alarm == null
          ? BorderSide.none
          : BorderSide(color: _alarm!, width: 3),
    ),
    child: FittedBox(
      child: SizedBox.fromSize(
        size: MiniHog.size,
        child: MouseRegion(
          onEnter: (_) => setState(() => _pointing = true),
          onExit: (_) => setState(() => _pointing = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => HogWindow.drag(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  // Only here, because waiting for a second click would make the
                  // buttons slow.
                  GestureDetector(
                    onDoubleTap: HogWindow.open,
                    child: Semantics(
                      container: true,
                      label: 'Pig, ${_mood.name}',
                      child: CustomPaint(
                        size: const Size(56, 56),
                        painter: _PigPainter(_mood),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: _pointing ? const _Buttons() : _rows()),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _rows() {
    final stats = widget.stats;
    if (widget.failed || stats == null) {
      return Text(
        widget.failed ? 'The engine stopped' : 'Looking…',
        style: HogText.body.copyWith(color: HogColors.onDark),
      );
    }
    String percent(double share) => '${(share * 100).round()}%';
    final memory = stats.memoryShare;
    final hungriest = _mood == Mood.calm ? null : widget.hungriest;
    final cpu = stats.cpuPercent / 100;
    final disk = stats.diskTotal == 0
        ? 0.0
        : 1 - stats.diskFree / stats.diskTotal;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 5,
      children: [
        _Row('MEM', memory, percent(memory), alarm: _alarm),
        _Row('CPU', cpu, percent(cpu)),
        _Row('DISK', disk, '${(stats.diskFree / (1 << 30)).round()} GB free'),
        if (hungriest != null) _Hungriest(hungriest),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.share, this.value, {this.alarm});
  final String label;
  final double share;
  final String value;
  final Color? alarm;

  @override
  Widget build(BuildContext context) {
    final style = HogText.number.copyWith(fontSize: 11, height: 1.3);
    return Row(
      children: [
        SizedBox(
          width: 36,
          child: Text(
            label,
            style: style.copyWith(color: HogColors.meterLabel),
          ),
        ),
        Expanded(
          child: SegmentMeter(
            share,
            segments: 8,
            height: 8,
            gap: 2,
            color: alarm ?? HogColors.meterOn,
          ),
        ),
        SizedBox(
          width: 82,
          child: Text(
            value,
            maxLines: 1,
            textAlign: TextAlign.end,
            style: style.copyWith(color: alarm ?? HogColors.onDark),
          ),
        ),
      ],
    );
  }
}

/// Names the app using the most memory.
class _Hungriest extends StatelessWidget {
  const _Hungriest(this.app);
  final AppGroup app;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      Expanded(
        child: Text(
          '${app.name} is hogging',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: HogText.body.copyWith(
            fontSize: 11,
            height: 1.3,
            color: HogColors.onDark,
          ),
        ),
      ),
      Text(
        formatBytes(app.memory),
        style: HogText.number.copyWith(
          fontSize: 11,
          height: 1.3,
          color: HogColors.onDark,
        ),
      ),
    ],
  );
}

class _Buttons extends StatefulWidget {
  const _Buttons();

  @override
  State<_Buttons> createState() => _ButtonsState();
}

class _ButtonsState extends State<_Buttons> {
  // Kept while the buttons come and go.
  static bool? _roaming;

  @override
  Widget build(BuildContext context) {
    final roaming = _roaming ?? !MediaQuery.disableAnimationsOf(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _button('Open', HogWindow.open),
        _button(roaming ? 'Stay' : 'Roam', () {
          setState(() => _roaming = !roaming);
          HogWindow.roam(!roaming);
        }),
        _button('Quit', HogWindow.quit),
      ],
    );
  }

  Widget _button(String label, VoidCallback onTap) => Semantics(
    button: true,
    child: Material(
      color: HogColors.meterOff,
      borderRadius: HogSpace.buttonRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: HogSpace.buttonRadius,
        hoverColor: Colors.white.withValues(alpha: 0.1),
        child: SizedBox(
          width: 56,
          height: 34,
          child: Center(
            child: Text(
              label,
              style: HogText.body.copyWith(
                fontSize: 13,
                color: HogColors.onDark,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The pig from the app's icon, which sweats as memory fills up.
class _PigPainter extends CustomPainter {
  const _PigPainter(this.mood);
  final Mood mood;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn in the icon's own units: the face is 640 wide, ears included 660.
    canvas
      ..scale(size.width / 680)
      ..translate(-172, -180);
    final (faceColor, shadeColor) = switch (mood) {
      Mood.calm => (const Color(0xFFA3C8F8), const Color(0xFF6EA0E8)),
      Mood.sweaty => (HogColors.sweaty, HogColors.sweatyShade),
      Mood.panicked => (HogColors.panicked, HogColors.panickedShade),
    };
    final face = Paint()..color = faceColor;
    final shade = Paint()..color = shadeColor;
    final dark = Paint()..color = HogColors.dark;
    final light = Paint()..color = HogColors.onDark;
    for (final side in [1.0, -1.0]) {
      double x(double v) => 512 + side * v;
      canvas.drawPath(
        Path()
          ..moveTo(x(330), 190)
          ..lineTo(x(110), 270)
          ..lineTo(x(300), 470)
          ..close(),
        shade,
      );
    }
    canvas
      ..drawOval(const Rect.fromLTRB(192, 230, 832, 850), face)
      ..drawOval(const Rect.fromLTRB(352, 520, 672, 740), shade);
    for (final side in [1.0, -1.0]) {
      Rect oval(double x, double y, double w, double h) => Rect.fromCenter(
        center: Offset(512 + side * x, y),
        width: w,
        height: h,
      );
      canvas.drawOval(oval(62, 630, 56, 84), dark);
      if (mood == Mood.panicked) {
        canvas
          ..drawOval(oval(140, 430, 150, 150), light)
          ..drawOval(oval(140, 430, 56, 56), dark);
      } else {
        canvas.drawOval(oval(140, 436, 72, 72), dark);
      }
      if (mood == Mood.sweaty) {
        // Eyebrows that rise towards the middle look worried.
        canvas.drawLine(
          Offset(512 + side * 84, 330),
          Offset(512 + side * 200, 372),
          Paint()
            ..color = HogColors.dark
            ..strokeWidth = 28
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    if (mood == Mood.calm) return;
    canvas.drawPath(_drop(778, 330), light);
    if (mood == Mood.panicked) {
      canvas
        ..drawPath(_drop(246, 330), light)
        ..drawOval(const Rect.fromLTRB(452, 756, 572, 832), dark); // mouth
    }
  }

  /// A drop of sweat, with its round part centred on [x] and [y].
  static Path _drop(double x, double y) => Path()
    ..moveTo(x, y - 110)
    ..quadraticBezierTo(x + 14, y - 60, x + 42, y - 14)
    ..arcToPoint(
      Offset(x - 42, y - 14),
      radius: const Radius.circular(46),
      largeArc: true,
    )
    ..quadraticBezierTo(x - 14, y - 60, x, y - 110)
    ..close();

  @override
  bool shouldRepaint(_PigPainter oldDelegate) => oldDelegate.mood != mood;
}
