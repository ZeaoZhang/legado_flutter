import 'dart:developer' as developer;

/// 符号化调试日志工具
///
/// 参考 legado Android Debug.kt 第32-70行
/// 提供统一的日志格式和符号，提升可读性和可过滤性
///
/// 符号说明:
/// - ︾ 步骤开始
/// - ︽ 步骤结束
/// - ≡ 状态提示
/// - ⇒ 用户输入
/// - ⇨ 处理结果
/// - ┌ 详情开始
/// - └ 详情结束
class DebugLogger {
  // ============================================================
  // 日志符号常量
  // ============================================================

  /// 开始步骤
  static const String symbolStart = '︾';

  /// 结束步骤
  static const String symbolEnd = '︽';

  /// 状态提示
  static const String symbolStatus = '≡';

  /// 用户输入
  static const String symbolInput = '⇒';

  /// 处理结果
  static const String symbolResult = '⇨';

  /// 详情开始
  static const String symbolDetailStart = '┌';

  /// 详情结束
  static const String symbolDetailEnd = '└';

  // ============================================================
  // 内部状态
  // ============================================================

  /// 当前调试的书源 URL
  static String? _debugSource;

  /// 调试开始时间
  static DateTime? _startTime;

  /// 是否启用调试日志
  static bool enabled = true;

  // ============================================================
  // 配置方法
  // ============================================================

  /// 设置当前调试的书源
  ///
  /// [sourceUrl] 书源 URL，用于日志标识
  /// 同时重置开始时间
  static void setDebugSource(String? sourceUrl) {
    _debugSource = sourceUrl;
    _startTime = DateTime.now();
  }

  /// 重置计时器
  static void resetTimer() {
    _startTime = DateTime.now();
  }

  // ============================================================
  // 日志方法
  // ============================================================

  /// 记录步骤开始
  ///
  /// 示例输出: [10ms] ︾发现页面解析
  static void logStart(String step, {String? sourceUrl}) {
    _log('$symbolStart$step', sourceUrl: sourceUrl);
  }

  /// 记录步骤结束
  ///
  /// 示例输出: [150ms] ︽发现页面解析
  static void logEnd(String step, {String? sourceUrl}) {
    _log('$symbolEnd$step', sourceUrl: sourceUrl);
  }

  /// 记录状态
  ///
  /// 示例输出: [20ms] ≡检测到重定向(2次)
  static void logStatus(String status, {String? sourceUrl}) {
    _log('$symbolStatus$status', sourceUrl: sourceUrl);
  }

  /// 记录详情（标题+内容）
  ///
  /// 示例输出:
  /// [30ms] ┌重定向地址
  /// [30ms] └https://example.com/new
  static void logDetail(String title, String content, {String? sourceUrl}) {
    _log('$symbolDetailStart$title', sourceUrl: sourceUrl);
    _log('$symbolDetailEnd$content', sourceUrl: sourceUrl);
  }

  /// 记录详情开始
  ///
  /// 用于多行详情的开始
  static void logDetailStart(String title, {String? sourceUrl}) {
    _log('$symbolDetailStart$title', sourceUrl: sourceUrl);
  }

  /// 记录详情结束
  ///
  /// 用于多行详情的结束
  static void logDetailEnd(String content, {String? sourceUrl}) {
    _log('$symbolDetailEnd$content', sourceUrl: sourceUrl);
  }

  /// 记录用户输入
  ///
  /// 示例输出: [0ms] ⇒关键词: 斗破苍穹
  static void logInput(String input, {String? sourceUrl}) {
    _log('$symbolInput$input', sourceUrl: sourceUrl);
  }

  /// 记录处理结果
  ///
  /// 示例输出: [200ms] ⇨找到 20 本书
  static void logResult(String result, {String? sourceUrl}) {
    _log('$symbolResult$result', sourceUrl: sourceUrl);
  }

  /// 记录普通消息（无符号）
  static void log(String message, {String? sourceUrl, int level = 0}) {
    _log(message, sourceUrl: sourceUrl, level: level);
  }

  /// 记录警告
  static void logWarning(String message, {String? sourceUrl}) {
    _log('⚠️ $message', sourceUrl: sourceUrl, level: 900);
  }

  /// 记录错误
  static void logError(String message, {String? sourceUrl, Object? error}) {
    _log('❌ $message', sourceUrl: sourceUrl, level: 1000);
    if (error != null) {
      _log('   $error', sourceUrl: sourceUrl, level: 1000);
    }
  }

  // ============================================================
  // 统计方法
  // ============================================================

  /// 获取响应时间（毫秒）
  static int getResponseTime() {
    if (_startTime == null) return 0;
    return DateTime.now().difference(_startTime!).inMilliseconds;
  }

  /// 获取格式化的响应时间
  static String getFormattedResponseTime() {
    final ms = getResponseTime();
    if (ms < 1000) {
      return '${ms}ms';
    } else {
      return '${(ms / 1000).toStringAsFixed(2)}s';
    }
  }

  // ============================================================
  // 内部方法
  // ============================================================

  /// 内部日志方法
  static void _log(String message, {String? sourceUrl, int level = 0}) {
    if (!enabled) return;

    final source = sourceUrl ?? _debugSource ?? 'Unknown';
    final elapsed = _startTime != null
        ? '${DateTime.now().difference(_startTime!).inMilliseconds}ms'
        : '';

    // 提取书源名称用于简短显示
    final sourceName = _extractSourceName(source);

    developer.log(
      '[$elapsed] $message',
      name: 'Debug:$sourceName',
      level: level,
    );
  }

  /// 从 URL 提取书源名称
  static String _extractSourceName(String source) {
    if (source.isEmpty || source == 'Unknown') {
      return source;
    }

    try {
      final uri = Uri.parse(source);
      // 返回域名作为简短标识
      return uri.host.isNotEmpty ? uri.host : source;
    } catch (_) {
      // URL 解析失败，返回原始值（可能已经是名称）
      return source.length > 30 ? '${source.substring(0, 30)}...' : source;
    }
  }
}
