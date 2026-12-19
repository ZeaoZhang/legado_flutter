import 'dart:io';
import 'package:legado_ios/utils/logger.dart';

/// WebSocket 调试会话管理器
///
/// 功能：
/// - 限制并发调试会话数量
/// - 追踪活跃的调试会话
/// - 提供会话统计信息
class DebugSessionManager {
  static final DebugSessionManager _instance = DebugSessionManager._internal();
  factory DebugSessionManager() => _instance;
  DebugSessionManager._internal();

  /// 最大并发调试会话数
  static const int maxConcurrentSessions = 10;

  /// 活跃的书源调试会话
  final Map<String, WebSocket> _bookSourceSessions = {};

  /// 活跃的 RSS 调试会话
  final Map<String, WebSocket> _rssSourceSessions = {};

  /// 活跃的搜索会话
  final Map<String, WebSocket> _searchSessions = {};

  /// 注册书源调试会话
  void registerBookSourceSession(String sourceUrl, WebSocket socket) {
    _checkLimit();
    _bookSourceSessions[sourceUrl] = socket;
    AppLogger.instance.debug(
      '[DebugSessionManager] 书源调试会话已注册: $sourceUrl (总计: $totalSessions)',
    );
  }

  /// 注销书源调试会话
  void unregisterBookSourceSession(String sourceUrl) {
    _bookSourceSessions.remove(sourceUrl);
    AppLogger.instance.debug(
      '[DebugSessionManager] 书源调试会话已移除: $sourceUrl (总计: $totalSessions)',
    );
  }

  /// 注册 RSS 调试会话
  void registerRssSourceSession(String sourceUrl, WebSocket socket) {
    _checkLimit();
    _rssSourceSessions[sourceUrl] = socket;
    AppLogger.instance.debug(
      '[DebugSessionManager] RSS 调试会话已注册: $sourceUrl (总计: $totalSessions)',
    );
  }

  /// 注销 RSS 调试会话
  void unregisterRssSourceSession(String sourceUrl) {
    _rssSourceSessions.remove(sourceUrl);
    AppLogger.instance.debug(
      '[DebugSessionManager] RSS 调试会话已移除: $sourceUrl (总计: $totalSessions)',
    );
  }

  /// 注册搜索会话
  String registerSearchSession(WebSocket socket) {
    _checkLimit();
    final sessionId = 'search_${DateTime.now().millisecondsSinceEpoch}';
    _searchSessions[sessionId] = socket;
    AppLogger.instance.debug(
      '[DebugSessionManager] 搜索会话已注册: $sessionId (总计: $totalSessions)',
    );
    return sessionId;
  }

  /// 注销搜索会话
  void unregisterSearchSession(String sessionId) {
    _searchSessions.remove(sessionId);
    AppLogger.instance.debug(
      '[DebugSessionManager] 搜索会话已移除: $sessionId (总计: $totalSessions)',
    );
  }

  /// 检查会话数量限制
  void _checkLimit() {
    if (totalSessions >= maxConcurrentSessions) {
      throw Exception('调试会话数量已达上限（$maxConcurrentSessions），请关闭其他调试窗口后重试');
    }
  }

  /// 清理所有会话
  Future<void> clearAll() async {
    AppLogger.instance.debug('[DebugSessionManager] 清理所有会话...');

    for (final socket in _bookSourceSessions.values) {
      try {
        await socket.close(WebSocketStatus.goingAway, '服务器关闭');
      } catch (_) {}
    }

    for (final socket in _rssSourceSessions.values) {
      try {
        await socket.close(WebSocketStatus.goingAway, '服务器关闭');
      } catch (_) {}
    }

    for (final socket in _searchSessions.values) {
      try {
        await socket.close(WebSocketStatus.goingAway, '服务器关闭');
      } catch (_) {}
    }

    _bookSourceSessions.clear();
    _rssSourceSessions.clear();
    _searchSessions.clear();

    AppLogger.instance.debug('[DebugSessionManager] 所有会话已清理');
  }

  /// 获取会话统计信息
  Map<String, dynamic> getStatistics() {
    return {
      'totalSessions': totalSessions,
      'bookSourceSessions': _bookSourceSessions.length,
      'rssSourceSessions': _rssSourceSessions.length,
      'searchSessions': _searchSessions.length,
      'maxConcurrentSessions': maxConcurrentSessions,
      'activeSources': {
        'bookSources': _bookSourceSessions.keys.toList(),
        'rssSources': _rssSourceSessions.keys.toList(),
      },
    };
  }

  // Getters
  int get totalSessions =>
      _bookSourceSessions.length +
      _rssSourceSessions.length +
      _searchSessions.length;

  int get availableSlots => maxConcurrentSessions - totalSessions;

  bool get canAcceptNewSession => totalSessions < maxConcurrentSessions;
}
