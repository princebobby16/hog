/// One running process.
class Proc {
  const Proc({
    required this.pid,
    required this.name,
    required this.memory,
    required this.cpu,
    required this.createdAt,
    required this.protected,
  });

  factory Proc.fromJson(Map<String, Object?> json) => Proc(
    pid: json['pid'] as int,
    name: json['name'] as String,
    memory: json['memoryUsage'] as int,
    cpu: (json['cpuUsage'] as num).toDouble(), // JSON writes 5.0 as 5
    createdAt: json['createdAt'] as int,
    protected: json['protected'] as bool,
  );

  final int pid;
  final String name;
  final int memory; // bytes
  final double cpu; // percent of the whole computer
  final int createdAt; // 0 if Windows won't say
  final bool protected;

  /// Windows reuses PIDs, so a process is only the same one if both match.
  (int, int) get key => (pid, createdAt);

  Map<String, Object?> toTarget() => {'pid': pid, 'createdAt': createdAt};
}

/// A TCP port a process is waiting for connections on.
class PortUse {
  const PortUse({
    required this.port,
    required this.pid,
    required this.createdAt,
    required this.network,
  });

  factory PortUse.fromJson(Map<String, Object?> json) => PortUse(
    port: json['port'] as int,
    pid: json['pid'] as int,
    createdAt: json['createdAt'] as int,
    network: json['network'] as bool,
  );

  final int port;
  final int pid;
  final int createdAt;
  final bool network; // false if only this computer can connect

  /// Matches [Proc.key].
  (int, int) get key => (pid, createdAt);
}

/// Memory and the Windows drive, for the meter.
class SystemStats {
  const SystemStats({
    required this.cpuPercent,
    required this.memoryUsed,
    required this.memoryTotal,
    required this.diskFree,
    required this.diskTotal,
  });

  factory SystemStats.fromJson(Map<String, Object?> json) {
    final cpu = json['cpu'] as Map<String, Object?>;
    final memory = json['memory'] as Map<String, Object?>;
    final disk = json['disk'] as Map<String, Object?>;
    return SystemStats(
      cpuPercent: (cpu['percent'] as num).toDouble(),
      memoryUsed: memory['used'] as int,
      memoryTotal: memory['total'] as int,
      diskFree: disk['free'] as int,
      diskTotal: disk['total'] as int,
    );
  }

  final double cpuPercent; // of the whole computer
  final int memoryUsed;
  final int memoryTotal;
  final int diskFree;
  final int diskTotal;

  /// From 0 to 1.
  double get memoryShare => memoryTotal == 0 ? 0 : memoryUsed / memoryTotal;
}

/// The part of a scan inside one folder.
class ScanFolder {
  const ScanFolder({
    required this.name,
    required this.files,
    required this.size,
  });

  factory ScanFolder.fromJson(Map<String, Object?> json) => ScanFolder(
    name: json['name'] as String,
    files: json['files'] as int,
    size: json['size'] as int,
  );

  final String name; // empty for files that aren't in a folder
  final int files;
  final int size;
}

/// One of the largest files on the computer.
class BigFile {
  const BigFile({required this.name, required this.folder, required this.size});

  factory BigFile.fromJson(Map<String, Object?> json) => BigFile(
    name: json['name'] as String,
    folder: json['folder'] as String,
    size: json['size'] as int,
  );

  final String name;
  final String folder;
  final int size;
}

/// Something programs can make again, such as a build cache.
class CacheItem {
  const CacheItem({
    required this.id,
    required this.name,
    required this.detail,
    required this.size,
    required this.clearable,
    required this.warning,
    required this.shrink,
  });

  factory CacheItem.fromJson(Map<String, Object?> json) => CacheItem(
    id: json['id'] as String,
    name: json['name'] as String,
    detail: json['detail'] as String,
    size: json['size'] as int,
    clearable: json['clearable'] as bool,
    warning: json['warning'] as String,
    shrink: json['shrink'] as bool,
  );

  final String id;
  final String name;
  final String detail;
  final int size;
  final bool clearable;
  final String warning; // empty when there is nothing to lose
  final bool shrink; // made smaller, with nothing deleted

  bool get inDocker => id.startsWith('docker-');
}

/// What a scan found.
class ScanResult {
  const ScanResult({
    required this.dir,
    required this.files,
    required this.size,
    required this.folders,
  });

  factory ScanResult.fromJson(Map<String, Object?> json) => ScanResult(
    dir: json['dir'] as String,
    files: json['files'] as int,
    size: json['size'] as int,
    folders: [
      for (final f in json['folders'] as List)
        ScanFolder.fromJson(f as Map<String, Object?>),
    ],
  );

  final String dir;
  final int files;
  final int size;
  final List<ScanFolder> folders; // the largest ones
}

/// What a clean deleted.
class CleanResult {
  const CleanResult({
    required this.files,
    required this.freed,
    required this.skipped,
  });

  factory CleanResult.fromJson(Map<String, Object?> json) => CleanResult(
    files: json['files'] as int,
    freed: json['freed'] as int,
    skipped: json['skipped'] as int,
  );

  final int files;
  final int freed;
  final int skipped;
}

/// Writes a size the way the design does, such as "2.9 GB" or "870 MB".
String formatBytes(int bytes) {
  const kb = 1024, mb = kb * 1024, gb = mb * 1024;
  // 1023.5 MB and up would round to "1024 MB".
  if (bytes >= gb - mb ~/ 2) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb - kb ~/ 2) return '${(bytes / mb).round()} MB';
  if (bytes >= kb) return '${(bytes / kb).round()} KB';
  return '$bytes B';
}

String formatPercent(double percent) => '${percent.toStringAsFixed(1)}%';

/// Writes 8214 as "8,214".
String formatCount(int count) =>
    '$count'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// "1 file" or "8,214 files".
String plural(int count, String one, String many) =>
    '${formatCount(count)} ${count == 1 ? one : many}';
