import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// An error the engine sent back, or a request that got no answer.
class EngineException implements Exception {
  EngineException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What the rest of the app needs from the engine. Tests use a fake one.
abstract class EngineApi extends ChangeNotifier {
  /// True once the engine has answered a ping.
  bool get connected;

  /// Why the engine isn't running, or null if it is running or starting.
  String? get failure;

  Future<void> start();

  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  });
}

/// Runs engine.exe and talks to it: one line of JSON per request and response.
class Engine extends EngineApi {
  Engine({Future<Process> Function()? launch}) : _launch = launch ?? _startExe;

  final Future<Process> Function() _launch;
  final _waiting = <int, Completer<Object?>>{};
  Process? _process;
  int _lastId = 0;
  bool _disposed = false;

  @override
  bool connected = false;

  @override
  String? failure;

  /// engine.exe sits beside the app's own .exe.
  static String get exePath =>
      '${File(Platform.resolvedExecutable).parent.path}'
      '${Platform.pathSeparator}engine.exe';

  static Future<Process> _startExe() => Process.start(exePath, ['--serve']);

  @override
  Future<void> start() async {
    failure = null;
    connected = false;
    notifyListeners();

    final Process process;
    try {
      process = await _launch();
    } on Exception catch (e) {
      _stopped(null, "The engine couldn't start: $e");
      return;
    }
    if (_disposed) {
      process.kill();
      return;
    }
    _process = process;

    const text = Utf8Decoder(allowMalformed: true);
    process.stdout
        .transform(text)
        .transform(const LineSplitter())
        .listen(_receive);
    process.stderr
        .transform(text)
        .transform(const LineSplitter())
        .listen((line) => debugPrint('engine: $line'));
    // Writing to an engine that just stopped fails here. exitCode handles it.
    unawaited(process.stdin.done.catchError((Object _) {}));
    unawaited(
      process.exitCode.then(
        (code) => _stopped(process, 'The engine stopped (exit code $code).'),
      ),
    );

    try {
      if (await request('ping') == 'pong' && _process == process) {
        connected = true;
        _notify();
      }
    } on EngineException catch (e) {
      debugPrint('ping: $e'); // it stopped, so failure is already set
    }
  }

  @override
  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  }) {
    final process = _process;
    if (process == null) {
      return Future.error(EngineException("The engine isn't running."));
    }

    final id = ++_lastId;
    final reply = Completer<Object?>();
    _waiting[id] = reply;
    process.stdin.writeln(jsonEncode({...params, 'id': id, 'method': method}));

    if (timeout == null) return reply.future;
    return reply.future.timeout(
      timeout,
      onTimeout: () {
        _waiting.remove(id);
        throw EngineException('The engine took too long to answer.');
      },
    );
  }

  /// Replies can arrive in any order. The id says which request each is for.
  void _receive(String line) {
    final Object? reply;
    try {
      reply = jsonDecode(line);
    } on FormatException {
      debugPrint('engine sent something unreadable: $line');
      return;
    }
    if (reply is! Map<String, Object?>) return;

    final waiting = _waiting.remove(reply['id']);
    if (waiting == null) return;
    final error = reply['error'];
    if (error == null) {
      waiting.complete(reply['result']);
    } else {
      waiting.completeError(EngineException('$error'));
    }
  }

  void _stopped(Process? process, String reason) {
    if (process != _process) return; // an old engine, already replaced
    _process = null;
    connected = false;
    failure = reason;

    final unanswered = _waiting.values.toList();
    _waiting.clear();
    for (final waiting in unanswered) {
      waiting.completeError(EngineException(reason));
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _process?.stdin.close().ignore(); // the engine exits when this closes
    super.dispose();
  }
}
