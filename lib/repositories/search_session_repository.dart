import 'dart:async';

import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/search_session.dart';

/// 搜索会话 Repository
/// 负责搜索会话的持久化存储和检索
class SearchSessionRepository {
  static const String _keyPrefix = 'search_session_';
  static const String _activeSessionKey = 'active_search_session_id';
  static const String _sessionListKey = 'search_session_ids';
  static const int _maxCachedSessions = 10;

  SharedPreferences? _prefs;
  Future<void> _writeQueue = Future<void>.value();

  Future<void> _enqueueWrite(Future<void> Function() operation) {
    final result = _writeQueue.then((_) => operation());
    _writeQueue = result.catchError((Object _) {});
    return result;
  }

  /// 初始化
  Future<void> initialize() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// 确保已初始化
  Future<SharedPreferences> _getPrefs() async {
    if (_prefs == null) {
      await initialize();
    }
    return _prefs!;
  }

  /// 保存搜索会话
  Future<void> saveSession(SearchSession session) async {
    await _enqueueWrite(() async {
      final prefs = await _getPrefs();

      // 保存会话数据
      final key = _keyPrefix + session.id;
      await prefs.setString(key, session.toJsonString());

      // 更新会话列表
      final sessionIds = await _getSessionIds();
      sessionIds.remove(session.id);
      sessionIds.insert(0, session.id);

      // 限制缓存数量，删除旧会话
      if (sessionIds.length > _maxCachedSessions) {
        final idsToRemove = sessionIds.sublist(_maxCachedSessions);
        for (final id in idsToRemove) {
          await prefs.remove(_keyPrefix + id);
        }
        sessionIds.removeRange(_maxCachedSessions, sessionIds.length);
      }

      await prefs.setStringList(_sessionListKey, sessionIds);

      AppLogger.instance.debug('[SearchSessionRepository] 保存会话: ${session.id}');
    });
  }

  /// 获取搜索会话
  Future<SearchSession?> getSession(String id) async {
    final prefs = await _getPrefs();
    final key = _keyPrefix + id;
    final jsonString = prefs.getString(key);

    if (jsonString == null) {
      return null;
    }

    try {
      return SearchSession.fromJsonString(jsonString);
    } catch (e) {
      AppLogger.instance.debug('[SearchSessionRepository] 解析会话失败: $e');
      return null;
    }
  }

  /// 删除搜索会话
  Future<void> deleteSession(String id) async {
    await _enqueueWrite(() async {
      final prefs = await _getPrefs();
      await prefs.remove(_keyPrefix + id);

      // 更新会话列表
      final sessionIds = await _getSessionIds();
      sessionIds.remove(id);
      await prefs.setStringList(_sessionListKey, sessionIds);

      // 如果删除的是活跃会话，清除活跃会话标记
      final activeId = prefs.getString(_activeSessionKey);
      if (activeId == id) {
        await prefs.remove(_activeSessionKey);
      }

      AppLogger.instance.debug('[SearchSessionRepository] 删除会话: $id');
    });
  }

  /// 获取所有会话 ID 列表
  Future<List<String>> _getSessionIds() async {
    final prefs = await _getPrefs();
    return prefs.getStringList(_sessionListKey)?.toList() ?? [];
  }

  /// 获取所有缓存的会话列表
  Future<List<SearchSession>> getAllSessions() async {
    final sessionIds = await _getSessionIds();
    final sessions = <SearchSession>[];

    for (final id in sessionIds) {
      final session = await getSession(id);
      if (session != null) {
        sessions.add(session);
      }
    }

    return sessions;
  }

  /// 设置活跃会话
  Future<void> setActiveSession(String? sessionId) async {
    await _enqueueWrite(() async {
      final prefs = await _getPrefs();
      if (sessionId == null) {
        await prefs.remove(_activeSessionKey);
      } else {
        await prefs.setString(_activeSessionKey, sessionId);
      }
    });
  }

  /// 获取活跃会话
  Future<SearchSession?> getActiveSession() async {
    final prefs = await _getPrefs();
    final activeId = prefs.getString(_activeSessionKey);

    if (activeId == null) {
      return null;
    }

    return getSession(activeId);
  }

  /// 获取最近的可恢复会话
  Future<SearchSession?> getResumableSession() async {
    final sessions = await getAllSessions();
    sessions.sort(
      (first, second) => second.updatedAt.compareTo(first.updatedAt),
    );

    for (final session in sessions) {
      if (session.canResume) {
        return session;
      }
      final pendingCount = session.waveSourceUrls.isEmpty
          ? session.totalSourceCount
          : session.waveSourceUrls.length;
      if (session.status == SearchSessionStatus.running &&
          session.snapshotVersion >= 2 &&
          session.processedSourceUrls.length < pendingCount) {
        return session.copyWith(status: SearchSessionStatus.paused);
      }
    }

    return null;
  }

  /// The most recently updated paused session, including legacy snapshots that
  /// can be displayed but do not contain enough state to resume safely.
  Future<SearchSession?> getLatestPausedSession() async {
    final sessions = await getAllSessions();
    final paused =
        sessions
            .where((session) => session.status == SearchSessionStatus.paused)
            .toList()
          ..sort(
            (first, second) => second.updatedAt.compareTo(first.updatedAt),
          );
    return paused.isEmpty ? null : paused.first;
  }

  /// 清除所有缓存的会话
  Future<void> clearAllSessions() async {
    await _enqueueWrite(() async {
      final prefs = await _getPrefs();
      final sessionIds = await _getSessionIds();

      for (final id in sessionIds) {
        await prefs.remove(_keyPrefix + id);
      }

      await prefs.remove(_sessionListKey);
      await prefs.remove(_activeSessionKey);

      AppLogger.instance.debug('[SearchSessionRepository] 已清除所有会话');
    });
  }

  /// 获取指定关键词的最新会话
  Future<SearchSession?> getSessionByKeyword(String keyword) async {
    final sessions = await getAllSessions();

    for (final session in sessions) {
      if (session.keyword == keyword) {
        return session;
      }
    }

    return null;
  }

  /// 更新会话结果（增量更新）
  Future<void> appendResults(
    String sessionId,
    List<dynamic> newResults,
    int completedCount,
    int currentBatch,
    Set<String> processedUrls,
  ) async {
    final session = await getSession(sessionId);
    if (session == null) return;

    final updatedSession = session.copyWith(
      results: [...session.results, ...newResults.cast()],
      completedSourceCount: completedCount,
      currentBatchStart: currentBatch,
      progress: session.totalSourceCount > 0
          ? completedCount / session.totalSourceCount
          : 0.0,
      processedSourceUrls: processedUrls,
    );

    await saveSession(updatedSession);
  }

  /// 更新会话状态
  Future<void> updateSessionStatus(
    String sessionId,
    SearchSessionStatus status, {
    String? errorMessage,
  }) async {
    final session = await getSession(sessionId);
    if (session == null) return;

    final updatedSession = session.copyWith(
      status: status,
      errorMessage: errorMessage,
    );

    await saveSession(updatedSession);
  }
}
