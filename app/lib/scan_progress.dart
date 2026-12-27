import 'dart:async';

import 'engine.dart';

/// Asks the engine how many files a running scan has checked.
class ScanProgress {
  ScanProgress(this._engine, this._scan, this._changed);
  final EngineApi _engine;
  final String _scan; // "temp" or "big"
  final void Function() _changed;
  Timer? _timer;
  bool _asking = false;
  int checked = 0;

  void start() {
    checked = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 300), (_) => _ask());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    try {
      final reply = await _engine.request('progress') as Map<String, Object?>;
      if (_timer == null) return; // the scan finished first
      checked = reply[_scan] as int;
      _changed();
    } on EngineException {
      // The scan itself reports what went wrong.
    } finally {
      _asking = false;
    }
  }
}
