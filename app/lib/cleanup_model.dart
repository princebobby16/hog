import 'package:flutter/foundation.dart';

import 'engine.dart';
import 'models.dart';
import 'scan_progress.dart';

enum CleanupPhase { idle, scanning, scanned, confirming, cleaning, cleaned }

class CleanupModel extends ChangeNotifier {
  CleanupModel(this._engine) {
    _engine.addListener(_engineChanged);
  }

  final EngineApi _engine;
  late final _progress = ScanProgress(_engine, 'temp', _notify);
  bool _disposed = false;

  CleanupPhase phase = CleanupPhase.idle;
  ScanResult? scanned;
  CleanResult? cleaned;
  String? error;

  int get checked => _progress.checked;

  bool get busy =>
      phase == CleanupPhase.scanning || phase == CleanupPhase.cleaning;

  /// A new engine doesn't know about the old one's scan.
  void _engineChanged() {
    if (_engine.failure == null || phase == CleanupPhase.idle) return;
    phase = CleanupPhase.idle;
    _notify();
  }

  Future<void> scan() async {
    if (busy) return;
    _progress.start();
    _begin(CleanupPhase.scanning);
    try {
      final result = await _engine.request('scan');
      scanned = ScanResult.fromJson(result as Map<String, Object?>);
      phase = CleanupPhase.scanned;
    } on EngineException catch (e) {
      _fail(e);
    } finally {
      _progress.stop();
    }
    _notify();
  }

  void askToClean() {
    if (phase != CleanupPhase.scanned || scanned!.files == 0) return;
    phase = CleanupPhase.confirming;
    _notify();
  }

  void keep() {
    if (phase != CleanupPhase.confirming) return;
    phase = CleanupPhase.scanned;
    _notify();
  }

  /// Deletes what the last scan found, once the user has confirmed it.
  Future<void> clean() async {
    if (phase != CleanupPhase.confirming) return;
    _begin(CleanupPhase.cleaning);
    try {
      final result = await _engine.request('clean');
      cleaned = CleanResult.fromJson(result as Map<String, Object?>);
      phase = CleanupPhase.cleaned;
    } on EngineException catch (e) {
      _fail(e);
    }
    _notify();
  }

  void _begin(CleanupPhase next) {
    phase = next;
    error = null;
    _notify();
  }

  void _fail(EngineException e) {
    phase = CleanupPhase.idle;
    error = e.message;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _progress.stop();
    _engine.removeListener(_engineChanged);
    super.dispose();
  }
}
