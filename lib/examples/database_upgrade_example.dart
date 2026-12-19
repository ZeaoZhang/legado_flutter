import 'package:flutter/material.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 数据库升级示例演示
/// 演示如何使用新的数据库功能
class DatabaseUpgradeExample {
  final DatabaseService _databaseService = DatabaseService();

  /// 演示书籍分组管理
  Future<void> demonstrateBookGroupManagement() async {
    logInfo('=== 书籍分组管理演示 ===');

    // 获取所有书籍分组
    final groups = await _databaseService.getAllBookGroups();
    logInfo('现有分组数量: ${groups.length}');

    // 创建新分组
    await _databaseService.insertBookGroup({
      'group_id': 100,
      'group_name': '科幻小说',
      'order_num': 1,
      'enable_refresh': 1,
      'show': 1,
    });

    // 查询特定分组的书籍
    final booksInGroup = await _databaseService.getBooksByGroup(100);
    logInfo('科幻小说分组中的书籍数量: ${booksInGroup.length}');
  }

  /// 演示替换规则管理
  Future<void> demonstrateReplaceRuleManagement() async {
    logInfo('=== 替换规则管理演示 ===');

    // 创建替换规则
    await _databaseService.insertReplaceRule({
      'name': '繁体转简体',
      'rule_group': '文本处理',
      'pattern': '繁體',
      'replacement': '繁体',
      'is_enabled': 1,
      'is_regex': 0,
      'sort_order': 1,
    });

    // 获取启用的替换规则
    final enabledRules = await _databaseService.getEnabledReplaceRules();
    logInfo('启用的替换规则数量: ${enabledRules.length}');
  }

  /// 演示书签功能
  Future<void> demonstrateBookmarkManagement() async {
    logInfo('=== 书签管理演示 ===');

    // 添加书签
    final now = DateTime.now().millisecondsSinceEpoch;
    await _databaseService.insertBookmark({
      'time': now,
      'book_name': '示例书籍',
      'book_author': '示例作者',
      'chapter_index': 5,
      'chapter_pos': 1024,
      'chapter_name': '第五章 重要节点',
      'book_text': '这是一个重要的段落...',
      'content': '用户备注：这里有重要信息',
    });

    // 查询书签
    final bookmarks = await _databaseService.getBookmarks(
      bookName: '示例书籍',
      bookAuthor: '示例作者',
    );
    logInfo('书签数量: ${bookmarks.length}');
  }

  /// 演示缓存管理
  Future<void> demonstrateCacheManagement() async {
    logInfo('=== 缓存管理演示 ===');

    // 添加缓存（1小时后过期）
    final expireTime = DateTime.now().millisecondsSinceEpoch + (60 * 60 * 1000);
    await _databaseService.putCache(
      'chapter_content_123',
      '这是章节内容...',
      deadline: expireTime,
    );

    // 获取缓存
    final cachedContent = await _databaseService.getCache(
      'chapter_content_123',
    );
    logInfo('缓存内容: ${cachedContent?.substring(0, 10)}...');

    // 添加永久缓存
    await _databaseService.putCache('app_config', '{"theme": "dark"}');
  }

  /// 演示复杂查询功能
  Future<void> demonstrateComplexQueries() async {
    logInfo('=== 复杂查询演示 ===');

    // 获取带分组信息的书籍列表
    final booksWithGroups = await _databaseService.getBooksWithGroups();
    logInfo('带分组信息的书籍数量: ${booksWithGroups.length}');

    // 获取最近阅读的书籍
    final recentBooks = await _databaseService.getRecentBooks(limit: 5);
    logInfo('最近阅读的书籍数量: ${recentBooks.length}');

    // 获取书籍统计信息
    final statistics = await _databaseService.getBookStatistics();
    logInfo('书籍统计: $statistics');
  }

  /// 演示RSS源管理
  Future<void> demonstrateRssSourceManagement() async {
    logInfo('=== RSS源管理演示 ===');

    // 添加RSS源
    await _databaseService.insertRssSource({
      'source_url': 'https://example.com/rss',
      'source_name': '示例RSS源',
      'source_group': '新闻',
      'enabled': 1,
      'rule_articles': '.article',
      'rule_title': '.title',
      'rule_link': '.link',
    });

    // 获取启用的RSS源
    final enabledSources = await _databaseService.getEnabledRssSources();
    logInfo('启用的RSS源数量: ${enabledSources.length}');
  }

  /// 演示HTTP TTS配置
  Future<void> demonstrateHttpTtsManagement() async {
    logInfo('=== HTTP TTS配置演示 ===');

    // 添加TTS配置
    await _databaseService.insertHttpTts({
      'name': '讯飞语音',
      'url': 'https://tts.example.com/api',
      'concurrent_rate': '2',
      'content_type': 'application/json',
    });

    // 获取所有TTS配置
    final ttsConfigs = await _databaseService.getAllHttpTts();
    logInfo('TTS配置数量: ${ttsConfigs.length}');
  }

  /// 演示批量操作
  Future<void> demonstrateBatchOperations() async {
    logInfo('=== 批量操作演示 ===');

    // 批量插入搜索结果
    final searchBooks = List.generate(
      10,
      (index) => {
        'name': '搜索书籍 $index',
        'author': '作者 $index',
        'book_url': 'https://example.com/book_$index',
        'origin': 'test_source',
        'origin_name': '测试书源',
        'origin_order': index,
        'type': 0,
        'time': DateTime.now().millisecondsSinceEpoch,
      },
    );

    await _databaseService.batchInsertSearchBooks(searchBooks);
    logInfo('批量插入了 ${searchBooks.length} 本搜索结果');

    // 搜索书籍
    final results = await _databaseService.searchBooks('搜索书籍');
    logInfo('搜索结果数量: ${results.length}');
  }

  /// 演示数据库维护
  Future<void> demonstrateDatabaseMaintenance() async {
    logInfo('=== 数据库维护演示 ===');

    // 创建数据库视图
    await _databaseService.createDatabaseViews();
    logInfo('数据库视图创建完成');

    // 执行数据库清理
    await _databaseService.cleanupDatabase();
    logInfo('数据库清理完成');
  }

  /// 运行完整演示
  Future<void> runFullDemonstration() async {
    logInfo('开始数据库升级功能演示...\n');

    try {
      await demonstrateBookGroupManagement();
      // Section separator

      await demonstrateReplaceRuleManagement();
      // Section separator

      await demonstrateBookmarkManagement();
      // Section separator

      await demonstrateCacheManagement();
      // Section separator

      await demonstrateRssSourceManagement();
      // Section separator

      await demonstrateHttpTtsManagement();
      // Section separator

      await demonstrateBatchOperations();
      // Section separator

      await demonstrateComplexQueries();
      // Section separator

      await demonstrateDatabaseMaintenance();
      // Section separator

      logInfo('数据库升级功能演示完成！');
    } catch (e) {
      logError('演示过程中发生错误', e);
    }
  }
}

/// 在Flutter应用中使用数据库升级功能的示例Widget
class DatabaseUpgradeWidget extends StatefulWidget {
  const DatabaseUpgradeWidget({super.key});

  @override
  State<DatabaseUpgradeWidget> createState() => _DatabaseUpgradeWidgetState();
}

class _DatabaseUpgradeWidgetState extends State<DatabaseUpgradeWidget> {
  final DatabaseUpgradeExample _example = DatabaseUpgradeExample();
  String _statusText = '点击按钮开始演示';
  bool _isRunning = false;

  Future<void> _runDemo() async {
    if (_isRunning) return;

    setState(() {
      _isRunning = true;
      _statusText = '正在运行演示...';
    });

    try {
      await _example.runFullDemonstration();
      setState(() {
        _statusText = '演示完成！检查控制台输出查看详细信息。';
      });
    } catch (e) {
      setState(() {
        _statusText = '演示失败: $e';
      });
    } finally {
      setState(() {
        _isRunning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('数据库升级演示')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              '数据库架构升级演示',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            const Text(
              '此演示将展示升级后的数据库功能，包括：\n'
              '• 书籍分组管理\n'
              '• 替换规则管理\n'
              '• 书签功能\n'
              '• 缓存管理\n'
              '• RSS源管理\n'
              '• HTTP TTS配置\n'
              '• 批量操作\n'
              '• 复杂查询\n'
              '• 数据库维护',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 30),
            ElevatedButton(
              onPressed: _isRunning ? null : _runDemo,
              child: _isRunning
                  ? const CircularProgressIndicator()
                  : const Text('开始演示'),
            ),
            const SizedBox(height: 20),
            Text(
              _statusText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _isRunning
                    ? Theme.of(context).colorScheme.primary
                    : Colors.green,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
