# 书籍详情页集成指南

## 快速开始

### 1. 导航到详情页

从任何地方导航到书籍详情页：

```dart
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/models/book.dart';

// 从书架导航
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => BookInfoPage(book: book),
  ),
);
```

### 2. 在主应用中注册依赖

确保在应用启动时注册所需的 Provider：

```dart
// lib/main.dart
import 'package:provider/provider.dart';
import 'repositories/book_repository.dart';
import 'repositories/book_source_repository.dart';
import 'services/book_source_service.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        // 仓储层
        Provider<BookRepository>(
          create: (_) => BookRepository(),
        ),
        Provider<BookSourceRepository>(
          create: (_) => BookSourceRepository(),
        ),

        // 服务层
        Provider<BookSourceService>(
          create: (context) => BookSourceService(
            context.read<BookSourceRepository>(),
          ),
        ),
      ],
      child: MyApp(),
    ),
  );
}
```

## 常见集成场景

### 场景 1：从书架进入

```dart
// lib/pages/bookshelf/widgets/book_item.dart
import 'package:legado_ios/pages/book/info/book_info_page.dart';

class BookItem extends StatelessWidget {
  final Book book;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(book.name),
      subtitle: Text(book.author),
      onTap: () async {
        // 导航到详情页
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BookInfoPage(book: book),
          ),
        );

        // 如果删除了书籍，result 为 true
        if (result == true) {
          // 刷新书架列表
          context.read<BookshelfProvider>().refresh();
        }
      },
    );
  }
}
```

### 场景 2：从搜索结果进入

```dart
// lib/pages/book/search/search_result_item.dart
import 'package:legado_ios/pages/book/info/book_info_page.dart';

class SearchResultItem extends StatelessWidget {
  final SearchBook searchBook;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(searchBook.name),
      subtitle: Text(searchBook.author),
      onTap: () {
        // 将 SearchBook 转换为 Book
        final book = Book(
          bookUrl: searchBook.bookUrl,
          tocUrl: searchBook.tocUrl ?? '',
          origin: searchBook.origin,
          originName: searchBook.originName,
          name: searchBook.name,
          author: searchBook.author,
          kind: searchBook.kind,
          coverUrl: searchBook.coverUrl,
          intro: searchBook.intro,
        );

        // 导航到详情页
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => BookInfoPage(book: book),
          ),
        );
      },
    );
  }
}
```

### 场景 3：从阅读器进入

```dart
// lib/pages/reader/reader_page.dart
import 'package:legado_ios/pages/book/info/book_info_page.dart';

class ReaderPage extends StatelessWidget {
  final Book book;

  void _showBookInfo(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BookInfoPage(book: book),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: Icon(Icons.info_outline),
            onPressed: () => _showBookInfo(context),
          ),
        ],
      ),
      // ... 阅读器内容
    );
  }
}
```

## 功能扩展

### 连接更换书源功能

当更换书源功能实现后，修改 `book_info_page.dart`：

```dart
void _handleChangeSource(BuildContext context, Book book) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => ChangeSourcePage(book: book),
    ),
  ).then((newSource) {
    if (newSource != null) {
      // 更新书籍书源
      _provider.updateBookSource(newSource);
    }
  });
}
```

### 连接更换封面功能

当更换封面功能实现后，修改 `book_info_page.dart`：

```dart
void _handleChangeCover(BuildContext context, Book book) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => ChangeCoverPage(book: book),
    ),
  ).then((newCoverUrl) {
    if (newCoverUrl != null) {
      // 更新自定义封面
      final updatedBook = book.copyWith(customCoverUrl: newCoverUrl);
      _provider.updateBook(updatedBook);
    }
  });
}
```

### 连接阅读器功能

当阅读器实现后，修改 `book_info_page.dart`：

```dart
void _handleRead(BuildContext context, Book book) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => ReaderPage(book: book),
    ),
  );
}
```

## 自定义样式

### 修改主题色

详情页使用 Material Design 3 主题，可以通过 ThemeData 自定义：

```dart
// lib/main.dart
MaterialApp(
  theme: ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
    useMaterial3: true,
  ),
  darkTheme: ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.dark,
    ),
    useMaterial3: true,
  ),
  // ...
);
```

### 自定义简介最大行数

```dart
// 修改 BookIntroCard 的 maxLines 参数
BookIntroCard(
  intro: provider.displayIntro,
  maxLines: 5, // 默认 3 行
)
```

## 错误处理

### 处理网络错误

详情页自动处理网络错误并显示错误信息：

```dart
// 在 Provider 中捕获错误
try {
  // 网络请求
} catch (e) {
  _errorMessage = '加载失败: $e';
  notifyListeners();
}
```

用户会看到错误提示和重试按钮。

### 处理书籍不存在

如果书籍在数据库中不存在，页面会显示"书籍不存在"提示。

## 性能优化

### 1. 图片缓存

封面图片自动缓存，无需额外配置：

```dart
// 已使用 CachedNetworkImage
CachedNetworkImage(
  imageUrl: coverUrl,
  fit: BoxFit.cover,
  placeholder: (context, url) => CircularProgressIndicator(),
  errorWidget: (context, url, error) => Icon(Icons.error),
)
```

### 2. 懒加载

简介文本支持展开/收起，避免渲染大量文本：

```dart
BookIntroCard(
  intro: provider.displayIntro,
  maxLines: 3, // 初始只显示 3 行
)
```

### 3. 状态优化

使用 Provider 的 Consumer 只在必要时重建 UI：

```dart
Consumer<BookInfoProvider>(
  builder: (context, provider, child) {
    // 只有 provider 变化时才重建
    return Scaffold(...);
  },
)
```

## 测试

### 单元测试示例

```dart
// test/providers/book_info_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

void main() {
  group('BookInfoProvider', () {
    late BookInfoProvider provider;
    late MockBookRepository mockRepository;

    setUp(() {
      mockRepository = MockBookRepository();
      provider = BookInfoProvider(
        bookRepository: mockRepository,
        bookSourceRepository: MockBookSourceRepository(),
        bookSourceService: MockBookSourceService(),
      );
    });

    test('loadBookInfo should load book successfully', () async {
      // Arrange
      final book = Book(bookUrl: 'test_url', name: 'Test Book');
      when(mockRepository.getBookByUrl('test_url'))
          .thenAnswer((_) async => book);

      // Act
      await provider.loadBookInfo('test_url');

      // Assert
      expect(provider.book, book);
      expect(provider.isLoading, false);
      expect(provider.errorMessage, null);
    });
  });
}
```

### Widget 测试示例

```dart
// test/pages/book/info/book_info_page_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

void main() {
  testWidgets('BookInfoPage displays book information', (tester) async {
    // Arrange
    final book = Book(
      bookUrl: 'test_url',
      name: 'Test Book',
      author: 'Test Author',
    );

    // Act
    await tester.pumpWidget(
      MaterialApp(
        home: BookInfoPage(book: book),
      ),
    );
    await tester.pumpAndSettle();

    // Assert
    expect(find.text('Test Book'), findsOneWidget);
    expect(find.text('Test Author'), findsOneWidget);
  });
}
```

## 常见问题

### Q: 为什么封面不显示？

A: 检查以下几点：
1. 确保 `coverUrl` 不为空
2. 检查网络连接
3. 确认图片 URL 有效
4. 查看控制台错误日志

### Q: 如何禁用某些功能按钮？

A: 在 `BookActionButtons` 中设置回调为 null：

```dart
BookActionButtons(
  onRead: () => _handleRead(context, book),
  onToggleBookshelf: null, // 禁用书架按钮
  onChangeSource: () => _handleChangeSource(context, book),
  onChangeCover: null, // 禁用换封面按钮
)
```

### Q: 如何自定义元数据显示？

A: 修改 `BookInfoMetadata` 组件的 `_buildMetadataGrid` 方法，添加或删除元数据项。

### Q: 刷新功能失效？

A: 确保：
1. BookSourceService 正确实现了 getBookInfo 方法
2. 书籍的 origin 不是 'local'
3. 书源存在且可用

## 后续计划

待实现功能：
- [ ] 章节列表预览
- [ ] 阅读进度可视化
- [ ] 书籍评分和笔记
- [ ] 批量操作（批量换源、更新）
- [ ] 保存封面到相册
- [ ] 书籍标签管理

## 参考资料

- [Flutter Provider 文档](https://pub.dev/packages/provider)
- [Material Design 3](https://m3.material.io/)
- [Android 版本实现](../../../legado/app/src/main/java/io/legado/app/ui/book/info/)
