import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/database_diagnostic.dart';
import 'package:legado_ios/utils/import_sample_sources.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 数据库诊断运行器
///
/// 在应用启动时运行诊断并自动修复常见问题
class DatabaseDiagnosticRunner {
  static bool _hasRun = false;

  /// 运行诊断和修复流程
  ///
  /// [autoImportSamples] 如果为 true，当没有书源时自动导入示例数据
  /// [showDetailedReport] 如果为 true，打印详细的诊断报告
  static Future<void> runDiagnosticAndFix({
    bool autoImportSamples = true,
    bool showDetailedReport = true,
  }) async {
    // 避免重复运行
    if (_hasRun) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 诊断已运行，跳过');
      return;
    }
    _hasRun = true;

    try {
      AppLogger.instance.debug('[DatabaseDiagnostic] 开始数据库诊断...');

      // 创建诊断工具
      final diagnostic = DatabaseDiagnostic();

      // 运行诊断
      final report = await diagnostic.runDiagnostic();

      // 打印报告
      if (showDetailedReport) {
        diagnostic.printReport(report);
      }

      // 分析问题并尝试修复
      if (report['success'] == true) {
        await _analyzeAndFix(report, autoImportSamples);
      }
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] 诊断失败: $e');
    }
  }

  /// 分析诊断报告并尝试自动修复
  static Future<void> _analyzeAndFix(
    Map<String, dynamic> report,
    bool autoImportSamples,
  ) async {
    final totalSources = report['total_sources'] as int;
    final enabledSources = report['enabled_sources'] as int;
    final searchSources = report['search_enabled_sources'] as int;
    final exploreSources = report['explore_enabled_sources'] as int;

    // 问题1: 没有任何书源
    if (totalSources == 0) {
      AppLogger.instance.debug('[DatabaseDiagnostic] ⚠️  检测到问题: 数据库中没有书源');

      if (autoImportSamples) {
        AppLogger.instance.debug('[DatabaseDiagnostic] 🔧 尝试修复: 导入示例书源...');
        await _importSampleSources();
      } else {
        AppLogger.instance.debug(
          '[DatabaseDiagnostic] 💡 建议: 请手动导入书源或启用自动导入示例书源',
        );
      }
      return;
    }

    // 问题2: 有书源但都未启用
    if (totalSources > 0 && enabledSources == 0) {
      AppLogger.instance.debug('[DatabaseDiagnostic] ⚠️  检测到问题: 所有书源都未启用');
      AppLogger.instance.debug('[DatabaseDiagnostic] 💡 建议: 请在书源管理中启用至少一个书源');
      return;
    }

    // 问题3: 有启用的书源但都不支持搜索和发现
    if (enabledSources > 0 && searchSources == 0 && exploreSources == 0) {
      AppLogger.instance.debug(
        '[DatabaseDiagnostic] ⚠️  检测到问题: 启用的书源都不支持搜索或发现功能',
      );
      AppLogger.instance.debug('[DatabaseDiagnostic] 💡 建议: 请检查书源配置或导入新的书源');

      if (autoImportSamples) {
        AppLogger.instance.debug('[DatabaseDiagnostic] 🔧 尝试修复: 补充示例书源...');
        await _importSampleSources();
      }
      return;
    }

    // 如果一切正常
    if (searchSources > 0 || exploreSources > 0) {
      AppLogger.instance.debug('[DatabaseDiagnostic] ✅ 数据层配置正常，功能可用');
      AppLogger.instance.debug(
        '[DatabaseDiagnostic] 📊 可用书源: 搜索 $searchSources 个，发现 $exploreSources 个',
      );
    }
  }

  /// 导入示例书源
  static Future<void> _importSampleSources() async {
    try {
      // 导入示例
      final bookSourceRepo = BookSourceRepository(
        databaseService: DatabaseService(),
      );
      final count = await ImportSampleSources.importSamples(bookSourceRepo);

      if (count > 0) {
        AppLogger.instance.debug('[DatabaseDiagnostic] ✅ 成功导入 $count 个示例书源');

        // 重新运行诊断验证
        AppLogger.instance.debug('[DatabaseDiagnostic] 🔍 重新验证...');
        final diagnostic = DatabaseDiagnostic();
        final newReport = await diagnostic.runDiagnostic();

        AppLogger.instance.debug('[DatabaseDiagnostic] 📊 验证结果:');
        AppLogger.instance.debug('   - 书源总数: ${newReport['total_sources']}');
        AppLogger.instance.debug('   - 已启用: ${newReport['enabled_sources']}');
        AppLogger.instance.debug(
          '   - 支持搜索: ${newReport['search_enabled_sources']}',
        );
        AppLogger.instance.debug(
          '   - 支持发现: ${newReport['explore_enabled_sources']}',
        );
      } else {
        AppLogger.instance.debug('[DatabaseDiagnostic] ❌ 未能成功导入示例书源');
      }
    } catch (e) {
      AppLogger.instance.debug('[DatabaseDiagnostic] ❌ 导入示例书源失败: $e');
    }
  }

  /// 重置诊断状态（用于测试）
  @visibleForTesting
  static void resetState() {
    _hasRun = false;
  }
}
