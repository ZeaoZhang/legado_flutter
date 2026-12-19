# 书源切换功能 (Change Source)

## 功能概述

书源切换功能允许用户为当前正在阅读的书籍切换到不同的书源，以获得更好的阅读体验（如更多章节、更快更新等）。

## 目录结构

```
changesource/
├── change_source_page.dart           # 主界面
├── change_source_exports.dart        # 导出文件
├── README.md                         # 本文档
└── widgets/
    ├── source_comparison_card.dart   # 书源对比卡片
    └── chapter_alignment_dialog.dart # 章节对齐对话框
```

## 核心功能

### 1. 多书源并发搜索
- 支持同时搜索多个书源（默认最多5个并发）
- 实时显示搜索进度
- 支持按书源分组搜索

### 2. 智能相似度匹配
- 使用 Jaro-Winkler 算法计算书名和作者的相似度
- 书名权重 70%，作者权重 30%
- 自动过滤相似度低于 70% 的结果

### 3. 书源对比
对比维度包括：
- 章节总数
- 最新章节标题
- 相似度评分
- 书源权重
- 响应时间

### 4. 多种排序方式
- 按相似度（默认）
- 按最新章节
- 按章节数量
- 按书源权重

### 5. 灵活的筛选条件
- 隐藏相同书源
- 只显示有效源

### 6. 换源后的章节定位
- 优先找同名章节，再按标题中的章号定位；没有可比较的章号时使用原目录序号。
- 正序、倒序以及开头置顶最新章节的目录均按实际章节定位。都匹配不到时回到第一章。
- 确认前可手动改选。切换成功后从章首阅读，不要求新旧正文相同。

## 依赖关系

### 核心依赖
```dart
// 数据模型
import '../../../models/book.dart';
import '../../../models/book_source.dart';
import '../../../models/book_chapter.dart';
import '../../../models/search_book_result.dart';

// 状态管理
import '../../../providers/change_source_provider.dart';

// 数据层
import '../../../repositories/book_repository.dart';
import '../../../repositories/book_source_repository.dart';
import '../../../repositories/chapter_repository.dart';

// 服务层
import '../../../services/book_source_service.dart';

// 工具类
import '../../../utils/string_similarity.dart';
```

### 新增模型类
- `SearchBookResult`: 书源搜索结果（扩展 SearchBook，增加换源相关字段）

### 新增工具类
- `StringSimilarity`: 字符串相似度计算工具（Jaro-Winkler 算法）

### 新增服务类
- `BookSourceService`: 书源服务（搜索、获取详情、获取章节）

### 新增Provider
- `ChangeSourceProvider`: 书源切换状态管理

## 使用方法

### 1. 在路由中注册页面

```dart
// 在 routes 配置中添加
routes: {
  '/change-source': (context) {
    final book = ModalRoute.of(context)!.settings.arguments as Book;
    return ChangeSourcePage(book: book);
  },
}
```

### 2. 初始化 Provider

```dart
// 在 main.dart 或相应的 Provider 配置中
MultiProvider(
  providers: [
    // 其他 providers...
    ChangeNotifierProvider(
      create: (context) => ChangeSourceProvider(
        bookRepository: context.read<BookRepository>(),
        bookSourceRepository: context.read<BookSourceRepository>(),
        chapterRepository: context.read<ChapterRepository>(),
        bookSourceService: BookSourceService(
          context.read<BookSourceRepository>(),
        ),
      ),
    ),
  ],
  child: MyApp(),
)
```

### 3. 导航到换源页面

```dart
// 从书籍详情页或阅读器页面
Navigator.pushNamed(
  context,
  '/change-source',
  arguments: currentBook,
);

// 或者直接使用
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => ChangeSourcePage(book: currentBook),
  ),
);
```

### 4. 处理返回结果

```dart
final result = await Navigator.push<bool>(
  context,
  MaterialPageRoute(
    builder: (context) => ChangeSourcePage(book: currentBook),
  ),
);

if (result == true) {
  // 书源切换成功，刷新当前页面
  _refreshBookInfo();
}
```

## 与 Android 版本对齐

### 已实现的 Android 功能
- ✅ 多书源并发搜索
- ✅ 相似度匹配和排序
- ✅ 书源对比信息展示
- ✅ 章节数量对比
- ✅ 最新章节对比
- ✅ 书源权重排序
- ✅ 筛选条件（隐藏相同书源）
- ✅ 章节对齐功能
- ✅ 阅读进度保持
- ✅ 搜索进度显示

### 待完善的功能
- ⚠️ 书源规则解析（需要实现 WebBook 功能）
- ⚠️ 章节内容字数统计（需要实际网络请求）
- ⚠️ 响应时间统计（需要实际网络请求）
- ⚠️ 书源评分系统（需要本地配置存储）
- ⚠️ 书源分组管理（需要完善 BookSource 数据结构）

### 差异说明

1. **网络请求层**
   - Android: 使用 OkHttp + Rhino JS 引擎解析规则
   - iOS: 需要实现类似的规则解析引擎

2. **并发控制**
   - Android: 使用 Kotlin Coroutines 和自定义线程池
   - iOS: 使用 Dart Future 和 async/await

3. **UI 框架**
   - Android: 使用 RecyclerView + ViewBinding
   - iOS: 使用 Flutter ListView + Provider

## 性能优化

### 已实现的优化
1. **并发控制**: 最多同时搜索 5 个书源，避免过多并发请求
2. **章节缓存**: 缓存已获取的章节列表，避免重复请求
3. **相似度预筛选**: 自动过滤相似度低于 70% 的结果
4. **懒加载**: 章节列表按需加载，不在搜索时全部加载

### 可优化的点
1. 添加搜索结果本地缓存（避免重复搜索）
2. 实现取消机制（用户返回时取消未完成的搜索）
3. 优化相似度算法性能（大量结果时）
4. 添加书源响应时间统计（帮助用户选择更快的书源）

## 错误处理

### 已处理的错误场景
1. 书源搜索失败（网络错误、超时等）
2. 章节列表获取失败
3. 章节对齐失败（无法找到匹配章节）
4. 数据库更新失败

### 错误提示方式
- 顶部横幅：持久性错误提示
- SnackBar：临时操作结果提示
- 对话框：重要操作确认

## 测试建议

### 单元测试
```dart
// test/utils/string_similarity_test.dart
testWidgets('String similarity calculation', (tester) async {
  expect(StringSimilarity.calculate('test', 'test'), 1.0);
  expect(StringSimilarity.calculate('', ''), 1.0);
  expect(StringSimilarity.calculate('abc', 'xyz'), lessThan(0.3));
});
```

### 集成测试
1. 搜索常见书籍（如"斗破苍穹"）
2. 切换到不同书源
3. 验证章节对齐是否正确
4. 验证阅读进度是否保持

## 已知问题

1. **书源规则解析未实现**:
   - 当前 `BookSourceService` 中的搜索、获取详情等方法为占位实现
   - 需要实现完整的规则解析引擎才能真正使用

2. **性能问题**:
   - 大量书源搜索时可能导致 UI 卡顿
   - 建议限制搜索的书源数量或增加分页加载

3. **网络错误处理**:
   - 需要更详细的错误分类和处理策略
   - 建议添加重试机制

## 后续优化计划

1. **实现书源规则解析引擎**
   - 参考 Android 版本的 WebBook 和 AnalyzeRule
   - 支持 Jsoup 和 JsonPath 规则

2. **添加书源测试功能**
   - 快速测试书源是否可用
   - 显示响应时间

3. **优化搜索性能**
   - 实现搜索结果缓存
   - 添加取消搜索功能
   - 优化相似度算法

4. **增强用户体验**
   - 添加搜索历史
   - 支持书源收藏
   - 添加更多排序和筛选选项

## 贡献指南

如需扩展或修改此功能，请遵循以下原则：

1. **保持与 Android 版本的一致性**
2. **遵循 Flutter 代码规范**
3. **添加必要的注释和文档**
4. **进行充分的错误处理**
5. **考虑性能影响**

## 参考资料

- Android 源码: `legado/app/src/main/java/io/legado/app/ui/book/changesource/`
- Jaro-Winkler 算法: https://en.wikipedia.org/wiki/Jaro%E2%80%93Winkler_distance
- Flutter Provider: https://pub.dev/packages/provider