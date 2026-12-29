import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/constants.dart';
import '../models/session_model.dart';
import '../services/history_service.dart';

enum HistoryFilter { all, practice, roleplay }

class HistoryViewModel extends ChangeNotifier {
  HistoryViewModel(this._service);

  final HistoryService _service;

  List<SessionSummary> _sessions = [];
  HistoryFilter filter = HistoryFilter.all;
  String query = '';
  bool loading = false;
  String? error;
  int _request = 0;
  bool _disposed = false;

  static String languagePairLabel(SessionSummary s) {
    if (s.nativeLang.isEmpty || s.targetLang.isEmpty) return '';
    return '${AppConstants.languageNameFor(s.nativeLang)} → '
        '${AppConstants.languageNameFor(s.targetLang)}';
  }

  List<SessionSummary> get visible {
    final q = query.trim().toLowerCase().replaceAll('->', '→');
    if (q.isEmpty) return _sessions;
    return _sessions
        .where(
          (s) => '${s.title} ${s.mode} ${languagePairLabel(s)}'
              .toLowerCase()
              .contains(q),
        )
        .toList();
  }

  Future<void> load() async {
    final request = ++_request;
    loading = true;
    error = null;
    _notify();
    try {
      final fetched = await _service.fetchSessions(
        mode: filter == HistoryFilter.all ? null : filter.name,
      );
      if (request != _request) return;
      _sessions = fetched;
    } on ApiException catch (e) {
      if (request == _request) error = e.message;
    } finally {
      if (request == _request) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> setFilter(HistoryFilter value) {
    filter = value;
    _sessions = [];
    return load();
  }

  void setQuery(String value) {
    query = value;
    _notify();
  }

  Future<bool> rename(String id, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return false;
    try {
      final saved = await _service.renameSession(id, trimmed);
      _sessions = [
        for (final s in _sessions) s.id == id ? s.copyWith(title: saved) : s,
      ];
      _notify();
      return true;
    } on ApiException catch (e) {
      error = e.message;
      _notify();
      return false;
    }
  }

  Future<bool> delete(String id) async {
    try {
      await _service.deleteSession(id);
    } on ApiException catch (e) {
      error = e.message;
      _notify();
      return false;
    }
    _sessions = _sessions.where((s) => s.id != id).toList();
    _notify();
    await load();
    return true;
  }

  Future<SessionDetail> detail(SessionSummary summary) =>
      _service.fetchSession(summary);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
