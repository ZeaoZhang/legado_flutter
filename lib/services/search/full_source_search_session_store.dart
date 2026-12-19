import 'dart:async';

import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/search/full_source_search_runner.dart';
import 'package:legado_ios/utils/logger.dart';

class FullSourceSearchSessionStore {
  FullSourceSearchSessionStore({required FullSourceSearchRunner runner})
    : _runner = runner;

  static const int _maxRetainedSessions = 100;
  static const Duration _completedSessionTtl = Duration(minutes: 30);

  final FullSourceSearchRunner _runner;
  final Map<String, FullSourceSearchSnapshot> _sessions =
      <String, FullSourceSearchSnapshot>{};
  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};
  final Map<String, Future<FullSourceSearchSnapshot>> _runningTasks =
      <String, Future<FullSourceSearchSnapshot>>{};

  int _counter = 0;

  FullSourceSearchSnapshot start({
    required String keyword,
    required List<BookSource> sources,
    int maxConcurrent = 5,
    Duration timeout = const Duration(seconds: 30),
    int maxResultsPerSource = 0,
  }) {
    _pruneCompletedSessions(
      maxSessions: _maxRetainedSessions,
      completedTtl: _completedSessionTtl,
    );

    final sessionId = _createSessionId();
    final cancelToken = CancelToken();
    final initial = FullSourceSearchSnapshot.initial(
      sessionId: sessionId,
      keyword: keyword,
      totalSources: sources.length,
    );
    _sessions[sessionId] = initial;
    _cancelTokens[sessionId] = cancelToken;

    final task = _runner.run(
      sessionId: sessionId,
      keyword: keyword,
      sources: sources,
      maxConcurrent: maxConcurrent,
      timeout: timeout,
      maxResultsPerSource: maxResultsPerSource,
      cancelToken: cancelToken,
      onUpdate: (FullSourceSearchSnapshot snapshot) {
        _sessions[sessionId] = snapshot;
      },
    );

    _runningTasks[sessionId] = task;
    unawaited(
      task
          .then((FullSourceSearchSnapshot snapshot) {
            _sessions[sessionId] = snapshot;
          })
          .catchError((Object error, StackTrace stackTrace) {
            AppLogger.instance.error(
              '[FullSourceSearchSessionStore] search session failed',
              error,
              stackTrace,
            );
          })
          .whenComplete(() {
            _runningTasks.remove(sessionId);
            _cancelTokens.remove(sessionId);
          }),
    );

    return initial;
  }

  FullSourceSearchSnapshot? get(String sessionId) {
    return _sessions[sessionId];
  }

  FullSourceSearchSnapshot? getLatestByKeyword(String keyword) {
    FullSourceSearchSnapshot? latest;
    for (final snapshot in _sessions.values) {
      if (snapshot.keyword != keyword) {
        continue;
      }
      if (latest == null || snapshot.startedAt.isAfter(latest.startedAt)) {
        latest = snapshot;
      }
    }
    return latest;
  }

  bool cancel(String sessionId) {
    final token = _cancelTokens[sessionId];
    if (token == null || token.isCancelled) {
      return false;
    }
    token.cancel('search session cancelled');
    return true;
  }

  String _createSessionId() {
    final now = DateTime.now().toUtc();
    final compact = now
        .toIso8601String()
        .replaceAll(RegExp(r'[^0-9]'), '')
        .padRight(17, '0')
        .substring(0, 17);
    _counter = (_counter + 1) % 100000;
    return 'search_${compact}_${_counter.toString().padLeft(5, '0')}';
  }

  void _pruneCompletedSessions({
    required int maxSessions,
    required Duration completedTtl,
  }) {
    final now = DateTime.now();
    final expired = _sessions.entries.where((entry) {
      final snapshot = entry.value;
      final terminalAt = snapshot.completedAt;
      return snapshot.isTerminal &&
          terminalAt != null &&
          now.difference(terminalAt) > completedTtl;
    }).toList();
    for (final entry in expired) {
      _sessions.remove(entry.key);
    }

    if (_sessions.length < maxSessions) {
      return;
    }
    final removable =
        _sessions.entries.where((entry) => entry.value.isTerminal).toList()
          ..sort((a, b) => a.value.startedAt.compareTo(b.value.startedAt));
    for (final entry in removable.take(_sessions.length - maxSessions + 1)) {
      _sessions.remove(entry.key);
    }
  }
}
