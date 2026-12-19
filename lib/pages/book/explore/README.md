# Legado iOS - 发现功能实现文档

## 概述

本模块实现了 Legado iOS 版本的书源发现功能，对齐 Android 版本的 `ui/book/explore` 模块。

## 功能特性

### 核心功能
- ✅ 书源发现列表展示
- ✅ 发现规则解析（支持 `标题::URL::样式` 格式）
- ✅ 分类标签切换
- ✅ 网格/列表布局切换
- ✅ 下拉刷新
- ✅ 上拉加载更多
- ✅ 书源分组筛选
- ✅ 书源搜索
- ✅ 分页支持（`<page>`, `{{page}}`, `{{page-1}}`）

### UI 特性
- Material Design 3 风格
- 深色模式支持
- 流畅的标签切换动画
- 封面图片缓存（CachedNetworkImage）
- 响应式布局

## 文件结构

```
lib/
├── models/
│   ├── explore_rule.dart              # 发现规则模型
│   ├── explore_rule.g.dart            # 自动生成
│   └── explore_result.dart            # 发现结果模型
│
├── services/
│   └── book_source_explore_service.dart  # 发现服务层
│
├── repositories/
│   └── book_source_repository.dart    # 扩展支持 explore
│
├── providers/
│   └── explore_provider.dart          # 状态管理
│
└── pages/book/explore/
    ├── explore_page.dart              # 发现主页面
    ├── explore_source_page.dart       # 书源发现页面
    ├── explore_result_page.dart       # 发现结果页面
    ├── explore_integration_example.dart  # 集成示例
    ├── README.md                      # 本文档
    └── widgets/
        ├── explore_book_item.dart     # 书籍项组件
        ├── explore_source_item.dart   # 书源项组件
        └── explore_category_tabs.dart # 分类标签栏
```

## 数据模型

### ExploreRule
发现规则模型，从 `BookSource.exploreUrl` 解析而来。

```dart
class ExploreRule {
  final String title;        // 规则标题（如"热门推荐"）
  final String url;          // 发现URL
  final int style;           // 展示样式（0: 列表，1: 网格）
}
```

**解析示例：**
```
热门推荐::https://example.com/hot
完本精品::https://example.com/finish::1
玄幻::https://example.com/xuanhuan?page=<page>
```

### ExploreResult
发现结果模型，包含书籍列表和分页信息。

```dart
class ExploreResult {
  final List<SearchBook> books;   // 书籍列表
  final String? nextPageUrl;      // 下一页URL
  final bool hasMore;             // 是否有更多
  final int currentPage;          // 当前页码
  final String? error;            // 错误信息
}
```

## 服务层

### BookSourceExploreService
核心发现服务，负责规则解析和发现请求执行。

**主要方法：**
```dart
// 获取书源的发现规则列表
List<ExploreRule> getExploreRules(BookSource source)

// 执行发现（支持分页）
Future<ExploreResult> explore(BookSource source, ExploreRule rule, {int page = 1})

// 刷新发现结果
Future<ExploreResult> refresh(BookSource source, ExploreRule rule)

// 判断书源是否支持发现
bool isExploreEnabled(BookSource source)
```

## Repository 扩展

在 `BookSourceRepository` 中添加了以下方法：

```dart
// 获取所有启用的、有发现功能的书源
Future<List<BookSource>> getExploreEnabledSources()

// 根据分组获取发现书源
Future<List<BookSource>> getExploreEnabledSourcesByGroup(String group)

// 获取发现分组列表
Future<List<String>> getExploreGroups()

// 搜索发现书源
Future<List<BookSource>> searchExploreEnabledSources(String keyword)
```

## 状态管理

### ExploreProvider
管理发现功能的所有状态。

**主要状态：**
```dart
List<BookSource> exploreSources       // 书源列表
BookSource? currentSource             // 当前书源
List<ExploreRule> currentRules        // 当前规则列表
ExploreRule? currentRule              // 当前规则
ExploreResult? currentResult          // 当前结果
List<SearchBook> books                // 书籍列表
bool isLoading                        // 加载状态
bool hasMore                          // 是否有更多
```

**主要方法：**
```dart
// 加载书源列表
Future<void> loadExploreSources({String? group})

// 搜索书源
Future<void> searchExploreSources(String keyword)

// 选择书源
Future<void> selectSource(BookSource source)

// 选择规则
Future<void> selectRule(ExploreRule rule)

// 加载更多
Future<void> loadMore()

// 刷新
Future<void> refresh()
```

## UI 组件

### ExplorePage
发现主页面，显示所有有发现功能的书源列表。

**功能：**
- 书源列表展示
- 搜索书源
- 分组筛选
- 下拉刷新
- 进入书源发现页面

### ExploreSourcePage
书源发现页面，显示单个书源的所有发现规则（标签形式）。

**功能：**
- 动态标签栏（根据发现规则生成）
- 标签切换
- 书源信息展示
- 分享书源

### ExploreResultPage
发现结果页面，显示特定规则下的书籍发现结果。

**功能：**
- 网格/列表布局切换
- 下拉刷新
- 上拉加载更多
- 回到顶部
- 进入书籍详情
- 加入书架

### ExploreBookItem
书籍项组件，支持网格和列表两种展示模式。

**网格模式：**
- 2:3 比例封面
- 书名（最多2行）
- 作者
- 最新章节

**列表模式：**
- 80x120 封面
- 书名、作者、分类
- 最新章节
- 简介（最多2行）

## 集成方法

### 1. 在主页面中集成

```dart
// 在 BottomNavigationBar 中添加"发现"项
BottomNavigationBar(
  items: [
    BottomNavigationBarItem(icon: Icon(Icons.library_books), label: '书架'),
    BottomNavigationBarItem(icon: Icon(Icons.explore), label: '发现'),  // 新增
    BottomNavigationBarItem(icon: Icon(Icons.settings), label: '设置'),
  ],
)

// 在对应的页面中添加 ExplorePage
IndexedStack(
  index: _currentIndex,
  children: [
    BookshelfPage(),
    ExplorePage(),  // 新增
    SettingsPage(),
  ],
)
```

### 2. Provider 配置

```dart
MultiProvider(
  providers: [
    Provider<BookSourceRepository>(
      create: (_) => BookSourceRepository(),
    ),
    Provider<BookSourceExploreService>(
      create: (_) => BookSourceExploreService(),
    ),
    ChangeNotifierProvider<ExploreProvider>(
      create: (context) => ExploreProvider(
        context.read<BookSourceRepository>(),
        context.read<BookSourceExploreService>(),
      ),
    ),
  ],
  child: MaterialApp(...),
)
```

### 3. 独立页面导航

```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => ExplorePage(),
  ),
);
```

## 分页支持

支持以下分页占位符：

- `<page>` - 页码（1, 2, 3...）
- `{{page}}` - 页码（1, 2, 3...）
- `{{page-1}}` - 页码-1（0, 1, 2...）

**示例：**
```
https://example.com/list?page=<page>
https://example.com/list?page={{page}}
https://example.com/list?start={{page-1}}
```

## 书源规则格式

### exploreUrl 格式
```
标题1::URL1
标题2::URL2::样式
标题3::URL3
```

**样式说明：**
- `0` 或省略：列表模式
- `1`：网格模式

**示例：**
```
热门推荐::https://example.com/hot
完本精品::https://example.com/finish::1
玄幻小说::https://example.com/xuanhuan?page=<page>
都市言情::https://example.com/dushi?start={{page-1}}
```

## 依赖项

本模块依赖以下组件：

### 必需依赖
- `provider` - 状态管理
- `cached_network_image` - 图片缓存
- `json_annotation` - JSON 序列化

### 内部依赖
- `BookSource` 模型
- `SearchBook` 模型
- `BookSourceRepository`
- 书源解析引擎（待实现）

## 待实现功能

以下功能标记为 TODO，需要后续实现：

1. **书源规则解析**
   - 使用 RuleAnalyzer 解析 HTML
   - 应用 exploreRule 规则提取书籍信息
   - 依赖：书源解析引擎

2. **网络请求**
   - 使用 NetworkService 发送 HTTP 请求
   - 应用书源的 header 配置
   - 处理 Cookie 和认证

3. **书籍详情页导航**
   - 从发现结果跳转到书籍详情页
   - 传递 SearchBook 数据

4. **加入书架功能**
   - 将发现的书籍添加到书架
   - 检查是否已在书架

5. **分享功能**
   - 分享书源
   - 分享书籍

6. **书源管理集成**
   - 从发现页跳转到书源管理
   - 从发现页编辑书源

## 性能优化

已实现的优化：

- ✅ 封面图片懒加载和缓存
- ✅ 列表虚拟滚动（ListView.builder / GridView.builder）
- ✅ TabView 页面保持（AutomaticKeepAliveClientMixin）
- ✅ 去重逻辑（防止重复书籍）
- ✅ 分页加载（避免一次加载过多）

建议的优化：

- 规则解析结果缓存
- 取消未完成的请求（页面切换时）
- 预加载下一页
- 图片占位符优化

## Android 版本对齐

已对齐的功能：

| 功能 | Android | iOS |
|------|---------|-----|
| 发现书源列表 | ✅ | ✅ |
| 分类标签 | ✅ | ✅ |
| 发现结果展示 | ✅ | ✅ |
| 分页加载 | ✅ | ✅ |
| 规则解析 | ✅ | ⚠️ (待实现) |
| 网格/列表切换 | ✅ | ✅ |
| 下拉刷新 | ✅ | ✅ |
| 上拉加载更多 | ✅ | ✅ |

## 测试建议

### 功能测试
1. 加载书源列表
2. 解析发现规则
3. 切换标签
4. 网格/列表切换
5. 分页加载
6. 搜索和筛选

### UI 测试
1. 深色模式
2. 不同屏幕尺寸
3. 长列表滚动性能
4. 图片加载和缓存

### 边界测试
1. 无书源
2. 无发现规则
3. 网络错误
4. 空结果
5. 大量数据

## 已知问题

1. **规则解析未实现**：需要实现书源规则解析引擎
2. **网络请求占位**：需要集成真实的网络服务
3. **书籍详情导航**：需要实现书籍详情页
4. **书架集成**：需要实现加入书架功能

## 更新日志

### 2025-10-03
- ✅ 创建数据模型（ExploreRule, ExploreResult）
- ✅ 实现 BookSourceExploreService 服务层
- ✅ 扩展 BookSourceRepository 支持 explore
- ✅ 创建 ExploreProvider 状态管理
- ✅ 实现 UI 组件（ExplorePage, ExploreSourcePage, ExploreResultPage）
- ✅ 实现 Widgets（ExploreBookItem, ExploreSourceItem）
- ✅ 添加集成示例和文档

## 联系方式

如有问题或建议，请联系开发团队。
