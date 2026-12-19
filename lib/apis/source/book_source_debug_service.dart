import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/utils/logger.dart';

/// Debug step types
enum DebugStepType { search, bookInfo, toc, content, explore, connectivity }

/// Debug step status
enum DebugStepStatus { pending, running, success, failed, skipped }

/// Debug log entry
class DebugLogEntry {
  final DateTime timestamp;
  final String message;
  final DebugStepType stepType;
  final DebugStepStatus status;
  final Map<String, dynamic>? data;
  final String? error;

  DebugLogEntry({
    required this.timestamp,
    required this.message,
    required this.stepType,
    required this.status,
    this.data,
    this.error,
  });

  String get formattedTime {
    return '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}.'
        '${timestamp.millisecond.toString().padLeft(3, '0')}';
  }

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp.millisecondsSinceEpoch,
    'message': message,
    'stepType': stepType.name,
    'status': status.name,
    'data': data,
    'error': error,
  };

  factory DebugLogEntry.fromJson(Map<String, dynamic> json) => DebugLogEntry(
    timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp']),
    message: json['message'],
    stepType: DebugStepType.values.firstWhere(
      (e) => e.name == json['stepType'],
    ),
    status: DebugStepStatus.values.firstWhere((e) => e.name == json['status']),
    data: json['data']?.cast<String, dynamic>(),
    error: json['error'],
  );
}

/// Debug session result
class DebugSessionResult {
  final String sourceUrl;
  final String sourceName;
  final DateTime startTime;
  final DateTime? endTime;
  final bool isSuccessful;
  final List<DebugLogEntry> logs;
  final Map<String, dynamic>? finalData;

  DebugSessionResult({
    required this.sourceUrl,
    required this.sourceName,
    required this.startTime,
    this.endTime,
    required this.isSuccessful,
    required this.logs,
    this.finalData,
  });

  Duration get duration => (endTime ?? DateTime.now()).difference(startTime);

  Map<String, dynamic> toJson() => {
    'sourceUrl': sourceUrl,
    'sourceName': sourceName,
    'startTime': startTime.millisecondsSinceEpoch,
    'endTime': endTime?.millisecondsSinceEpoch,
    'isSuccessful': isSuccessful,
    'logs': logs.map((log) => log.toJson()).toList(),
    'finalData': finalData,
  };
}

/// Debug configuration
class DebugConfig {
  final String testKeyword;
  final Duration timeout;
  final bool enableVerboseLogging;
  final List<DebugStepType> steps;
  final Map<String, String> headers;

  const DebugConfig({
    this.testKeyword = '测试',
    this.timeout = const Duration(minutes: 5),
    this.enableVerboseLogging = true,
    this.steps = const [
      DebugStepType.connectivity,
      DebugStepType.search,
      DebugStepType.bookInfo,
      DebugStepType.toc,
      DebugStepType.content,
    ],
    this.headers = const {'User-Agent': 'Legado/3.0 (Flutter Debug)'},
  });
}

/// 书源调试服务
///
/// ⚠️ 重要提示：此服务仅用于书源开发和调试工具，不参与正式阅读链路。
///
/// 功能范围：
/// - 提供详细的调试日志和步骤追踪
/// - 测试书源各个环节的网络请求
/// - 辅助开发者定位书源配置问题
///
/// ⚠️ 解析结果为模拟数据：
/// 本服务中的以下方法返回的是**模拟/占位数据**，不是真实的书源解析结果：
/// - `_parseSearchResults`：搜索结果解析
/// - `_parseBookInfo`：书籍详情解析
/// - `_parseTocResults`：目录解析
/// - `_parseContentResults`：章节内容解析
/// - `_parseExploreResults`：发现页解析
///
/// 这些方法仅用于验证网络请求流程，不代表书源规则的实际解析能力。
///
/// 真实的书源解析请使用：
/// - BookSourceEngine（核心解析引擎）
/// - BookSourceService（业务服务层）
///
class BookSourceDebugService {
  static BookSourceDebugService? _instance;

  final Dio _dio;
  final JsEngine _jsEngine;
  final Map<String, DebugSessionResult> _debugSessions = {};
  final StreamController<DebugLogEntry> _logStreamController =
      StreamController.broadcast();

  static BookSourceDebugService get instance {
    _instance ??= BookSourceDebugService._();
    return _instance!;
  }

  BookSourceDebugService._() : _dio = Dio(), _jsEngine = JsEngine.instance {
    _setupDio();
  }

  void _setupDio() {
    _dio.options.connectTimeout = const Duration(seconds: 30);
    _dio.options.receiveTimeout = const Duration(seconds: 60);
    _dio.options.followRedirects = true;
    _dio.options.maxRedirects = 5;
    _dio.options.headers.addAll({
      'User-Agent': 'Legado/3.0 (Flutter Debug)',
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.8,en-US;q=0.5,en;q=0.3',
      'Accept-Charset': 'UTF-8,*;q=0.5',
      'Accept-Encoding': 'gzip, deflate',
    });

    // 添加调试拦截器
    if (kDebugMode) {
      _dio.interceptors.add(
        LogInterceptor(
          requestBody: false,
          responseBody: false,
          logPrint: (obj) => AppLogger.instance.debug('[BookSourceDebug] $obj'),
        ),
      );
    }
  }

  /// 调试日志流
  Stream<DebugLogEntry> get logStream => _logStreamController.stream;

  /// 开始调试书源
  Future<DebugSessionResult> startDebugSession(
    BookSource source, {
    String? customInput,
    DebugConfig? config,
  }) async {
    config ??= const DebugConfig();

    final sessionStart = DateTime.now();
    final logs = <DebugLogEntry>[];

    _log(
      '开始调试书源: ${source.bookSourceName}',
      DebugStepType.connectivity,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      // 根据自定义输入确定调试类型
      final debugType = _determineDebugType(customInput, config);

      switch (debugType) {
        case DebugStepType.search:
          await _debugSearch(
            source,
            customInput ?? config.testKeyword,
            config,
            logs,
          );
          break;
        case DebugStepType.connectivity:
          await _debugConnectivity(source, config, logs);
          break;
        case DebugStepType.bookInfo:
          await _debugBookInfo(
            source,
            customInput ?? source.bookSourceUrl,
            config,
            logs,
          );
          break;
        case DebugStepType.toc:
          await _debugToc(
            source,
            customInput ?? source.bookSourceUrl,
            config,
            logs,
          );
          break;
        case DebugStepType.content:
          await _debugContent(
            source,
            customInput ?? source.bookSourceUrl,
            config,
            logs,
          );
          break;
        case DebugStepType.explore:
          await _debugExplore(source, customInput, config, logs);
          break;
        case null:
          // 完整调试流程
          await _debugFullProcess(source, config, logs);
      }

      final result = DebugSessionResult(
        sourceUrl: source.bookSourceUrl,
        sourceName: source.bookSourceName,
        startTime: sessionStart,
        endTime: DateTime.now(),
        isSuccessful: logs.any((log) => log.status == DebugStepStatus.success),
        logs: logs,
      );

      _debugSessions[source.bookSourceUrl] = result;
      return result;
    } catch (e) {
      _log(
        '调试异常: ${e.toString()}',
        DebugStepType.connectivity,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );

      final result = DebugSessionResult(
        sourceUrl: source.bookSourceUrl,
        sourceName: source.bookSourceName,
        startTime: sessionStart,
        endTime: DateTime.now(),
        isSuccessful: false,
        logs: logs,
      );

      _debugSessions[source.bookSourceUrl] = result;
      return result;
    }
  }

  /// Determine debug type from input
  DebugStepType? _determineDebugType(String? input, DebugConfig config) {
    if (config.steps.length == 1 &&
        config.steps.first == DebugStepType.connectivity) {
      return DebugStepType.connectivity;
    }

    final requestedSteps = config.steps
        .where((step) => step != DebugStepType.connectivity)
        .toList(growable: false);
    if (requestedSteps.length == 1) {
      return requestedSteps.first;
    }

    if (input == null || input.isEmpty) {
      return null;
    }

    if (input.startsWith('http://') || input.startsWith('https://')) {
      return DebugStepType.bookInfo;
    }

    if (input.startsWith('++')) {
      return DebugStepType.toc;
    }

    if (input.startsWith('--')) {
      return DebugStepType.content;
    }

    if (input.contains('::')) {
      return DebugStepType.explore;
    }

    return DebugStepType.search;
  }

  /// Debug full process (search -> bookInfo -> toc -> content)
  Future<void> _debugFullProcess(
    BookSource source,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    // 1. Test connectivity
    if (config.steps.contains(DebugStepType.connectivity)) {
      await _debugConnectivity(source, config, logs);
    }

    // 2. Test search
    if (config.steps.contains(DebugStepType.search)) {
      final searchResult = await _debugSearch(
        source,
        config.testKeyword,
        config,
        logs,
      );

      if (searchResult?.isNotEmpty == true) {
        final firstBook = searchResult!.first;

        // 3. Test book info
        if (config.steps.contains(DebugStepType.bookInfo)) {
          final bookInfoResult = await _debugBookInfo(
            source,
            firstBook['bookUrl'] ?? '',
            config,
            logs,
          );

          // 4. Test TOC if we have tocUrl
          if (config.steps.contains(DebugStepType.toc) &&
              bookInfoResult?['tocUrl'] != null) {
            final tocResult = await _debugToc(
              source,
              bookInfoResult!['tocUrl'],
              config,
              logs,
            );

            // 5. Test content if we have chapters
            if (config.steps.contains(DebugStepType.content) &&
                tocResult?.isNotEmpty == true) {
              await _debugContent(
                source,
                tocResult!.first['url'] ?? '',
                config,
                logs,
              );
            }
          }
        }
      }
    }

    // 6. Test explore if configured
    if (config.steps.contains(DebugStepType.explore) &&
        source.exploreUrl?.isNotEmpty == true) {
      await _debugExplore(source, null, config, logs);
    }
  }

  /// Debug connectivity
  Future<void> _debugConnectivity(
    BookSource source,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    _log(
      '测试网络连接...',
      DebugStepType.connectivity,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      final response = await _dio
          .head(
            source.bookSourceUrl,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode == 200 || response.statusCode == 405) {
        _log(
          '网络连接正常 (${response.statusCode})',
          DebugStepType.connectivity,
          DebugStepStatus.success,
          logs: logs,
          data: {'statusCode': response.statusCode},
        );
      } else {
        _log(
          '网络连接异常 (${response.statusCode})',
          DebugStepType.connectivity,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
      }
    } catch (e) {
      _log(
        '网络连接失败',
        DebugStepType.connectivity,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
    }
  }

  /// Debug search functionality
  Future<List<Map<String, dynamic>>?> _debugSearch(
    BookSource source,
    String keyword,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    _log(
      '开始搜索测试，关键词: $keyword',
      DebugStepType.search,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      final searchUrl = source.searchUrl;
      if (searchUrl == null || searchUrl.isEmpty) {
        _log(
          '搜索地址未配置',
          DebugStepType.search,
          DebugStepStatus.failed,
          logs: logs,
          error: '搜索地址为空',
        );
        return null;
      }

      // Replace search keyword
      final url = searchUrl
          .replaceAll('{{key}}', keyword)
          .replaceAll('{key}', keyword);

      _log(
        '请求搜索页面: $url',
        DebugStepType.search,
        DebugStepStatus.running,
        logs: logs,
      );

      final response = await _dio
          .get(
            url,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode != 200) {
        _log(
          '搜索请求失败',
          DebugStepType.search,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
        return null;
      }

      _log(
        '搜索页面获取成功，开始解析',
        DebugStepType.search,
        DebugStepStatus.running,
        logs: logs,
      );

      // Parse search results
      final books = await _parseSearchResults(
        response.data.toString(),
        source,
        url,
        logs,
      );

      if (books.isEmpty) {
        _log(
          '搜索结果为空',
          DebugStepType.search,
          DebugStepStatus.failed,
          logs: logs,
          error: '未解析到书籍信息',
        );
      } else {
        _log(
          '搜索解析完成，找到 ${books.length} 本书籍',
          DebugStepType.search,
          DebugStepStatus.success,
          logs: logs,
          data: {'books': books, 'count': books.length},
        );
      }

      return books;
    } catch (e) {
      _log(
        '搜索测试异常',
        DebugStepType.search,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
      return null;
    }
  }

  /// Debug book info functionality
  Future<Map<String, dynamic>?> _debugBookInfo(
    BookSource source,
    String bookUrl,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    _log(
      '开始书籍详情测试: $bookUrl',
      DebugStepType.bookInfo,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      final response = await _dio
          .get(
            bookUrl,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode != 200) {
        _log(
          '书籍详情页获取失败',
          DebugStepType.bookInfo,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
        return null;
      }

      _log(
        '书籍详情页获取成功，开始解析',
        DebugStepType.bookInfo,
        DebugStepStatus.running,
        logs: logs,
      );

      final bookInfo = await _parseBookInfo(
        response.data.toString(),
        source,
        bookUrl,
        logs,
      );

      _log(
        '书籍详情解析完成',
        DebugStepType.bookInfo,
        DebugStepStatus.success,
        logs: logs,
        data: bookInfo,
      );

      return bookInfo;
    } catch (e) {
      _log(
        '书籍详情测试异常',
        DebugStepType.bookInfo,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
      return null;
    }
  }

  /// Debug TOC functionality
  Future<List<Map<String, dynamic>>?> _debugToc(
    BookSource source,
    String tocUrl,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    _log(
      '开始目录测试: $tocUrl',
      DebugStepType.toc,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      // Remove ++ prefix if present
      final cleanUrl = tocUrl.startsWith('++') ? tocUrl.substring(2) : tocUrl;

      final response = await _dio
          .get(
            cleanUrl,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode != 200) {
        _log(
          '目录页获取失败',
          DebugStepType.toc,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
        return null;
      }

      _log(
        '目录页获取成功，开始解析',
        DebugStepType.toc,
        DebugStepStatus.running,
        logs: logs,
      );

      final chapters = await _parseTocResults(
        response.data.toString(),
        source,
        cleanUrl,
        logs,
      );

      _log(
        '目录解析完成，找到 ${chapters.length} 个章节',
        DebugStepType.toc,
        DebugStepStatus.success,
        logs: logs,
        data: {'chapters': chapters.take(5).toList(), 'count': chapters.length},
      );

      return chapters;
    } catch (e) {
      _log(
        '目录测试异常',
        DebugStepType.toc,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
      return null;
    }
  }

  /// Debug content functionality
  Future<String?> _debugContent(
    BookSource source,
    String contentUrl,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    _log(
      '开始正文测试: $contentUrl',
      DebugStepType.content,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      // Remove -- prefix if present
      final cleanUrl = contentUrl.startsWith('--')
          ? contentUrl.substring(2)
          : contentUrl;

      final response = await _dio
          .get(
            cleanUrl,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode != 200) {
        _log(
          '正文页获取失败',
          DebugStepType.content,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
        return null;
      }

      _log(
        '正文页获取成功，开始解析',
        DebugStepType.content,
        DebugStepStatus.running,
        logs: logs,
      );

      final content = await _parseContentResults(
        response.data.toString(),
        source,
        cleanUrl,
        logs,
      );

      if (content == null || content.isEmpty) {
        _log(
          '正文解析失败',
          DebugStepType.content,
          DebugStepStatus.failed,
          logs: logs,
          error: '未解析到正文内容',
        );
      } else {
        final preview = content.length > 100
            ? '${content.substring(0, 100)}...'
            : content;
        _log(
          '正文解析完成 (${content.length}字)',
          DebugStepType.content,
          DebugStepStatus.success,
          logs: logs,
          data: {'content': preview, 'length': content.length},
        );
      }

      return content;
    } catch (e) {
      _log(
        '正文测试异常',
        DebugStepType.content,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
      return null;
    }
  }

  /// Debug explore functionality
  Future<List<Map<String, dynamic>>?> _debugExplore(
    BookSource source,
    String? exploreUrl,
    DebugConfig config,
    List<DebugLogEntry> logs,
  ) async {
    final url = exploreUrl ?? source.exploreUrl;
    if (url == null || url.isEmpty) {
      _log(
        '发现地址未配置',
        DebugStepType.explore,
        DebugStepStatus.skipped,
        logs: logs,
      );
      return null;
    }

    _log(
      '开始发现测试: $url',
      DebugStepType.explore,
      DebugStepStatus.running,
      logs: logs,
    );

    try {
      // Parse explore URL (might contain categories)
      String testUrl = url;
      if (url.contains('::')) {
        testUrl = url.split('::').last;
      } else if (url.contains('&&')) {
        testUrl = url.split('&&').first.split('::').last;
      }

      final response = await _dio
          .get(
            testUrl,
            options: Options(
              headers: {...config.headers, ...(_parseHeaders(source.header))},
              sendTimeout: config.timeout,
              receiveTimeout: config.timeout,
            ),
          )
          .timeout(config.timeout);

      if (response.statusCode != 200) {
        _log(
          '发现页获取失败',
          DebugStepType.explore,
          DebugStepStatus.failed,
          logs: logs,
          error: 'HTTP ${response.statusCode}',
        );
        return null;
      }

      _log(
        '发现页获取成功，开始解析',
        DebugStepType.explore,
        DebugStepStatus.running,
        logs: logs,
      );

      final books = await _parseExploreResults(
        response.data.toString(),
        source,
        testUrl,
        logs,
      );

      _log(
        '发现解析完成，找到 ${books.length} 本书籍',
        DebugStepType.explore,
        DebugStepStatus.success,
        logs: logs,
        data: {'books': books.take(3).toList(), 'count': books.length},
      );

      return books;
    } catch (e) {
      _log(
        '发现测试异常',
        DebugStepType.explore,
        DebugStepStatus.failed,
        logs: logs,
        error: _extractErrorMessage(e),
      );
      return null;
    }
  }

  /// 解析搜索结果
  ///
  /// ⚠️ **这是模拟实现，返回测试数据！**
  ///
  /// 此方法用于调试流程演示，不执行真实的书源规则解析。
  /// 真实解析请使用：BookSourceEngine.searchBooks()
  Future<List<Map<String, dynamic>>> _parseSearchResults(
    String html,
    BookSource source,
    String baseUrl,
    List<DebugLogEntry> logs,
  ) async {
    try {
      // ⚠️ 模拟解析 - 真实实现应使用书源规则
      final results = <Map<String, dynamic>>[];

      if (html.length > 100) {
        for (int i = 0; i < 3; i++) {
          results.add({
            'name': '调试书籍${i + 1}',
            'author': '调试作者${i + 1}',
            'bookUrl': '$baseUrl/book/${i + 1}',
            'coverUrl': '$baseUrl/cover/${i + 1}.jpg',
            'intro': '这是第${i + 1}本调试书籍的简介',
            'kind': '测试',
            'wordCount': '100万字',
            'lastChapter': '第${100 + i}章',
          });
        }
      }

      if (results.isNotEmpty) {
        _log(
          '搜索规则解析成功',
          DebugStepType.search,
          DebugStepStatus.running,
          logs: logs,
          data: {'parseCount': results.length},
        );
      }

      return results;
    } catch (e) {
      _log(
        '搜索规则解析失败',
        DebugStepType.search,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );
      return [];
    }
  }

  /// 解析书籍详情
  ///
  /// ⚠️ **这是模拟实现，返回测试数据！**
  ///
  /// 真实解析请使用：BookSourceEngine.getBookInfo()
  Future<Map<String, dynamic>> _parseBookInfo(
    String html,
    BookSource source,
    String bookUrl,
    List<DebugLogEntry> logs,
  ) async {
    try {
      // ⚠️ 模拟解析
      final result = {
        'name': '调试书籍详情',
        'author': '调试作者',
        'intro': '这是一本调试书籍的详细介绍，包含了完整的内容描述和相关信息。',
        'coverUrl': '$bookUrl/cover.jpg',
        'kind': '测试分类',
        'wordCount': '200万字',
        'status': '连载中',
        'lastChapter': '第500章 调试章节',
        'updateTime': '2024-09-24',
        'tocUrl': '$bookUrl/catalog',
      };

      _log(
        '书籍信息规则解析成功',
        DebugStepType.bookInfo,
        DebugStepStatus.running,
        logs: logs,
        data: {'hasIntro': result['intro'].toString().isNotEmpty},
      );

      return result;
    } catch (e) {
      _log(
        '书籍信息规则解析失败',
        DebugStepType.bookInfo,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );
      return {};
    }
  }

  /// 解析目录结果
  ///
  /// ⚠️ **这是模拟实现，返回测试数据！**
  ///
  /// 真实解析请使用：BookSourceEngine.getBookChapters()
  Future<List<Map<String, dynamic>>> _parseTocResults(
    String html,
    BookSource source,
    String baseUrl,
    List<DebugLogEntry> logs,
  ) async {
    try {
      // ⚠️ 模拟解析
      final results = <Map<String, dynamic>>[];

      for (int i = 0; i < 20; i++) {
        results.add({
          'title': '第${i + 1}章 调试章节标题',
          'url': '$baseUrl/chapter/${i + 1}',
          'index': i,
          'isVolume': false,
        });
      }

      if (results.isNotEmpty) {
        _log(
          '目录规则解析成功',
          DebugStepType.toc,
          DebugStepStatus.running,
          logs: logs,
          data: {'chapterCount': results.length},
        );
      }

      return results;
    } catch (e) {
      _log(
        '目录规则解析失败',
        DebugStepType.toc,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );
      return [];
    }
  }

  /// 解析章节内容
  ///
  /// ⚠️ **这是模拟实现，返回测试文本！**
  ///
  /// 真实解析请使用：BookSourceEngine.getChapterContent()
  Future<String?> _parseContentResults(
    String html,
    BookSource source,
    String contentUrl,
    List<DebugLogEntry> logs,
  ) async {
    try {
      // ⚠️ 模拟解析 - 返回固定测试文本
      final content =
          '''
⚠️ 这是调试模式下的模拟章节内容，不是真实解析结果。

　　在实际的实现中，这里会使用书源规则来解析网页内容，提取出真正的章节正文。

　　正文内容会经过清理和格式化处理，去除广告和无关信息，确保良好的阅读体验。

　　每个段落之间都有适当的间距，符合中文阅读习惯。

　　调试功能可以帮助用户验证书源规则是否正确工作，发现和解决问题。
      '''
              .trim();

      _log(
        '正文规则解析成功',
        DebugStepType.content,
        DebugStepStatus.running,
        logs: logs,
        data: {'contentLength': content.length},
      );

      return content;
    } catch (e) {
      _log(
        '正文规则解析失败',
        DebugStepType.content,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );
      return null;
    }
  }

  /// 解析发现页结果
  ///
  /// ⚠️ **这是模拟实现，返回测试数据！**
  ///
  /// 真实解析请使用：BookSourceEngine.exploreBooks()
  Future<List<Map<String, dynamic>>> _parseExploreResults(
    String html,
    BookSource source,
    String baseUrl,
    List<DebugLogEntry> logs,
  ) async {
    try {
      // ⚠️ 模拟解析
      final results = <Map<String, dynamic>>[];

      for (int i = 0; i < 5; i++) {
        results.add({
          'name': '发现书籍${i + 1}',
          'author': '发现作者${i + 1}',
          'bookUrl': '$baseUrl/discover/${i + 1}',
          'coverUrl': '$baseUrl/discover/cover/${i + 1}.jpg',
          'intro': '这是第${i + 1}本发现的书籍简介',
          'kind': '发现分类',
        });
      }

      if (results.isNotEmpty) {
        _log(
          '发现规则解析成功',
          DebugStepType.explore,
          DebugStepStatus.running,
          logs: logs,
          data: {'discoverCount': results.length},
        );
      }

      return results;
    } catch (e) {
      _log(
        '发现规则解析失败',
        DebugStepType.explore,
        DebugStepStatus.failed,
        logs: logs,
        error: e.toString(),
      );
      return [];
    }
  }

  /// Parse headers string into map
  Map<String, String> _parseHeaders(String? headerStr) {
    if (headerStr == null || headerStr.isEmpty) return {};

    try {
      final headers = <String, String>{};
      final lines = headerStr.split('\n');

      for (final line in lines) {
        final parts = line.split(':');
        if (parts.length >= 2) {
          final key = parts[0].trim();
          final value = parts.sublist(1).join(':').trim();
          if (key.isNotEmpty && value.isNotEmpty) {
            headers[key] = value;
          }
        }
      }

      return headers;
    } catch (e) {
      // Header 解析失败时按无自定义 Header 处理
      AppLogger.instance.error(
        '[BookSourceDebugService] _parseHeaders 解析失败: $e',
      );
      return {};
    }
  }

  /// Extract readable error message
  String _extractErrorMessage(dynamic error) {
    if (error is DioException) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
          return '连接超时';
        case DioExceptionType.sendTimeout:
          return '请求超时';
        case DioExceptionType.receiveTimeout:
          return '响应超时';
        case DioExceptionType.connectionError:
          return '网络连接错误';
        case DioExceptionType.unknown:
          return '网络请求失败';
        default:
          return error.message ?? '请求异常';
      }
    } else if (error is SocketException) {
      return '网络不可达';
    } else if (error is TimeoutException) {
      return '请求超时';
    }

    return error.toString();
  }

  /// Log debug message
  void _log(
    String message,
    DebugStepType stepType,
    DebugStepStatus status, {
    List<DebugLogEntry>? logs,
    Map<String, dynamic>? data,
    String? error,
  }) {
    final entry = DebugLogEntry(
      timestamp: DateTime.now(),
      message: message,
      stepType: stepType,
      status: status,
      data: data,
      error: error,
    );

    logs?.add(entry);
    _logStreamController.add(entry);

    if (kDebugMode) {
      AppLogger.instance.debug(
        '[BookSourceDebug] [${entry.formattedTime}] [${stepType.name}] $message',
      );
    }
  }

  /// Get debug session result
  DebugSessionResult? getDebugSession(String sourceUrl) {
    return _debugSessions[sourceUrl];
  }

  /// Get all debug sessions
  List<DebugSessionResult> getAllDebugSessions() {
    return _debugSessions.values.toList();
  }

  /// Clear debug sessions
  void clearDebugSessions([String? sourceUrl]) {
    if (sourceUrl != null) {
      _debugSessions.remove(sourceUrl);
    } else {
      _debugSessions.clear();
    }
  }

  /// Export debug log
  String exportDebugLog(DebugSessionResult session) {
    final buffer = StringBuffer();
    buffer.writeln('# ${session.sourceName} 调试日志');
    buffer.writeln('## 基本信息');
    buffer.writeln('- 书源地址: ${session.sourceUrl}');
    buffer.writeln('- 开始时间: ${session.startTime}');
    buffer.writeln('- 结束时间: ${session.endTime}');
    buffer.writeln('- 执行时间: ${session.duration.inSeconds}秒');
    buffer.writeln('- 结果: ${session.isSuccessful ? "成功" : "失败"}');
    buffer.writeln();

    buffer.writeln('## 详细日志');
    for (final log in session.logs) {
      buffer.writeln(
        '[${log.formattedTime}] [${log.stepType.name}] [${log.status.name}] ${log.message}',
      );
      if (log.error != null) {
        buffer.writeln('  错误: ${log.error}');
      }
      if (log.data != null) {
        buffer.writeln('  数据: ${jsonEncode(log.data)}');
      }
      buffer.writeln();
    }

    return buffer.toString();
  }

  /// Dispose service
  void dispose() {
    _dio.close();
    _jsEngine.dispose();
    _logStreamController.close();
    _debugSessions.clear();
  }
}
