import 'package:flutter/foundation.dart';

import 'engine.dart';
import 'models.dart';
import 'scan_progress.dart';

/// Finds the largest files in the user's folder. It never deletes anything.
class BigFilesModel extends ChangeNotifier {
  BigFilesModel(this._engine) {
    _engine.addListener(_engineChanged);
  }

  final EngineApi _engine;
  late final _progress = ScanProgress(_engine, 'big', _notify);
  bool _disposed = false;

  /// Null until a search has finished.
  List<BigFile>? files;
  bool searching = false;
  int? selected;
  String? error;

  int get checked => _progress.checked;
  int get totalSize => (files ?? []).fold(0, (sum, f) => sum + f.size);

  /// A new engine doesn't know about the old one's results.
  void _engineChanged() {
    if (_engine.failure == null) return;
    files = null;
    selected = null;
    _notify();
  }

  Future<void> search() async {
    if (searching) return;
    searching = true;
    files = null;
    selected = null;
    error = null;
    _progress.start();
    _notify();
    try {
      final result = await _engine.request('findBig');
      files = [
        for (final f in result as List)
          BigFile.fromJson(f as Map<String, Object?>),
      ];
    } on EngineException catch (e) {
      error = e.message;
    } finally {
      _progress.stop();
      searching = false;
      _notify();
    }
  }

  void select(int index) {
    selected = index == selected ? null : index;
    error = null;
    _notify();
  }

  /// Opens the selected file's folder in File Explorer.
  Future<void> show() async {
    final index = selected;
    if (index == null) return;
    try {
      await _engine.request('showBig', params: {'index': index});
    } on EngineException catch (e) {
      error = e.message;
      _notify();
    }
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
