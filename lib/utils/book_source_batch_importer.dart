import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'dart:io';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/utils/book_source_url_fixer.dart';

/// 书源批量导入工具
///
/// 从 Legado Android 格式的 JSON 文件导入书源到 iOS 应用
class BookSourceBatchImporter {
  final BookSourceRepository _repository;

  BookSourceBatchImporter({required BookSourceRepository repository})
    : _repository = repository;

  /// 从 JSON 文件导入书源
  ///
  /// [filePath] JSON 文件路径
  /// [validate] 是否验证 URL 格式
  /// [skipInvalid] 是否跳过无效的书源
  /// [autoFixRelativePaths] 是否自动修复相对路径 URL（新增）
  Future<ImportResult> importFromFile(
    String filePath, {
    bool validate = true,
    bool skipInvalid = true,
    bool autoFixRelativePaths = true,
  }) async {
    final result = ImportResult();

    try {
      AppLogger.instance.debug('[IMPORT] Reading file: $filePath');
      final file = File(filePath);
      if (!await file.exists()) {
        result.errors.add('File not found: $filePath');
        return result;
      }

      final jsonString = await file.readAsString();
      final List<dynamic> jsonList = jsonDecode(jsonString);

      AppLogger.instance.debug(
        '[IMPORT] Found ${jsonList.length} sources in file',
      );

      // 第一阶段：解析和验证，收集有效书源
      final validSources = <BookSource>[];

      for (int i = 0; i < jsonList.length; i++) {
        try {
          final json = jsonList[i] as Map<String, dynamic>;
          var source = _parseBookSource(json);

          if (source == null) {
            result.skipped++;
            result.warnings.add('Source $i: Failed to parse');
            continue;
          }

          // 尝试修复相对路径 URL
          if (autoFixRelativePaths) {
            final fixResult = BookSourceUrlFixer.fixBookSource(source);
            if (fixResult.fixed) {
              source = fixResult.fixedSource;
              result.fixedCount++;
              if (fixResult.changes.isNotEmpty) {
                AppLogger.instance.debug('[URL FIX] ${source.bookSourceName}:');
                for (final change in fixResult.changes) {
                  AppLogger.instance.debug('  $change');
                }
              }
            }
          }

          // 验证书源
          if (validate) {
            final issues = _validateSource(source);
            if (issues.isNotEmpty) {
              result.skipped++;
              result.warnings.add(
                'Source ${source.bookSourceName}: ${issues.join(", ")}',
              );
              if (!skipInvalid) {
                result.errors.add(
                  'Validation failed: ${source.bookSourceName}',
                );
              }
              continue;
            }
          }

          // 收集有效书源
          validSources.add(source);
          result.sources.add(source);
        } catch (e, stackTrace) {
          result.skipped++;
          result.errors.add('Source $i: $e');
          AppLogger.instance.debug('[IMPORT ERROR] Source $i: $e');
          AppLogger.instance.debug('[IMPORT ERROR] Stack: $stackTrace');
        }
      }

      // 第二阶段：批量导入（只触发一次变更通知）
      if (validSources.isNotEmpty) {
        AppLogger.instance.debug(
          '[IMPORT] Batch importing ${validSources.length} sources...',
        );

        try {
          await _repository.insertOrUpdateBookSources(validSources);
          result.imported = validSources.length;
        } catch (e) {
          // 批量导入失败，回退到单个导入
          AppLogger.instance.debug(
            '[IMPORT] Batch import failed, falling back to individual: $e',
          );

          for (final source in validSources) {
            try {
              await _repository.insertOrUpdateBookSource(source);
              result.imported++;
            } catch (e) {
              result.errors.add('Failed to import: ${source.bookSourceName}');
            }
          }
        }
      }

      AppLogger.instance.debug('[IMPORT] Import completed');
      AppLogger.instance.debug('[IMPORT]   Imported: ${result.imported}');
      AppLogger.instance.debug('[IMPORT]   Fixed: ${result.fixedCount}');
      AppLogger.instance.debug('[IMPORT]   Skipped: ${result.skipped}');
      AppLogger.instance.debug('[IMPORT]   Errors: ${result.errors.length}');
    } catch (e, stackTrace) {
      result.errors.add('Import failed: $e');
      AppLogger.instance.debug('[IMPORT ERROR] $e');
      AppLogger.instance.debug('[IMPORT ERROR] Stack: $stackTrace');
    }

    return result;
  }

  /// 解析单个书源
  BookSource? _parseBookSource(Map<String, dynamic> json) {
    try {
      // 提取基本信息
      final bookSourceUrl = json['bookSourceUrl'] as String?;
      final bookSourceName = json['bookSourceName'] as String?;

      if (bookSourceUrl == null || bookSourceName == null) {
        return null;
      }

      // 解析规则
      final ruleSearch = _parseRuleSearch(json['ruleSearch']);
      final ruleExplore = _parseRuleExplore(json['ruleExplore']);
      final ruleBookInfo = _parseRuleBookInfo(json['ruleBookInfo']);
      final ruleToc = _parseRuleToc(json['ruleToc']);
      final ruleContent = _parseRuleContent(json['ruleContent']);

      return BookSource(
        bookSourceUrl: bookSourceUrl,
        bookSourceName: bookSourceName,
        bookSourceGroup: json['bookSourceGroup'] as String? ?? '',
        bookSourceType: json['bookSourceType'] as int? ?? 0,
        bookSourceComment: json['bookSourceComment'] as String?,
        enabled: json['enabled'] as bool? ?? true,
        enabledExplore: json['enabledExplore'] as bool? ?? false,
        enabledCookieJar: json['enabledCookieJar'] as bool? ?? false,
        weight: json['weight'] as int? ?? 0,
        respondTime: json['respondTime'] as int? ?? 5000,
        customOrder: json['customOrder'] as int? ?? 0,
        lastUpdateTime:
            json['lastUpdateTime'] as int? ??
            DateTime.now().millisecondsSinceEpoch,
        searchUrl: json['searchUrl'] as String?,
        exploreUrl: json['exploreUrl'] as String?,
        header: json['header'] as String?,
        loginUrl: json['loginUrl'] as String?,
        bookUrlPattern: json['bookUrlPattern'] as String?,
        ruleSearch: ruleSearch,
        ruleExplore: ruleExplore,
        ruleBookInfo: ruleBookInfo,
        ruleToc: ruleToc,
        ruleContent: ruleContent,
      );
    } catch (e) {
      AppLogger.instance.debug('[PARSE ERROR] Failed to parse source: $e');
      return null;
    }
  }

  /// 解析搜索规则
  SearchRule? _parseRuleSearch(dynamic json) {
    if (json == null || json is! Map<String, dynamic>) return null;
    if (json.isEmpty) return null;

    try {
      return SearchRule(
        bookList: json['bookList'] as String?,
        name: json['name'] as String?,
        author: json['author'] as String?,
        bookUrl: json['bookUrl'] as String?,
        coverUrl: json['coverUrl'] as String?,
        kind: json['kind'] as String?,
        intro: json['intro'] as String?,
        lastChapter: json['lastChapter'] as String?,
        wordCount: json['wordCount'] as String?,
      );
    } catch (e) {
      return null;
    }
  }

  /// 解析发现规则
  ExploreRule? _parseRuleExplore(dynamic json) {
    if (json == null || json is! Map<String, dynamic>) return null;
    if (json.isEmpty) return null;

    try {
      return ExploreRule(
        bookList: json['bookList'] as String?,
        name: json['name'] as String?,
        author: json['author'] as String?,
        bookUrl: json['bookUrl'] as String?,
        coverUrl: json['coverUrl'] as String?,
        kind: json['kind'] as String?,
        intro: json['intro'] as String?,
        lastChapter: json['lastChapter'] as String?,
        wordCount: json['wordCount'] as String?,
      );
    } catch (e) {
      return null;
    }
  }

  /// 解析书籍信息规则
  BookInfoRule? _parseRuleBookInfo(dynamic json) {
    if (json == null || json is! Map<String, dynamic>) return null;
    if (json.isEmpty) return null;

    try {
      return BookInfoRule(
        name: json['name'] as String?,
        author: json['author'] as String?,
        coverUrl: json['coverUrl'] as String?,
        intro: json['intro'] as String?,
        kind: json['kind'] as String?,
        lastChapter: json['lastChapter'] as String?,
        tocUrl: json['tocUrl'] as String?,
        wordCount: json['wordCount'] as String?,
        init: json['init'] as String?,
      );
    } catch (e) {
      return null;
    }
  }

  /// 解析目录规则
  TocRule? _parseRuleToc(dynamic json) {
    if (json == null || json is! Map<String, dynamic>) return null;
    if (json.isEmpty) return null;

    try {
      return TocRule(
        chapterList: json['chapterList'] as String?,
        chapterName: json['chapterName'] as String?,
        chapterUrl: json['chapterUrl'] as String?,
        isVolume: json['isVolume'] as String?,
        updateTime: json['updateTime'] as String?,
        preUpdateJs: json['preUpdateJs'] as String?,
      );
    } catch (e) {
      return null;
    }
  }

  /// 解析内容规则
  ContentRule? _parseRuleContent(dynamic json) {
    if (json == null || json is! Map<String, dynamic>) return null;
    if (json.isEmpty) return null;

    try {
      return ContentRule(
        content: json['content'] as String?,
        nextContentUrl: json['nextContentUrl'] as String?,
        webJs: json['webJs'] as String?,
        sourceRegex: json['sourceRegex'] as String?,
        replaceRegex: json['replaceRegex'] as String?,
        imageStyle: json['imageStyle'] as String?,
        payAction: json['payAction'] as String?,
      );
    } catch (e) {
      return null;
    }
  }

  /// 验证书源
  List<String> _validateSource(BookSource source) {
    final issues = <String>[];

    // 检查 URL 格式
    if (!_isValidUrl(source.bookSourceUrl)) {
      issues.add('Invalid bookSourceUrl');
    }

    // 检查搜索 URL
    if (source.searchUrl != null && source.searchUrl!.isNotEmpty) {
      if (_containsRelativePath(source.searchUrl!)) {
        issues.add('searchUrl contains relative path');
      }
    }

    // 检查发现 URL
    if (source.exploreUrl != null && source.exploreUrl!.isNotEmpty) {
      final exploreUrls = source.exploreUrl!.split('\n');
      for (final line in exploreUrls) {
        if (line.trim().isEmpty) continue;
        final parts = line.split('::');
        if (parts.length >= 2) {
          final url = parts[1].trim();
          if (_containsRelativePath(url)) {
            issues.add('exploreUrl contains relative path');
            break;
          }
        }
      }
    }

    return issues;
  }

  /// 检查是否是有效的 URL
  bool _isValidUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.hasScheme && uri.host.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// 检查是否包含相对路径
  bool _containsRelativePath(String url) {
    final cleaned = url.replaceAll(RegExp(r'<[^>]*>'), ''); // 移除占位符
    return cleaned.startsWith('/') && !cleaned.startsWith('http');
  }

  /// 获取导入统计
  Future<ImportStats> getImportStats() async {
    final stats = ImportStats();

    try {
      final allSources = await _repository.getAllBookSources();
      stats.total = allSources.length;
      stats.enabled = allSources.where((s) => s.enabled).length;
      stats.withSearch = allSources.where((s) => s.searchUrl != null).length;
      stats.withExplore = allSources
          .where((s) => s.exploreUrl != null && s.exploreUrl!.isNotEmpty)
          .length;
      stats.withBoth = allSources
          .where(
            (s) =>
                s.searchUrl != null &&
                s.exploreUrl != null &&
                s.exploreUrl!.isNotEmpty,
          )
          .length;
    } catch (e) {
      AppLogger.instance.debug('[STATS ERROR] $e');
    }

    return stats;
  }

  /// 打印导入结果
  void printImportResult(ImportResult result) {
    AppLogger.instance.debug('\n========================================');
    AppLogger.instance.debug('  书源导入结果');
    AppLogger.instance.debug('========================================\n');

    AppLogger.instance.debug('✅ 成功导入: ${result.imported} 个书源');
    if (result.fixedCount > 0) {
      AppLogger.instance.debug('🔧 URL修复: ${result.fixedCount} 个书源');
    }
    AppLogger.instance.debug('⏭️  跳过: ${result.skipped} 个书源');
    AppLogger.instance.debug('❌ 错误: ${result.errors.length} 个\n');

    if (result.warnings.isNotEmpty && result.warnings.length <= 10) {
      AppLogger.instance.debug('⚠️ 警告:');
      for (final warning in result.warnings) {
        AppLogger.instance.debug('  $warning');
      }
      AppLogger.instance.debug('');
    } else if (result.warnings.isNotEmpty) {
      AppLogger.instance.debug('⚠️ 警告: ${result.warnings.length} 个（仅显示前10个）');
      for (final warning in result.warnings.take(10)) {
        AppLogger.instance.debug('  $warning');
      }
      AppLogger.instance.debug('');
    }

    if (result.errors.isNotEmpty && result.errors.length <= 5) {
      AppLogger.instance.debug('❌ 错误:');
      for (final error in result.errors) {
        AppLogger.instance.debug('  $error');
      }
      AppLogger.instance.debug('');
    } else if (result.errors.isNotEmpty) {
      AppLogger.instance.debug('❌ 错误: ${result.errors.length} 个（仅显示前5个）');
      for (final error in result.errors.take(5)) {
        AppLogger.instance.debug('  $error');
      }
      AppLogger.instance.debug('');
    }

    if (result.imported > 0) {
      AppLogger.instance.debug('示例书源:');
      for (final source in result.sources.take(5)) {
        AppLogger.instance.debug('  • ${source.bookSourceName}');
        if (source.searchUrl != null) {
          AppLogger.instance.debug('    搜索: ✅');
        }
        if (source.exploreUrl != null && source.exploreUrl!.isNotEmpty) {
          AppLogger.instance.debug('    发现: ✅');
        }
      }
    }

    AppLogger.instance.debug('\n========================================');
  }

  /// 打印统计信息
  void printStats(ImportStats stats) {
    AppLogger.instance.debug('\n========================================');
    AppLogger.instance.debug('  书源统计');
    AppLogger.instance.debug('========================================\n');

    AppLogger.instance.debug('📚 总书源数: ${stats.total}');
    AppLogger.instance.debug('✅ 已启用: ${stats.enabled}');
    AppLogger.instance.debug('🔍 支持搜索: ${stats.withSearch}');
    AppLogger.instance.debug('🌟 支持发现: ${stats.withExplore}');
    AppLogger.instance.debug('💯 搜索+发现: ${stats.withBoth}\n');

    AppLogger.instance.debug('========================================\n');
  }
}

/// 导入结果
class ImportResult {
  int imported = 0;
  int skipped = 0;
  int fixedCount = 0; // 修复的书源数量
  List<String> errors = [];
  List<String> warnings = [];
  List<BookSource> sources = [];
}

/// 导入统计
class ImportStats {
  int total = 0;
  int enabled = 0;
  int withSearch = 0;
  int withExplore = 0;
  int withBoth = 0;
}
