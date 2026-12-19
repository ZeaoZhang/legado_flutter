import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// 请求时序模拟器
///
/// 模拟真实用户的浏览行为：
/// 1. 合理的请求间隔（避免过快）
/// 2. 正确的 Referer 链路
/// 3. 页面内资源的加载顺序
class RequestSequencer {
  static final RequestSequencer _instance = RequestSequencer._internal();
  factory RequestSequencer() => _instance;
  RequestSequencer._internal();

  final Random _random = Random();

  // 最后一次请求的时间
  DateTime? _lastRequestTime;

  // 最后一次请求的 URL
  String? _lastUrl;

  // URL 访问历史（用于构建 Referer 链）
  final List<String> _urlHistory = [];
  static const int _maxHistorySize = 10;

  /// 等待模拟真实用户的请求间隔
  ///
  /// 真实用户浏览行为：
  /// - 快速点击：0.5-1秒
  /// - 正常浏览：1-3秒
  /// - 仔细阅读：3-10秒
  Future<void> waitBeforeRequest({
    Duration? minInterval,
    Duration? maxInterval,
  }) async {
    if (_lastRequestTime == null) {
      _lastRequestTime = DateTime.now();
      return;
    }

    final elapsed = DateTime.now().difference(_lastRequestTime!);

    // 默认间隔：800ms - 3s
    final min = minInterval ?? const Duration(milliseconds: 800);

    if (elapsed < min) {
      // 需要等待
      final waitTime = min - elapsed;

      // 添加随机抖动（±200ms）
      final jitter = _random.nextInt(400) - 200;
      final finalWait = waitTime + Duration(milliseconds: jitter);

      if (finalWait.inMilliseconds > 0) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RequestSequencer] 等待 ${finalWait.inMilliseconds}ms (模拟真实用户)',
          );
        }
        await Future.delayed(finalWait);
      }
    }

    _lastRequestTime = DateTime.now();
  }

  /// 获取合适的 Referer
  ///
  /// 规则：
  /// 1. 如果是同域名，使用上一个 URL
  /// 2. 如果是跨域名，根据情况决定是否带 Referer
  /// 3. 首次访问不带 Referer
  String? getReferer(String currentUrl) {
    if (_lastUrl == null) {
      // 首次访问
      _recordUrl(currentUrl);
      return null;
    }

    try {
      final currentUri = Uri.parse(currentUrl);
      final lastUri = Uri.parse(_lastUrl!);

      String? referer;

      // 同域名：使用上一个 URL 作为 Referer
      if (currentUri.host == lastUri.host) {
        referer = _lastUrl;
      }
      // 跨域名：根据策略决定
      else {
        // 常见的跨域场景：图片、CSS、JS 等资源
        if (_isResourceRequest(currentUrl)) {
          // 资源请求带上来源页面作为 Referer
          referer = _lastUrl;
        } else {
          // 页面导航：不带 Referer（保护隐私）
          referer = null;
        }
      }

      _recordUrl(currentUrl);
      return referer;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error('[RequestSequencer] 解析 URL 失败', e);
      }
      _recordUrl(currentUrl);
      return null;
    }
  }

  /// 记录 URL 到历史
  void _recordUrl(String url) {
    _lastUrl = url;
    _urlHistory.add(url);

    // 限制历史大小
    if (_urlHistory.length > _maxHistorySize) {
      _urlHistory.removeAt(0);
    }
  }

  /// 判断是否为资源请求
  bool _isResourceRequest(String url) {
    final lower = url.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.css') ||
        lower.endsWith('.js') ||
        lower.endsWith('.svg') ||
        lower.endsWith('.ico');
  }

  /// 获取 URL 访问历史
  List<String> getHistory() => List.unmodifiable(_urlHistory);

  /// 清除历史（用于新会话）
  void clearHistory() {
    _lastRequestTime = null;
    _lastUrl = null;
    _urlHistory.clear();

    if (kDebugMode) {
      AppLogger.instance.debug('[RequestSequencer] 历史已清除');
    }
  }

  /// 模拟页面加载序列
  ///
  /// 真实浏览器加载页面的顺序：
  /// 1. HTML 页面
  /// 2. CSS 样式表
  /// 3. JavaScript 脚本
  /// 4. 图片和其他资源
  ///
  /// [mainUrl] 主页面 URL
  /// [resourceUrls] 资源 URL 列表
  /// [onRequest] 请求回调
  Future<void> simulatePageLoad({
    required String mainUrl,
    List<String>? resourceUrls,
    required Future<void> Function(String url, String? referer) onRequest,
  }) async {
    // 1. 加载主页面
    await waitBeforeRequest();
    await onRequest(mainUrl, getReferer(mainUrl));

    if (resourceUrls == null || resourceUrls.isEmpty) {
      return;
    }

    // 2. 分类资源
    final cssUrls = <String>[];
    final jsUrls = <String>[];
    final imageUrls = <String>[];

    for (final url in resourceUrls) {
      if (url.endsWith('.css')) {
        cssUrls.add(url);
      } else if (url.endsWith('.js')) {
        jsUrls.add(url);
      } else if (_isResourceRequest(url)) {
        imageUrls.add(url);
      }
    }

    // 3. 加载 CSS（并发，但有短暂间隔）
    for (final url in cssUrls) {
      await Future.delayed(Duration(milliseconds: 50 + _random.nextInt(100)));
      unawaited(onRequest(url, mainUrl));
    }

    // 4. 加载 JS（并发）
    for (final url in jsUrls) {
      await Future.delayed(Duration(milliseconds: 100 + _random.nextInt(200)));
      unawaited(onRequest(url, mainUrl));
    }

    // 5. 加载图片（并发，延迟更大）
    for (final url in imageUrls) {
      await Future.delayed(Duration(milliseconds: 200 + _random.nextInt(500)));
      unawaited(onRequest(url, mainUrl));
    }
  }

  /// 模拟真实用户的导航行为
  ///
  /// [urls] URL 序列（按访问顺序）
  /// [onNavigate] 导航回调
  Future<void> simulateNavigation({
    required List<String> urls,
    required Future<void> Function(String url, String? referer) onNavigate,
  }) async {
    for (int i = 0; i < urls.length; i++) {
      final url = urls[i];

      // 模拟用户阅读/思考时间
      if (i > 0) {
        final thinkTime = Duration(milliseconds: 1000 + _random.nextInt(3000));

        if (kDebugMode) {
          AppLogger.instance.debug(
            '[RequestSequencer] 模拟用户思考 ${thinkTime.inMilliseconds}ms',
          );
        }

        await Future.delayed(thinkTime);
      }

      // 执行导航
      await waitBeforeRequest();
      await onNavigate(url, getReferer(url));
    }
  }
}

/// 用于异步调用但不等待结果
void unawaited(Future<void> future) {
  future.catchError((error) {
    if (kDebugMode) {
      AppLogger.instance.error('[Unawaited] 异步操作失败', error);
    }
  });
}

/// 请求时序策略
enum TimingStrategy {
  /// 快速（机器人行为）- 不推荐
  fast,

  /// 正常（模拟普通用户）
  normal,

  /// 谨慎（模拟仔细阅读的用户）
  cautious,
}

/// 时序策略配置
class TimingConfig {
  final Duration minInterval;
  final Duration maxInterval;
  final bool addJitter;

  const TimingConfig({
    required this.minInterval,
    required this.maxInterval,
    this.addJitter = true,
  });

  static const TimingConfig fast = TimingConfig(
    minInterval: Duration(milliseconds: 200),
    maxInterval: Duration(milliseconds: 800),
  );

  static const TimingConfig normal = TimingConfig(
    minInterval: Duration(milliseconds: 800),
    maxInterval: Duration(seconds: 3),
  );

  static const TimingConfig cautious = TimingConfig(
    minInterval: Duration(seconds: 2),
    maxInterval: Duration(seconds: 8),
  );

  factory TimingConfig.fromStrategy(TimingStrategy strategy) {
    switch (strategy) {
      case TimingStrategy.fast:
        return fast;
      case TimingStrategy.normal:
        return normal;
      case TimingStrategy.cautious:
        return cautious;
    }
  }
}
