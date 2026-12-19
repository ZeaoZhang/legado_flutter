import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

/// RSS sortUrl 解析器
///
/// 负责解析 RSS 源的 sortUrl 字段，支持以下格式：
/// - 静态分类列表：`分类1::url1&&分类2::url2`
/// - JavaScript 动态生成：`<js>...</js>` 或 `@js:...`
///
/// 对于 JS 类型的 sortUrl，解析结果会被缓存以避免重复执行。
/// 缓存键基于 sourceUrl + sortUrl 的 MD5 哈希。
///
/// 对标 Android Legado 的 RssSourceExtensions.kt 实现：
/// - sortUrls() 方法
/// - ACache 缓存机制
class RssSortUrlResolver {
  /// 全局单例
  static RssSortUrlResolver? _instance;

  /// 缓存前缀
  static const String _cachePrefix = 'rss_sort_url_cache_';

  /// 缓存有效期（7 天）
  static const Duration _cacheTtl = Duration(days: 7);

  /// 缓存时间戳后缀
  static const String _cacheTimestampSuffix = '_ts';

  final RuleJsExecutor _jsExecutor;
  SharedPreferences? _prefs;

  /// 获取单例实例
  static RssSortUrlResolver get instance {
    _instance ??= RssSortUrlResolver._();
    return _instance!;
  }

  RssSortUrlResolver._() : _jsExecutor = RuleJsExecutor.instance;

  /// 用于测试的构造函数
  RssSortUrlResolver.forTest({
    required RuleJsExecutor jsExecutor,
    SharedPreferences? prefs,
  }) : _jsExecutor = jsExecutor,
       _prefs = prefs;

  /// 初始化（加载 SharedPreferences）
  Future<void> initialize() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// 解析 sortUrl，返回分类列表
  ///
  /// [source] RSS 源
  ///
  /// 返回格式：`List<(name, url)>`
  /// - name: 分类名称
  /// - url: 分类对应的 URL（可能包含 `{{page}}` 等模板）
  ///
  /// 如果 sortUrl 为空或 singleUrl 为 true，返回 `[(sourceName, sourceUrl)]`
  /// 对于普通 RSS Feed，会自动检测是否支持 WordPress/Typecho 风格分页
  Future<List<SortUrlEntry>> resolve(RssSource source) async {
    await initialize();

    final List<SortUrlEntry> entries = [];
    final String baseUrl = source.sourceUrl;

    // 单 URL 模式或无 sortUrl
    if (source.singleUrl ||
        source.sortUrl == null ||
        source.sortUrl!.trim().isEmpty) {
      // 检测是否支持 WordPress/Typecho 风格分页（/feed/page/N）
      final paginatedTemplate = _buildWordPressPaginatedTemplate(baseUrl);
      if (paginatedTemplate != null) {
        AppLogger.instance.debug(
          '[RssSortUrlResolver] Auto-detected WordPress/Typecho pagination for ${source.sourceName}: $paginatedTemplate',
        );
        entries.add(
          SortUrlEntry(
            name: source.sourceName,
            url: baseUrl,
            isPaginated: true,
            urlTemplate: paginatedTemplate,
          ),
        );
      } else {
        entries.add(SortUrlEntry(name: source.sourceName, url: baseUrl));
      }
      return entries;
    }

    final String sortString = source.sortUrl!.trim();

    // 检查是否为 JS 类型
    if (_isJsRule(sortString)) {
      AppLogger.instance.debug(
        '[RssSortUrlResolver] Detected JS sortUrl for ${source.sourceName}',
      );

      try {
        final resolvedString = await _resolveJsSortUrl(source, sortString);
        if (resolvedString != null && resolvedString.isNotEmpty) {
          _parseSortEntries(
            resolvedString,
            baseUrl,
            source.sourceName,
            entries,
          );
        }
      } catch (e, stackTrace) {
        AppLogger.instance.error(
          '[RssSortUrlResolver] Failed to execute JS sortUrl: $e',
          stackTrace,
        );
        // JS 执行失败，降级为 sourceUrl
        entries.add(SortUrlEntry(name: source.sourceName, url: baseUrl));
      }
    } else {
      // 静态分类列表
      _parseSortEntries(sortString, baseUrl, source.sourceName, entries);
    }

    // 兜底：如果没有解析出任何条目，使用 sourceUrl
    if (entries.isEmpty) {
      entries.add(SortUrlEntry(name: source.sourceName, url: baseUrl));
    }

    return entries;
  }

  /// 清除指定源的 sortUrl 缓存
  ///
  /// 当源配置更新时应调用此方法
  Future<void> clearCache(RssSource source) async {
    await initialize();
    if (_prefs == null) return;

    final cacheKey = _getCacheKey(source);
    await _prefs!.remove('$_cachePrefix$cacheKey');
    await _prefs!.remove('$_cachePrefix$cacheKey$_cacheTimestampSuffix');

    AppLogger.instance.debug(
      '[RssSortUrlResolver] Cleared cache for ${source.sourceName}',
    );
  }

  /// 清除所有 sortUrl 缓存
  Future<void> clearAllCache() async {
    await initialize();
    if (_prefs == null) return;

    final keys = _prefs!.getKeys().where((k) => k.startsWith(_cachePrefix));
    for (final key in keys) {
      await _prefs!.remove(key);
    }

    AppLogger.instance.debug('[RssSortUrlResolver] Cleared all cache');
  }

  /// 检查是否为 JS 规则
  bool _isJsRule(String rule) {
    final trimmed = rule.trim();
    return trimmed.startsWith('<js>') || trimmed.startsWith('@js:');
  }

  /// 提取 JS 代码
  String _extractJsCode(String rule) {
    final trimmed = rule.trim();
    if (trimmed.startsWith('@js:')) {
      return trimmed.substring(4);
    } else if (trimmed.startsWith('<js>')) {
      final endIndex = trimmed.lastIndexOf('</js>');
      if (endIndex > 4) {
        return trimmed.substring(4, endIndex);
      }
      return trimmed.substring(4);
    }
    return trimmed;
  }

  /// 执行 JS sortUrl 并返回结果
  Future<String?> _resolveJsSortUrl(RssSource source, String sortUrl) async {
    // 1. 尝试从缓存获取
    final cacheKey = _getCacheKey(source);
    final cached = await _getFromCache(cacheKey);
    if (cached != null) {
      AppLogger.instance.debug(
        '[RssSortUrlResolver] Using cached sortUrl for ${source.sourceName}',
      );
      return cached;
    }

    // 2. 执行 JS
    AppLogger.instance.debug(
      '[RssSortUrlResolver] Executing JS sortUrl for ${source.sourceName}',
    );

    final jsCode = _extractJsCode(sortUrl);
    final context = RuleContext(baseUrl: source.sourceUrl, rssSource: source);

    final result = await _jsExecutor.execute(jsCode, context);
    final resultString = result?.toString();

    // 3. 缓存结果
    if (resultString != null && resultString.isNotEmpty) {
      await _saveToCache(cacheKey, resultString);
      AppLogger.instance.debug(
        '[RssSortUrlResolver] Cached JS result for ${source.sourceName}',
      );
    }

    return resultString;
  }

  /// 生成缓存键（基于 sourceUrl + sortUrl 的 MD5）
  String _getCacheKey(RssSource source) {
    final input = '${source.sourceUrl}${source.sortUrl ?? ''}';
    final bytes = utf8.encode(input);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 从缓存获取
  Future<String?> _getFromCache(String key) async {
    if (_prefs == null) return null;

    // 检查时间戳
    final timestamp = _prefs!.getInt('$_cachePrefix$key$_cacheTimestampSuffix');
    if (timestamp != null) {
      final cacheTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
      if (DateTime.now().difference(cacheTime) > _cacheTtl) {
        // 缓存过期
        await _prefs!.remove('$_cachePrefix$key');
        await _prefs!.remove('$_cachePrefix$key$_cacheTimestampSuffix');
        return null;
      }
    }

    return _prefs!.getString('$_cachePrefix$key');
  }

  /// 保存到缓存
  Future<void> _saveToCache(String key, String value) async {
    if (_prefs == null) return;

    await _prefs!.setString('$_cachePrefix$key', value);
    await _prefs!.setInt(
      '$_cachePrefix$key$_cacheTimestampSuffix',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 解析分类条目
  ///
  /// 对齐 Android Legado 行为：
  /// - 只有包含 `::` 的行才被解析为分类
  /// - 无 `::` 的行（如 "看👀"、"搜🔍"）是分组标题，跳过
  void _parseSortEntries(
    String sortString,
    String baseUrl,
    String defaultName,
    List<SortUrlEntry> entries,
  ) {
    // 按 && 或换行分割
    final segments = sortString
        .split(RegExp(r'(?:&&|\n)+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);

    for (final segment in segments) {
      // 对齐 Android：必须包含 :: 才是有效分类，否则跳过（分组标题）
      if (!segment.contains('::')) {
        continue;
      }

      final parts = segment.split('::');
      final name = parts[0].trim().isEmpty ? defaultName : parts[0].trim();
      final url = parts.length > 1 ? parts[1].trim() : '';

      // 跳过空 URL 或仅为 # 的占位符
      if (url.isEmpty || url == '#') continue;

      // 检测是否包含模板（如 {{page}}）
      final isPaginated = url.contains('{{page}}');

      // 解析相对 URL
      final resolvedUrl = _resolveUrl(baseUrl, url);

      entries.add(
        SortUrlEntry(
          name: name,
          url: resolvedUrl,
          isPaginated: isPaginated,
          urlTemplate: isPaginated ? url : null,
        ),
      );
    }
  }

  /// 解析相对 URL
  String _resolveUrl(String baseUrl, String target) {
    if (target.isEmpty) return baseUrl;

    // 已经是绝对 URL 或包含模板
    if (target.startsWith('http://') ||
        target.startsWith('https://') ||
        target.contains('{{')) {
      return target;
    }

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(target);
      return resolved.toString();
    } catch (_) {
      return target;
    }
  }

  /// 构建 WordPress/Typecho 风格的分页 URL 模板
  ///
  /// 支持的 URL 格式：
  /// - https://example.com/feed -> https://example.com/feed/page/{{page}}
  /// - https://example.com/feed/ -> https://example.com/feed/page/{{page}}
  /// - https://example.com/rss -> https://example.com/rss/page/{{page}}
  /// - https://example.com/atom.xml -> null（不支持）
  ///
  /// 返回包含 {{page}} 占位符的模板，如果 URL 不适合分页则返回 null
  String? _buildWordPressPaginatedTemplate(String baseUrl) {
    try {
      final uri = Uri.parse(baseUrl);
      if (uri.scheme.isEmpty || uri.host.isEmpty) {
        return null;
      }

      String path = uri.path;

      // 检查是否为常见的 RSS/Atom 路径
      // 支持: /feed, /rss, /atom（及其子路径）
      final lowerPath = path.toLowerCase();
      final supportedPatterns = ['/feed', '/rss', '/atom'];

      // 检查路径是否匹配支持的模式
      bool isSupported = false;
      for (final pattern in supportedPatterns) {
        if (lowerPath == pattern ||
            lowerPath.startsWith('$pattern/') ||
            lowerPath.startsWith('$pattern?')) {
          isSupported = true;
          break;
        }
      }

      // 如果不是标准 RSS 路径，不启用自动分页
      if (!isSupported) {
        return null;
      }

      // 移除尾部斜杠
      if (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }

      // 构建分页路径: /feed -> /feed/page/{{page}}
      // 注意：不能使用 uri.replace()，因为它会对 {{page}} 进行 URL 编码
      final paginatedPath = '$path/page/{{page}}';
      final scheme = uri.scheme;
      final host = uri.host;
      final port = uri.hasPort ? ':${uri.port}' : '';

      return '$scheme://$host$port$paginatedPath';
    } catch (e) {
      AppLogger.instance.debug(
        '[RssSortUrlResolver] Failed to build paginated template for $baseUrl: $e',
      );
      return null;
    }
  }
}

/// 分类 URL 条目
class SortUrlEntry {
  /// 分类名称
  final String name;

  /// 分类 URL（已解析）
  final String url;

  /// 是否为分页 URL
  final bool isPaginated;

  /// URL 模板（包含 {{page}} 等占位符的原始模板）
  final String? urlTemplate;

  const SortUrlEntry({
    required this.name,
    required this.url,
    this.isPaginated = false,
    this.urlTemplate,
  });

  @override
  String toString() =>
      'SortUrlEntry(name: $name, url: $url, isPaginated: $isPaginated)';
}
