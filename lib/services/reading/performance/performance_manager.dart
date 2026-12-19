import 'package:legado_ios/services/reading/performance/page_cache_manager.dart';
import 'package:legado_ios/services/reading/performance/page_object_pool.dart';
import 'package:legado_ios/services/reading/performance/render_performance_monitor.dart';
import 'package:legado_ios/services/reading/performance/memory_monitor.dart';
import 'package:legado_ios/utils/logger.dart';

/// 性能管理器（单例）
///
/// 统一管理所有性能优化和监控组件
class PerformanceManager {
  /// 私有构造函数
  PerformanceManager._();

  /// 单例实例
  static final PerformanceManager _instance = PerformanceManager._();

  /// 获取单例实例
  factory PerformanceManager() => _instance;

  /// 页面缓存管理器
  late final PageCacheManager pageCacheManager;

  /// 页面对象池
  late final PageObjectPool pageObjectPool;

  /// 渲染性能监控器
  late final RenderPerformanceMonitor renderMonitor;

  /// 内存监控器
  late final MemoryMonitor memoryMonitor;

  /// 是否已初始化
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  /// 是否启用性能监控（默认在 Debug 模式下启用）
  bool _enableMonitoring = false;
  bool get enableMonitoring => _enableMonitoring;

  /// 初始化性能管理器
  ///
  /// 参数:
  /// - [enableMonitoring]: 是否启用性能监控（默认根据构建模式决定）
  /// - [maxCacheSize]: 最大缓存章节数
  /// - [maxPoolSize]: 最大对象池大小
  /// - [fpsThreshold]: FPS 阈值
  /// - [memoryThresholdMB]: 内存阈值（MB）
  void initialize({
    bool? enableMonitoring,
    int maxCacheSize = 10,
    int maxPoolSize = 20,
    int fpsThreshold = 55,
    int memoryThresholdMB = 150,
  }) {
    if (_isInitialized) {
      AppLogger.instance.debug('性能管理器: 已初始化，跳过');
      return;
    }

    // 确定是否启用监控（Debug 模式默认启用）
    _enableMonitoring =
        enableMonitoring ??
        (const bool.fromEnvironment('dart.vm.product') == false);

    // 初始化各组件
    pageCacheManager = PageCacheManager(maxCacheSize: maxCacheSize);
    pageObjectPool = PageObjectPool(maxPoolSize: maxPoolSize);
    renderMonitor = RenderPerformanceMonitor(fpsThreshold: fpsThreshold);
    memoryMonitor = MemoryMonitor(memoryThresholdMB: memoryThresholdMB);

    // 设置警告回调
    if (_enableMonitoring) {
      renderMonitor.onPerformanceWarning = (String warning) {
        AppLogger.instance.warning('🚨 性能警告: $warning');
      };

      memoryMonitor.onMemoryWarning = (String warning) {
        AppLogger.instance.warning('🚨 内存警告: $warning');
      };
    }

    _isInitialized = true;

    AppLogger.instance.debug('===== 性能管理器已初始化 =====');
    AppLogger.instance.debug('性能监控: ${_enableMonitoring ? '启用' : '禁用'}');
    AppLogger.instance.debug('最大缓存章节数: $maxCacheSize');
    AppLogger.instance.debug('最大对象池大小: $maxPoolSize');
    AppLogger.instance.debug('FPS 阈值: $fpsThreshold');
    AppLogger.instance.debug('内存阈值: $memoryThresholdMB MB');
    AppLogger.instance.debug('=============================');
  }

  /// 开始性能监控
  void startMonitoring() {
    if (!_isInitialized) {
      AppLogger.instance.debug('性能管理器: 未初始化，无法启动监控');
      return;
    }

    if (!_enableMonitoring) {
      AppLogger.instance.debug('性能管理器: 性能监控未启用');
      return;
    }

    renderMonitor.startMonitoring();
    memoryMonitor.startMonitoring();

    AppLogger.instance.debug('性能管理器: 已启动性能监控');
  }

  /// 停止性能监控
  void stopMonitoring() {
    if (!_isInitialized) return;

    renderMonitor.stopMonitoring();
    memoryMonitor.stopMonitoring();

    AppLogger.instance.debug('性能管理器: 已停止性能监控');
  }

  /// 打印所有统计信息
  void printAllStats() {
    if (!_isInitialized) {
      AppLogger.instance.debug('性能管理器: 未初始化');
      return;
    }

    AppLogger.instance.debug('\n========== 性能统计报告 ==========');
    pageCacheManager.printStats();
    pageObjectPool.printStats();

    if (_enableMonitoring) {
      renderMonitor.printStats();
      memoryMonitor.printStats();
    }

    AppLogger.instance.debug('====================================\n');
  }

  /// 获取综合统计信息
  ///
  /// 返回: Map 包含所有性能统计数据
  Map<String, dynamic> getAllStats() {
    if (!_isInitialized) {
      return <String, dynamic>{'initialized': false};
    }

    return <String, dynamic>{
      'initialized': true,
      'enableMonitoring': _enableMonitoring,
      'pageCache': pageCacheManager.getStats(),
      'objectPool': pageObjectPool.getStats(),
      'renderPerformance': _enableMonitoring ? renderMonitor.getStats() : null,
      'memory': _enableMonitoring ? memoryMonitor.getStats() : null,
    };
  }

  /// 清理所有缓存和池
  void clearAll() {
    if (!_isInitialized) return;

    pageCacheManager.clearAll();
    pageObjectPool.clear();

    AppLogger.instance.debug('性能管理器: 已清理所有缓存和对象池');
  }

  /// 重置所有统计数据
  void resetAllStats() {
    if (!_isInitialized) return;

    if (_enableMonitoring) {
      renderMonitor.reset();
      memoryMonitor.reset();
    }

    AppLogger.instance.debug('性能管理器: 已重置所有统计数据');
  }

  /// 释放所有资源
  void dispose() {
    if (!_isInitialized) return;

    stopMonitoring();

    pageCacheManager.dispose();
    pageObjectPool.dispose();
    renderMonitor.dispose();
    memoryMonitor.dispose();

    _isInitialized = false;

    AppLogger.instance.debug('性能管理器: 已释放所有资源');
  }
}
