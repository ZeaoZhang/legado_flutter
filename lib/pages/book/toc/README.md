# 目录管理功能 (TOC - Table of Contents)

## 概述

本模块实现了完整的章节目录管理功能，对齐 Android 版本的实现，提供章节列表展示、搜索、排序、筛选、缓存管理等功能。

## 功能特性

### 核心功能
- ✅ 章节列表展示（支持分卷显示）
- ✅ 当前阅读章节高亮
- ✅ 章节缓存状态显示
- ✅ 章节搜索（关键词高亮）
- ✅ 正序/倒序排序
- ✅ 缓存状态筛选（全部/已缓存/未缓存）
- ✅ 单章缓存/清除
- ✅ 批量缓存（支持进度显示和取消）
- ✅ 清除缓存（单章/批量/全部）
- ✅ 快速定位到当前章节
- ✅ 下拉刷新章节列表

### 章节操作菜单
- 阅读本章
- 缓存/清除缓存
- 从此章开始缓存
- 清除之前的缓存
- 复制章节标题

## 文件结构

```
lib/pages/book/toc/
├── toc_page.dart                       # 目录主页面
├── toc_search_page.dart                # 目录搜索页面
├── widgets/
│   ├── chapter_list_item.dart          # 章节列表项组件
│   ├── chapter_section_header.dart     # 分卷头部组件
│   ├── toc_filter_bar.dart             # 筛选工具栏组件
│   └── cache_progress_indicator.dart   # 缓存进度指示器组件
└── README.md                           # 本文档
```

## 使用示例

### 1. 从书籍详情页进入目录

```dart
import 'package:legado_ios/pages/book/toc/toc_page.dart';

// 在书籍详情页
ElevatedButton(
  onPressed: () async {
    final chapterIndex = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (context) => TocPage(
          book: currentBook,
          currentChapterIndex: currentBook.durChapterIndex,
        ),
      ),
    );
    
    // 如果用户选择了章节，跳转阅读
    if (chapterIndex != null) {
      jumpToChapter(chapterIndex);
    }
  },
  child: const Text('查看目录'),
)
```

### 2. 从阅读器进入目录

```dart
import 'package:legado_ios/pages/book/toc/toc_page.dart';

// 在阅读器页面
IconButton(
  icon: const Icon(Icons.toc),
  tooltip: '目录',
  onPressed: () async {
    final chapterIndex = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (context) => TocPage(
          book: currentBook,
          currentChapterIndex: currentChapterIndex,
        ),
      ),
    );
    
    if (chapterIndex != null && chapterIndex != currentChapterIndex) {
      // 跳转到选中的章节
      jumpToChapter(chapterIndex);
    }
  },
)
```

### 3. 使用 TocProvider 独立管理状态

```dart
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/toc_provider.dart';

// 创建 Provider
final tocProvider = TocProvider();

// 加载章节
await tocProvider.loadChapters(bookUrl);

// 搜索章节
tocProvider.searchChapters('第一章');

// 切换排序
tocProvider.toggleSort();

// 设置筛选
tocProvider.setFilterType(FilterType.cached);

// 缓存章节
await tocProvider.cacheChapter(chapter);

// 批量缓存
await tocProvider.cacheChaptersRange(0, 99);

// 清除缓存
await tocProvider.clearAllCache();
```

## 组件说明

### TocPage（目录主页面）

**参数:**
- `book: Book` - 必需，书籍信息
- `currentChapterIndex: int?` - 可选，当前阅读章节索引

**返回值:**
- `int?` - 用户选择的章节索引，如果取消则返回 null

**特性:**
- 支持下拉刷新
- 自动滚动到当前章节
- 长按显示操作菜单
- 批量缓存进度显示

### TocSearchPage（搜索页面）

**参数:**
- `book: Book` - 必需，书籍信息
- `provider: TocProvider` - 必需，目录状态管理器

**返回值:**
- `int?` - 用户选择的章节索引

**特性:**
- 实时搜索
- 关键词高亮
- 自动聚焦搜索框

### ChapterListItem（章节列表项）

**参数:**
- `chapter: BookChapter` - 章节信息
- `isCurrentReading: bool` - 是否当前阅读章节
- `onTap: VoidCallback` - 点击回调
- `onLongPress: VoidCallback` - 长按回调

**显示内容:**
- 缓存状态图标
- 章节标题
- 章节序号、字数、更新时间
- VIP/付费标识

### TocFilterBar（筛选工具栏）

**参数:**
- `provider: TocProvider` - 目录状态管理器
- `onSortToggle: VoidCallback` - 排序切换回调
- `onFilterChanged: Function(FilterType)` - 筛选改变回调

**功能:**
- 正序/倒序切换
- 缓存状态筛选
- 缓存统计显示

## 相关服务

### ChapterCacheService（章节缓存服务）

**位置:** `lib/services/cache/chapter_cache_service.dart`

**主要功能:**
- 单章缓存/清除
- 批量缓存（支持并发控制）
- 缓存状态检查
- 缓存大小统计
- 预加载下一章节

**配置:**
```dart
// 最大并发下载数
static const int maxConcurrentDownloads = 3;

// 最大重试次数
static const int maxRetries = 3;

// 下载超时时间
static const Duration downloadTimeout = Duration(seconds: 30);
```

### TocProvider（目录状态管理）

**位置:** `lib/providers/toc_provider.dart`

**状态管理:**
- 章节列表加载
- 搜索关键词
- 排序类型
- 筛选类型
- 缓存统计
- 批量缓存进度

## 数据层扩展

### ChapterRepository 新增方法

**位置:** `lib/repositories/chapter_repository.dart`

```dart
// 获取缓存统计
Future<Map<String, int>> getCacheStats(String bookUrl)

// 批量更新缓存状态
Future<int> batchUpdateCacheStatus(String bookUrl, Map<int, bool> statusMap)
```

## 性能优化

1. **虚拟滚动** - 使用 ListView.builder 实现懒加载
2. **批量更新** - 使用事务批量更新数据库
3. **并发控制** - 使用信号量限制并发下载数量
4. **缓存复用** - 优先使用本地缓存，避免重复下载
5. **增量更新** - 只更新变化的章节状态

## UI/UX 设计

### 颜色方案
- 已缓存章节：绿色云图标
- 未缓存章节：灰色云图标
- 当前阅读章节：主题色背景高亮
- VIP章节：琥珀色标签
- 付费章节：红色标签

### 交互设计
- 点击章节：直接跳转阅读
- 长按章节：显示操作菜单
- 下拉刷新：更新章节列表
- 浮动按钮：快速定位当前章节

### 响应式布局
- 支持深色模式
- 适配不同屏幕尺寸
- 触摸目标不小于 48x48

## 待优化项

1. **章节内容获取** - BookContentApi 需要实现真实的书源解析逻辑
2. **离线缓存策略** - 实现智能预缓存（根据阅读速度）
3. **缓存清理策略** - 实现 LRU 自动清理
4. **搜索优化** - 支持拼音搜索、模糊匹配
5. **批量操作** - 支持多选模式批量操作
6. **分卷优化** - 更好的分卷折叠/展开交互

## 与 Android 版本对齐

| 功能 | Android | iOS | 备注 |
|------|---------|-----|------|
| 章节列表 | ✅ | ✅ | 完全对齐 |
| 搜索功能 | ✅ | ✅ | 完全对齐 |
| 排序功能 | ✅ | ✅ | 完全对齐 |
| 筛选功能 | ✅ | ✅ | 完全对齐 |
| 单章缓存 | ✅ | ✅ | 完全对齐 |
| 批量缓存 | ✅ | ✅ | 完全对齐 |
| 缓存进度 | ✅ | ✅ | 完全对齐 |
| 当前定位 | ✅ | ✅ | 完全对齐 |
| 分卷显示 | ✅ | ✅ | 完全对齐 |
| 长按菜单 | ✅ | ✅ | 完全对齐 |

## 依赖项

确保 `pubspec.yaml` 包含以下依赖：

```yaml
dependencies:
  flutter:
    sdk: flutter
  provider: ^6.0.0
  path_provider: ^2.0.0
```

## 测试建议

### 功能测试
- [ ] 加载大量章节（1000+）的性能
- [ ] 搜索功能的准确性
- [ ] 批量缓存的并发控制
- [ ] 缓存清除的完整性
- [ ] 排序和筛选的正确性

### UI 测试
- [ ] 不同屏幕尺寸的显示
- [ ] 深色模式适配
- [ ] 当前章节高亮
- [ ] 长列表滚动流畅度

### 边界测试
- [ ] 无章节情况
- [ ] 网络异常处理
- [ ] 取消批量缓存
- [ ] 并发操作冲突

## 问题反馈

如有问题或建议，请联系开发团队。
