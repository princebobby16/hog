import 'known_apps.dart';
import 'models.dart';

enum Metric { memory, cpu }

enum AppKind {
  app,

  /// Everything protected, in one locked block.
  windows,

  /// The apps too small for a block of their own.
  other,
}

/// All the processes of one app.
class AppGroup {
  AppGroup(this.name, this.procs, {this.kind = AppKind.app})
    : memory = procs.fold(0, (sum, p) => sum + p.memory),
      cpu = procs.fold(0, (sum, p) => sum + p.cpu);

  final String name;
  final List<Proc> procs;
  final AppKind kind;
  final int memory;
  final double cpu;

  /// Stays the same between refreshes. The kind is in it so that a program
  /// called "Windows" can't be mistaken for the locked block.
  String get id => '${kind.name}:$name';

  double use(Metric metric) => switch (metric) {
    Metric.memory => memory.toDouble(),
    Metric.cpu => cpu,
  };

  /// How many processes it has, such as "31 processes".
  String get countText => plural(procs.length, 'process', 'processes');

  /// What it is, in plain English, or null if hog doesn't know it.
  String? get what => switch (kind) {
    AppKind.app => knownApp(procs.first.name)?.what,
    AppKind.windows => 'The core of Windows, and hog itself',
    AppKind.other => null,
  };

  String useText(Metric metric) => switch (metric) {
    Metric.memory => formatBytes(memory),
    Metric.cpu => formatPercent(cpu),
  };
}

/// Groups processes by friendly name. Protected ones all go into "Windows".
({List<AppGroup> apps, AppGroup? windows}) groupProcs(List<Proc> procs) {
  final byName = <String, List<Proc>>{};
  final locked = <Proc>[];
  for (final p in procs) {
    if (p.protected) {
      locked.add(p);
    } else {
      (byName[friendlyName(p.name)] ??= []).add(p);
    }
  }
  return (
    apps: [for (final e in byName.entries) AppGroup(e.key, e.value)],
    windows: locked.isEmpty
        ? null
        : AppGroup('Windows', locked, kind: AppKind.windows),
  );
}

/// chrome.exe becomes Chrome.
String friendlyName(String file) {
  final name = withoutExe(file);
  if (name.isEmpty) return 'Unknown';
  return knownApp(file)?.name ?? name[0].toUpperCase() + name.substring(1);
}
