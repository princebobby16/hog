import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for engine.exe. The test reads requests and writes the replies.
class FakeProcess implements Process {
  final _in = StreamController<List<int>>();
  final _out = StreamController<List<int>>();
  final _exit = Completer<int>();
  late final requests = StreamIterator(
    _in.stream.transform(utf8.decoder).transform(const LineSplitter()),
  );

  Future<Map<String, Object?>> nextRequest() async {
    await requests.moveNext();
    return jsonDecode(requests.current) as Map<String, Object?>;
  }

  void sendLine(String line) => _out.add(utf8.encode('$line\n'));
  void reply(Object? id, Object? result) =>
      sendLine(jsonEncode({'id': id, 'result': result}));
  void stop(int code) => _exit.complete(code);

  @override
  late final IOSink stdin = IOSink(_in.sink);
  @override
  Stream<List<int>> get stdout => _out.stream;
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  Future<int> get exitCode => _exit.future;
  @override
  int get pid => 1;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}

void main() {
  late List<FakeProcess> launched;
  late Engine engine;

  setUp(() {
    launched = [];
    engine = Engine(
      launch: () async {
        launched.add(FakeProcess());
        return launched.last;
      },
    );
  });

  Future<FakeProcess> connect() async {
    final started = engine.start();
    await pumpEventQueue();
    final process = launched.last;
    final ping = await process.nextRequest();
    expect(ping['method'], 'ping');
    expect(engine.connected, isFalse);
    process.reply(ping['id'], 'pong');
    await started;
    expect(engine.connected, isTrue);
    return process;
  }

  test('matches replies to requests that arrive out of order', () async {
    final process = await connect();
    final first = engine.request('list');
    final second = engine.request('close', params: {'processes': <Object>[]});
    final a = await process.nextRequest();
    final b = await process.nextRequest();
    expect(b, {'id': b['id'], 'method': 'close', 'processes': <Object>[]});

    process.reply(b['id'], 'second');
    process.sendLine('not json');
    process.reply(9999, 'nobody asked');
    process.reply(a['id'], 'first');
    expect(await first, 'first');
    expect(await second, 'second');
  });

  test('passes on errors', () async {
    final process = await connect();
    final reply = engine.request('clean');
    final request = await process.nextRequest();
    process.sendLine('{"id":${request['id']},"error":"scan before cleaning"}');
    await expectLater(
      reply,
      throwsA(
        isA<EngineException>().having(
          (e) => e.message,
          'message',
          'scan before cleaning',
        ),
      ),
    );
  });

  test('fails waiting requests when the engine stops, then restarts', () async {
    final process = await connect();
    final failed = expectLater(
      engine.request('list'),
      throwsA(isA<EngineException>()),
    );
    process.stop(1);
    await failed;
    expect(engine.connected, isFalse);
    expect(engine.failure, contains('exit code 1'));
    await expectLater(engine.request('list'), throwsA(isA<EngineException>()));

    await connect();
    expect(engine.failure, isNull);
    expect(launched, hasLength(2));
  });

  test('reports an engine that cannot start', () async {
    final missing = Engine(
      launch: () async => throw const ProcessException('engine.exe', []),
    );
    await missing.start();
    expect(missing.failure, contains("couldn't start"));
  });
}
