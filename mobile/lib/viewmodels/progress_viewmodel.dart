import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../models/progress_model.dart';
import '../services/history_service.dart';
import '../services/progress_service.dart';

class ProgressViewModel extends ChangeNotifier {
  ProgressViewModel(this._progress, this._history);

  final ProgressService _progress;
  final HistoryService _history;

  ProgressData data = const ProgressData();
  List<int> week = List<int>.filled(7, 0);
  bool loading = false;
  String? error;
  bool _disposed = false;

  int get streakDays => data.streakDays;

  Future<void> load() async {
    if (loading) return;
    loading = true;
    error = null;
    _notify();
    try {
      data = await _progress.fetch();
      try {
        week = weeklyActivity(await _history.fetchSessions());
      } on ApiException {
        // The chart is derived data; keep the KPIs if history fails.
      }
    } on ApiException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
