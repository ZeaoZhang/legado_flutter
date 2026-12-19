import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book_source.dart';

/// 书源 URL 修复工具 - 自动修复相对路径
class BookSourceUrlFixer {
  static FixResult fixBookSource(
    BookSource source, {
    bool autoFixRelativePaths = true,
  }) {
    final result = FixResult();
    result.originalSource = source;

    // 首先清理所有URL字段的首尾空格
    var fixedSource = source;
    var modified = false;

    // 清理 bookSourceUrl
    final trimmedBookSourceUrl = source.bookSourceUrl.trim();
    if (trimmedBookSourceUrl != source.bookSourceUrl) {
      fixedSource = fixedSource.copyWith(bookSourceUrl: trimmedBookSourceUrl);
      result.changes.add('bookSourceUrl: 去除了首尾空格');
      modified = true;
    }

    if (!_isValidUrl(fixedSource.bookSourceUrl)) {
      result.errors.add('bookSourceUrl 无效');
      return result;
    }
    final baseUrl = _normalizeBaseUrl(fixedSource.bookSourceUrl);

    // 清理 searchUrl
    if (fixedSource.searchUrl != null && fixedSource.searchUrl!.isNotEmpty) {
      final trimmedSearchUrl = fixedSource.searchUrl!.trim();
      if (trimmedSearchUrl != fixedSource.searchUrl) {
        fixedSource = fixedSource.copyWith(searchUrl: trimmedSearchUrl);
        result.changes.add('searchUrl: 去除了首尾空格');
        modified = true;
      }
    }

    // 清理 exploreUrl
    if (fixedSource.exploreUrl != null && fixedSource.exploreUrl!.isNotEmpty) {
      final trimmedExploreUrl = fixedSource.exploreUrl!.trim();
      if (trimmedExploreUrl != fixedSource.exploreUrl) {
        fixedSource = fixedSource.copyWith(exploreUrl: trimmedExploreUrl);
        result.changes.add('exploreUrl: 去除了首尾空格');
        modified = true;
      }
    }

    // 修复相对路径 - searchUrl
    if (fixedSource.searchUrl != null && fixedSource.searchUrl!.isNotEmpty) {
      final searchUrlResult = _fixUrl(
        fixedSource.searchUrl!,
        baseUrl,
        autoFixRelativePaths,
      );
      if (searchUrlResult.fixed) {
        fixedSource = fixedSource.copyWith(searchUrl: searchUrlResult.fixedUrl);
        result.changes.add(
          'searchUrl: ${searchUrlResult.originalUrl} → ${searchUrlResult.fixedUrl}',
        );
        modified = true;
      }
    }

    // 修复相对路径 - exploreUrl
    if (fixedSource.exploreUrl != null && fixedSource.exploreUrl!.isNotEmpty) {
      final exploreUrlResult = _fixExploreUrl(
        fixedSource.exploreUrl!,
        baseUrl,
        autoFixRelativePaths,
      );
      if (exploreUrlResult.fixed) {
        fixedSource = fixedSource.copyWith(
          exploreUrl: exploreUrlResult.fixedUrl,
        );
        result.changes.add('exploreUrl: 修复了 ${exploreUrlResult.lineCount} 行');
        modified = true;
      }
    }
    result.fixed = modified;
    result.fixedSource = modified ? fixedSource : source;
    return result;
  }

  static BatchFixResult fixBookSources(
    List<BookSource> sources, {
    bool autoFixRelativePaths = true,
  }) {
    final batchResult = BatchFixResult();
    for (final source in sources) {
      final result = fixBookSource(
        source,
        autoFixRelativePaths: autoFixRelativePaths,
      );
      if (result.fixed) {
        batchResult.fixed.add(result);
      } else if (result.errors.isNotEmpty) {
        batchResult.failed.add(result);
      } else {
        batchResult.unchanged.add(result);
      }
    }
    return batchResult;
  }

  static bool _isValidUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.hasScheme && uri.host.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  static String _normalizeBaseUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    } catch (e) {
      return url;
    }
  }

  static UrlFixResult _fixUrl(String url, String baseUrl, bool autoFix) {
    final result = UrlFixResult();
    result.originalUrl = url;
    final cleaned = url
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\{\{[^}]*\}\}'), '');
    if (cleaned.startsWith('http://') || cleaned.startsWith('https://')) {
      result.fixedUrl = url;
      return result;
    }
    if (!cleaned.trim().startsWith('/')) {
      return result;
    }
    if (!autoFix) {
      return result;
    }
    try {
      String path;
      String? config;
      if (url.contains(',{')) {
        final parts = url.split(',{');
        path = parts[0];
        config = ',{${parts.sublist(1).join(',{')}';
      } else if (url.contains(',@')) {
        final commaIndex = url.indexOf(',');
        path = url.substring(0, commaIndex);
        config = url.substring(commaIndex);
      } else {
        path = url;
      }
      if (!path.startsWith('/')) path = '/$path';
      final fixedPath = '$baseUrl$path';
      result.fixedUrl = config != null ? fixedPath + config : fixedPath;
      result.fixed = true;
    } catch (_) {
      // 故意忽略异常：URL 修复失败时保持原始结果，避免影响后续流程
    }
    return result;
  }

  static ExploreUrlFixResult _fixExploreUrl(
    String exploreUrl,
    String baseUrl,
    bool autoFix,
  ) {
    final result = ExploreUrlFixResult();
    final lines = exploreUrl.split('\n');
    final fixedLines = <String>[];
    var fixedCount = 0;
    for (final line in lines) {
      if (line.trim().isEmpty || !line.contains('::')) {
        fixedLines.add(line);
        continue;
      }
      final parts = line.split('::');
      if (parts.length < 2) {
        fixedLines.add(line);
        continue;
      }
      final categoryName = parts[0];
      final url = parts.sublist(1).join('::');
      final urlResult = _fixUrl(url, baseUrl, autoFix);
      if (urlResult.fixed) {
        fixedLines.add('$categoryName::${urlResult.fixedUrl}');
        fixedCount++;
      } else {
        fixedLines.add(line);
      }
    }
    if (fixedCount > 0) {
      result.fixedUrl = fixedLines.join('\n');
      result.fixed = true;
      result.lineCount = fixedCount;
    }
    return result;
  }

  static void printFixStats(BatchFixResult result) {
    AppLogger.instance.debug('\n======================================== ');
    AppLogger.instance.debug('  书源 URL 修复统计');
    AppLogger.instance.debug('========================================\n');
    AppLogger.instance.debug('✅ 已修复: ${result.fixed.length} 个');
    AppLogger.instance.debug('⏭️  未修改: ${result.unchanged.length} 个');
    AppLogger.instance.debug('❌ 失败: ${result.failed.length} 个\n');
    if (result.fixed.isNotEmpty) {
      AppLogger.instance.debug('修复详情:');
      for (final fix in result.fixed.take(10)) {
        AppLogger.instance.debug('  • ${fix.originalSource.bookSourceName}');
        for (final change in fix.changes) {
          AppLogger.instance.debug('    $change');
        }
      }
      if (result.fixed.length > 10) {
        AppLogger.instance.debug('  ... 还有 ${result.fixed.length - 10} 个');
      }
    }
    AppLogger.instance.debug('========================================\n');
  }
}

class UrlFixResult {
  String originalUrl = '';
  String fixedUrl = '';
  bool fixed = false;
}

class ExploreUrlFixResult {
  String fixedUrl = '';
  bool fixed = false;
  int lineCount = 0;
}

class FixResult {
  late BookSource originalSource;
  late BookSource fixedSource;
  bool fixed = false;
  List<String> changes = [];
  List<String> errors = [];
}

class BatchFixResult {
  List<FixResult> fixed = [];
  List<FixResult> unchanged = [];
  List<FixResult> failed = [];
  int get total => fixed.length + unchanged.length + failed.length;
  List<BookSource> get fixedSources => fixed.map((r) => r.fixedSource).toList();
}

extension BookSourceCopyWith on BookSource {
  BookSource copyWith({
    String? bookSourceUrl,
    String? searchUrl,
    String? exploreUrl,
  }) {
    return BookSource(
      bookSourceUrl: bookSourceUrl ?? this.bookSourceUrl,
      bookSourceName: bookSourceName,
      bookSourceGroup: bookSourceGroup,
      bookSourceType: bookSourceType,
      bookSourceComment: bookSourceComment,
      enabled: enabled,
      enabledExplore: enabledExplore,
      enabledCookieJar: enabledCookieJar,
      weight: weight,
      respondTime: respondTime,
      customOrder: customOrder,
      lastUpdateTime: lastUpdateTime,
      searchUrl: searchUrl ?? this.searchUrl,
      exploreUrl: exploreUrl ?? this.exploreUrl,
      header: header,
      loginUrl: loginUrl,
      bookUrlPattern: bookUrlPattern,
      ruleSearch: ruleSearch,
      ruleExplore: ruleExplore,
      ruleBookInfo: ruleBookInfo,
      ruleToc: ruleToc,
      ruleContent: ruleContent,
    );
  }
}
