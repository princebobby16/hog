import 'package:material_ui/material_ui.dart';

import 'app_group.dart';
import 'apps_view.dart';
import 'focus_list.dart';
import 'focus_view.dart';
import 'hog_model.dart';
import 'mini_hog.dart';
import 'models.dart';
import 'ports_view.dart';
import 'theme.dart';
import 'widgets.dart';

/// The headline, the blocks or rows, and the dark base.
class MainScreen extends StatelessWidget {
  const MainScreen({super.key, required this.model, required this.animate});
  final HogModel model;
  final bool animate;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final (message, buttons) = _base();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HogSpace.window),
            child: _headline(),
          ),
          const SizedBox(height: 22),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: HogSpace.window),
              child: model.focusOpen
                  ? FocusView(model: model)
                  : model.portsOpen
                  ? PortsView(model: model)
                  : model.otherOpen
                  ? OtherApps(model: model)
                  : model.blocks
                  ? BlocksView(model: model, animate: animate)
                  : AppRows(model: model, apps: model.items),
            ),
          ),
          const SizedBox(height: HogSpace.window),
          DarkBase(stats: model.stats, message: message, buttons: buttons),
        ],
      );
    },
  );

  Widget _headline() {
    final error = model.error;
    if (!model.loaded) {
      return Headline('Looking for', 'the hog', error ?? 'One moment');
    }
    if (model.focusOpen) return _focusHeadline();
    if (model.portsOpen) return _portsHeadline();
    final soft = error != null
        ? "Couldn't refresh: $error"
        : model.selected != null
        ? _explain(model.selected!)
        : model.otherOpen
        ? 'Select an app to see more or end it'
        : model.blocks
        ? 'Select a block to see more or end it'
        : 'Select a row to see more or end it';
    final verb = model.metric == Metric.memory ? 'is hogging' : 'is using';
    return switch (model.heaviest) {
      final app? => Headline(
        '${app.name} $verb',
        app.useText(model.metric),
        soft,
      ),
      null => Headline('Nothing is', 'hogging', soft),
    };
  }

  Widget _focusHeadline() {
    final soft = model.error != null
        ? "Couldn't refresh: ${model.error}"
        : !model.focusSaved
        ? "Couldn't save your choices, so they'll be gone when hog quits"
        : 'Tick what distracts you. hog remembers it for next time';
    return model.focusCount == 0
        ? Headline('Focus mode closes', 'nothing yet', soft)
        : Headline(
            'Focus mode closes',
            plural(model.focusCount, 'app', 'apps'),
            soft,
          );
  }

  Widget _portsHeadline() {
    final selected = model.selectedPort;
    final soft = model.error != null
        ? "Couldn't refresh: ${model.error}"
        : selected != null
        ? '${selected.name}: ${selected.what}'
        : 'Select a port to see more or free it';
    final ports = model.ports;
    if (ports == null) return Headline('Looking for', 'ports', soft);
    if (model.wantedPort case final wanted?) {
      final users = {
        for (final row in model.portRows)
          if (row.use.port == wanted) row.name,
      };
      return users.isEmpty
          ? Headline('Port $wanted is', 'free', soft)
          : Headline('Port $wanted is used by', users.join(', '), soft);
    }
    final count = {for (final use in ports) use.port}.length;
    return Headline('Ports in use', '$count', soft);
  }

  static String _explain(AppGroup app) => switch (app.what) {
    final what? => '${app.name}: $what',
    null =>
      "hog doesn't know ${app.procs.first.name}. "
          'Look it up before you end it.',
  };

  (String, List<Widget>) _base() {
    if (model.endTask case final task?) {
      if (task.focus) return _focusTask(task);
      final name = task.name;
      return switch (task.phase) {
        EndPhase.closing => ('Ending $name…', const []),
        EndPhase.forcing => ('Force ending $name…', const []),
        EndPhase.stillRunning => (
          '$name is still running. Force it? Unsaved work will be lost.',
          [
            BaseButton.quiet('Keep it', onTap: model.keep),
            BaseButton.remove('Force end', onTap: model.forceEnd),
          ],
        ),
        EndPhase.failed => ("Couldn't end $name: ${task.error}", const []),
        EndPhase.ended => (
          switch (task.port) {
            null => '$name ended. ${formatBytes(task.memory)} freed.',
            final port when model.portTakenAgain(task) =>
              '$name ended, but something else is using port $port now',
            final port => '$name ended. Port $port is free.',
          },
          const [],
        ),
      };
    }

    if (model.focusOpen) return _focusBase();
    final app = model.selected;
    if (app == null) {
      return (
        'Nothing selected',
        [
          if (model.otherOpen)
            BaseButton.quiet('Back to all apps', onTap: model.closeOther)
          else if (!model.portsOpen)
            const StartupSwitch(),
        ],
      );
    }
    if (app.kind == AppKind.windows) {
      return (
        model.portsOpen
            ? 'Windows needs this, so it is locked'
            : 'Windows needs these, so they are locked',
        const [],
      );
    }
    if (model.confirming) {
      return (
        'End ${app.name}? Unsaved work will be lost.',
        [
          BaseButton.quiet('Keep it', onTap: model.keep),
          BaseButton.remove('End it', onTap: model.end),
        ],
      );
    }
    return (
      '${app.name}: ${app.countText}, '
          '${formatBytes(app.memory)}, ${formatPercent(app.cpu)} CPU',
      [
        if (model.otherOpen)
          BaseButton.quiet('Back to all apps', onTap: model.closeOther),
        BaseButton.remove('End ${app.name}', onTap: model.askToEnd),
      ],
    );
  }

  (String, List<Widget>) _focusTask(EndTask task) {
    final left = task.appsLeft;
    return switch (task.phase) {
      EndPhase.closing => ('Closing ${task.name}…', const []),
      EndPhase.forcing => ('Force ending ${joinNames(left)}…', const []),
      EndPhase.stillRunning => (
        '${joinNames(left)} ${left.length == 1 ? 'is' : 'are'} still running. '
            'Unsaved work may be lost.',
        [
          BaseButton.quiet(
            left.length == 1 ? 'Keep it' : 'Keep them',
            onTap: model.keep,
          ),
          BaseButton.remove('Force end', onTap: model.forceEnd),
        ],
      ),
      EndPhase.failed => (
        "Couldn't end ${joinNames(left)}: ${task.error}",
        const [],
      ),
      EndPhase.ended => (
        'Time to focus. ${task.name} closed, '
            '${formatBytes(task.memory)} freed.',
        const [],
      ),
    };
  }

  (String, List<Widget>) _focusBase() {
    if (model.focusCount == 0) return ('No apps chosen', const []);
    final apps = model.focusApps;
    if (apps == null) return ('None of your chosen apps are running', const []);
    final count = model.focusRunning.length;
    if (model.confirming) {
      return (
        'Close ${apps.name}? Unsaved work will be lost.',
        [
          BaseButton.quiet(
            count == 1 ? 'Keep it' : 'Keep them',
            onTap: model.keep,
          ),
          BaseButton.remove(
            count == 1 ? 'Close it' : 'Close them',
            onTap: model.end,
          ),
        ],
      );
    }
    return (
      'Running now: ${apps.name}, ${formatBytes(apps.memory)}',
      [
        BaseButton.remove(
          'Close ${plural(count, 'app', 'apps')}',
          onTap: model.askToEnd,
        ),
      ],
    );
  }
}

/// Shown instead of either screen when there is no engine to ask.
class StoppedScreen extends StatelessWidget {
  const StoppedScreen({
    super.key,
    required this.reason,
    required this.onRestart,
  });
  final String reason;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: HogSpace.window),
        child: Headline('The engine', 'stopped', reason),
      ),
      const Spacer(),
      DarkBase(
        stats: null,
        message: "hog can't see your apps without it",
        buttons: [BaseButton.quiet('Restart', onTap: onRestart)],
      ),
    ],
  );
}

/// Turns starting with Windows on or off.
class StartupSwitch extends StatefulWidget {
  const StartupSwitch({super.key});

  @override
  State<StartupSwitch> createState() => _StartupSwitchState();
}

class _StartupSwitchState extends State<StartupSwitch> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask([bool? change]) async {
    try {
      final on = await HogWindow.startup(change);
      if (mounted) setState(() => _on = on);
    } on Exception {
      // Without an answer there is nothing to switch, so it stays hidden.
    }
  }

  @override
  Widget build(BuildContext context) => switch (_on) {
    null => const SizedBox.shrink(),
    final on => BaseButton.quiet(
      'Start with Windows: ${on ? 'on' : 'off'}',
      onTap: () => _ask(!on),
    ),
  };
}
