import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 章节诊断工具
/// 用于调试章节显示问题
class ChapterDiagnostic {
  final ChapterRepository _chapterRepository;

  ChapterDiagnostic({ChapterRepository? chapterRepository})
    : _chapterRepository =
          chapterRepository ??
          ChapterRepository(databaseService: DatabaseService.instance);

  /// 诊断指定书籍的章节
  ///
  /// 返回诊断报告
  Future<Map<String, dynamic>> diagnose(String bookUrl) async {
    AppLogger.instance.debug('=== 开始章节诊断 ===');
    AppLogger.instance.debug('书籍URL: $bookUrl');

    try {
      // 1. 从数据库获取章节
      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);

      AppLogger.instance.debug('数据库中的章节数: ${chapters.length}');

      if (chapters.isEmpty) {
        return {
          'status': 'error',
          'message': '数据库中没有找到任何章节',
          'bookUrl': bookUrl,
          'chapterCount': 0,
        };
      }

      // 2. 检查章节索引连续性
      final List<int> missingIndexes = [];
      final List<int> duplicateIndexes = [];
      final Set<int> seenIndexes = {};

      for (final chapter in chapters) {
        if (seenIndexes.contains(chapter.index)) {
          duplicateIndexes.add(chapter.index);
        }
        seenIndexes.add(chapter.index);
      }

      // 检查是否有缺失的索引
      final maxIndex = chapters
          .map((c) => c.index)
          .reduce((a, b) => a > b ? a : b);
      for (int i = 0; i <= maxIndex; i++) {
        if (!seenIndexes.contains(i)) {
          missingIndexes.add(i);
        }
      }

      // 3. 获取前后各5章的信息
      final firstChapters = chapters.take(5).toList();
      final lastChapters = chapters.length > 5
          ? chapters.skip(chapters.length - 5).toList()
          : <BookChapter>[];

      // 4. 生成报告
      final report = {
        'status': 'success',
        'bookUrl': bookUrl,
        'chapterCount': chapters.length,
        'hasGaps': missingIndexes.isNotEmpty,
        'missingIndexes': missingIndexes,
        'hasDuplicates': duplicateIndexes.isNotEmpty,
        'duplicateIndexes': duplicateIndexes,
        'firstChapters': firstChapters
            .map(
              (c) => {
                'index': c.index,
                'title': c.title,
                'url': c.url,
                'isCached': c.isCached,
              },
            )
            .toList(),
        'lastChapters': lastChapters
            .map(
              (c) => {
                'index': c.index,
                'title': c.title,
                'url': c.url,
                'isCached': c.isCached,
              },
            )
            .toList(),
      };

      // 打印详细信息
      AppLogger.instance.debug('');
      AppLogger.instance.debug('=== 诊断报告 ===');
      AppLogger.instance.debug('章节总数: ${chapters.length}');
      AppLogger.instance.debug('索引范围: 0 - $maxIndex');

      if (missingIndexes.isNotEmpty) {
        AppLogger.instance.debug('⚠️  发现缺失的索引: $missingIndexes');
      }

      if (duplicateIndexes.isNotEmpty) {
        AppLogger.instance.debug('⚠️  发现重复的索引: $duplicateIndexes');
      }

      AppLogger.instance.debug('');
      AppLogger.instance.debug('前5章:');
      for (final chapter in firstChapters) {
        AppLogger.instance.debug('  [${chapter.index}] ${chapter.title}');
      }

      if (lastChapters.isNotEmpty) {
        AppLogger.instance.debug('');
        AppLogger.instance.debug('后5章:');
        for (final chapter in lastChapters) {
          AppLogger.instance.debug('  [${chapter.index}] ${chapter.title}');
        }
      }

      AppLogger.instance.debug('');
      AppLogger.instance.debug('=== 诊断完成 ===');

      // 特别检查：如果只有4章，发出警告
      if (chapters.length == 4) {
        AppLogger.instance.debug('');
        AppLogger.instance.debug('❌ 警告：检测到只有4个章节！');
        AppLogger.instance.debug('   这可能是用户报告的bug');
        AppLogger.instance.debug(
          '   前2章: ${firstChapters.take(2).map((c) => c.title).join(", ")}',
        );
        AppLogger.instance.debug(
          '   后2章: ${lastChapters.map((c) => c.title).join(", ")}',
        );
      }

      return report;
    } catch (e, stackTrace) {
      AppLogger.instance.debug('');
      AppLogger.instance.debug('❌ 诊断失败: $e');
      AppLogger.instance.debug('堆栈追踪: $stackTrace');

      return {'status': 'error', 'message': e.toString(), 'bookUrl': bookUrl};
    }
  }

  /// 对比数据库中的章节和实际解析出的章节
  ///
  /// 用于检测是否是导入时出现问题
  Future<Map<String, dynamic>> compareWithParsed(
    String bookUrl,
    List<BookChapter> parsedChapters,
  ) async {
    AppLogger.instance.debug('=== 对比章节数据 ===');

    final dbChapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);

    final report = {
      'parsedCount': parsedChapters.length,
      'dbCount': dbChapters.length,
      'match': parsedChapters.length == dbChapters.length,
    };

    AppLogger.instance.debug('解析的章节数: ${parsedChapters.length}');
    AppLogger.instance.debug('数据库中的章节数: ${dbChapters.length}');

    if (parsedChapters.length != dbChapters.length) {
      AppLogger.instance.debug('');
      AppLogger.instance.debug('❌ 章节数量不匹配！');
      AppLogger.instance.debug('   解析出 ${parsedChapters.length} 章');
      AppLogger.instance.debug('   但数据库只有 ${dbChapters.length} 章');
      AppLogger.instance.debug(
        '   可能在导入过程中丢失了 ${parsedChapters.length - dbChapters.length} 章',
      );
    } else {
      AppLogger.instance.debug('✓ 章节数量一致');
    }

    return report;
  }
}
