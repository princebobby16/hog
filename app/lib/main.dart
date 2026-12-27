import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_group.dart';
import 'big_files_model.dart';
import 'caches_model.dart';
import 'clean_screen.dart';
import 'cleanup_model.dart';
import 'engine.dart';
import 'focus_list.dart';
import 'hog_model.dart';
import 'mini_hog.dart';
import 'screens.dart';
import 'theme.dart';
import 'widgets.dart';

void main(List<String> args) {
  runApp(
    HogApp(
      engine: Engine()..start(),
      focus: FocusList.saved(),
      // The Windows runner adds this when animations are turned off in Windows.
      animate: !args.contains('--no-animations'),
    ),
  );
}

class HogApp extends StatelessWidget {
  const HogApp({
    super.key,
    required this.engine,
    this.focus,
    this.animate = true,
  });
  final EngineApi engine;
  final FocusList? focus;
  final bool animate;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'hog',
    debugShowCheckedModeBanner: false,
    theme: hogTheme(),
    home: Home(engine: engine, focus: focus, animate: animate),
  );
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.engine,
    required this.focus,
    required this.animate,
  });
  final EngineApi engine;
  final FocusList? focus;
  final bool animate;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final HogModel _hog;
  late final CleanupModel _cleanup;
  late final CachesModel _caches;
  late final BigFilesModel _bigFiles;
  bool _cleaning = false;
  CleanView _cleanView = CleanView.temp;

  @override
  void initState() {
    super.initState();
    _hog = HogModel(widget.engine, focus: widget.focus);
    _cleanup = CleanupModel(widget.engine);
    _caches = CachesModel(widget.engine);
    _bigFiles = BigFilesModel(widget.engine);
  }

  @override
  void dispose() {
    _hog.dispose();
    _cleanup.dispose();
    _caches.dispose();
    _bigFiles.dispose();
    super.dispose();
  }

  void _openPorts() {
    _hog.openPorts();
    setState(() => _cleaning = false);
  }

  void _openFocus() {
    _hog.openFocus();
    setState(() => _cleaning = false);
  }

  void _openCleanup() {
    _hog.showApps();
    setState(() => _cleaning = true);
    _cleanup.scan(); // only looks, never deletes
  }

  void _openCleanView(CleanView view) {
    setState(() => _cleanView = view);
    _scan(view);
  }

  /// Looks for things to clean. The slow scans keep their results until the
  /// user asks to scan again.
  void _scan(CleanView view) {
    switch (view) {
      case CleanView.temp:
        break; // scanned whenever Clean up opens
      case CleanView.caches:
        if (_caches.phase == CachesPhase.idle) _caches.look();
      case CleanView.big:
        if (_bigFiles.files == null) _bigFiles.search();
    }
  }

  /// Applies a main screen option, coming back from another screen.
  void _show(VoidCallback change) {
    _hog.showApps();
    change();
    setState(() => _cleaning = false);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The Windows part changes the window's size, and the size says which hog.
      final small = MiniHog.fits(constraints.maxWidth);
      _hog.statsOnly = small;
      return small ? _miniHog() : _fullHog();
    },
  );

  Widget _miniHog() => ListenableBuilder(
    listenable: Listenable.merge([widget.engine, _hog]),
    builder: (context, _) => MiniHog(
      stats: _hog.stats,
      hungriest: _hog.hungriest,
      failed: widget.engine.failure != null,
    ),
  );

  Widget _fullHog() => Scaffold(
    body: ListenableBuilder(
      listenable: Listenable.merge([widget.engine, _hog]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HogSpace.window,
              20,
              HogSpace.window - 12, // the last toggle's text meets the edge
              24,
            ),
            child: _header(),
          ),
          Expanded(child: _screen()),
        ],
      ),
    ),
  );

  Widget _header() {
    Toggle main(String label, bool selected, VoidCallback change) => Toggle(
      label: label,
      selected: selected && !_cleaning && !_hog.portsOpen && !_hog.focusOpen,
      onTap: () => _show(change),
    );
    return Row(
      spacing: 4,
      children: [
        const Text('hog', style: HogText.logo),
        const Spacer(),
        main(
          'Memory',
          _hog.metric == Metric.memory,
          () => _hog.setMetric(Metric.memory),
        ),
        main(
          'CPU',
          _hog.metric == Metric.cpu,
          () => _hog.setMetric(Metric.cpu),
        ),
        const SizedBox(width: 12),
        main('Blocks', _hog.blocks, () => _hog.setBlocks(true)),
        main('List', !_hog.blocks, () => _hog.setBlocks(false)),
        const SizedBox(width: 12),
        Toggle(label: 'Ports', selected: _hog.portsOpen, onTap: _openPorts),
        Toggle(label: 'Focus', selected: _hog.focusOpen, onTap: _openFocus),
        Toggle(label: 'Clean up', selected: _cleaning, onTap: _openCleanup),
        const SizedBox(width: 12),
        const Toggle(label: 'Float', selected: false, onTap: HogWindow.float),
      ],
    );
  }

  Widget _screen() {
    if (widget.engine.failure case final reason?) {
      return StoppedScreen(
        reason: reason,
        onRestart: () async {
          await widget.engine.start();
          if (!_cleaning || !mounted) return;
          unawaited(_cleanup.scan());
          _scan(_cleanView);
        },
      );
    }
    if (_cleaning) {
      return CleanScreen(
        temp: _cleanup,
        caches: _caches,
        big: _bigFiles,
        hog: _hog,
        view: _cleanView,
        onView: _openCleanView,
      );
    }
    return MainScreen(
      model: _hog,
      animate: widget.animate && !MediaQuery.disableAnimationsOf(context),
    );
  }
}
