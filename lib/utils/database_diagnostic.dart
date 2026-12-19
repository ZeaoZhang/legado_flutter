import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';

/// 数据库诊断工具
///
/// 用于检查书源数据的完整性和可用性
/// 帮助排查搜索和发现功能返回空结果的问题
class DatabaseDiagnostic {
  final DatabaseService _databaseService;
  final BookSourceRepository _bookSourceRepository;

  DatabaseDiagnostic({
    DatabaseService? databaseService,
    BookSourceRepository? bookSourceRepository,
  }) : _databaseService = databaseService ?? DatabaseService(),
       _bookSourceRepository = bookSourceRepository ?? BookSourceRepository();

  /// 运行完整诊断并生成报告
  ///
  /// 返回包含诊断信息的 Map
  Future<Map<String, dynamic>> runDiagnostic() async {
    final report = <String, dynamic>{};

    try {
      // 1. 检查数据库连接
      report['database_connected'] = await _checkDatabaseConnection();

      // 2. 检查 book_sources 表是否存在
      report['book_sources_table_exists'] =
          await _checkBookSourcesTableExists();

      if (!report['book_sources_table_exists']) {
        report['error'] = 'book_sources 表不存在';
        return report;
      }

      // 3. 统计书源总数
      report['total_sources'] = await _countTotalSources();

      // 4. 统计已启用书源数量
      report['enabled_sources'] = await _countEnabledSources();

      // 5. 统计支持搜索的书源数量
      report['search_enabled_sources'] = await _countSearchEnabledSources();

      // 6. 统计支持发现的书源数量
      report['explore_enabled_sources'] = await _countExploreEnabledSources();

      // 7. 检查搜索配置完整性
      report['search_config_issues'] = await _checkSearchConfigIntegrity();

      // 8. 检查发现配置完整性
      report['explore_config_issues'] = await _checkExploreConfigIntegrity();

      // 9. 获取示例书源详情
      report['sample_sources'] = await _getSampleSourceDetails();

      report['success'] = true;
    } catch (e) {
      report['success'] = false;
      report['error'] = e.toString();
    }

    return report;
  }

  /// 检查数据库连接
  Future<bool> _checkDatabaseConnection() async {
    try {
      final db = await _databaseService.database;
      return db.isOpen;
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 数据库连接失败: $e');
      return false;
    }
  }

  /// 检查 book_sources 表是否存在
  Future<bool> _checkBookSourcesTableExists() async {
    try {
      final db = await _databaseService.database;
      final result = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='book_sources'",
      );
      return result.isNotEmpty;
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 检查表存在性失败: $e');
      return false;
    }
  }

  /// 统计书源总数
  Future<int> _countTotalSources() async {
    try {
      return await _bookSourceRepository.getBookSourceCount();
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 统计总书源数失败: $e');
      return 0;
    }
  }

  /// 统计已启用书源数量
  Future<int> _countEnabledSources() async {
    try {
      return await _bookSourceRepository.getEnabledBookSourceCount();
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 统计已启用书源数失败: $e');
      return 0;
    }
  }

  /// 统计支持搜索的书源数量（已启用 + 配置了 searchUrl）
  Future<int> _countSearchEnabledSources() async {
    try {
      final db = await _databaseService.database;
      final result = await db.rawQuery('''
        SELECT COUNT(*) as count
        FROM book_sources
        WHERE enabled = 1
          AND search_url IS NOT NULL
          AND search_url != ''
      ''');
      return result.first['count'] as int;
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 统计支持搜索的书源数失败: $e');
      return 0;
    }
  }

  /// 统计支持发现的书源数量（已启用 + 配置了 exploreUrl）
  Future<int> _countExploreEnabledSources() async {
    try {
      return await _bookSourceRepository.getExploreEnabledSourceCount();
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 统计支持发现的书源数失败: $e');
      return 0;
    }
  }

  /// 检查搜索配置完整性
  ///
  /// 返回存在问题的书源列表
  Future<List<Map<String, String>>> _checkSearchConfigIntegrity() async {
    final issues = <Map<String, String>>[];

    try {
      final enabledSources = await _bookSourceRepository
          .getEnabledBookSources();

      for (final source in enabledSources) {
        // 检查是否配置了 searchUrl
        if (source.searchUrl == null || source.searchUrl!.isEmpty) {
          issues.add({
            'source_name': source.bookSourceName,
            'source_url': source.bookSourceUrl,
            'issue': '未配置 searchUrl',
          });
          continue;
        }

        // 检查是否配置了 ruleSearch
        if (source.ruleSearch == null) {
          issues.add({
            'source_name': source.bookSourceName,
            'source_url': source.bookSourceUrl,
            'issue': '未配置 ruleSearch（搜索规则）',
          });
        }
      }
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 检查搜索配置完整性失败: $e');
    }

    return issues;
  }

  /// 检查发现配置完整性
  ///
  /// 返回存在问题的书源列表
  Future<List<Map<String, String>>> _checkExploreConfigIntegrity() async {
    final issues = <Map<String, String>>[];

    try {
      final enabledSources = await _bookSourceRepository
          .getEnabledBookSources();

      for (final source in enabledSources) {
        // 检查是否配置了 exploreUrl
        if (source.exploreUrl == null || source.exploreUrl!.isEmpty) {
          issues.add({
            'source_name': source.bookSourceName,
            'source_url': source.bookSourceUrl,
            'issue': '未配置 exploreUrl',
          });
          continue;
        }

        // 检查是否配置了 ruleExplore
        if (source.ruleExplore == null) {
          issues.add({
            'source_name': source.bookSourceName,
            'source_url': source.bookSourceUrl,
            'issue': '未配置 ruleExplore（发现规则）',
          });
        }
      }
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 检查发现配置完整性失败: $e');
    }

    return issues;
  }

  /// 获取前3个书源的详细信息（用于示例）
  Future<List<Map<String, dynamic>>> _getSampleSourceDetails() async {
    final samples = <Map<String, dynamic>>[];

    try {
      final sources = await _bookSourceRepository.getEnabledBookSources();
      final samplesToShow = sources.take(3);

      for (final source in samplesToShow) {
        samples.add({
          'name': source.bookSourceName,
          'url': source.bookSourceUrl,
          'enabled': source.enabled,
          'has_search_url':
              source.searchUrl != null && source.searchUrl!.isNotEmpty,
          'has_explore_url':
              source.exploreUrl != null && source.exploreUrl!.isNotEmpty,
          'has_search_rule': source.ruleSearch != null,
          'has_explore_rule': source.ruleExplore != null,
        });
      }
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 获取示例书源详情失败: $e');
    }

    return samples;
  }

  /// 诊断 rule_subscriptions 表状态
  ///
  /// 用于排查数据库迁移问题
  static Future<Map<String, dynamic>> diagnoseRuleSubscriptionsTable() async {
    final report = <String, dynamic>{};

    try {
      final dbService = DatabaseService();
      final db = await dbService.database;

      // 1. 获取数据库版本
      final versionResult = await db.rawQuery('PRAGMA user_version');
      final version = versionResult.isNotEmpty
          ? (versionResult.first['user_version'] as int? ?? 0)
          : 0;
      report['version'] = version;
      report['target_version'] = 13;

      AppLogger.instance.debug(
        '[规则订阅诊断] ========================================',
      );
      AppLogger.instance.debug('[规则订阅诊断] 当前数据库版本: $version / 目标版本: 13');

      // 2. 检查 rule_subs 旧表是否存在
      final ruleSubsExists = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='rule_subs'",
      );
      report['rule_subs_exists'] = ruleSubsExists.isNotEmpty;
      AppLogger.instance.debug(
        '[规则订阅诊断] rule_subs 旧表存在: ${ruleSubsExists.isNotEmpty}',
      );

      // 3. 检查 rule_subscriptions 新表是否存在
      final ruleSubscriptionsExists = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='rule_subscriptions'",
      );
      report['rule_subscriptions_exists'] = ruleSubscriptionsExists.isNotEmpty;
      AppLogger.instance.debug(
        '[规则订阅诊断] rule_subscriptions 新表存在: ${ruleSubscriptionsExists.isNotEmpty}',
      );

      // 4. 诊断状态
      if (ruleSubscriptionsExists.isEmpty && ruleSubsExists.isEmpty) {
        report['status'] = 'missing_both';
        report['message'] = '⚠️ 警告：两个表都不存在！数据库可能损坏。';
        AppLogger.instance.debug('[规则订阅诊断] ${report['message']}');
      } else if (ruleSubscriptionsExists.isEmpty && ruleSubsExists.isNotEmpty) {
        report['status'] = 'needs_migration';
        report['message'] = '⚠️ 检测到旧表 rule_subs，需要执行 v7→v8 迁移！';
        AppLogger.instance.debug('[规则订阅诊断] ${report['message']}');
        AppLogger.instance.debug('[规则订阅诊断] 解决方案：');
        AppLogger.instance.debug('[规则订阅诊断]   1. 删除应用并重新安装');
        AppLogger.instance.debug('[规则订阅诊断]   2. 或备份数据后手动触发迁移');
      } else if (ruleSubscriptionsExists.isNotEmpty &&
          ruleSubsExists.isNotEmpty) {
        report['status'] = 'migration_incomplete';
        report['message'] = '⚠️ 迁移未完成：新旧表都存在！';
        AppLogger.instance.debug('[规则订阅诊断] ${report['message']}');
      } else {
        report['status'] = 'ok';
        report['message'] = '✅ 表结构正常';
        AppLogger.instance.debug('[规则订阅诊断] ${report['message']}');

        // 显示表结构
        final columns = await db.rawQuery(
          "PRAGMA table_info('rule_subscriptions')",
        );
        AppLogger.instance.debug('[规则订阅诊断] 表结构 (${columns.length} 列):');
        for (final column in columns) {
          AppLogger.instance.debug(
            '[规则订阅诊断]   - ${column['name']} (${column['type']})',
          );
        }
      }

      AppLogger.instance.debug(
        '[规则订阅诊断] ========================================',
      );
      report['success'] = true;
    } catch (e) {
      report['success'] = false;
      report['error'] = e.toString();
      AppLogger.instance.debug('[规则订阅诊断] ❌ 诊断失败: $e');
    }

    return report;
  }

  /// 打印诊断报告到控制台
  void printReport(Map<String, dynamic> report) {
    AppLogger.instance.debug('\n========================================');
    AppLogger.instance.debug('       数据库诊断报告');
    AppLogger.instance.debug('========================================\n');

    if (!report['success']) {
      AppLogger.instance.debug('❌ 诊断失败: ${report['error']}');
      AppLogger.instance.debug('========================================\n');
      return;
    }

    AppLogger.instance.debug(
      '✅ 数据库连接: ${report['database_connected'] ? "正常" : "失败"}',
    );
    AppLogger.instance.debug(
      '✅ book_sources 表: ${report['book_sources_table_exists'] ? "存在" : "不存在"}',
    );
    AppLogger.instance.debug('');

    AppLogger.instance.debug('📊 书源统计:');
    AppLogger.instance.debug('   - 书源总数: ${report['total_sources']}');
    AppLogger.instance.debug('   - 已启用: ${report['enabled_sources']}');
    AppLogger.instance.debug('   - 支持搜索: ${report['search_enabled_sources']}');
    AppLogger.instance.debug('   - 支持发现: ${report['explore_enabled_sources']}');
    AppLogger.instance.debug('');

    final searchIssues = report['search_config_issues'] as List;
    if (searchIssues.isEmpty) {
      AppLogger.instance.debug('✅ 搜索配置: 完整（无问题）');
    } else {
      AppLogger.instance.debug('⚠️  搜索配置问题: ${searchIssues.length} 个');
      for (var issue in searchIssues.take(3)) {
        AppLogger.instance.debug(
          '   - ${issue['source_name']}: ${issue['issue']}',
        );
      }
      if (searchIssues.length > 3) {
        AppLogger.instance.debug('   ... 以及 ${searchIssues.length - 3} 个其他问题');
      }
    }
    AppLogger.instance.debug('');

    final exploreIssues = report['explore_config_issues'] as List;
    if (exploreIssues.isEmpty) {
      AppLogger.instance.debug('✅ 发现配置: 完整（无问题）');
    } else {
      AppLogger.instance.debug('⚠️  发现配置问题: ${exploreIssues.length} 个');
      for (var issue in exploreIssues.take(3)) {
        AppLogger.instance.debug(
          '   - ${issue['source_name']}: ${issue['issue']}',
        );
      }
      if (exploreIssues.length > 3) {
        AppLogger.instance.debug('   ... 以及 ${exploreIssues.length - 3} 个其他问题');
      }
    }
    AppLogger.instance.debug('');

    final samples = report['sample_sources'] as List;
    if (samples.isNotEmpty) {
      AppLogger.instance.debug('📝 示例书源详情（前3个）:');
      for (var sample in samples) {
        AppLogger.instance.debug('   ${sample['name']}:');
        AppLogger.instance.debug('     - URL: ${sample['url']}');
        AppLogger.instance.debug('     - 启用: ${sample['enabled']}');
        AppLogger.instance.debug(
          '     - 搜索URL: ${sample['has_search_url'] ? "✓" : "✗"}',
        );
        AppLogger.instance.debug(
          '     - 发现URL: ${sample['has_explore_url'] ? "✓" : "✗"}',
        );
        AppLogger.instance.debug(
          '     - 搜索规则: ${sample['has_search_rule'] ? "✓" : "✗"}',
        );
        AppLogger.instance.debug(
          '     - 发现规则: ${sample['has_explore_rule'] ? "✓" : "✗"}',
        );
        AppLogger.instance.debug('');
      }
    }

    AppLogger.instance.debug('========================================');
    AppLogger.instance.debug('       诊断结论');
    AppLogger.instance.debug('========================================');

    // 分析结论
    if (report['total_sources'] == 0) {
      AppLogger.instance.debug('⚠️  数据库中没有书源数据');
      AppLogger.instance.debug('   建议: 导入示例书源或从阅读APP导入书源配置');
    } else if (report['enabled_sources'] == 0) {
      AppLogger.instance.debug('⚠️  没有已启用的书源');
      AppLogger.instance.debug('   建议: 在书源管理中启用至少一个书源');
    } else if (report['search_enabled_sources'] == 0 &&
        report['explore_enabled_sources'] == 0) {
      AppLogger.instance.debug('⚠️  没有配置搜索或发现功能的书源');
      AppLogger.instance.debug('   建议: 检查书源配置，确保包含 searchUrl/exploreUrl 和相应规则');
    } else {
      AppLogger.instance.debug('✅ 数据层配置正常');
      if (searchIssues.isEmpty && exploreIssues.isEmpty) {
        AppLogger.instance.debug('   所有书源配置完整，可以正常使用');
      } else {
        AppLogger.instance.debug('   部分书源配置不完整，可能影响搜索/发现功能');
      }
    }

    AppLogger.instance.debug('========================================\n');
  }
}
