# 性能优化模块使用指南

## 概述

本模块提供了完整的性能优化解决方案，包括：

- **页面缓存管理器** - 避免重复分页计算
- **页面对象池** - 复用对象，减少 GC 压力
- **渲染性能监控** - 实时 FPS 监控
- **内存监控** - 实时内存使用监控
- **综合性能管理器** - 统一管理所有性能组件

## 快速开始

### 1. 初始化（必需）

在应用启动时初始化性能管理器：

```dart
import 'package:flutter/foundation.dart';
import 'package:legado_ios/services/reading/performance/performance_manager.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  
  // 初始化性能管理器
  PerformanceManager().initialize(
    enableMonitoring: kDebugMode, // 仅 Debug 模式启用监控
    maxCacheSize: 10,              // 最大缓存章节数
    maxPoolSize: 20,               // 最大对象池大小
    fpsThreshold: 55,              // FPS 阈值
    memoryThresholdMB: 150,        // 内存阈值（MB）
  );
  
  // 启动性能监控（可选）
  if (kDebugMode) {
    PerformanceManager().startMonitoring();
  }
  
  runApp(MyApp());
}
```

### 2. 使用增强版 TextPageFactory

在 `ReaderStateProvider` 或其他需要分页的地方：

```dart
import 'package:legado_ios/services/reading/text_page_factory_enhanced.dart';

class ReaderStateProvider extends ChangeNotifier {
  TextPageFactoryEnhanced? _pageFactory;
  
  Future<void> _createPages(String content) async {
    // 创建增强版工厂（会自动使用缓存）
    _pageFactory ??= TextPageFactoryEnhanced(
      _readConfig,
      _replaceService,
    );
    
    // 创建页面（自动检查缓存）
    _currentPages = await _pageFactory!.createPages(
      chapter,
      content,
      _pageSize,
    );
    
    // 输出：
    // 首次: "分页完成: 10 页, 耗时: 35 ms"
    // 缓存命中: "使用缓存页面: 10 页"
  }
  
  @override
  void dispose() {
    _pageFactory?.dispose();
    super.dispose();
  }
}
```

### 3. 查看性能统计（开发调试）

添加开发者菜单或调试按钮：

```dart
// 在设置页面或开发者选项中
ElevatedButton(
  onPressed: () {
    // 打印所有性能统计
    PerformanceManager().printAllStats();
  },
  child: Text('性能统计'),
)

// 或者获取统计数据用于 UI 显示
ElevatedButton(
  onPressed: () {
    final stats = PerformanceManager().getAllStats();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('性能统计'),
        content: Text(stats.toString()),
      ),
    );
  },
  child: Text('查看统计'),
)
```

## 高级用法

### 1. 自定义缓存管理器

如果需要自定义缓存行为：

```dart
import 'package:legado_ios/services/reading/performance/page_cache_manager.dart';

// 创建自定义缓存管理器
final customCacheManager = PageCacheManager(
  maxCacheSize: 20, // 更大的缓存
);

// 传入 TextPageFactoryEnhanced
final factory = TextPageFactoryEnhanced(
  config,
  replaceService,
  cacheManager: customCacheManager,
);
```

### 2. 手动管理对象池

如果需要手动控制对象池：

```dart
import 'package:legado_ios/services/reading/performance/page_object_pool.dart';

final pool = PerformanceManager().pageObjectPool;

// 获取对象
final page = pool.acquire();

// 使用对象...

// 释放对象
pool.release(page);

// 批量释放
pool.releaseAll(pageList);

// 查看统计
pool.printStats();
```

### 3. 监听性能警告

设置性能警告回调：

```dart
// 渲染性能警告
PerformanceManager().renderMonitor.onPerformanceWarning = (warning) {
  print('⚠️ 渲染性能警告: $warning');
  // 可以发送到日志系统或显示通知
};

// 内存警告
PerformanceManager().memoryMonitor.onMemoryWarning = (warning) {
  print('⚠️ 内存警告: $warning');
  // 可以触发内存清理
  PerformanceManager().pageCacheManager.clearAll();
};
```

### 4. 运行时控制

动态启动/停止监控：

```dart
// 启动监控
PerformanceManager().startMonitoring();

// 停止监控
PerformanceManager().stopMonitoring();

// 重置统计
PerformanceManager().resetAllStats();

// 清理所有缓存
PerformanceManager().clearAll();
```

## 性能监控输出

### 完整统计报告

调用 `PerformanceManager().printAllStats()` 输出：

```
========== 性能统计报告 ==========

===== 页面缓存统计 =====
缓存章节数: 8
总页面数: 156
总缓存大小: 0.30 MB
最大缓存章节数: 10
最大缓存大小: 50.00 MB
=======================

===== 对象池统计 =====
当前池大小: 15/20
获取次数: 245
释放次数: 260
创建次数: 28
复用次数: 217
复用率: 88.57%
====================

===== 渲染性能统计 =====
监控状态: 运行中
当前 FPS: 59.2
平均 FPS: 58.7
最低 FPS: 54.3
最高 FPS: 60.0
平均帧时间: 16.85 ms
最大帧时间: 18.42 ms
FPS 阈值: 55
=======================

===== 内存使用统计 =====
监控状态: 运行中
当前内存: 124.3 MB
峰值内存: 138.7 MB
平均内存: 119.5 MB
内存阈值: 150 MB
采样次数: 42
=======================

====================================
```

### 实时日志

在运行时会输出实时性能日志：

```
页面缓存命中: book_123_0_45678, 页数: 10
对象池: 复用对象, 池剩余: 14
分页完成: 12 页, 耗时: 28 ms
页面已缓存: book_123_1_45678, 页数: 12, 大小: 24KB
⚠️ 性能警告: FPS 过低: 52.3 < 55
```

## 最佳实践

### 1. 生命周期管理

确保在适当时机清理资源：

```dart
@override
void dispose() {
  // 清理页面工厂
  _pageFactory?.dispose();
  
  // 如果使用自定义缓存管理器，需要手动清理
  // customCacheManager.dispose();
  
  super.dispose();
}
```

### 2. 配置调优

根据目标设备和应用场景调整参数：

```dart
// 低端设备：减少缓存，避免内存压力
PerformanceManager().initialize(
  maxCacheSize: 5,
  maxPoolSize: 10,
  memoryThresholdMB: 100,
);

// 高端设备：增加缓存，提升性能
PerformanceManager().initialize(
  maxCacheSize: 15,
  maxPoolSize: 30,
  memoryThresholdMB: 200,
);
```

### 3. 仅在必要时启用监控

监控有一定性能开销，建议：

```dart
// 方案1：仅 Debug 模式
PerformanceManager().initialize(
  enableMonitoring: kDebugMode,
);

// 方案2：通过配置控制
PerformanceManager().initialize(
  enableMonitoring: userSettings.enablePerformanceMonitoring,
);

// 方案3：动态控制
if (needProfiling) {
  PerformanceManager().startMonitoring();
}
```

### 4. 定期清理缓存

在内存压力大时主动清理：

```dart
// 监听内存警告
void onMemoryWarning() {
  // 清理页面缓存
  PerformanceManager().pageCacheManager.clearAll();
  
  // 清理对象池
  PerformanceManager().pageObjectPool.clear();
  
  // 触发 GC（系统自动）
}
```

## 性能指标参考

### 预期性能

| 指标 | 首次分页 | 缓存命中 | 提升倍数 |
|-----|---------|---------|---------|
| 分页时间 | 10-50ms | <1ms | 10-100x |
| 内存使用 | 0 | ~400KB | - |
| CPU 使用 | 5-15% | <1% | - |

### 缓存效率

| 场景 | 缓存命中率 | 说明 |
|-----|-----------|-----|
| 重读章节 | 90-100% | 配置不变时 |
| 顺序阅读 | 70-90% | 部分章节缓存 |
| 跳跃阅读 | 40-60% | 缓存经常淘汰 |
| 配置频繁变化 | 0-20% | 缓存失效 |

### 对象池效率

| 指标 | 典型值 | 说明 |
|-----|-------|-----|
| 复用率 | 50-90% | 取决于使用模式 |
| 池大小 | 10-20 | 稳定后 |
| 创建次数 | 20-50 | 初始阶段 |

## 故障排查

### 1. 缓存未生效

**现象**: 每次都重新分页，没有 "使用缓存页面" 日志

**可能原因**:
- 配置频繁变化（字体、大小等）
- 章节内容变化
- 缓存被清理

**解决方案**:
```dart
// 检查配置是否稳定
debugPrint('Config hash: ${_calculateConfigHash()}');

// 检查缓存状态
PerformanceManager().pageCacheManager.printStats();
```

### 2. 对象池复用率低

**现象**: 复用率 < 30%

**可能原因**:
- 没有主动释放对象
- 池大小设置过小

**解决方案**:
```dart
// 确保释放对象
pageObjectPool.release(page);
pageObjectPool.releaseAll(oldPages);

// 增加池大小
PerformanceManager().initialize(maxPoolSize: 30);
```

### 3. FPS 持续过低

**现象**: FPS 长时间 < 55

**可能原因**:
- 渲染逻辑复杂
- 内存不足
- 设备性能限制

**解决方案**:
```dart
// 降低渲染复杂度
// 清理缓存释放内存
PerformanceManager().clearAll();

// 降低缓存大小
PerformanceManager().initialize(maxCacheSize: 5);
```

### 4. 内存持续增长

**现象**: 内存使用不断上升

**可能原因**:
- 缓存未限制
- 对象未释放
- 内存泄漏

**解决方案**:
```dart
// 检查缓存大小
PerformanceManager().pageCacheManager.printStats();

// 检查对象池
PerformanceManager().pageObjectPool.printStats();

// 手动清理
PerformanceManager().clearAll();
```

## 常见问题

**Q: 性能监控对性能的影响？**

A: 在 Debug 模式下，监控的 CPU 开销约 < 1%。在 Release 模式下建议禁用监控（默认禁用）。

**Q: 缓存大小如何设置？**

A: 建议根据设备内存设置：
- 低端设备（< 2GB）: 5-8章
- 中端设备（2-4GB）: 8-12章
- 高端设备（> 4GB）: 12-20章

**Q: 对象池大小如何设置？**

A: 建议设置为：`maxPoolSize = maxCacheSize * 平均页数 / 10`

例如：10章 × 20页/章 ÷ 10 = 20个对象

**Q: 是否需要手动清理？**

A: 通常不需要。性能管理器会自动管理缓存和对象池。只在内存压力大或收到内存警告时才需要手动清理。

**Q: 如何集成到现有代码？**

A: 只需三步：
1. 在 `main()` 中初始化 `PerformanceManager`
2. 使用 `TextPageFactoryEnhanced` 替换原有工厂
3. 可选：添加性能统计查看入口

**Q: 是否支持持久化缓存？**

A: 当前版本仅支持内存缓存。持久化缓存计划在后续版本实现。

## 更多信息

- 详细实施报告: `CHANGELOG_PHASE3_6_1.md`
- 设计文档: `docs/todo_reader.md`
- 单元测试: `test/services/reading/performance/`

## 贡献

如有建议或发现问题，请提交 Issue 或 Pull Request。

---

**最后更新**: 2025-11-09
**版本**: 1.0.0
**维护者**: Claude (AI Assistant)
