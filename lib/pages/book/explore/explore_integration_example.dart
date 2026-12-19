// 这是一个示例文件，展示如何将发现功能集成到主应用中

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/explore_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/pages/book/explore/explore_page.dart';

/// 示例：在主页面中添加发现标签
///
/// 使用方法：
/// 1. 在主页面的 BottomNavigationBar 中添加"发现"项
/// 2. 在对应的 PageView 或 IndexedStack 中添加 ExplorePage
///
/// 示例代码：
/// ```dart
/// class MainPage extends StatefulWidget {
///   @override
///   State<MainPage> createState() => _MainPageState();
/// }
///
/// class _MainPageState extends State<MainPage> {
///   int _currentIndex = 0;
///
///   @override
///   Widget build(BuildContext context) {
///     return Scaffold(
///       body: IndexedStack(
///         index: _currentIndex,
///         children: [
///           BookshelfPage(),    // 书架
///           ExplorePage(),      // 发现 (新增)
///           SettingsPage(),     // 设置
///         ],
///       ),
///       bottomNavigationBar: BottomNavigationBar(
///         currentIndex: _currentIndex,
///         onTap: (index) => setState(() => _currentIndex = index),
///         items: [
///           BottomNavigationBarItem(
///             icon: Icon(Icons.library_books),
///             label: '书架',
///           ),
///           BottomNavigationBarItem(
///             icon: Icon(Icons.explore),   // 新增
///             label: '发现',
///           ),
///           BottomNavigationBarItem(
///             icon: Icon(Icons.settings),
///             label: '设置',
///           ),
///         ],
///       ),
///     );
///   }
/// }
/// ```

/// 示例：使用 Provider 包装应用
///
/// 在 main.dart 或根 Widget 中添加 ExploreProvider：
/// ```dart
/// MultiProvider(
///   providers: [
///     // ... 其他 providers
///     ChangeNotifierProvider(
///       create: (context) => ExploreProvider(
///         context.read<BookSourceRepository>(),
///         context.read<BookSourceExploreService>(),
///       ),
///     ),
///   ],
///   child: MaterialApp(
///     // ...
///   ),
/// )
/// ```

/// 示例：直接打开发现页面
///
/// 从任何页面导航到发现页面：
/// ```dart
/// IconButton(
///   icon: Icon(Icons.explore),
///   onPressed: () {
///     Navigator.push(
///       context,
///       MaterialPageRoute(
///         builder: (context) => MultiProvider(
///           providers: [
///             ChangeNotifierProvider(
///               create: (_) => ExploreProvider(
///                 BookSourceRepository(DatabaseService()),
///                 BookSourceExploreService(),
///               ),
///             ),
///           ],
///           child: ExplorePage(),
///         ),
///       ),
///     );
///   },
/// )
/// ```

/// 完整集成示例
class ExploreIntegrationExample extends StatelessWidget {
  const ExploreIntegrationExample({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // 注入 BookSourceRepository
        Provider<BookSourceRepository>(create: (_) => BookSourceRepository()),
        // 注入 BookSourceExploreService
        Provider<BookSourceExploreService>(
          create: (_) => BookSourceExploreService(),
        ),
        // 注入 ExploreProvider
        ChangeNotifierProvider<ExploreProvider>(
          create: (context) => ExploreProvider(
            context.read<BookSourceRepository>(),
            context.read<BookSourceExploreService>(),
          ),
        ),
      ],
      child: MaterialApp(
        title: 'Legado iOS - 发现功能',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.deepPurple,
            brightness: Brightness.dark,
          ),
        ),
        home: const ExplorePage(),
      ),
    );
  }
}

/// 测试用的简单启动页面
void main() {
  runApp(const ExploreIntegrationExample());
}
