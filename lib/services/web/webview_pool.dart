import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:legado_ios/utils/logger.dart';

/// WebView 实例包装类
///
/// 封装 HeadlessInAppWebView 实例及其状态信息
class PooledWebView {
  /// WebView 实例
  final HeadlessInAppWebView webView;

  /// WebView 控制器（在 run() 后可用）
  InAppWebViewController? get controller => webView.webViewController;

  /// 创建时间
  final DateTime createdAt;

  /// 最后使用时间
  DateTime lastUsedAt;

  /// 是否正在使用
  bool _inUse = false;

  /// 是否已初始化（已调用 run()）
  bool _initialized = false;

  PooledWebView({required this.webView})
    : createdAt = DateTime.now(),
      lastUsedAt = DateTime.now();

  /// 是否正在使用
  bool get inUse => _inUse;

  /// 是否已初始化
  bool get initialized => _initialized;

  /// 标记为已初始化
  void markInitialized() {
    _initialized = true;
  }

  /// 标记为使用中
  void acquire() {
    _inUse = true;
    lastUsedAt = DateTime.now();
  }

  /// 标记为空闲
  void release() {
    _inUse = false;
    lastUsedAt = DateTime.now();
  }

  /// 空闲时间
  Duration get idleTime => DateTime.now().difference(lastUsedAt);

  /// 销毁 WebView
  Future<void> dispose() async {
    await webView.dispose();
  }
}

/// WebView 池配置
class WebViewPoolConfig {
  /// 最大池大小
  final int maxPoolSize;

  /// 最小池大小（预热数量）
  final int minPoolSize;

  /// 空闲超时时间（超时后销毁）
  final Duration idleTimeout;

  /// 清理检查间隔
  final Duration cleanupInterval;

  const WebViewPoolConfig({
    this.maxPoolSize = 3,
    this.minPoolSize = 1,
    this.idleTimeout = const Duration(minutes: 5),
    this.cleanupInterval = const Duration(minutes: 1),
  });
}

/// WebView 实例池
///
/// 管理 HeadlessInAppWebView 实例的创建、复用和销毁。
/// 通过池化机制减少 WebView 的创建/销毁开销。
///
/// 功能特性：
/// - 实例复用：acquire/release 机制
/// - 预热：应用启动时预创建实例
/// - 空闲清理：超时后自动销毁空闲实例
/// - 并发控制：限制最大实例数
class WebViewPool {
  static WebViewPool? _instance;

  /// 单例访问
  static WebViewPool get instance {
    _instance ??= WebViewPool._();
    return _instance!;
  }

  /// 池配置
  final WebViewPoolConfig _config;

  /// 实例池
  final List<PooledWebView> _pool = [];

  /// 等待队列
  final Queue<Completer<PooledWebView>> _waitQueue = Queue();

  /// 清理定时器
  Timer? _cleanupTimer;

  /// 是否已初始化
  bool _initialized = false;

  /// 统计：创建总数
  int _totalCreated = 0;

  /// 统计：复用次数
  int _reuseCount = 0;

  WebViewPool._({WebViewPoolConfig? config})
    : _config = config ?? const WebViewPoolConfig() {
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[WebViewPool] 初始化：maxPoolSize=${_config.maxPoolSize}, '
        'minPoolSize=${_config.minPoolSize}, '
        'idleTimeout=${_config.idleTimeout.inMinutes}min',
      );
    }
  }

  /// 初始化池（预热）
  ///
  /// 应在应用启动时调用，预创建最小数量的 WebView 实例
  Future<void> initialize() async {
    if (_initialized) return;

    // 检查平台是否可用
    try {
      if (InAppWebViewPlatform.instance == null) {
        if (kDebugMode) {
          AppLogger.instance.debug('[WebViewPool] 平台不可用，跳过初始化');
        }
        return;
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug('[WebViewPool] 平台检查失败：$e');
      }
      return;
    }

    _initialized = true;

    // 启动清理定时器
    _startCleanupTimer();

    // 预热：创建最小数量的实例
    if (_config.minPoolSize > 0) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewPool] 开始预热 ${_config.minPoolSize} 个实例...',
        );
      }

      for (var i = 0; i < _config.minPoolSize; i++) {
        try {
          final pooledWebView = await _createWebView();
          _pool.add(pooledWebView);
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[WebViewPool] 预热实例 ${i + 1}/${_config.minPoolSize} 完成',
            );
          }
        } catch (e) {
          if (kDebugMode) {
            AppLogger.instance.error('[WebViewPool] 预热实例失败：$e');
          }
        }
      }
    }

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewPool] 初始化完成，池大小：${_pool.length}');
    }
  }

  /// 获取 WebView 实例
  ///
  /// 优先从池中获取空闲实例，如果没有则创建新实例（不超过最大数量）。
  /// 如果池已满且所有实例都在使用，会等待有实例释放。
  ///
  /// 返回可用的 [PooledWebView]
  Future<PooledWebView> acquire() async {
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[WebViewPool] acquire() 请求，当前池大小：${_pool.length}，'
        '使用中：${_pool.where((p) => p.inUse).length}',
      );
    }

    // 1. 查找空闲实例
    for (final pooled in _pool) {
      if (!pooled.inUse) {
        pooled.acquire();
        _reuseCount++;
        if (kDebugMode) {
          AppLogger.instance.debug('[WebViewPool] ✓ 复用空闲实例（复用次数：$_reuseCount）');
        }
        return pooled;
      }
    }

    // 2. 如果池未满，创建新实例
    if (_pool.length < _config.maxPoolSize) {
      try {
        final pooled = await _createWebView();
        pooled.acquire();
        _pool.add(pooled);
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[WebViewPool] ✓ 创建新实例（池大小：${_pool.length}/${_config.maxPoolSize}）',
          );
        }
        return pooled;
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.error('[WebViewPool] 创建实例失败：$e');
        }
        rethrow;
      }
    }

    // 3. 池已满，等待释放
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[WebViewPool] 池已满，等待释放（等待队列：${_waitQueue.length}）',
      );
    }

    final completer = Completer<PooledWebView>();
    _waitQueue.add(completer);

    return completer.future;
  }

  /// 释放 WebView 实例
  ///
  /// 将实例标记为空闲，如果有等待的请求则直接分配给它。
  /// 可选择在释放前重置实例状态。
  ///
  /// [pooled] 要释放的实例
  /// [reset] 是否重置实例状态（清除 Cookie、历史记录等）
  Future<void> release(PooledWebView pooled, {bool reset = false}) async {
    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewPool] release() 请求，reset=$reset');
    }

    // 可选：重置状态
    if (reset && pooled.controller != null) {
      try {
        // 清除当前页面
        await pooled.controller!.loadUrl(
          urlRequest: URLRequest(url: WebUri('about:blank')),
        );
        // 清除 Cookie（可选，看需求）
        // await CookieManager.instance().deleteAllCookies();
      } catch (e) {
        if (kDebugMode) {
          AppLogger.instance.error('[WebViewPool] 重置实例状态失败：$e');
        }
      }
    }

    // 如果有等待的请求，直接分配
    if (_waitQueue.isNotEmpty) {
      final waiting = _waitQueue.removeFirst();
      pooled.acquire();
      waiting.complete(pooled);
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewPool] ✓ 直接分配给等待请求（等待队列：${_waitQueue.length}）',
        );
      }
      return;
    }

    // 标记为空闲
    pooled.release();
    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewPool] ✓ 实例已释放为空闲');
    }
  }

  /// 创建新的 WebView 实例
  Future<PooledWebView> _createWebView() async {
    _totalCreated++;

    final webView = HeadlessInAppWebView(
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        useHybridComposition: true,
        mediaPlaybackRequiresUserGesture: false,
        cacheEnabled: true,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
      ),
    );

    // 启动 WebView
    await webView.run();

    final pooled = PooledWebView(webView: webView);
    pooled.markInitialized();

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewPool] 新实例创建完成（总创建数：$_totalCreated）');
    }

    return pooled;
  }

  /// 启动清理定时器
  void _startCleanupTimer() {
    _cleanupTimer?.cancel();
    _cleanupTimer = Timer.periodic(_config.cleanupInterval, (_) {
      _cleanupIdleInstances();
    });
  }

  /// 清理空闲超时的实例
  void _cleanupIdleInstances() {
    final toRemove = <PooledWebView>[];

    for (final pooled in _pool) {
      // 跳过使用中的实例
      if (pooled.inUse) continue;

      // 保留最小数量
      final idleCount = _pool.where((p) => !p.inUse).length;
      if (idleCount <= _config.minPoolSize) break;

      // 检查空闲超时
      if (pooled.idleTime > _config.idleTimeout) {
        toRemove.add(pooled);
      }
    }

    // 移除超时实例
    for (final pooled in toRemove) {
      _pool.remove(pooled);
      pooled.dispose();
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[WebViewPool] 清理空闲超时实例（空闲时间：${pooled.idleTime.inMinutes}min）',
        );
      }
    }

    if (kDebugMode && toRemove.isNotEmpty) {
      AppLogger.instance.debug('[WebViewPool] 清理完成，池大小：${_pool.length}');
    }
  }

  /// 获取池统计信息
  Map<String, dynamic> getStats() {
    final inUseCount = _pool.where((p) => p.inUse).length;
    final idleCount = _pool.length - inUseCount;

    return {
      'poolSize': _pool.length,
      'maxPoolSize': _config.maxPoolSize,
      'inUse': inUseCount,
      'idle': idleCount,
      'waitQueueLength': _waitQueue.length,
      'totalCreated': _totalCreated,
      'reuseCount': _reuseCount,
      'reuseRate': _totalCreated > 0
          ? (_reuseCount / (_reuseCount + _totalCreated) * 100).toStringAsFixed(
              1,
            )
          : '0.0',
    };
  }

  /// 销毁池
  Future<void> dispose() async {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;

    // 完成所有等待的请求（以错误）
    while (_waitQueue.isNotEmpty) {
      final waiting = _waitQueue.removeFirst();
      waiting.completeError(StateError('WebViewPool 已销毁'));
    }

    // 销毁所有实例
    for (final pooled in _pool) {
      await pooled.dispose();
    }
    _pool.clear();

    _initialized = false;
    _instance = null;

    if (kDebugMode) {
      AppLogger.instance.debug('[WebViewPool] 池已销毁');
    }
  }
}
