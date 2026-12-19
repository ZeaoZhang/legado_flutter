import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

/// 规则执行上下文
///
/// 负责存储规则解析过程中的变量状态，实现请求间隔离。
/// 每个请求创建独立的 RuleContext，避免并发场景下变量串台。
class RuleContext {
  /// 取消当前书源请求时用于中断脚本桥接发起的网络请求。
  final CancelToken? cancelToken;

  /// 变量存储（@put/@get 系统）
  final Map<String, String> _variables = {};

  /// 临时存储的 @put:{key:value} 格式规则
  String? pendingPutRule;

  /// 规则执行缓存的隔离视图（key=ruleStr, value=解析结果缓存）
  /// 注意：编译后的 RuleParts 可共享，但执行结果应属于上下文
  final Map<String, dynamic> _executionCache = {};

  RuleContext({this.cancelToken});

  /// 获取变量值
  String? getVariable(String key) => _variables[key];

  /// 设置变量值
  void setVariable(String key, String value) {
    _variables[key] = value;
  }

  /// 获取所有变量（只读视图）
  Map<String, String> get variables => Map.unmodifiable(_variables);

  /// 获取内部可变变量 Map（仅供 JsBridge 使用）
  ///
  /// 这是为了在 JS 执行期间允许 java.put() 直接修改变量存储，
  /// 对齐 Legado Kotlin 中 `bindings["java"] = this` 的行为。
  Map<String, String> get mutableVariables => _variables;

  /// 批量设置变量
  void setVariables(Map<String, String> vars) {
    _variables.addAll(vars);
  }

  /// 清空变量
  void clearVariables() {
    _variables.clear();
    pendingPutRule = null;
  }

  /// 获取执行缓存
  dynamic getExecutionCache(String key) => _executionCache[key];

  /// 设置执行缓存
  void setExecutionCache(String key, dynamic value) {
    _executionCache[key] = value;
  }

  /// 创建副本（用于子请求继承父上下文的变量）
  RuleContext copyWith() {
    final copy = RuleContext(cancelToken: cancelToken);
    copy._variables.addAll(_variables);
    copy.pendingPutRule = pendingPutRule;
    return copy;
  }
}

/// 书源请求上下文
///
/// 为每一次"书源请求"（搜索/发现/详情/目录/正文）创建的上下文对象。
/// 在调用链路中显式传递，实现状态隔离与可追溯。
class BookSourceRequestContext {
  /// 唯一追踪ID，用于日志串联
  final String traceId;

  /// 取消令牌，用于硬取消
  final CancelToken cancelToken;

  /// 规则执行上下文
  final RuleContext ruleContext;

  /// variableStore 快照（请求开始时从 BookSource.variableStore 解码）
  /// 使用 variableStoreSnapshot getter 访问
  final Map<String, dynamic> _variableStoreSnapshot;

  /// 获取 variableStore 快照（只读）
  Map<String, dynamic> get variableStoreSnapshot =>
      Map.unmodifiable(_variableStoreSnapshot);

  /// variableStore 是否已更新
  bool _variableStoreUpdated = false;

  /// 更新后的 variableStore 内容
  Map<String, dynamic>? _updatedVariableStore;

  /// 请求开始时间
  final DateTime startTime;

  /// 请求超时时间
  final Duration? timeout;

  /// 书源URL（用于日志和调试）
  final String? bookSourceUrl;

  /// 请求类型（search/explore/bookInfo/toc/content）
  final String requestType;

  BookSourceRequestContext._({
    required this.traceId,
    required this.cancelToken,
    required this.ruleContext,
    required Map<String, dynamic> variableStoreSnapshot,
    required this.startTime,
    this.timeout,
    this.bookSourceUrl,
    required this.requestType,
  }) : _variableStoreSnapshot = Map.from(variableStoreSnapshot);

  /// 创建新的请求上下文
  ///
  /// [variableStoreJson] 从 BookSource.variableStore 获取的 JSON 字符串
  /// [cancelToken] 取消令牌，用于硬取消
  /// [timeout] 请求超时时间
  /// [bookSourceUrl] 书源URL
  /// [requestType] 请求类型
  factory BookSourceRequestContext.create({
    String? variableStoreJson,
    CancelToken? cancelToken,
    Duration? timeout,
    String? bookSourceUrl,
    required String requestType,
  }) {
    // 解析 variableStore
    Map<String, dynamic> variableStoreSnapshot = {};
    if (variableStoreJson != null && variableStoreJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(variableStoreJson);
        if (decoded is Map<String, dynamic>) {
          variableStoreSnapshot = decoded;
        }
      } catch (e) {
        // 解析失败，使用空 map
      }
    }

    final effectiveCancelToken = cancelToken ?? CancelToken();
    return BookSourceRequestContext._(
      traceId: const Uuid().v4(),
      cancelToken: effectiveCancelToken,
      ruleContext: RuleContext(cancelToken: effectiveCancelToken),
      variableStoreSnapshot: variableStoreSnapshot,
      startTime: DateTime.now(),
      timeout: timeout,
      bookSourceUrl: bookSourceUrl,
      requestType: requestType,
    );
  }

  /// 获取 variableStore 中的值
  dynamic getStoreVariable(String key) => _variableStoreSnapshot[key];

  /// 设置 variableStore 中的值（会标记为已更新）
  void setStoreVariable(String key, dynamic value) {
    _variableStoreSnapshot[key] = value;
    _variableStoreUpdated = true;
    _updatedVariableStore = Map.from(_variableStoreSnapshot);
  }

  /// 移除 variableStore 中的值
  void removeStoreVariable(String key) {
    _variableStoreSnapshot.remove(key);
    _variableStoreUpdated = true;
    _updatedVariableStore = Map.from(_variableStoreSnapshot);
  }

  /// variableStore 是否已更新
  bool get isVariableStoreUpdated => _variableStoreUpdated;

  /// 获取更新后的 variableStore JSON 字符串
  /// 仅在 isVariableStoreUpdated 为 true 时有意义
  String? get updatedVariableStoreJson {
    if (!_variableStoreUpdated || _updatedVariableStore == null) {
      return null;
    }
    return jsonEncode(_updatedVariableStore);
  }

  /// 检查是否已超时
  bool get isTimedOut {
    if (timeout == null) return false;
    return DateTime.now().difference(startTime) > timeout!;
  }

  /// 检查是否已取消
  bool get isCancelled => cancelToken.isCancelled;

  /// 获取已用时间
  Duration get elapsedTime => DateTime.now().difference(startTime);

  /// 取消请求
  void cancel([String? reason]) {
    cancelToken.cancel(reason ?? 'Request cancelled');
  }

  /// 创建子上下文（用于内部子请求，共享 cancelToken 但隔离变量）
  BookSourceRequestContext createChildContext({required String requestType}) {
    return BookSourceRequestContext._(
      traceId: '$traceId-${const Uuid().v4().substring(0, 8)}',
      cancelToken: cancelToken, // 共享 cancelToken
      ruleContext: ruleContext.copyWith(), // 复制变量并共享取消令牌
      variableStoreSnapshot: Map.from(_variableStoreSnapshot),
      startTime: DateTime.now(),
      timeout: timeout,
      bookSourceUrl: bookSourceUrl,
      requestType: requestType,
    );
  }

  @override
  String toString() {
    return 'BookSourceRequestContext(traceId: $traceId, type: $requestType, '
        'source: $bookSourceUrl, elapsed: ${elapsedTime.inMilliseconds}ms, '
        'cancelled: $isCancelled)';
  }
}

/// 请求上下文作用域管理
///
/// 用于在异步操作中传递上下文，避免显式参数传递的复杂性。
/// 注意：这是一个可选的便利工具，核心逻辑仍应支持显式传递。
class RequestContextScope {
  static final Map<String, BookSourceRequestContext> _contexts = {};

  /// 注册上下文
  static void register(BookSourceRequestContext context) {
    _contexts[context.traceId] = context;
  }

  /// 获取上下文
  static BookSourceRequestContext? get(String traceId) {
    return _contexts[traceId];
  }

  /// 移除上下文
  static void remove(String traceId) {
    _contexts.remove(traceId);
  }

  /// 清理所有上下文
  static void clear() {
    _contexts.clear();
  }

  /// 清理已取消或超时的上下文
  static void cleanup() {
    _contexts.removeWhere((_, ctx) => ctx.isCancelled || ctx.isTimedOut);
  }
}
