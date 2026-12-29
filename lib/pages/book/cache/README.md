# Chapter Cache Management - 章节缓存管理

完整的章节缓存管理功能实现，对齐Android版本的缓存管理特性。

## 功能概述

### 核心功能

1. **缓存列表管理**
   - 显示所有已缓存书籍
   - 缓存大小统计
   - 缓存进度可视化
   - 书籍缓存信息详情

2. **批量缓存**
   - 缓存全部章节
   - 缓存未读章节
   - 选择章节范围缓存
   - 自定义章节选择

3. **任务管理**
   - 后台缓存任务
   - 任务进度追踪
   - 暂停/继续/取消任务
   - 并发下载控制

4. **缓存清理**
   - 清理单本书缓存
   - 清理所有缓存
   - 自动清理旧缓存
   - 清理损坏缓存

5. **导入导出**
   - 导出书籍缓存到ZIP
   - 导入缓存从ZIP
   - 批量导出多本书

6. **缓存验证**
   - 验证缓存完整性
   - 自动修复损坏缓存
   - 缓存文件校验

## 项目结构

```
lib/pages/book/cache/
├── README.md                         # 本文档
├── cache_list_page.dart             # 缓存列表主页面
├── cache_detail_page.dart           # 书籍缓存详情页
├── cache_settings_page.dart         # 缓存设置页面
└── widgets/
    ├── cache_statistics_card.dart   # 统计卡片
    ├── book_cache_item.dart         # 书籍缓存列表项
    ├── task_list_item.dart          # 任务列表项
    └── chapter_cache_item.dart      # 章节缓存列表项

lib/models/
└── cache_info.dart                  # 缓存模型

lib/services/cache/
├── cache_management_service.dart    # 缓存管理服务
├── chapter_cache_service.dart       # 章节缓存服务（已有）
├── cache_optimizer.dart             # 缓存优化器（已有）
└── enhanced_cache_manager.dart      # 增强缓存管理器（已有）

lib/repositories/
├── cache_repository.dart            # 通用缓存仓储（已有）
└── chapter_cache_repository.dart    # 章节缓存仓储

lib/providers/
└── cache_provider.dart              # 缓存状态管理
```

## 数据模型

### CacheInfo - 缓存信息
```dart
class CacheInfo {
  final String bookUrl;           // 书籍URL
  final int chapterIndex;         // 章节索引
  final String? chapterTitle;     // 章节标题
  final int size;                 // 文件大小（字节）
  final String path;              // 文件路径
  final DateTime createTime;      // 创建时间
  final DateTime? lastAccessTime; // 最后访问时间
  final bool isCached;            // 是否已缓存
}
```

### CacheTask - 缓存任务
```dart
class CacheTask {
  final String taskId;                  // 任务ID
  final String bookUrl;                 // 书籍URL
  final String bookName;                // 书籍名称
  final List<int> chapterIndexes;       // 待缓存章节
  final List<int> completedIndexes;     // 已完成章节
  final List<int> failedIndexes;        // 失败章节
  final CacheTaskStatus status;         // 任务状态
  final DateTime createTime;            // 创建时间
  final DateTime? startTime;            // 开始时间
  final DateTime? completedTime;        // 完成时间
  final String? error;                  // 错误信息
}
```

### CacheStatistics - 缓存统计
```dart
class CacheStatistics {
  final int totalSize;                          // 总大小（字节）
  final int fileCount;                          // 文件数量
  final int bookCount;                          // 书籍数量
  final Map<String, BookCacheInfo> bookCaches;  // 书籍缓存信息
  final DateTime statisticsTime;                // 统计时间
}
```

### BookCacheInfo - 书籍缓存信息
```dart
class BookCacheInfo {
  final String bookUrl;             // 书籍URL
  final String bookName;            // 书籍名称
  final String? author;             // 作者
  final String? coverUrl;           // 封面URL
  final int cacheSize;              // 缓存大小
  final int cachedChapterCount;     // 已缓存章节数
  final int totalChapterCount;      // 总章节数
  final DateTime? lastCacheTime;    // 最后缓存时间
}
```

## 使用指南

### 1. 初始化Provider

在应用启动时注册CacheProvider：

```dart
MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (_) => CacheProvider()),
    // ... 其他providers
  ],
  child: MyApp(),
)
```

### 2. 导航到缓存管理页面

```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => const CacheListPage(),
  ),
);
```

### 3. 使用缓存服务

#### 创建缓存任务

```dart
final provider = context.read<CacheProvider>();

// 缓存全部章节
final task = await provider.cacheAllChapters(book);

// 缓存未读章节
final task = await provider.cacheUnreadChapters(book);

// 缓存指定范围
final task = await provider.cacheChapterRange(book, 0, 100);

// 缓存选定章节
final task = await provider.cacheSelectedChapters(book, [1, 2, 3, 10]);
```

#### 管理任务

```dart
// 暂停任务
provider.pauseTask(taskId);

// 恢复任务
provider.resumeTask(taskId);

// 取消任务
provider.cancelTask(taskId);

// 删除任务
provider.deleteTask(taskId);
```

#### 清理缓存

```dart
// 清理单本书
final count = await provider.clearBookCache(bookUrl);

// 清理所有缓存
final count = await provider.clearAllCache();

// 清理旧缓存
final count = await provider.clearOldCache();

// 清理损坏缓存
final count = await provider.clearCorruptedCache(bookUrl);
```

#### 导出导入

```dart
// 导出单本书缓存
final path = await provider.exportBookCache(book, '/path/to/output.zip');

// 导入缓存
final success = await provider.importBookCache('/path/to/cache.zip', bookUrl);

// 批量导出
final path = await provider.exportMultipleBooksCaches(books, '/path/to/output.zip');
```

#### 验证和修复

```dart
// 验证缓存
final corruptedIndexes = await provider.verifyCache(bookUrl);

// 修复缓存
final repairedCount = await provider.repairCache(bookUrl);
```

### 4. 监听缓存统计

```dart
Consumer<CacheProvider>(
  builder: (context, provider, child) {
    final statistics = provider.statistics;

    if (statistics != null) {
      return Text('总大小: ${statistics.formattedTotalSize}');
    }

    return const CircularProgressIndicator();
  },
)
```

### 5. 配置缓存设置

```dart
final provider = context.read<CacheProvider>();

// 设置最大并发数
provider.setMaxConcurrent(5);

// 设置自动清理天数
provider.setAutoClearDays(30);

// 启用自动清理
provider.setAutoCleanEnabled(true);

// 设置缓存大小限制（MB）
provider.setCacheSizeLimit(1000);
```

## 页面功能详解

### CacheListPage - 缓存列表页

**主要功能：**
- 显示所有已缓存书籍列表
- 显示缓存统计信息
- 显示缓存任务列表
- 提供缓存管理操作

**操作选项：**
- 刷新缓存信息
- 打开缓存设置
- 清理所有缓存
- 清理旧缓存
- 导出所有缓存
- 添加缓存任务

### CacheDetailPage - 缓存详情页

**主要功能：**
- 显示单本书的章节缓存详情
- 显示缓存进度
- 提供章节级别的缓存管理

**操作选项：**
- 缓存全部章节
- 缓存未读章节
- 选择章节缓存
- 清理全部缓存
- 验证缓存完整性
- 导出书籍缓存

**选择模式：**
- 支持多选章节
- 批量缓存选中章节
- 全选/取消全选

### CacheSettingsPage - 设置页面

**配置选项：**

1. **下载设置**
   - 最大并发下载数（1-10）

2. **自动清理**
   - 默认关闭。启用后，每次启动应用时清理超过保留期未访问的章节缓存。
   - 保留期可选 7、14、30、60 或 90 天，默认 30 天。关闭自动清理后仍可手动清理。

3. **存储限制**
   - 缓存大小限制（100/200/500/1000/2000/5000 MB）
   - 当前使用量显示
   - 超限警告

4. **清理操作**
   - 清理所有缓存
   - 清理旧缓存

## UI组件说明

### CacheStatisticsCard - 统计卡片

显示缓存的统计信息，包括：
- 总大小
- 书籍数量
- 章节数量
- 平均大小

### BookCacheItem - 书籍缓存列表项

显示单本书的缓存信息：
- 书籍封面
- 书名和作者
- 缓存进度条
- 已缓存章节数/总章节数
- 缓存大小
- 操作菜单（缓存/清理/导出）

### TaskListItem - 任务列表项

显示缓存任务信息：
- 任务名称（书名）
- 任务状态（等待/运行/暂停/完成/失败/取消）
- 进度条和百分比
- 已完成/总数/失败数
- 错误信息
- 操作按钮（暂停/继续/取消/删除）

### ChapterCacheItem - 章节缓存列表项

显示单个章节的缓存状态：
- 缓存状态图标
- 章节标题
- 缓存大小
- 操作菜单（缓存/清理）
- 选择模式支持

## 技术特性

### 1. 并发控制

使用信号量控制下载并发数，避免过多并发请求：

```dart
class _Semaphore {
  final int _maxCount;
  int _currentCount = 0;
  final List<Completer<void>> _waitQueue = [];

  Future<void> acquire() async { ... }
  void release() { ... }
}
```

### 2. 任务管理

- 使用StreamController广播任务状态变化
- 支持任务暂停/继续/取消
- 自动重试失败的下载
- 超时控制

### 3. 进度追踪

- 实时更新下载进度
- 显示当前章节标题
- 计算完成百分比
- 统计失败数量

### 4. 文件管理

- 使用book URL的hash值作为目录名
- 避免特殊字符问题
- 自动创建目录结构
- 支持文件完整性验证

### 5. 导出导入

使用`archive`包处理ZIP文件：
- 导出时包含元数据
- 导入时自动更新数据库
- 支持批量导出

### 6. 缓存优化

- LRU缓存策略（在已有的enhanced_cache_manager.dart中）
- 自动清理过期缓存
- 损坏文件检测和修复
- 空间使用监控

## 性能优化

### 1. 内存管理

- 使用流式处理大文件
- 及时释放资源
- 避免一次性加载所有章节

### 2. 网络优化

- 并发下载控制
- 请求超时设置
- 自动重试机制
- 下载进度回调

### 3. UI优化

- 使用ListView.builder懒加载
- 图片缓存（CachedNetworkImage）
- 进度条平滑动画
- 防抖动处理

## 依赖要求

添加到`pubspec.yaml`：

```yaml
dependencies:
  # 状态管理
  provider: ^6.0.0

  # 图片缓存
  cached_network_image: ^3.3.0

  # ZIP压缩
  archive: ^3.4.0

  # 文件路径
  path_provider: ^2.1.0

  # JSON序列化
  json_annotation: ^4.8.0

dev_dependencies:
  # JSON代码生成
  build_runner: ^2.4.0
  json_serializable: ^6.7.0
```

## 数据库迁移

缓存相关表已在数据库中定义（cache表），无需额外迁移。

章节表需要包含缓存状态字段：
- `is_cached` (INTEGER): 0=未缓存, 1=已缓存
- `chapter_size` (INTEGER): 章节文件大小（字节）

## 未来扩展

1. **云端同步**
   - 支持WebDAV同步缓存
   - 多设备缓存共享

2. **智能预缓存**
   - 根据阅读习惯预测
   - WiFi环境自动缓存

3. **缓存分析**
   - 使用统计
   - 空间分析
   - 推荐清理

4. **高级过滤**
   - 按书源筛选
   - 按时间筛选
   - 按大小筛选

## 故障排除

### 缓存失败

**可能原因：**
1. 网络连接问题
2. 书源规则错误
3. 存储空间不足
4. 权限问题

**解决方法：**
1. 检查网络连接
2. 验证书源规则
3. 清理旧缓存释放空间
4. 检查存储权限

### 损坏的缓存

**检测方法：**
- 使用验证功能检查完整性
- 查看文件大小（0字节文件）
- 尝试读取文件内容

**修复方法：**
- 使用修复功能自动重新下载
- 手动清理后重新缓存

### 导入导出失败

**可能原因：**
1. ZIP文件损坏
2. 路径权限问题
3. 磁盘空间不足

**解决方法：**
1. 验证ZIP文件完整性
2. 检查文件权限
3. 确保足够的存储空间

## 最佳实践

1. **合理设置并发数**
   - WiFi环境: 5-10
   - 移动网络: 2-3

2. **定期清理**
   - 启用自动清理
   - 设置合理的清理天数（30天）

3. **控制缓存大小**
   - 根据设备存储设置限制
   - 推荐500MB-2GB

4. **验证重要缓存**
   - 定期运行验证功能
   - 及时修复损坏文件

5. **备份重要缓存**
   - 使用导出功能备份
   - 保存到云存储

## 参考资料

- [Android CacheActivity实现](../../app/src/main/java/io/legado/app/ui/book/cache/CacheActivity.kt)
- [Android CacheViewModel](../../app/src/main/java/io/legado/app/ui/book/cache/CacheViewModel.kt)
- [Android CacheBookService](../../app/src/main/java/io/legado/app/service/CacheBookService.kt)
- [Flutter代码规范](../../../docs/flutter_code_rule.md)

## 联系支持

如有问题或建议，请提交Issue或Pull Request。
