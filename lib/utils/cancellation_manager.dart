import 'package:dio/dio.dart';

/// 请求取消管理器
///
/// 统一管理网络请求的取消令牌，支持：
/// - 按 key 创建和取消单个请求
/// - 按 scope 批量取消一组请求
/// - 全局取消所有请求
///
/// 使用示例:
/// ```dart
/// // 在 Provider 中
/// final _cancellation = CancellationManager();
///
/// Future<void> search(String keyword) async {
///   // 创建新 token，自动取消同 key 的旧请求
///   final token = _cancellation.createToken('search');
///   try {
///     await api.search(keyword, cancelToken: token);
///   } on DioException catch (e) {
///     if (e.type == DioExceptionType.cancel) {
///       return; // 请求被取消，静默返回
///     }
///     rethrow;
///   }
/// }
///
/// @override
/// void dispose() {
///   _cancellation.cancelAll();
///   super.dispose();
/// }
/// ```
class CancellationManager {
  /// 存储所有活跃的 CancelToken
  /// key -> CancelToken
  final Map<String, CancelToken> _tokens = {};

  /// 存储 scope -> keys 的映射，用于批量取消
  final Map<String, Set<String>> _scopes = {};

  /// 创建新的 CancelToken
  ///
  /// 如果同 key 的 token 已存在，会先取消旧的再创建新的。
  /// 这确保了同一操作只有一个活跃请求。
  ///
  /// [key] 唯一标识符，如 'search', 'explore', 'loadChapter_123'
  /// [scope] 可选的分组标识，用于批量取消，如 'page_explore', 'rss_refresh'
  CancelToken createToken(String key, {String? scope}) {
    // 取消同 key 的旧请求
    cancel(key);

    // 创建新 token
    final token = CancelToken();
    _tokens[key] = token;

    // 注册到 scope
    if (scope != null) {
      _scopes.putIfAbsent(scope, () => {});
      _scopes[scope]!.add(key);
    }

    return token;
  }

  /// 获取已存在的 token（不创建新的）
  ///
  /// 用于检查某个请求是否正在进行
  CancelToken? getToken(String key) => _tokens[key];

  /// 检查某个 key 的请求是否已被取消
  bool isCancelled(String key) {
    final token = _tokens[key];
    return token?.isCancelled ?? true;
  }

  /// 取消指定 key 的请求
  ///
  /// [key] 要取消的请求标识符
  /// [reason] 取消原因，用于日志调试
  void cancel(String key, {String? reason}) {
    final token = _tokens.remove(key);
    if (token != null && !token.isCancelled) {
      token.cancel(reason ?? 'Cancelled: $key');
    }

    // 从所有 scope 中移除
    for (final scopeKeys in _scopes.values) {
      scopeKeys.remove(key);
    }
  }

  /// 取消指定 scope 下的所有请求
  ///
  /// [scope] 分组标识符
  /// [reason] 取消原因
  void cancelScope(String scope, {String? reason}) {
    final keys = _scopes.remove(scope);
    if (keys != null) {
      for (final key in keys) {
        final token = _tokens.remove(key);
        if (token != null && !token.isCancelled) {
          token.cancel(reason ?? 'Scope cancelled: $scope');
        }
      }
    }
  }

  /// 取消所有请求
  ///
  /// 通常在 dispose() 中调用
  void cancelAll({String? reason}) {
    for (final entry in _tokens.entries) {
      if (!entry.value.isCancelled) {
        entry.value.cancel(reason ?? 'All cancelled');
      }
    }
    _tokens.clear();
    _scopes.clear();
  }

  /// 获取当前活跃的请求数量
  int get activeCount => _tokens.values.where((t) => !t.isCancelled).length;

  /// 获取所有活跃的 key 列表（调试用）
  List<String> get activeKeys => _tokens.entries
      .where((e) => !e.value.isCancelled)
      .map((e) => e.key)
      .toList();

  /// 清理已完成或已取消的 token
  ///
  /// 可定期调用以释放内存，但通常不需要手动调用
  void cleanup() {
    _tokens.removeWhere((_, token) => token.isCancelled);
    for (final scopeKeys in _scopes.values) {
      scopeKeys.removeWhere((key) => !_tokens.containsKey(key));
    }
    _scopes.removeWhere((_, keys) => keys.isEmpty);
  }
}

/// CancellationManager 的便捷扩展
extension CancellationManagerExtensions on CancellationManager {
  /// 创建带前缀的 token，方便区分不同模块
  ///
  /// 示例: createPrefixedToken('explore', 'rule_1') -> key: 'explore:rule_1'
  CancelToken createPrefixedToken(String prefix, String id, {String? scope}) {
    return createToken('$prefix:$id', scope: scope ?? prefix);
  }

  /// 取消带前缀的 token
  void cancelPrefixed(String prefix, String id, {String? reason}) {
    cancel('$prefix:$id', reason: reason);
  }
}

/// 检查 DioException 是否为取消异常的扩展方法
extension DioExceptionCancellation on DioException {
  /// 判断是否为请求取消异常
  bool get isCancellation => type == DioExceptionType.cancel;
}

/// 用于在 catch 块中快速判断是否为取消异常
bool isCancellationException(Object e) {
  return e is DioException && e.type == DioExceptionType.cancel;
}
