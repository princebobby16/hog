import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_group.dart';
import 'engine.dart';
import 'focus_list.dart';
import 'known_apps.dart';
import 'models.dart';
import 'mood.dart';

enum EndPhase { closing, stillRunning, forcing, failed, ended }

/// An app the user confirmed ending, and how far that has got.
class EndTask {
  EndTask(AppGroup app, {this.port, this.focus = false})
    : name = app.name,
      memory = app.memory,
      keys = {for (final p in app.procs) p.key},
      remaining = app.procs;

  final String name;
  final int memory; // what it used when it was ended
  final Set<(int, int)> keys;
  final int? port; // the port to free, if that's why it was ended
  final bool focus; // whether it's all the apps of focus mode
  List<Proc> remaining;
  EndPhase phase = EndPhase.closing;
  String error = '';

  /// How many apps are still running, and their names.
  Set<String> get appsLeft => {for (final p in remaining) friendlyName(p.name)};
}

/// An app that focus mode can close.
class FocusRow {
  const FocusRow(this.name, this.app, {required this.chosen});
  final String name;
  final AppGroup? app; // null if it isn't running
  final bool chosen;
}

/// A port in use, and the one process using it.
class PortRow {
  PortRow(this.use, Proc? proc)
    : app = proc == null
          ? null
          : AppGroup(friendlyName(proc.name), [
              proc,
            ], kind: proc.protected ? AppKind.windows : AppKind.app);

  final PortUse use;

  /// Only the process using the port, not everything with its name. Null if
  /// Windows won't say what it is.
  final AppGroup? app;

  String get id => 'port:${use.port}:${use.pid}:${use.createdAt}';
  bool get locked => app?.kind != AppKind.app;
  String get name => app?.name ?? 'Unknown';
  String get file => app?.procs.first.name ?? '';
  String get what => switch (app) {
    null => "Windows won't say what this is",
    _ => knownApp(file)?.what ?? (locked ? 'Part of Windows' : file),
  };
}

/// Everything the main screen shows.
class HogModel extends ChangeNotifier {
  HogModel(this._engine, {FocusList? focus}) : _focus = focus ?? FocusList() {
    _engine.addListener(_engineChanged);
    _timer = Timer.periodic(refreshEvery, (_) => refresh());
    _engineChanged();
  }

  static const refreshEvery = Duration(seconds: 2);
  static const forceAfter = Duration(seconds: 3);

  /// Blocks move only every third refresh, so they stay put while clicking.
  static const _arrangeEvery = 3;
  static const _timeout = Duration(seconds: 20);

  /// An app needs this share of the total for its own block.
  static const _minShare = 0.025;
  static const _maxApps = 8;

  final EngineApi _engine;
  final FocusList _focus;
  late final Timer _timer;
  bool _refreshing = false;
  bool _disposed = false;
  int _refreshes = 0;

  List<Proc> _procs = [];
  List<AppGroup> _apps = [];
  AppGroup? _windows;
  SystemStats? stats;
  String? error;
  bool loaded = false;

  /// Set while hog is small. The list of apps is then only fetched when memory
  /// is getting full, to name the app behind it.
  bool statsOnly = false;
  bool _listed = false; // whether the last refresh fetched the list

  bool get _calm => moodFor(stats?.memoryShare ?? 0) == Mood.calm;

  /// The app using the most memory, or null without a fresh list.
  AppGroup? get hungriest {
    if (!_listed) return null;
    AppGroup? top;
    for (final app in _apps) {
      if (app.memory > (top?.memory ?? 0)) top = app;
    }
    return top;
  }

  Metric metric = Metric.memory;
  bool blocks = true;
  bool otherOpen = false;
  String searchText = '';

  bool portsOpen = false;
  String portText = '';
  List<PortUse>? ports; // null until they are fetched

  bool focusOpen = false;
  String focusText = '';
  bool focusSaved = true; // whether the last change could be saved
  List<String> _focusOrder = []; // rows stay put, so clicks don't miss

  // Decided by _arrange, and kept until the next one.
  Set<String> _featured = {};
  List<String> _order = [];
  Map<String, double> _useWhenArranged = {};

  /// The blocks or rows, heaviest first.
  List<AppGroup> items = [];

  /// Each item's size on screen. It lags behind the numbers on purpose.
  List<double> get weights => [
    for (final item in items) _useWhenArranged[item.id] ?? 0,
  ];

  String? _selectedId;
  String? get selectedId => _selectedId;
  bool confirming = false;
  EndTask? endTask;

  /// Null once the app has exited.
  AppGroup? get selected => focusOpen
      ? focusApps
      : portsOpen
      ? selectedPort?.app
      : [...items, ..._apps].where((app) => app.id == _selectedId).firstOrNull;

  PortRow? get selectedPort => portsOpen
      ? _allPorts.where((row) => row.id == _selectedId).firstOrNull
      : null;

  List<PortRow> get _allPorts {
    final procs = {for (final p in _procs) p.key: p};
    return [for (final use in ports ?? const []) PortRow(use, procs[use.key])];
  }

  /// The ports that match the search. A number finds ports starting with it.
  List<PortRow> get portRows {
    final wanted = portText.trim().toLowerCase();
    final number = int.tryParse(wanted) != null;
    return [
      for (final row in _allPorts)
        if (number
            ? '${row.use.port}'.startsWith(wanted)
            : '${row.name} ${row.file} ${row.what}'.toLowerCase().contains(
                wanted,
              ))
          row,
    ];
  }

  int get focusCount => _focus.names.length;

  List<AppGroup> get focusRunning => [
    for (final app in _apps)
      if (_focus.names.contains(app.name) && offeredForFocus(app)) app,
  ];

  /// All the chosen apps that are running, as if they were one app.
  AppGroup? get focusApps {
    final running = focusRunning;
    if (running.isEmpty) return null;
    return AppGroup(joinNames(running.map((app) => app.name)), [
      for (final app in running) ...app.procs,
    ]);
  }

  /// The apps to choose from that match the search.
  List<FocusRow> get focusRows {
    final wanted = focusText.trim().toLowerCase();
    final running = {for (final app in _apps) app.name: app};
    return [
      for (final name in _focusOrder)
        if ((running[name], _focus.names.contains(name)) case (
          final app,
          final chosen,
        ) when app != null || chosen)
          if ('$name ${app?.what ?? ''}'.toLowerCase().contains(wanted))
            FocusRow(name, app, chosen: chosen),
    ];
  }

  /// Adds apps that have started since. The others keep their places.
  void _orderFocus() {
    final known = _focusOrder.toSet();
    final apps = [
      for (final app in _apps)
        if (offeredForFocus(app)) app,
    ]..sort((a, b) => b.memory.compareTo(a.memory));
    for (final name in [
      ...[..._focus.names]..sort(),
      for (final app in apps) app.name,
    ]) {
      if (known.add(name)) _focusOrder.add(name);
    }
  }

  /// The full port number typed in the search, if there is one.
  int? get wantedPort => int.tryParse(portText.trim());

  /// Whether something other than what was ended is using the port now.
  bool portTakenAgain(EndTask task) => (ports ?? const []).any(
    (use) => use.port == task.port && !task.keys.contains(use.key),
  );

  bool get _ending =>
      endTask?.phase == EndPhase.closing || endTask?.phase == EndPhase.forcing;

  /// The app for the headline. Unlike the blocks, it follows the live numbers:
  /// CPU use can change completely between two arrangements.
  AppGroup? get heaviest {
    AppGroup? top;
    for (final app in _apps) {
      if (app.use(metric) > (top?.use(metric) ?? 0)) top = app;
    }
    return top;
  }

  /// What's inside "Other apps", filtered by the search.
  List<AppGroup> get otherApps {
    final wanted = searchText.trim().toLowerCase();
    bool matches(AppGroup app) =>
        app.name.toLowerCase().contains(wanted) ||
        (app.what?.toLowerCase().contains(wanted) ?? false) ||
        app.procs.any((p) => p.name.toLowerCase().contains(wanted));
    return [
      for (final app in _apps)
        if (!_featured.contains(app.name) && matches(app)) app,
    ]..sort(_byUseWhenArranged);
  }

  int _byUseWhenArranged(AppGroup a, AppGroup b) {
    final order = (_useWhenArranged[b.id] ?? 0).compareTo(
      _useWhenArranged[a.id] ?? 0,
    );
    return order != 0 ? order : a.name.compareTo(b.name);
  }

  void _engineChanged() {
    if (_engine.connected) {
      refresh();
    } else if (_engine.failure != null) {
      endTask = null;
      confirming = false;
      _notify();
    }
  }

  /// Fetches new numbers. Skips this turn if the last one is still running.
  Future<void> refresh() async {
    if (_refreshing || !_engine.connected) return;
    _refreshing = true;
    if (statsOnly && endTask == null && _calm) {
      _listed = false;
      try {
        final system = await _engine.request('stats', timeout: _timeout);
        stats = SystemStats.fromJson(system as Map<String, Object?>);
      } on EngineException {
        // Keep the last numbers. A stopped engine is shown separately.
      } finally {
        _refreshing = false;
        _notify();
      }
      return;
    }
    try {
      final (list, system, used) = await (
        _engine.request('list', timeout: _timeout),
        _engine.request('stats', timeout: _timeout),
        portsOpen && !statsOnly
            ? _engine.request('ports', timeout: _timeout)
            : Future<Object?>.value(),
      ).wait;
      if (used != null) {
        ports = [
          for (final p in used as List)
            PortUse.fromJson(p as Map<String, Object?>),
        ];
      }
      _procs = [
        for (final p in list as List) Proc.fromJson(p as Map<String, Object?>),
      ];
      stats = SystemStats.fromJson(system as Map<String, Object?>);
      error = null;
      loaded = true;
      _listed = true;
      final groups = groupProcs(_procs);
      _apps = groups.apps;
      _windows = groups.windows;
      if (focusOpen) _orderFocus();
      _checkEndTask();
      if (_refreshes++ % _arrangeEvery == 0) {
        _arrange();
      } else {
        _buildItems();
      }
      if (selected == null) confirming = false;
    } on ParallelWaitError catch (e) {
      final (listError, statsError, portsError) =
          e.errors as (AsyncError?, AsyncError?, AsyncError?);
      error = '${(listError ?? statsError ?? portsError)?.error}';
    } finally {
      _refreshing = false;
      _notify();
    }
  }

  /// Decides which apps get their own block, and the order and size of all.
  void _arrange() {
    final all = [..._apps, ?_windows];
    final total = all.fold(0.0, (sum, app) => sum + app.use(metric));
    final ranked = [..._apps]
      ..sort((a, b) {
        final order = b.use(metric).compareTo(a.use(metric));
        return order != 0 ? order : a.name.compareTo(b.name);
      });
    _featured = {
      for (final app in ranked.take(_maxApps))
        if (total > 0 && app.use(metric) / total >= _minShare) app.name,
      // Don't sweep a block into "Other apps" while the user is acting on it.
      for (final app in _apps)
        if (app.id == _selectedId && _featured.contains(app.name)) app.name,
    };
    final current = _groupItems();
    _useWhenArranged = {
      for (final app in [..._apps, ...current]) app.id: app.use(metric),
    };
    current.sort(_byUseWhenArranged);
    _order = [for (final item in current) item.id];
    items = current;
  }

  /// Puts new numbers in the current arrangement.
  void _buildItems() {
    final current = {for (final item in _groupItems()) item.id: item};
    if (current.length != _order.length || !_order.every(current.containsKey)) {
      _arrange(); // something exited, so its space is free now
      return;
    }
    items = [for (final id in _order) current[id]!];
  }

  List<AppGroup> _groupItems() {
    final other = [
      for (final app in _apps)
        if (!_featured.contains(app.name)) ...app.procs,
    ];
    return [
      for (final app in _apps)
        if (_featured.contains(app.name)) app,
      if (other.isNotEmpty) AppGroup('Other apps', other, kind: AppKind.other),
      ?_windows,
    ];
  }

  void setMetric(Metric value) {
    if (value == metric) return;
    metric = value;
    _arrange();
    _notify();
  }

  void setBlocks(bool value) {
    blocks = value;
    if (otherOpen) {
      closeOther();
    } else {
      _notify();
    }
  }

  /// Selects an app, or clears it if it was selected already. "Other apps"
  /// opens instead.
  void select(AppGroup app) {
    if (app.kind == AppKind.other) {
      _selectedId = null;
      otherOpen = true;
    } else {
      _selectedId = app.id == _selectedId ? null : app.id;
    }
    confirming = false;
    if (!_ending) endTask = null; // done with the last message
    _notify();
  }

  void openFocus() {
    if (focusOpen) return;
    showApps();
    focusOpen = true;
    _focusOrder = [];
    _orderFocus();
    _notify();
  }

  void toggleFocus(String name) {
    focusSaved = _focus.toggle(name);
    confirming = false; // the question was about other apps
    if (!_ending) endTask = null;
    _notify();
  }

  void searchFocus(String text) {
    focusText = text;
    _notify();
  }

  void openPorts() {
    if (portsOpen) return;
    showApps();
    portsOpen = true;
    ports = null;
    if (!_ending) endTask = null;
    refresh();
    _notify();
  }

  /// Goes back to the apps from Ports, Focus or "Other apps".
  void showApps() {
    if (!portsOpen && !focusOpen && !otherOpen) return;
    portsOpen = focusOpen = otherOpen = false;
    portText = focusText = searchText = '';
    _selectedId = null;
    confirming = false;
    if (!_ending) endTask = null;
    _notify();
  }

  void selectPort(PortRow row) {
    if (row.app == null) return;
    _selectedId = row.id == _selectedId ? null : row.id;
    confirming = false;
    if (!_ending) endTask = null;
    _notify();
  }

  void searchPorts(String text) {
    portText = text;
    // As in search: nothing hidden may stay selected.
    if (!portRows.any((row) => row.id == _selectedId)) {
      _selectedId = null;
      confirming = false;
    }
    _notify();
  }

  void closeOther() {
    otherOpen = false;
    searchText = '';
    _selectedId = null;
    confirming = false;
    _notify();
  }

  void search(String text) {
    searchText = text;
    // A hidden app must not stay selected, or it could be ended unseen.
    if (!otherApps.any((app) => app.id == _selectedId)) {
      _selectedId = null;
      confirming = false;
    }
    _notify();
  }

  void askToEnd() {
    final app = selected;
    if (app == null || app.kind != AppKind.app || _ending) return;
    confirming = true;
    _notify();
  }

  void keep() {
    confirming = false;
    if (!_ending) endTask = null;
    _notify();
  }

  /// Asks the selected app to close, once the user has confirmed it.
  Future<void> end() async {
    final app = selected;
    if (!confirming || app == null || app.kind != AppKind.app || _ending) {
      return;
    }
    confirming = false;
    final task = endTask = EndTask(
      app,
      port: selectedPort?.use.port,
      focus: focusOpen,
    );
    _notify();

    // The engine can take a while to answer, so the 3 seconds don't wait for it.
    unawaited(_send('close', task));
    await Future<void>.delayed(forceAfter);
    if (task != endTask || task.phase != EndPhase.closing) return;
    task.phase = EndPhase.stillRunning;
    _notify();
    await refresh(); // may turn it into "ended"
  }

  /// Ends whatever is left immediately. The button that calls this is the
  /// user's confirmation.
  Future<void> forceEnd() async {
    final task = endTask;
    if (task == null || task.phase != EndPhase.stillRunning) return;
    task.phase = EndPhase.forcing;
    _notify();
    final error = await _send('forceKill', task);
    if (task != endTask || task.phase != EndPhase.forcing) return;
    if (error != null) {
      task
        ..phase = EndPhase.failed
        ..error = error;
    }
    _notify();
    await refresh();
  }

  /// Returns the first reason something couldn't be ended, or null.
  Future<String?> _send(String method, EndTask task) async {
    try {
      final results = await _engine.request(
        method,
        params: {
          'processes': [for (final p in task.remaining) p.toTarget()],
        },
      );
      return (results as List)
          .map((r) => (r as Map<String, Object?>)['error'] as String?)
          .nonNulls
          .firstOrNull;
    } on EngineException catch (e) {
      return e.message;
    }
  }

  void _checkEndTask() {
    final task = endTask;
    if (task == null || task.phase == EndPhase.ended) return;
    final running = {for (final p in _procs) p.key};
    task.remaining = [
      for (final p in task.remaining)
        if (running.contains(p.key)) p,
    ];
    if (task.remaining.isNotEmpty) return;
    task.phase = EndPhase.ended;
    if (selected == null ||
        selected!.name == task.name ||
        (task.focus && focusOpen)) {
      _selectedId = null;
    } else {
      endTask = null; // the user has moved on to another app
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    _engine.removeListener(_engineChanged);
    super.dispose();
  }
}
