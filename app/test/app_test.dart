import 'dart:async';
import 'dart:io';

import 'package:app/app_group.dart';
import 'package:app/engine.dart';
import 'package:app/focus_list.dart';
import 'package:app/known_apps.dart';
import 'package:app/main.dart';
import 'package:app/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> proc(
  int pid,
  String name, {
  double cpu = 1,
  int mb = 10,
  int createdAt = 100,
  bool protected = false,
}) => {
  'pid': pid,
  'name': name,
  'cpuUsage': cpu,
  'memoryUsage': mb << 20,
  'createdAt': createdAt,
  'protected': protected,
};

class FakeEngine extends EngineApi {
  @override
  bool connected = true;
  @override
  String? failure;

  List<Map<String, Object?>> procs = [
    proc(1, 'chrome.exe', cpu: 5, mb: 2000),
    proc(2, 'chrome.exe', cpu: 3, mb: 970),
    proc(3, 'notepad.exe', cpu: 12, mb: 700),
    proc(4, 'lsass.exe', cpu: 0.5, mb: 400, protected: true),
    proc(5, 'tiny.exe', cpu: 0.1, mb: 12),
    proc(6, 'small.exe', cpu: 0, mb: 9),
  ];
  final calls = <(String, Map<String, Object?>)>[];
  Completer<void>? holdList;
  Completer<void>? holdScan;
  String? clearError;
  List<Map<String, Object?>> caches = [
    for (final (id, name, gb, clearable) in [
      ('npm', 'npm cache', 1, true),
      ('docker-logs', 'Docker logs', 2, true),
      ('docker-disk', "Docker's disk", 30, false),
    ])
      {
        'id': id,
        'name': name,
        'detail': 'Detail',
        'size': gb << 30,
        'clearable': clearable,
        'shrink': false,
        'warning': id == 'docker-logs' ? 'They can hold databases.' : '',
      },
  ];
  bool closeWorks = true;
  String? killError;
  int files = 8214;
  List<Map<String, Object?>> ports = [
    for (final (port, pid, network) in [
      (135, 4, true),
      (3000, 5, false),
      (8080, 1, true),
    ])
      {'port': port, 'pid': pid, 'createdAt': 100, 'network': network},
  ];
  int memoryUsed = 12025908429;

  int count(String method) => calls.where((c) => c.$1 == method).length;
  Map<String, Object?> params(String method) =>
      calls.lastWhere((c) => c.$1 == method).$2;

  @override
  Future<void> start() async {
    failure = null;
    connected = true;
    notifyListeners();
  }

  void stop() {
    connected = false;
    failure = 'The engine stopped (exit code 1).';
    notifyListeners();
  }

  List<Object?> _end(Map<String, Object?> params, String? error) {
    final pids = {
      for (final p in params['processes'] as List) (p as Map)['pid'],
    };
    if (error == null) {
      procs = [
        for (final p in procs)
          if (!pids.contains(p['pid'])) p,
      ];
    }
    return [
      for (final pid in pids) {'pid': pid, 'ok': error == null, 'error': error},
    ];
  }

  @override
  Future<Object?> request(
    String method, {
    Map<String, Object?> params = const {},
    Duration? timeout,
  }) async {
    calls.add((method, params));
    switch (method) {
      case 'list':
        await holdList?.future;
        return procs;
      case 'stats':
        return {
          'cpu': {'percent': 12.4},
          'memory': {'used': memoryUsed, 'total': 16 << 30},
          'disk': {'free': 6 << 30, 'total': 476 << 30},
        };
      case 'ports':
        final pids = {for (final p in procs) p['pid']};
        return [
          for (final p in ports)
            if (pids.contains(p['pid'])) p,
        ];
      case 'close':
        return _end(params, closeWorks ? null : "didn't accept it");
      case 'forceKill':
        return _end(params, killError);
      case 'scan':
        await holdScan?.future;
        return {
          'dir': r'C:\Temp',
          'files': files,
          'size': 3650722202,
          'folders': [
            {'name': 'go-build', 'files': 8000, 'size': 3 << 30},
            {'name': '', 'files': 214, 'size': 300 << 20},
          ],
        };
      case 'progress':
        return {'temp': 1234, 'big': 56789};
      case 'findBig':
        await holdScan?.future;
        return [
          {'name': 'backup.zip', 'folder': r'C:\Me\Downloads', 'size': 5 << 30},
          {'name': 'video.mp4', 'folder': r'C:\Me\Videos', 'size': 1 << 30},
        ];
      case 'findCaches':
        return caches;
      case 'clearCache':
        if (clearError case final error?) throw EngineException(error);
        caches = [
          for (final c in caches)
            if (c['id'] != params['item']) c,
        ];
        return 2 << 30;
      case 'showBig':
        return 'shown';
      case 'clean':
        return {'files': 8100, 'freed': 3328599654, 'skipped': 114};
    }
    throw EngineException('unknown method');
  }
}

void main() {
  late FakeEngine engine;

  setUpAll(() async {
    Future<ByteData> file(String name) =>
        rootBundle.load('assets/fonts/$name.ttf');
    await (FontLoader('Geist')
          ..addFont(file('Geist-Regular'))
          ..addFont(file('Geist-Medium')))
        .load();
    await (FontLoader('Geist Mono')
          ..addFont(file('GeistMono-Regular'))
          ..addFont(file('GeistMono-Medium')))
        .load();
  });
  setUp(() => engine = FakeEngine());

  Finder text(String s) => find.text(s, findRichText: true);
  Finder block(String name) => find.bySemanticsLabel(RegExp('^$name, '));

  Future<void> open(WidgetTester tester, {Size? size}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size ?? const Size(944, 721);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(HogApp(engine: engine));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> refreshes(WidgetTester tester, [int count = 1]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }
  }

  test('known apps', () {
    final names = <String>{};
    for (final MapEntry(key: file, value: app) in knownApps.entries) {
      expect(file, file.toLowerCase()); // or it would never be found
      expect(app.what.length, lessThan(56), reason: file);
      expect(app.what, isNot(endsWith('.')), reason: file);
      // Both Outlooks are the same app to the user.
      if (file != 'olk') expect(names.add(app.name), isTrue, reason: file);
    }
  });

  testWidgets('explains what things are', (tester) async {
    engine.procs = [...engine.procs, proc(7, 'ctfmon.exe', mb: 8)];
    await open(tester);
    await tap(tester, block('Chrome'));
    expect(text("Chrome: Google's web browser"), findsOneWidget);
    await tap(tester, block('Windows'));
    expect(
      text('Windows: The core of Windows, and hog itself'),
      findsOneWidget,
    );

    await tap(tester, block('Other apps'));
    expect(text('1 process · Handles keyboards and languages'), findsOneWidget);
    await tap(tester, text('Tiny'));
    expect(
      text("hog doesn't know tiny.exe. Look it up before you end it."),
      findsOneWidget,
    );
    // The search looks in the explanations too.
    await tester.enterText(find.byType(TextFormField), 'keyboards');
    await tester.pumpAndSettle();
    expect(text('Text input'), findsOneWidget);
    expect(text('Tiny'), findsNothing);
  });

  test('friendly names', () {
    expect(friendlyName('chrome.exe'), 'Chrome');
    expect(friendlyName('msedge.exe'), 'Edge');
    expect(friendlyName('GoLand64.EXE'), 'GoLand');
    expect(friendlyName('Memory Compression'), 'Memory Compression');
    expect(friendlyName(''), 'Unknown');
  });

  testWidgets('shows the heaviest app, blocks and meter', (tester) async {
    await open(tester);
    expect(text('Chrome is hogging'), findsOneWidget);
    expect(text('2.9 GB'), findsNWidgets(2)); // headline and block
    expect(text('Select a block to see more or end it'), findsOneWidget);
    expect(text('11.2 / 16 GB'), findsOneWidget);
    expect(text('Nothing selected'), findsOneWidget);
    expect(block('Windows'), findsOneWidget);
    expect(block('Other apps'), findsOneWidget);
    expect(block('Tiny'), findsNothing);
    expect(text('2 processes'), findsWidgets); // Chrome's block
    final lit = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((b) => b.color == HogColors.meterOn);
    expect(lit, hasLength(28)); // 11.2 of 16 GB is 70% of 40

    final chrome = tester.getSize(block('Chrome'));
    final notepad = tester.getSize(block('Notepad'));
    expect(
      chrome.width * chrome.height / (notepad.width * notepad.height),
      closeTo(2970 / 700, 0.3), // the gaps account for the difference
    );
  });

  testWidgets('switches to CPU and List', (tester) async {
    await open(tester);
    await tap(tester, text('CPU'));
    expect(text('Notepad is using'), findsOneWidget);
    expect(text('12.0%'), findsWidgets);
    await tap(tester, text('List'));
    expect(text('2 processes'), findsOneWidget); // Other apps
    expect(text("2 processes · Google's web browser"), findsOneWidget);
    expect(text('1 process'), findsOneWidget); // Notepad
    expect(
      text('1 process · The core of Windows, and hog itself'),
      findsOneWidget,
    );
    double y(String name) => tester.getTopLeft(text(name)).dy;
    expect(y('Notepad'), lessThan(y('Chrome')));
    expect(y('Chrome'), lessThan(y('Windows')));
    double right(String number) => tester.getTopRight(text(number).last).dx;
    expect(right('12.0%'), 944 - 28 - 12); // lined up on the right
    expect(right('8.0%'), right('12.0%'));
    await tap(tester, text('Memory'));
    expect(y('Chrome'), lessThan(y('Notepad')));
  });

  testWidgets('ends an app after confirming', (tester) async {
    await open(tester);
    await tap(tester, block('Chrome'));
    expect(text('Chrome: 2 processes, 2.9 GB, 8.0% CPU'), findsOneWidget);
    await tap(tester, text('End Chrome'));
    expect(text('End Chrome? Unsaved work will be lost.'), findsOneWidget);
    await tap(tester, text('Keep it'));
    expect(engine.count('close'), 0);

    await tap(tester, text('End Chrome'));
    await tester.tap(text('End it'));
    await tester.pump();
    expect(text('Ending Chrome…'), findsOneWidget);
    expect(engine.params('close')['processes'], [
      {'pid': 1, 'createdAt': 100},
      {'pid': 2, 'createdAt': 100},
    ]);
    await refreshes(tester);
    await tester.pumpAndSettle();
    expect(text('Chrome ended. 2.9 GB freed.'), findsOneWidget);
    expect(block('Chrome'), findsNothing);
    expect(text('Notepad is hogging'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(text('Force end'), findsNothing);
  });

  testWidgets('offers force end after 3 seconds', (tester) async {
    engine.closeWorks = false;
    await open(tester);
    await tap(tester, block('Notepad'));
    await tap(tester, text('End Notepad'));
    await tester.tap(text('End it'));
    await tester.pump();
    expect(text('Force end'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(
      text('Notepad is still running. Force it? Unsaved work will be lost.'),
      findsOneWidget,
    );
    expect(engine.count('forceKill'), 0); // only when asked

    await tester.tap(text('Force end'));
    await refreshes(tester);
    expect(text('Notepad ended. 700 MB freed.'), findsOneWidget);
  });

  testWidgets('says why force end failed', (tester) async {
    engine
      ..closeWorks = false
      ..killError = 'access denied';
    await open(tester);
    await tap(tester, block('Notepad'));
    await tap(tester, text('End Notepad'));
    await tester.tap(text('End it'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await tester.tap(text('Force end'));
    await refreshes(tester);
    expect(text("Couldn't end Notepad: access denied"), findsOneWidget);
    await tap(tester, block('Chrome')); // moves on
    expect(text('End Chrome'), findsOneWidget);
  });

  testWidgets('Windows is locked', (tester) async {
    await open(tester);
    await tap(tester, block('Windows'));
    expect(text('Windows needs these, so they are locked'), findsOneWidget);
    expect(find.textContaining('End ', findRichText: true), findsNothing);
  });

  testWidgets('Other apps opens a searchable list', (tester) async {
    await open(tester);
    await tap(tester, block('Other apps'));
    expect(text('Tiny'), findsOneWidget);
    expect(text('Small'), findsOneWidget);
    expect(text('Chrome'), findsNothing);
    await tap(tester, text('Tiny'));
    expect(text('End Tiny'), findsOneWidget);

    // A hidden app can't be ended.
    await tester.enterText(find.byType(TextField), 'SMALL');
    await tester.pumpAndSettle();
    expect(text('Tiny'), findsNothing);
    expect(text('End Tiny'), findsNothing);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(text('No other app matches'), findsOneWidget);
    await tap(tester, text('Back to all apps'));
    expect(block('Chrome'), findsOneWidget);
  });

  testWidgets('blocks hold still between arrangements', (tester) async {
    await open(tester);
    final before = tester.getRect(block('Notepad'));
    engine.procs[2] = proc(3, 'notepad.exe', mb: 3500);
    await refreshes(tester);
    await tester.pumpAndSettle();
    expect(text('3.4 GB'), findsNWidgets(2)); // the numbers are new
    expect(text('Notepad is hogging'), findsOneWidget); // so is the headline
    expect(tester.getRect(block('Notepad')), before); // the block isn't
    await refreshes(tester, 2);
    await tester.pumpAndSettle();
    expect(tester.getSize(block('Notepad')).width, greaterThan(before.width));
    expect(text('Notepad is hogging'), findsOneWidget);
  });

  testWidgets('skips a refresh while the last one is running', (tester) async {
    engine.holdList = Completer();
    await open(tester);
    expect(text('Looking for'), findsOneWidget);
    await refreshes(tester, 2);
    expect(engine.count('list'), 1);
    engine.holdList!.complete();
    engine.holdList = null;
    await tester.pump();
    await refreshes(tester);
    expect(engine.count('list'), 2);
  });

  testWidgets('cleans up after confirming', (tester) async {
    await open(tester);
    await tap(tester, text('Clean up'));
    expect(text('Old temp files'), findsOneWidget);
    expect(text('3.4 GB'), findsOneWidget);
    expect(
      text('8,214 files, all older than 24 hours. Files in use are skipped.'),
      findsOneWidget,
    );
    expect(text('Nothing is deleted until you confirm'), findsOneWidget);
    await tap(tester, text('Clean 3.4 GB'));
    expect(text('Delete 8,214 files for good?'), findsOneWidget);
    await tap(tester, text('Keep them'));
    expect(engine.count('clean'), 0);
    await tap(tester, text('Clean 3.4 GB'));
    await tap(tester, text('Delete them'));
    expect(text('All clean'), findsOneWidget);
    expect(text('3.1 GB freed'), findsWidgets);
    expect(engine.params('clean'), isEmpty); // never sends paths
    await tap(tester, text('Memory'));
    expect(text('Chrome is hogging'), findsOneWidget);
  });

  testWidgets('shows free space and what takes the most', (tester) async {
    engine.holdScan = Completer();
    await open(tester);
    await tester.tap(text('Clean up'));
    await tester.pump();
    expect(text('Scanning…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(text('1,234 files checked'), findsOneWidget);
    engine.holdScan!.complete();
    await tester.pumpAndSettle();
    expect(text('DISK'), findsOneWidget);
    expect(text('6 GB free of 476'), findsOneWidget);
    expect(text('go-build'), findsOneWidget);
    expect(text('8,000 files'), findsOneWidget);
    expect(text('Not in a folder'), findsOneWidget);
    await tap(tester, text('Scan again'));
    expect(engine.count('scan'), 2);
    await tap(tester, text('Memory'));
    expect(text('MEM'), findsOneWidget);
  });

  testWidgets('finds big files and shows their folder', (tester) async {
    await open(tester);
    await tap(tester, text('Clean up'));
    expect(engine.count('findBig'), 0); // slow, so only when asked
    await tap(tester, text('Big files'));
    expect(text('Biggest files'), findsOneWidget);
    expect(text('6.0 GB'), findsOneWidget);
    expect(text('Show in folder'), findsNothing);
    await tap(tester, text('video.mp4'));
    await tap(tester, text('Show in folder'));
    expect(engine.params('showBig'), {'index': 1}); // never a path

    await tap(tester, text('Temp files'));
    await tap(tester, text('Big files'));
    expect(engine.count('findBig'), 1); // kept
    await tap(tester, text('Scan again'));
    expect(engine.count('findBig'), 2);
  });

  testWidgets('clears one cache after confirming', (tester) async {
    await open(tester);
    await tap(tester, text('Clean up'));
    await tap(tester, text('Caches'));
    expect(text('Caches and logs'), findsOneWidget);
    expect(text('3.0 GB'), findsOneWidget); // without Docker's disk
    double y(String name) => tester.getTopLeft(text(name)).dy;
    expect(y("Docker's disk"), lessThan(y('Docker logs')));
    expect(y('Docker logs'), lessThan(y('npm cache')));
    await tap(tester, text("Docker's disk"));
    expect(text("Docker's disk: Detail."), findsOneWidget);
    expect(find.textContaining('Clear ', findRichText: true), findsNothing);

    await tap(tester, text('Docker logs'));
    await tap(tester, text('Clear 2.0 GB'));
    expect(text('Clear Docker logs? They can hold databases.'), findsOneWidget);
    await tap(tester, text('Keep it'));
    expect(engine.count('clearCache'), 0);
    await tap(tester, text('Clear 2.0 GB'));
    await tap(tester, text('Clear it'));
    expect(engine.params('clearCache'), {'item': 'docker-logs'});
    expect(
      text("Docker logs cleared. 2.0 GB freed inside Docker's disk."),
      findsOneWidget,
    );
    expect(text('Docker logs'), findsNothing);

    engine.clearError = 'npm: no';
    await tap(tester, text('npm cache'));
    await tap(tester, text('Clear 1.0 GB'));
    await tap(tester, text('Clear it'));
    expect(text("Couldn't finish: npm: no"), findsOneWidget);
  });

  testWidgets("shrinks Docker's disk after confirming", (tester) async {
    engine.caches = [
      {
        'id': 'docker-disk',
        'name': "Docker's disk file",
        'detail': 'Only 1.4 GB is inside',
        'size': 29 << 30,
        'clearable': true,
        'shrink': true,
        'warning': 'Docker and WSL will close. Nothing inside is deleted.',
      },
    ];
    await open(tester);
    await tap(tester, text('Clean up'));
    await tap(tester, text('Caches'));
    expect(text('None'), findsOneWidget); // 29 GB isn't what it would free
    await tap(tester, text("Docker's disk file"));
    await tap(tester, text('Shrink'));
    expect(
      text(
        "Shrink Docker's disk file? Docker and WSL will close. "
        'Nothing inside is deleted.',
      ),
      findsOneWidget,
    );
    await tap(tester, text('Not now'));
    expect(engine.count('clearCache'), 0);
    await tap(tester, text('Shrink'));
    await tap(tester, text('Shrink it'));
    expect(engine.params('clearCache'), {'item': 'docker-disk'});
    expect(
      text(
        "Docker's disk file shrunk. 2.0 GB freed. Docker is closed for now.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('has nothing to press when there is nothing to clean', (
    tester,
  ) async {
    engine.files = 0;
    await open(tester);
    await tap(tester, text('Clean up'));
    expect(text('Nothing to clean'), findsOneWidget);
    expect(find.textContaining('Clean 3', findRichText: true), findsNothing);
  });

  testWidgets('restarts a stopped engine', (tester) async {
    await open(tester);
    engine.stop();
    await tester.pump();
    expect(text('The engine stopped (exit code 1).'), findsOneWidget);
    await tap(tester, text('Restart'));
    expect(text('Chrome is hogging'), findsOneWidget);
  });

  testWidgets('switches starting with Windows', (tester) async {
    var on = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hog/window'),
      (call) async => on = call.arguments as bool? ?? on,
    );
    await open(tester);
    await tap(tester, text('Start with Windows: off'));
    expect(on, isTrue);
    await tap(tester, text('Start with Windows: on'));
    expect(on, isFalse);
    await tap(tester, block('Chrome')); // makes room for the app's button
    expect(text('Start with Windows: off'), findsNothing);
  });

  testWidgets('finds what is using a port and frees it', (tester) async {
    await open(tester);
    await refreshes(tester);
    expect(engine.count('ports'), 0); // only asked for when needed
    await tap(tester, text('Ports'));
    await refreshes(tester);
    expect(text('Ports in use'), findsOneWidget);
    expect(text('Open to network'), findsNWidgets(2));
    expect(text('This computer only'), findsOneWidget);

    Future<void> type(String s) async {
      await tester.enterText(find.byType(TextFormField), s);
      await tester.pumpAndSettle();
    }

    await type('135');
    await tap(tester, text('Lsass').last);
    expect(text('Windows needs this, so it is locked'), findsOneWidget);
    expect(text('End Lsass'), findsNothing);

    await type('9999');
    expect(text('Port 9999 is'), findsOneWidget);
    expect(text('free'), findsOneWidget);

    await type('8080');
    expect(text('Port 8080 is used by'), findsOneWidget);
    await tap(tester, text("Google's web browser"));
    await tap(tester, text('End Chrome'));
    await tap(tester, text('End it'));
    // Chrome's other process doesn't use the port, so it's left alone.
    expect(engine.params('close')['processes'], [
      {'pid': 1, 'createdAt': 100},
    ]);
    await refreshes(tester, 2);
    expect(text('Chrome ended. Port 8080 is free.'), findsOneWidget);
    expect(text('Port 8080 is'), findsOneWidget);

    await tap(tester, text('Blocks'));
    expect(block('Chrome'), findsOneWidget);
    final asked = engine.count('ports');
    await refreshes(tester);
    expect(engine.count('ports'), asked);
    await tester.pump(const Duration(seconds: 3));
  });

  test('remembers the focus list', () {
    final dir = Directory.systemTemp.createTempSync('hog_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/new/focus.json');
    expect(FocusList(file).names, isEmpty);
    expect(FocusList(file).toggle('Slack'), isTrue);
    expect(FocusList(file).toggle('Chrome'), isTrue);
    expect(FocusList(file).names, {'Chrome', 'Slack'});
    FocusList(file).toggle('Slack');
    expect(FocusList(file).names, {'Chrome'});
    file.writeAsStringSync('{broken');
    expect(FocusList(file).names, isEmpty);
    // A folder can't be written as a file.
    expect(FocusList(File(dir.path)).toggle('Slack'), isFalse);
  });

  test('joins names', () {
    expect(joinNames(['B', 'A']), 'A and B');
    expect(joinNames(['C', 'B', 'A']), 'A, B and C');
    expect(joinNames(['D', 'C', 'B', 'A']), 'A, B and 2 more');
  });

  testWidgets('focus mode closes only the chosen apps', (tester) async {
    engine.procs.add(proc(7, 'explorer.exe', mb: 300));
    await open(tester);
    await tap(tester, text('Focus'));
    expect(text('nothing yet'), findsOneWidget);
    // Closing these would break Windows, so they aren't offered.
    expect(text('File Explorer'), findsNothing);
    expect(text('Lsass'), findsNothing);

    await tap(tester, text('Chrome'));
    await tap(tester, text('Notepad'));
    await tap(tester, text('Tiny'));
    await tap(tester, text('Tiny')); // changed their mind
    expect(text('2 apps'), findsOneWidget);
    await tap(tester, text('Close 2 apps'));
    expect(engine.count('close'), 0);
    await tap(tester, text('Keep them'));
    await tap(tester, text('Close 2 apps'));
    expect(
      text('Close Chrome and Notepad? Unsaved work will be lost.'),
      findsOneWidget,
    );
    await tap(tester, text('Close them'));
    expect(
      {for (final p in engine.params('close')['processes'] as List) p['pid']},
      {1, 2, 3},
    );
    await refreshes(tester, 2);
    expect(
      text('Time to focus. Chrome and Notepad closed, 3.6 GB freed.'),
      findsOneWidget,
    );
    expect(text('Not running'), findsNWidgets(2)); // still on the list
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('focus mode offers force end for what is left', (tester) async {
    engine.closeWorks = false;
    await open(tester);
    await tap(tester, text('Focus'));
    await tap(tester, text('Chrome'));
    await tap(tester, text('Notepad'));
    await tap(tester, text('Close 2 apps'));
    await tap(tester, text('Close them'));
    engine.procs.removeWhere((p) => p['name'] == 'notepad.exe');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(
      text('Chrome is still running. Unsaved work may be lost.'),
      findsOneWidget,
    );
    expect(engine.count('forceKill'), 0);
    await tap(tester, text('Force end'));
    expect(
      {
        for (final p in engine.params('forceKill')['processes'] as List)
          p['pid'],
      },
      {1, 2},
    );
    await refreshes(tester);
    expect(
      find.textContaining('Time to focus', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('floats as a small hog', (tester) async {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hog/window'),
      (call) async {
        if (call.method == 'startup') return false;
        asked.add('${call.method} ${call.arguments ?? ''}'.trim());
        return null;
      },
    );
    await open(tester);
    await tap(tester, text('Float'));
    expect(asked, ['float']);

    tester.view.physicalSize = const Size(280, 88);
    await tester.pumpAndSettle();
    expect(text('70%'), findsOneWidget); // memory
    expect(text('12%'), findsOneWidget); // CPU
    expect(text('6 GB free'), findsOneWidget);
    final lists = engine.count('list');
    final stats = engine.count('stats');
    await refreshes(tester, 2);
    expect(engine.count('list'), lists); // nothing to list while small
    expect(engine.count('stats'), stats + 2);

    // The buttons appear when pointing at it.
    expect(text('Quit'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(30, 40));
    await tester.pumpAndSettle();
    await tap(tester, text('Stay'));
    await tap(tester, text('Roam'));
    await tap(tester, text('Open'));
    await tap(tester, text('Quit'));
    expect(asked.skip(1), ['roam false', 'roam true', 'open', 'quit']);

    tester.view.physicalSize = const Size(944, 721);
    await tester.pumpAndSettle();
    await refreshes(tester);
    expect(text('Chrome is hogging'), findsOneWidget);
    expect(engine.count('list'), greaterThan(lists));
  });

  testWidgets('the pig sweats and names the hungriest app', (tester) async {
    const hogging = 'Chrome is hogging';
    Finder pig(String mood) => find.bySemanticsLabel('Pig, $mood');
    await open(tester, size: const Size(280, 88));
    await refreshes(tester);
    expect(pig('calm'), findsOneWidget);
    expect(text(hogging), findsNothing);

    engine.memoryUsed = (0.85 * (16 << 30)).round();
    await refreshes(tester, 2); // notices, then fetches the list
    expect(pig('sweaty'), findsOneWidget);
    expect(text(hogging), findsOneWidget);
    expect(text('2.9 GB'), findsOneWidget);

    engine.memoryUsed = (0.95 * (16 << 30)).round();
    await refreshes(tester);
    expect(pig('panicked'), findsOneWidget);
    expect(text(hogging), findsOneWidget);

    engine.memoryUsed = 8 << 30;
    await refreshes(tester);
    expect(pig('calm'), findsOneWidget);
    expect(text(hogging), findsNothing);
    final lists = engine.count('list');
    await refreshes(tester, 2);
    expect(engine.count('list'), lists); // calm again, so only the stats
  });

  testWidgets('fits the smallest window', (tester) async {
    await open(tester, size: const Size(704, 521));
    await tap(tester, block('Chrome'));
    await tap(tester, text('End Chrome'));
    await tap(tester, text('Clean up'));
    await tap(tester, text('Clean 3.4 GB'));
    await tap(tester, text('Ports'));
    await refreshes(tester);
    await tap(tester, text('Focus'));
    await tap(tester, text('Chrome'));
    await tap(tester, text('Tiny'));
    await tap(tester, text('Close 2 apps'));
    await tap(tester, text('Clean up'));
    await tap(tester, text('Big files'));
    await tap(tester, text('backup.zip'));
    expect(tester.takeException(), isNull);
  });
}
