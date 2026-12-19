import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/rss_source_preview_item.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/rss_source_rule_validator.dart';
import 'package:legado_ios/services/import/rss_aggregate_import_service.dart';
import 'package:xml/xml.dart' as xml;

/// 导入预览错误
class ImportPreviewError implements Exception {
  final String message;
  final String type; // http, parse, field
  final String? context; // 额外上下文信息

  ImportPreviewError({required this.message, required this.type, this.context});

  @override
  String toString() {
    if (context != null) {
      return '导入失败: $message\n详情: $context';
    }
    return '导入失败: $message';
  }
}

/// A read-only snapshot fetched while adding a standard feed.
class RssFeedPreview {
  const RssFeedPreview({
    required this.source,
    required this.articles,
    required this.requestedUrl,
    this.existing,
  });

  final RssSource source;
  final List<RssArticle> articles;
  final String requestedUrl;
  final RssSource? existing;
}

Uri? parseRssFeedAddress(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri.removeFragment();
}

/// RSS 导入预览服务
///
/// 负责解析导入数据并生成预览列表，支持：
/// - JSON 字符串解析（RssSource 配置）
/// - 标准 RSS/Atom feed URL 直接订阅
/// - URL 下载
/// - 聚合配置处理
/// - 已存在源检测
class RssImportPreviewService {
  final DatabaseService _databaseService;
  final RssAggregateImportService _aggregateService;
  final Dio _dio;

  /// 响应体大小限制（5MB），防止恶意超大 feed 造成内存问题
  static const int _maxResponseSize = 5 * 1024 * 1024;

  /// 日志标签
  static const String _tag = 'RssImportPreview';

  RssImportPreviewService({required DatabaseService databaseService, Dio? dio})
    : _databaseService = databaseService,
      _dio = dio ?? Dio(),
      _aggregateService = RssAggregateImportService(dio: dio);

  /// 从 JSON 字符串或 URL 解析并生成预览列表
  ///
  /// [input] 可以是：
  /// - JSON 字符串
  /// - HTTP/HTTPS URL
  ///
  /// 返回预览项列表，包含已存在标记和默认保留策略
  ///
  /// 抛出 [ImportPreviewError] 当解析失败时
  Future<List<RssSourcePreviewItem>> parseAndPreview(String input) async {
    try {
      // 判断是 URL 还是 JSON 字符串
      if (_isUrl(input)) {
        return await _previewFromUrl(input);
      } else {
        return await _previewFromJson(input);
      }
    } catch (e) {
      if (e is ImportPreviewError) {
        rethrow;
      }
      throw ImportPreviewError(message: e.toString(), type: 'unknown');
    }
  }

  /// Fetch XML only. JSON and rule-based subscriptions belong to Import.
  /// No scripts, embedded media, or article URLs are fetched for this preview.
  Future<RssFeedPreview> previewStandardFeed(
    String input, {
    CancelToken? cancelToken,
  }) async {
    final address = parseRssFeedAddress(input);
    if (address == null) {
      throw ImportPreviewError(
        message: '请输入有效的 HTTP 或 HTTPS 订阅地址',
        type: 'field',
      );
    }
    final cancellation = cancelToken ?? CancelToken();
    final timeout = Timer(const Duration(seconds: 20), () {
      cancellation.cancel('feed timeout');
    });
    try {
      final response = await _dio.get<ResponseBody>(
        address.toString(),
        cancelToken: cancellation,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Accept':
                'application/rss+xml, application/atom+xml, application/xml, text/xml, */*;q=0.1',
          },
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      final stream = response.data?.stream;
      if (stream == null) {
        throw ImportPreviewError(message: '订阅地址没有返回内容', type: 'parse');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (bytes.length + chunk.length > _maxResponseSize) {
          throw ImportPreviewError(message: '订阅文件超过 5 MB', type: 'parse');
        }
        bytes.add(chunk);
      }
      final data = utf8
          .decode(bytes.takeBytes(), allowMalformed: true)
          .replaceFirst(RegExp(r'^﻿'), '');
      final resolved =
          parseRssFeedAddress(response.realUri.toString()) ?? address;
      final resolvedUrl = resolved.toString();
      final source = _tryParseRssFeed(
        data,
        resolvedUrl,
      )?.copyWith(enableJs: false);
      if (source == null) {
        throw ImportPreviewError(
          message: '这里不是 RSS 或 Atom 订阅地址。若是社区规则，请用「导入源配置」。',
          type: 'parse',
        );
      }
      final parsed = await RssParser.parse(
        source: source,
        sortName: source.sourceName,
        sortUrl: resolvedUrl,
        responseUrl: resolvedUrl,
        body: data,
      );
      if (parsed.hasParseFailure) {
        throw ImportPreviewError(message: '订阅地址返回了无法读取的文章列表', type: 'parse');
      }
      final seen = <String>{};
      final cached = await _databaseService.getAllRssSources();
      final existing = cached
          .where(
            (row) =>
                row['source_url'] == resolvedUrl ||
                row['source_url'] == address.toString(),
          )
          .firstOrNull;
      return RssFeedPreview(
        source: source,
        requestedUrl: address.toString(),
        articles: List.unmodifiable(
          parsed.articles
              .where(
                (article) =>
                    parseRssFeedAddress(article.link) != null &&
                    seen.add(article.link),
              )
              .take(100),
        ),
        existing: existing == null
            ? null
            : RssSource.fromJson(
                RssSourceCompat.normalizeMapWithValues(existing),
              ),
      );
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel &&
          error.error == 'feed timeout') {
        throw ImportPreviewError(message: '连接订阅地址超时，请重试', type: 'http');
      }
      throw _createHttpError(error);
    } finally {
      timeout.cancel();
    }
  }

  /// 判断输入是否为 URL
  bool _isUrl(String input) {
    return input.trim().startsWith('http://') ||
        input.trim().startsWith('https://');
  }

  /// 从 URL 下载并预览
  ///
  /// 支持两种格式：
  /// 1. JSON 格式的 RssSource 配置
  /// 2. 标准 RSS/Atom feed URL（如 https://kexue.fm/feed）
  Future<List<RssSourcePreviewItem>> _previewFromUrl(String url) async {
    try {
      AppLogger.instance.info('[$_tag] 开始下载: $url');

      final response = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'User-Agent': 'Legado/3.0'},
          // 设置超时防止长时间阻塞
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

      if (response.statusCode != 200) {
        AppLogger.instance.warning('[$_tag] HTTP 请求失败: ${response.statusCode}');
        throw ImportPreviewError(
          message: 'HTTP ${response.statusCode}',
          type: 'http',
          context: response.statusMessage,
        );
      }

      final data = response.data;
      if (data == null || data.isEmpty) {
        AppLogger.instance.warning('[$_tag] 响应数据为空');
        throw ImportPreviewError(message: '响应数据为空', type: 'http');
      }

      // 检查响应大小，防止超大响应导致内存问题
      if (data.length > _maxResponseSize) {
        AppLogger.instance.warning(
          '[$_tag] 响应过大: ${data.length} 字节，超过限制 $_maxResponseSize 字节',
        );
        throw ImportPreviewError(
          message: '响应数据过大',
          type: 'http',
          context:
              '数据大小 ${(data.length / 1024 / 1024).toStringAsFixed(2)} MB 超过限制',
        );
      }

      AppLogger.instance.debug('[$_tag] 下载完成，数据大小: ${data.length} 字节');

      // 优先尝试 JSON 解析（现有 RssSource 配置格式）
      try {
        AppLogger.instance.debug('[$_tag] 尝试 JSON 解析...');
        return await _previewFromJson(data);
      } on ImportPreviewError catch (jsonError) {
        // JSON 解析失败，尝试作为标准 RSS/Atom feed 解析
        AppLogger.instance.debug(
          '[$_tag] JSON 解析失败 (${jsonError.message})，尝试 RSS/Atom 解析...',
        );

        final feedSource = _tryParseRssFeed(data, url);
        if (feedSource != null) {
          AppLogger.instance.info(
            '[$_tag] 成功解析为 RSS/Atom feed: ${feedSource.sourceName}',
          );
          return await _createPreviewItems([feedSource.toJson()]);
        }

        // 两种方式都失败，提供更明确的错误信息
        AppLogger.instance.warning('[$_tag] JSON 和 RSS/Atom 解析均失败');
        throw ImportPreviewError(
          message: '无法识别的格式',
          type: 'parse',
          context: '该 URL 既不是有效的 JSON 配置，也不是标准的 RSS/Atom feed',
        );
      }
    } on ImportPreviewError {
      rethrow;
    } on DioException catch (e) {
      AppLogger.instance.error('[$_tag] 网络请求异常', e);
      throw _createHttpError(e);
    }
  }

  /// 尝试将内容解析为 RSS/Atom feed 并创建 RssSource
  ///
  /// 返回 null 表示不是有效的 RSS/Atom feed
  ///
  /// 支持的格式：
  /// - RSS 2.0 (`<rss version="2.0">`)
  /// - Atom (`<feed xmlns="...">`)
  /// - RSS 1.0/RDF (`<rdf:RDF>`)
  RssSource? _tryParseRssFeed(String content, String feedUrl) {
    try {
      final trimmed = content.trim();

      // 放宽 XML 判定条件：
      // 1. 以 <?xml 开头（标准 XML 声明）
      // 2. 以 < 开头且包含常见 RSS/Atom 标签
      // 3. 排除 HTML（以 <!DOCTYPE html 或 <html 开头）
      if (!_looksLikeXmlFeed(trimmed)) {
        AppLogger.instance.debug('[$_tag] 内容不像 XML feed，跳过 RSS 解析');
        return null;
      }

      // 安全检查：拒绝包含 DOCTYPE 声明的 XML（防止 XXE 攻击）
      if (_containsDoctypeDeclaration(trimmed)) {
        AppLogger.instance.warning('[$_tag] 检测到 DOCTYPE 声明，拒绝解析（安全考虑）');
        return null;
      }

      AppLogger.instance.debug('[$_tag] 开始解析 XML...');
      final document = xml.XmlDocument.parse(content);
      final root = document.rootElement;
      final rootName = root.name.local.toLowerCase();

      AppLogger.instance.debug('[$_tag] XML 根元素: ${root.name.local}');

      // 检测 RSS 2.0
      if (rootName == 'rss') {
        AppLogger.instance.debug('[$_tag] 检测到 RSS 2.0 格式');
        return _parseRss2Feed(document, feedUrl);
      }

      // 检测 Atom
      if (rootName == 'feed') {
        AppLogger.instance.debug('[$_tag] 检测到 Atom 格式');
        return _parseAtomFeed(document, feedUrl);
      }

      // 检测 RSS 1.0 (RDF)
      if (rootName == 'rdf') {
        AppLogger.instance.debug('[$_tag] 检测到 RSS 1.0 (RDF) 格式');
        return _parseRss1Feed(document, feedUrl);
      }

      AppLogger.instance.debug('[$_tag] 未知的 XML 根元素: ${root.name.local}');
      return null;
    } catch (e) {
      AppLogger.instance.debug('[$_tag] XML 解析异常: $e');
      return null;
    }
  }

  /// 检查内容是否看起来像 XML feed
  bool _looksLikeXmlFeed(String trimmed) {
    // 必须以 < 开头
    if (!trimmed.startsWith('<')) {
      return false;
    }

    // 排除 HTML
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('<!doctype html') || lower.startsWith('<html')) {
      return false;
    }

    // 接受以下情况：
    // 1. XML 声明
    // 2. 直接以 RSS/Atom/RDF 标签开头
    // 3. 以 XML 注释开头（后面可能是 feed）
    if (trimmed.startsWith('<?xml')) return true;
    if (lower.startsWith('<rss')) return true;
    if (lower.startsWith('<feed')) return true;
    if (lower.startsWith('<rdf:rdf')) return true;
    if (trimmed.startsWith('<!--')) return true; // XML 注释

    return false;
  }

  /// 检查是否包含 DOCTYPE 声明（安全检查，防止 XXE）
  bool _containsDoctypeDeclaration(String content) {
    // 简单检查，不区分大小写
    return content.toUpperCase().contains('<!DOCTYPE') ||
        content.toUpperCase().contains('<!ENTITY');
  }

  /// 解析 RSS 2.0 feed
  RssSource? _parseRss2Feed(xml.XmlDocument document, String feedUrl) {
    final channel = document.findAllElements('channel').firstOrNull;
    if (channel == null) {
      AppLogger.instance.debug('[$_tag] RSS 2.0: 未找到 <channel> 元素');
      return null;
    }

    final title = _getElementText(channel, 'title') ?? 'RSS订阅';
    final description = _getElementText(channel, 'description');
    final image = _sanitizeIconUrl(_getChannelImage(channel));

    AppLogger.instance.debug('[$_tag] RSS 2.0 解析完成: title=$title');
    return RssSource(
      sourceUrl: feedUrl,
      sourceName: title,
      sourceIcon: image,
      sourceComment: description,
      sourceGroup: 'RSS订阅',
      enabled: true,
      singleUrl: false,
    );
  }

  /// 解析 Atom feed
  RssSource? _parseAtomFeed(xml.XmlDocument document, String feedUrl) {
    final feed = document.rootElement;

    final title = _getElementText(feed, 'title') ?? 'Atom订阅';
    final subtitle = _getElementText(feed, 'subtitle');
    final rawIcon =
        _getElementText(feed, 'icon') ?? _getElementText(feed, 'logo');
    final icon = _sanitizeIconUrl(rawIcon);

    AppLogger.instance.debug('[$_tag] Atom 解析完成: title=$title');
    return RssSource(
      sourceUrl: feedUrl,
      sourceName: title,
      sourceIcon: icon,
      sourceComment: subtitle,
      sourceGroup: 'RSS订阅',
      enabled: true,
      singleUrl: false,
    );
  }

  /// 解析 RSS 1.0 (RDF) feed
  RssSource? _parseRss1Feed(xml.XmlDocument document, String feedUrl) {
    final channel = document.findAllElements('channel').firstOrNull;
    if (channel == null) {
      AppLogger.instance.debug('[$_tag] RSS 1.0: 未找到 <channel> 元素');
      return null;
    }

    final title = _getElementText(channel, 'title') ?? 'RSS订阅';
    final description = _getElementText(channel, 'description');

    AppLogger.instance.debug('[$_tag] RSS 1.0 解析完成: title=$title');
    return RssSource(
      sourceUrl: feedUrl,
      sourceName: title,
      sourceComment: description,
      sourceGroup: 'RSS订阅',
      enabled: true,
      singleUrl: false,
    );
  }

  /// 清理图标 URL，仅允许 http/https scheme
  String _sanitizeIconUrl(String? url) {
    if (url == null || url.isEmpty) return '';

    final trimmed = url.trim();
    // 仅允许 http 和 https scheme
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    // 其他 scheme（如 javascript:, data:, file:）不安全，忽略
    AppLogger.instance.debug('[$_tag] 忽略不安全的图标 URL: $trimmed');
    return '';
  }

  /// 获取元素文本内容
  String? _getElementText(xml.XmlElement parent, String name) {
    final element = parent.getElement(name);
    if (element == null) return null;
    final text = element.innerText.trim();
    return text.isEmpty ? null : text;
  }

  /// 获取 RSS channel 的图标
  String? _getChannelImage(xml.XmlElement channel) {
    // 尝试 <image><url>...</url></image>
    final image = channel.getElement('image');
    if (image != null) {
      final url = _getElementText(image, 'url');
      if (url != null && url.isNotEmpty) return url;
    }

    // 尝试 itunes:image
    for (final el in channel.findElements('itunes:image')) {
      final href = el.getAttribute('href');
      if (href != null && href.isNotEmpty) return href;
    }

    return null;
  }

  /// 从 JSON 字符串预览
  Future<List<RssSourcePreviewItem>> _previewFromJson(String jsonString) async {
    try {
      // 解析 JSON
      final payload = jsonDecode(jsonString);

      // 检测是否为聚合配置
      if (RssAggregateImportService.isAggregateConfig(payload)) {
        return await _previewAggregateConfig(payload);
      }

      // 普通配置，使用 RssSourceCompat 解析
      final sourceMaps = RssSourceCompat.prepareSources(payload);

      if (sourceMaps.isEmpty) {
        throw ImportPreviewError(message: '没有找到有效的订阅源', type: 'parse');
      }

      return await _createPreviewItems(sourceMaps);
    } on ImportPreviewError {
      rethrow;
    } on FormatException catch (e) {
      throw ImportPreviewError(
        message: 'JSON 解析错误',
        type: 'parse',
        context: e.message,
      );
    } on ArgumentError catch (e) {
      throw ImportPreviewError(
        message: '数据格式错误',
        type: 'parse',
        context: e.message,
      );
    } catch (e) {
      // 捕获所有其他异常
      throw ImportPreviewError(
        message: '解析失败',
        type: 'parse',
        context: e.toString(),
      );
    }
  }

  /// 预览聚合配置
  Future<List<RssSourcePreviewItem>> _previewAggregateConfig(
    Map<String, dynamic> payload,
  ) async {
    AppLogger.instance.info('检测到聚合配置，开始聚合下载');

    final result = await _aggregateService.importAggregateConfig(payload);

    // 如果有错误，记录日志但继续处理成功的部分
    if (result.hasErrors) {
      AppLogger.instance.warning('聚合下载部分失败: ${result.errorCount} 个 URL');
      for (final error in result.errors) {
        AppLogger.instance.error('URL 下载失败', error);
      }
    }

    if (result.sources.isEmpty) {
      // 如果全部失败，抛出错误
      final errorMessages = result.errors.map((e) => e.toString()).join('\n');
      throw ImportPreviewError(
        message: '所有 URL 下载失败',
        type: 'http',
        context: errorMessages,
      );
    }

    return await _createPreviewItems(result.sources);
  }

  /// 创建预览项列表
  Future<List<RssSourcePreviewItem>> _createPreviewItems(
    List<Map<String, dynamic>> sourceMaps,
  ) async {
    final previewItems = <RssSourcePreviewItem>[];

    // 获取所有现有的订阅源
    final existingSourcesData = await _databaseService.getAllRssSources();
    final existingSources = existingSourcesData.map((data) {
      final normalized = RssSourceCompat.normalizeMapWithValues(data);
      return RssSource.fromJson(normalized);
    }).toList();

    // 创建 sourceUrl -> RssSource 的映射
    final existingMap = <String, RssSource>{};
    for (final source in existingSources) {
      existingMap[source.sourceUrl] = source;
    }

    // 为每个待导入源创建预览项
    for (int i = 0; i < sourceMaps.length; i++) {
      try {
        final sourceMap = sourceMaps[i];
        final source = RssSource.fromJson(sourceMap);

        // 校验规则
        final validationResult = RssSourceRuleValidator.validate(source);

        final existing = existingMap[source.sourceUrl];
        final exists = existing != null;

        previewItems.add(
          RssSourcePreviewItem(
            source: source,
            exists: exists,
            existing: existing,
            selected: validationResult.isValid, // 校验失败的默认不勾选
            validationErrors: validationResult.errors,
            validationWarnings: validationResult.warnings,
          ),
        );
      } catch (e) {
        // 单个源解析失败，抛出详细错误
        throw ImportPreviewError(
          message: '字段类型错误',
          type: 'field',
          context: 'item[$i]: ${e.toString()}',
        );
      }
    }

    return previewItems;
  }

  /// 创建 HTTP 错误
  ImportPreviewError _createHttpError(DioException e) {
    String message;
    String? context;

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        message = 'HTTP 连接超时';
        break;
      case DioExceptionType.sendTimeout:
        message = 'HTTP 发送超时';
        break;
      case DioExceptionType.receiveTimeout:
        message = 'HTTP 接收超时';
        break;
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        message = 'HTTP $statusCode';
        context = e.response?.statusMessage;
        break;
      case DioExceptionType.cancel:
        message = '请求已取消';
        break;
      case DioExceptionType.connectionError:
        message = '网络连接错误';
        break;
      default:
        message = e.message ?? 'HTTP 请求失败';
    }

    return ImportPreviewError(message: message, type: 'http', context: context);
  }
}
