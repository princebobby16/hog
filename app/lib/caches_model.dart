import 'package:flutter/foundation.dart';

import 'engine.dart';
import 'models.dart';

enum CachesPhase { idle, looking, ready, confirming, clearing }

/// Shows what programs can make again, and clears one item at a time.
class CachesModel extends ChangeNotifier {
  CachesModel(this._engine) {
    _engine.addListener(_engineChanged);
  }

  final EngineApi _engine;
  bool _disposed = false;

  CachesPhase phase = CachesPhase.idle;
  List<CacheItem> items = const [];
  String? error;

  /// What the last clear did, such as "Go build cache cleared. 2.1 GB freed."
  String? done;
  String? _selectedId;

  CacheItem? get selected =>
      items.where((item) => item.id == _selectedId).firstOrNull;
  int get clearable => items
      .where((i) => i.clearable && !i.shrink) // its size is not what it frees
      .fold(0, (sum, i) => sum + i.size);

  /// A new engine doesn't know about the old one's results.
  void _engineChanged() {
    if (_engine.failure == null) return;
    phase = CachesPhase.idle;
    items = const [];
    done = null;
    _notify();
  }

  Future<void> look() async {
    if (phase == CachesPhase.looking || phase == CachesPhase.clearing) return;
    done = null;
    await _look();
  }

  Future<void> _look() async {
    phase = CachesPhase.looking;
    error = null;
    _selectedId = null;
    _notify();
    try {
      final result = await _engine.request('findCaches') as List;
      items =
          [
            for (final i in result)
              CacheItem.fromJson(i as Map<String, Object?>),
          ]..sort((a, b) {
            // Docker's parts stay together at the top.
            if (a.inDocker != b.inDocker) return a.inDocker ? -1 : 1;
            return b.size.compareTo(a.size);
          });
      phase = CachesPhase.ready;
    } on EngineException catch (e) {
      error = e.message;
      phase = CachesPhase.idle;
    }
    _notify();
  }

  void select(CacheItem item) {
    if (phase == CachesPhase.clearing) return;
    phase = CachesPhase.ready;
    _selectedId = item.id == _selectedId ? null : item.id;
    error = null;
    done = null;
    _notify();
  }

  void askToClear() {
    if (phase != CachesPhase.ready || !(selected?.clearable ?? false)) return;
    phase = CachesPhase.confirming;
    _notify();
  }

  void keep() {
    if (phase != CachesPhase.confirming) return;
    phase = CachesPhase.ready;
    _notify();
  }

  /// Clears the selected item, once the user has confirmed it.
  Future<void> clear() async {
    final item = selected;
    if (phase != CachesPhase.confirming || item == null) return;
    phase = CachesPhase.clearing;
    _notify();
    try {
      final freed = await _engine.request(
        'clearCache',
        params: {'item': item.id},
      );
      final size = formatBytes(freed as int);
      done = item.shrink
          ? '${item.name} shrunk. $size freed. Docker is closed for now.'
          : item.inDocker
          ? "${item.name} cleared. $size freed inside Docker's disk."
          : '${item.name} cleared. $size freed.';
    } on EngineException catch (e) {
      if (_engine.failure != null) return; // the stopped screen says why
      error = "Couldn't finish: ${e.message}";
      phase = CachesPhase.ready;
      _notify();
      return;
    }
    await _look();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _engine.removeListener(_engineChanged);
    super.dispose();
  }
}
