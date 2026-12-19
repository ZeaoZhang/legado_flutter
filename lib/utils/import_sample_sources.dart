import 'dart:developer' as developer;
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/sample_book_sources.dart';

/// 书源导入工具
///
/// 纯Dart实现，不依赖Flutter UI库
/// 用于在应用启动时导入示例书源
class ImportSampleSources {
  /// 导入示例书源
  ///
  /// 会先清理旧的测试书源，然后导入新的示例
  /// 返回导入成功的书源数量
  static Future<int> importSamples(BookSourceRepository repository) async {
    try {
      developer.log('[导入书源] 开始导入示例书源...');

      // 步骤1: 清理旧的测试书源
      await _cleanupOldSamples(repository);

      // 步骤2: 获取示例书源列表
      final samples = SampleBookSources.getAllSamples();
      developer.log('[导入书源] 准备导入 ${samples.length} 个示例书源');

      // 步骤3: 批量导入（只触发一次变更通知）
      int successCount = 0;
      try {
        await repository.insertOrUpdateBookSources(samples);
        successCount = samples.length;
        for (final source in samples) {
          developer.log('[导入书源] ✓ ${source.bookSourceName}');
        }
      } catch (e) {
        // 批量导入失败，回退到单个导入
        developer.log('[导入书源] 批量导入失败，尝试逐个导入: $e');
        for (final source in samples) {
          try {
            await repository.insertOrUpdateBookSource(source);
            successCount++;
            developer.log('[导入书源] ✓ ${source.bookSourceName}');
          } catch (e) {
            developer.log('[导入书源] ✗ 导入失败: ${source.bookSourceName}, 错误: $e');
          }
        }
      }

      developer.log('[导入书源] 完成！成功导入 $successCount/${samples.length} 个书源');
      return successCount;
    } catch (e) {
      developer.log('[导入书源] 导入过程出错: $e');
      return 0;
    }
  }

  /// 清理旧的测试书源
  ///
  /// 删除包含特定标识的书源（测试分组、示例书源等）
  static Future<void> _cleanupOldSamples(
    BookSourceRepository repository,
  ) async {
    try {
      developer.log('[导入书源] 清理旧的测试书源...');

      // 获取所有书源
      final allSources = await repository.getAllBookSources();

      // 过滤出需要删除的测试书源
      final testSources = allSources.where((source) {
        return _isTestSource(source);
      }).toList();

      if (testSources.isEmpty) {
        developer.log('[导入书源] 没有找到旧的测试书源');
        return;
      }

      developer.log('[导入书源] 发现 ${testSources.length} 个旧测试书源，准备删除');

      // 逐个删除
      int deletedCount = 0;
      for (final source in testSources) {
        try {
          await repository.deleteBookSource(source.bookSourceUrl);
          deletedCount++;
          developer.log('[导入书源] 删除: ${source.bookSourceName}');
        } catch (e) {
          developer.log('[导入书源] 删除失败: ${source.bookSourceName}, 错误: $e');
        }
      }

      developer.log('[导入书源] 清理完成，删除了 $deletedCount 个旧书源');
    } catch (e) {
      developer.log('[导入书源] 清理过程出错: $e');
    }
  }

  /// 判断是否为测试书源
  ///
  /// 通过书源名称、分组、URL等特征识别测试书源
  static bool _isTestSource(BookSource source) {
    // 检查书源名称
    final name = source.bookSourceName.toLowerCase();
    if (name.contains('示例') ||
        name.contains('测试') ||
        name.contains('sample') ||
        name.contains('test') ||
        name.contains('demo')) {
      return true;
    }

    // 检查分组
    final group = source.bookSourceGroup?.toLowerCase() ?? '';
    if (group.contains('测试') ||
        group.contains('示例') ||
        group.contains('test') ||
        group.contains('sample')) {
      return true;
    }

    // 检查URL
    final url = source.bookSourceUrl.toLowerCase();
    if (url.contains('example') ||
        url.contains('demo') ||
        url.contains('test') ||
        url.contains('sample')) {
      return true;
    }

    return false;
  }

  /// 快速导入（用于开发调试）
  ///
  /// 不清理旧数据，直接导入
  static Future<int> quickImport(BookSourceRepository repository) async {
    try {
      developer.log('[快速导入] 开始...');

      final samples = SampleBookSources.getAllSamples();
      int successCount = 0;

      // 批量导入（只触发一次变更通知）
      try {
        await repository.insertOrUpdateBookSources(samples);
        successCount = samples.length;
        for (final source in samples) {
          developer.log('[快速导入] ✓ ${source.bookSourceName}');
        }
      } catch (e) {
        // 批量导入失败，回退到单个导入
        developer.log('[快速导入] 批量导入失败，尝试逐个导入: $e');
        for (final source in samples) {
          try {
            await repository.insertOrUpdateBookSource(source);
            successCount++;
            developer.log('[快速导入] ✓ ${source.bookSourceName}');
          } catch (e) {
            developer.log('[快速导入] ✗ ${source.bookSourceName}: $e');
          }
        }
      }

      developer.log('[快速导入] 完成！导入 $successCount/${samples.length} 个书源');
      return successCount;
    } catch (e) {
      developer.log('[快速导入] 出错: $e');
      return 0;
    }
  }

  /// 检查示例书源状态
  ///
  /// 返回每个示例书源的存在状态
  static Future<Map<String, bool>> checkStatus(
    BookSourceRepository repository,
  ) async {
    final status = <String, bool>{};

    try {
      final samples = SampleBookSources.getAllSamples();

      for (final source in samples) {
        final exists = await repository.bookSourceExists(source.bookSourceUrl);
        status[source.bookSourceName] = exists;
      }

      developer.log('[状态检查] 示例书源状态: $status');
    } catch (e) {
      developer.log('[状态检查] 出错: $e');
    }

    return status;
  }

  /// 删除所有示例书源
  ///
  /// 用于清理测试数据
  static Future<int> removeAll(BookSourceRepository repository) async {
    try {
      developer.log('[删除书源] 开始删除所有示例书源...');

      final samples = SampleBookSources.getAllSamples();
      int removedCount = 0;

      for (final source in samples) {
        try {
          final exists = await repository.bookSourceExists(
            source.bookSourceUrl,
          );
          if (exists) {
            await repository.deleteBookSource(source.bookSourceUrl);
            removedCount++;
            developer.log('[删除书源] ✓ ${source.bookSourceName}');
          }
        } catch (e) {
          developer.log('[删除书源] ✗ ${source.bookSourceName}: $e');
        }
      }

      developer.log('[删除书源] 完成！删除了 $removedCount 个书源');
      return removedCount;
    } catch (e) {
      developer.log('[删除书源] 出错: $e');
      return 0;
    }
  }
}
