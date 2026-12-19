# 书源切换功能集成指南

## 快速开始

### 1. 添加必要的依赖

在 `pubspec.yaml` 中确保已添加以下依赖：

```yaml
dependencies:
  flutter:
    sdk: flutter
  provider: ^6.0.0
  # 其他已有依赖...
```

### 2. 注册 Provider

在应用的主入口文件（通常是 `main.dart`）中注册 `ChangeSourceProvider`：

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// 导入必要的依赖
import 'providers/change_source_provider.dart';
import 'repositories/book_repository.dart';
import 'repositories/book_source_repository.dart';
import 'repositories/chapter_repository.dart';
import 'services/book_source_service.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        // 数据层 Providers
        Provider<BookRepository>(
          create: (_) => BookRepository(),
        ),
        Provider<BookSourceRepository>(
          create: (_) => BookSourceRepository(),
        ),
        Provider<ChapterRepository>(
          create: (_) => ChapterRepository(),
        ),

        // 服务层 Providers
        ProxyProvider<BookSourceRepository, BookSourceService>(
          update: (_, bookSourceRepo, __) => BookSourceService(bookSourceRepo),
        ),

        // 书源切换 Provider
        ChangeNotifierProxyProvider4<
          BookRepository,
          BookSourceRepository,
          ChapterRepository,
          BookSourceService,
          ChangeSourceProvider
        >(
          create: (context) => ChangeSourceProvider(
            bookRepository: context.read<BookRepository>(),
            bookSourceRepository: context.read<BookSourceRepository>(),
            chapterRepository: context.read<ChapterRepository>(),
            bookSourceService: context.read<BookSourceService>(),
          ),
          update: (_, bookRepo, sourceRepo, chapterRepo, sourceService, provider) {
            return provider ?? ChangeSourceProvider(
              bookRepository: bookRepo,
              bookSourceRepository: sourceRepo,
              chapterRepository: chapterRepo,
              bookSourceService: sourceService,
            );
          },
        ),

        // 其他 Providers...
      ],
      child: MyApp(),
    ),
  );
}
```

### 3. 在书籍详情页添加"更换书源"按钮

```dart
// lib/pages/book/info/book_info_page.dart

import 'package:flutter/material.dart';
import '../../models/book.dart';
import '../changesource/change_source_exports.dart';

class BookInfoPage extends StatelessWidget {
  final Book book;

  const BookInfoPage({Key? key, required this.book}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(book.name),
        actions: [
          // 更换书源按钮
          IconButton(
            icon: const Icon(Icons.swap_horiz),
            tooltip: '更换书源',
            onPressed: () => _changeSource(context),
          ),
        ],
      ),
      body: _buildBookInfo(context),
    );
  }

  Widget _buildBookInfo(BuildContext context) {
    // 书籍详情UI...
    return Column(
      children: [
        // 书籍信息...

        // 操作按钮
        ElevatedButton.icon(
          onPressed: () => _changeSource(context),
          icon: const Icon(Icons.swap_horiz),
          label: const Text('更换书源'),
        ),
      ],
    );
  }

  Future<void> _changeSource(BuildContext context) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => ChangeSourcePage(book: book),
      ),
    );

    if (result == true && context.mounted) {
      // 书源切换成功，刷新书籍信息
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('书源已更换，请重新加载书籍信息'),
          backgroundColor: Colors.green,
        ),
      );
      // 触发刷新逻辑
      // _refreshBookInfo();
    }
  }
}
```

### 4. 在阅读器页面添加"更换书源"选项

```dart
// lib/pages/reading/reading_page.dart

import 'package:flutter/material.dart';
import '../../models/book.dart';
import '../changesource/change_source_exports.dart';

class ReadingPage extends StatefulWidget {
  final Book book;

  const ReadingPage({Key? key, required this.book}) : super(key: key);

  @override
  State<ReadingPage> createState() => _ReadingPageState();
}

class _ReadingPageState extends State<ReadingPage> {
  late Book _currentBook;

  @override
  void initState() {
    super.initState();
    _currentBook = widget.book;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_currentBook.name),
        actions: [
          // 设置菜单
          PopupMenuButton<String>(
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'change_source',
                child: Row(
                  children: [
                    Icon(Icons.swap_horiz),
                    SizedBox(width: 8),
                    Text('更换书源'),
                  ],
                ),
              ),
              // 其他菜单项...
            ],
          ),
        ],
      ),
      body: _buildContent(),
    );
  }

  Widget _buildContent() {
    // 阅读器内容...
    return Container();
  }

  Future<void> _handleMenuAction(String action) async {
    switch (action) {
      case 'change_source':
        await _changeSource();
        break;
      // 其他操作...
    }
  }

  Future<void> _changeSource() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => ChangeSourcePage(book: _currentBook),
      ),
    );

    if (result == true && mounted) {
      // 书源切换成功，重新加载当前章节
      setState(() {
        // 更新当前书籍信息
        _loadBookInfo();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('书源已更换，正在重新加载...'),
          backgroundColor: Colors.green,
        ),
      );

      // 重新加载章节内容
      await _reloadCurrentChapter();
    }
  }

  Future<void> _loadBookInfo() async {
    // 从数据库重新加载书籍信息
    // final book = await context.read<BookRepository>().getBookByUrl(_currentBook.bookUrl);
    // if (book != null) {
    //   setState(() {
    //     _currentBook = book;
    //   });
    // }
  }

  Future<void> _reloadCurrentChapter() async {
    // 重新加载当前章节内容
    // ...
  }
}
```

### 5. 在书架长按菜单中添加

```dart
// lib/pages/bookshelf/bookshelf_page.dart

class BookshelfPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      itemBuilder: (context, index) {
        final book = books[index];
        return GestureDetector(
          onLongPress: () => _showBookMenu(context, book),
          child: BookCard(book: book),
        );
      },
    );
  }

  void _showBookMenu(BuildContext context, Book book) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: const Text('更换书源'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ChangeSourcePage(book: book),
                ),
              );
            },
          ),
          // 其他菜单项...
        ],
      ),
    );
  }
}
```

## 高级用法

### 自定义搜索选项

```dart
// 按分组搜索
await changeSourceProvider.searchBook(group: '优质书源');

// 设置排序方式
changeSourceProvider.setSortType(SourceSortType.chapterCount);

// 设置筛选条件
changeSourceProvider.setHideSameSource(false);
changeSourceProvider.setOnlyShowValid(true);
```

### 手动触发章节对齐

```dart
// 在切换书源后手动显示章节对齐对话框
final oldChapter = await chapterRepository.getChapterByIndex(
  book.bookUrl,
  book.durChapterIndex,
);

final newChapters = await changeSourceProvider.getChapterList(result);

if (oldChapter != null && newChapters != null && newChapters.isNotEmpty) {
  final newChapterIndex = await changeSourceProvider._findMatchingChapter(
    oldChapter.title,
    newChapters,
  );

  final confirmed = await ChapterAlignmentDialog.show(
    context,
    oldChapterTitle: oldChapter.title,
    newChapterTitle: newChapters[newChapterIndex].title,
    oldChapterIndex: book.durChapterIndex,
    newChapterIndex: newChapterIndex,
    confidence: 0.85,
  );

  if (confirmed == true) {
    // 执行切换
  }
}
```

### 监听搜索进度

```dart
// 使用 Consumer 监听搜索进度
Consumer<ChangeSourceProvider>(
  builder: (context, provider, child) {
    if (provider.isSearching) {
      return LinearProgressIndicator(
        value: provider.totalSources > 0
            ? provider.searchProgress / provider.totalSources
            : 0,
      );
    }
    return const SizedBox.shrink();
  },
)
```

## 故障排除

### 问题 1: Provider 未注册

**错误信息**: `Provider not found`

**解决方案**: 确保在 `main.dart` 中正确注册了所有必要的 Provider。

### 问题 2: 搜索结果为空

**可能原因**:
1. 书源规则解析未实现（当前版本）
2. 网络连接问题
3. 书源已失效

**解决方案**:
1. 等待书源规则解析功能实现
2. 检查网络连接
3. 更新书源

### 问题 3: 章节对齐不准确

**可能原因**:
1. 章节标题差异较大
2. 相似度阈值设置过低

**解决方案**:
1. 调整相似度阈值
2. 使用更精确的匹配算法
3. 提供手动选择章节的选项

## 测试清单

在部署到生产环境前，请确保完成以下测试：

- [ ] 书源搜索功能正常
- [ ] 搜索进度正确显示
- [ ] 书源对比信息准确
- [ ] 排序功能正常
- [ ] 筛选功能正常
- [ ] 书源切换成功
- [ ] 章节对齐准确
- [ ] 阅读进度保持正确
- [ ] 错误处理正常
- [ ] UI 响应流畅

## 性能监控

### 关键性能指标

1. **搜索响应时间**: 应在 60 秒内完成
2. **UI 响应性**: 搜索过程中 UI 不应卡顿
3. **内存使用**: 不应显著增加内存占用
4. **网络请求数**: 合理控制并发数

### 监控代码示例

```dart
// 添加性能监控
final stopwatch = Stopwatch()..start();

await changeSourceProvider.searchBook();

stopwatch.stop();
debugPrint('Search completed in ${stopwatch.elapsedMilliseconds}ms');
```

## 常见问题

**Q: 为什么搜索不到结果？**
A: 当前版本的 `BookSourceService` 为占位实现，需要实现完整的书源规则解析引擎才能正常工作。

**Q: 如何添加新的排序方式？**
A: 在 `SourceSortType` 枚举中添加新类型，然后在 `ChangeSourceProvider._sortResults()` 中实现排序逻辑。

**Q: 可以自定义相似度算法吗？**
A: 可以，修改 `StringSimilarity` 类中的算法实现即可。

**Q: 如何禁用某个书源的搜索？**
A: 在数据库中设置书源的 `enabled` 字段为 false。

## 更新日志

### v1.0.0 (2025-09-30)
- ✅ 实现基本的书源切换功能
- ✅ 实现智能相似度匹配
- ✅ 实现章节对齐功能
- ✅ 实现多种排序和筛选方式
- ⚠️ 书源规则解析功能待实现

## 反馈与支持

如有问题或建议，请提交 Issue 或联系开发团队。