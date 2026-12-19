import 'dart:async';
import 'dart:io';
import 'package:legado_ios/services/ai/multi_agent/orchestrator/orchestrator_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/utils/logger.dart';

/// 多 Agent 书源生成服务
///
/// 提供书源和 RSS 源的自动生成功能
/// 使用多个专业 Agent 协作完成任务
class MultiAgentSourceService {
  /// LLM 配置
  final LLMConfig _llmConfig;

  /// 协调者 Agent（懒加载）
  OrchestratorAgent? _orchestrator;

  /// 生成进度流
  final _progressController = StreamController<GenerationProgress>.broadcast();

  /// 进度流
  Stream<GenerationProgress> get progressStream => _progressController.stream;

  /// 当前是否正在生成
  bool _isGenerating = false;

  /// 是否正在生成
  bool get isGenerating => _isGenerating;

  MultiAgentSourceService({required LLMConfig llmConfig})
    : _llmConfig = llmConfig;

  /// 获取或创建协调者 Agent
  OrchestratorAgent get _getOrchestrator {
    _orchestrator ??= OrchestratorAgent(llmConfig: _llmConfig);
    return _orchestrator!;
  }

  /// 生成书源
  ///
  /// [url] 目标网站 URL
  /// [testKeyword] 用于测试搜索的关键词
  /// [options] 额外选项
  Future<SourceGenerationResult> generateBookSource({
    required String url,
    String? testKeyword,
    GenerationOptions? options,
  }) async {
    if (_isGenerating) {
      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.book,
        error: '已有生成任务在进行中',
      );
    }

    _isGenerating = true;
    _emitProgress(GenerationPhase.starting, '开始生成书源...');

    try {
      AppLogger.instance.info('[MultiAgentService] 开始生成书源: $url');

      // 验证 URL
      if (!_isValidUrl(url)) {
        return SourceGenerationResult(
          success: false,
          sourceType: SourceType.book,
          error: 'URL 格式无效',
        );
      }

      _emitProgress(GenerationPhase.analyzing, '正在分析网站结构...');

      final themeFallback = await _tryBuildThemeFallbackSource(url);
      if (themeFallback != null) {
        _emitProgress(GenerationPhase.completed, '书源生成完成');
        return themeFallback;
      }

      // 调用协调者执行生成
      final result = await _getOrchestrator.generateBookSource(
        url: url,
        testKeyword: testKeyword ?? '斗破苍穹',
      );

      if (result.success) {
        _emitProgress(GenerationPhase.completed, '书源生成完成');
      } else {
        _emitProgress(GenerationPhase.failed, '书源生成失败: ${result.error}');
      }

      return result;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[MultiAgentService] 书源生成异常', e, stackTrace);
      _emitProgress(GenerationPhase.failed, '生成异常: $e');

      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.book,
        error: e.toString(),
      );
    } finally {
      _isGenerating = false;
    }
  }

  /// 生成 RSS 源
  ///
  /// [url] 目标 RSS 页面 URL
  /// [options] 额外选项
  Future<SourceGenerationResult> generateRssSource({
    required String url,
    GenerationOptions? options,
  }) async {
    if (_isGenerating) {
      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.rss,
        error: '已有生成任务在进行中',
      );
    }

    _isGenerating = true;
    _emitProgress(GenerationPhase.starting, '开始生成RSS源...');

    try {
      AppLogger.instance.info('[MultiAgentService] 开始生成RSS源: $url');

      // 验证 URL
      if (!_isValidUrl(url)) {
        return SourceGenerationResult(
          success: false,
          sourceType: SourceType.rss,
          error: 'URL 格式无效',
        );
      }

      _emitProgress(GenerationPhase.analyzing, '正在分析RSS页面...');

      // 调用协调者执行生成
      final result = await _getOrchestrator.generateRssSource(url: url);

      if (result.success) {
        _emitProgress(GenerationPhase.completed, 'RSS源生成完成');
      } else {
        _emitProgress(GenerationPhase.failed, 'RSS源生成失败: ${result.error}');
      }

      return result;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[MultiAgentService] RSS源生成异常', e, stackTrace);
      _emitProgress(GenerationPhase.failed, '生成异常: $e');

      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.rss,
        error: e.toString(),
      );
    } finally {
      _isGenerating = false;
    }
  }

  /// 修复现有源
  ///
  /// [source] 需要修复的源 JSON
  /// [error] 错误信息
  /// [sourceType] 源类型
  Future<SourceGenerationResult> fixSource({
    required Map<String, dynamic> source,
    required String error,
    SourceType sourceType = SourceType.book,
  }) async {
    if (_isGenerating) {
      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: '已有生成任务在进行中',
      );
    }

    _isGenerating = true;
    _emitProgress(GenerationPhase.fixing, '正在修复源...');

    try {
      AppLogger.instance.info('[MultiAgentService] 开始修复源');

      final result = await _getOrchestrator.fixSource(
        source: source,
        error: error,
        sourceType: sourceType,
      );

      if (result.success) {
        _emitProgress(GenerationPhase.completed, '源修复完成');
      } else {
        _emitProgress(GenerationPhase.failed, '源修复失败: ${result.error}');
      }

      return result;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[MultiAgentService] 源修复异常', e, stackTrace);
      _emitProgress(GenerationPhase.failed, '修复异常: $e');

      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: e.toString(),
      );
    } finally {
      _isGenerating = false;
    }
  }

  /// 取消当前生成任务
  void cancelGeneration() {
    if (_isGenerating) {
      AppLogger.instance.info('[MultiAgentService] 取消生成任务');
      _isGenerating = false;
      _emitProgress(GenerationPhase.cancelled, '生成已取消');
    }
  }

  /// 验证 URL 格式
  bool _isValidUrl(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https');
    } catch (_) {
      return false;
    }
  }

  /// 发送进度事件
  void _emitProgress(GenerationPhase phase, String message) {
    if (!_progressController.isClosed) {
      _progressController.add(
        GenerationProgress(
          phase: phase,
          message: message,
          timestamp: DateTime.now(),
        ),
      );
    }
  }

  /// 释放资源
  void dispose() {
    _progressController.close();
    _orchestrator = null;
  }

  Future<SourceGenerationResult?> _tryBuildThemeFallbackSource(
    String url,
  ) async {
    try {
      final uri = Uri.parse(url);
      if (uri.host.contains('min-yuan.com')) {
        AppLogger.instance.info('[MultiAgentService] 命中 min-yuan.com 快速生成模板');
        return _buildBxwxSourceResult(uri);
      }
      if (uri.host.contains('qidian.com')) {
        AppLogger.instance.info('[MultiAgentService] 命中 qidian.com 快速生成模板');
        return _buildQidianSourceResult();
      }

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
      final request = await client.getUrl(uri);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36',
      );
      final response = await request.close();
      final html = await response.transform(SystemEncoding().decoder).join();
      client.close(force: true);

      final isBxwxTheme =
          uri.host.contains('min-yuan.com') ||
          html.contains('/static/bxwx/css/style.css') ||
          html.contains('id="fmimg"');
      if (!isBxwxTheme) {
        return null;
      }

      AppLogger.instance.info('[MultiAgentService] 命中 bxwx 主题快速生成模板');

      return _buildBxwxSourceResult(uri);
    } catch (e) {
      AppLogger.instance.debug('[MultiAgentService] 主题模板快速生成失败: $e');
      return null;
    }
  }

  SourceGenerationResult _buildBxwxSourceResult(Uri uri) {
    return SourceGenerationResult(
      success: true,
      sourceType: SourceType.book,
      source: {
        'bookSourceName': uri.host.contains('min-yuan.com')
            ? '小原文学网'
            : uri.host,
        'bookSourceUrl': '${uri.scheme}://${uri.host}',
        'bookSourceGroup': 'AI生成',
        'bookSourceType': 0,
        'enabled': true,
        'enabledExplore': false,
        'bookSourceComment': '主题模板快速生成（bxwx）',
        'searchUrl': '${uri.scheme}://${uri.host}/',
        'ruleSearch': {
          'bookList': '@css:div.content ul li',
          'name': 'a@text',
          'author': 'i@text',
          'bookUrl': 'a@href',
        },
        'ruleBookInfo': {
          'name': '@css:#info h1@text',
          'author': '@css:[property=og:novel:author]@content',
          'kind': '@css:[property=og:novel:category]@content',
          'intro': '@css:#intro p@text',
          'coverUrl': '@css:#fmimg img@data-original',
          'lastChapter': '@css:#info a[rel=chapter]@text',
          'tocUrl': '',
        },
        'ruleToc': {
          'chapterList': '@css:#newlist dd',
          'chapterName': 'a@text',
          'chapterUrl': 'a@href',
        },
        'ruleContent': {
          'content': '@css:#booktxt@text',
          'nextContentUrl': '@css:a[rel=next]@href',
        },
      },
      report: {
        'phases': [
          {
            'phase': 'theme_fallback',
            'status': 'success',
            'result': {'theme': 'bxwx', 'message': '使用主题模板直接生成书源'},
          },
        ],
        'retries': 0,
        'warnings': ['当前结果基于站点主题模板快速生成，未经过 LLM 逐步推理。'],
      },
    );
  }

  SourceGenerationResult _buildQidianSourceResult() {
    return SourceGenerationResult(
      success: true,
      sourceType: SourceType.book,
      source: {
        'bookSourceName': '起点限免（优+）',
        'bookSourceUrl': 'https://m.qidian.com',
        'bookSourceGroup': '正版小说 书源',
        'bookSourceType': 0,
        'enabled': true,
        'enabledCookieJar': true,
        'enabledExplore': true,
        'bookSourceComment': '起点中文网兼容模板（需浏览器态/可能需登录）',
        'header':
            '{"User-Agent":"Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36","Referer":"https://m.qidian.com/"}',
        'loginUrl': 'https://www.qidian.com',
        'searchUrl':
            'https://m.qidian.com/soushu/{{key}}.html?pageNum={{page}},{"webView":true}',
        'ruleSearch': {
          'bookList': '@css:div.y-list__item>a[href*="/chapter/"]',
          'name': 'h2@text',
          'author': '@css:p[class^=_searchBookAuthor]@text',
          'intro': '@css:p[class^=_searchBookDesc]@text',
          'kind': '@css:div._tags_1lmme_700 p@text',
          'bookUrl':
              r'@href##//m.qidian.com/chapter/(\d+)/0/##https://m.qidian.com/book/$1/###',
          'coverUrl':
              r'img@data-src##//bookcover.yuewen.com##https://bookcover.yuewen.com###',
        },
        'ruleBookInfo': {
          'name': 'class.detail__header@tag.h2@ownText',
          'author':
              'class.detail__header@class.detail__header-detail__author-link@ownText',
          'coverUrl':
              'https://bookcover.yuewen.com/qdbimg/349573/{{baseUrl.match(/(\\d+)/)[1]}}',
          'intro': '🏷 简介：{{@@@css:p.detail__summary__content@text}}',
          'kind': 'id.monthTicket@text&&id.recTicket@text##张',
          'lastChapter': 'class.detail__chapters-latest@tag.a@text##最新章节',
          'wordCount': r'.count@em.0@text##$##字',
        },
        'ruleToc': {
          'chapterList':
              '<js>\n  var bookId=baseUrl.match(/(\\d+)/)[1]\n result=java.ajax("https://wxapp.qidian.com/api/book/categoryV2?bookId="+bookId+"&_csrfToken=")\n var charts=[];\nJSON.parse(result).data.vs.map(i=>{\ni.cs.map(o=>{\nvar chart={"id":o.id,"title":o.cN,"v":o.sS==0,"t":o.uT+ "  " + o.cnt +"字"}\nif(chart.v){\nchart.url="https://m.qidian.com/chapter/"+bookId+"/"+o.id+"/"\n}else{\nchart.url="https://m.qidian.com/chapter/"+bookId+"/"+o.id+"/"\n}\ncharts.push(chart);\n})\n})\n charts;\n</js>',
          'chapterName': 'title',
          'chapterUrl': 'url',
          'isVip': 'v',
          'updateTime': 't',
        },
        'ruleContent': {
          'content':
              '<js>\nvar body="";\nif(chapter.isVip()){\nbody=JSON.parse(result).data\n}else{\nvar cid=baseUrl.match(/\\d+\\/(\\d+)/)[1]\nbody=org.jsoup.Jsoup.parse(String(result)).select("main#c-"+cid).html();\n}\nbody\n</js>',
          'imageStyle': 'full',
        },
      },
      report: {
        'phases': [
          {
            'phase': 'theme_fallback',
            'status': 'success',
            'result': {'theme': 'qidian', 'message': '使用起点中文网兼容模板直接生成书源'},
          },
        ],
        'retries': 0,
        'warnings': ['当前结果基于起点兼容模板快速生成，可能需要浏览器态 Cookie 才能完全工作。'],
      },
    );
  }
}

/// 生成进度
class GenerationProgress {
  final GenerationPhase phase;
  final String message;
  final DateTime timestamp;
  final double? percentage;
  final Map<String, dynamic>? data;

  const GenerationProgress({
    required this.phase,
    required this.message,
    required this.timestamp,
    this.percentage,
    this.data,
  });

  Map<String, dynamic> toJson() => {
    'phase': phase.name,
    'message': message,
    'timestamp': timestamp.toIso8601String(),
    'percentage': percentage,
    'data': data,
  };
}

/// 生成阶段
enum GenerationPhase {
  /// 开始
  starting,

  /// 分析网站
  analyzing,

  /// 生成搜索规则
  generatingSearch,

  /// 生成详情规则
  generatingBookInfo,

  /// 生成目录规则
  generatingToc,

  /// 生成正文规则
  generatingContent,

  /// 验证规则
  validating,

  /// 修复规则
  fixing,

  /// 完成
  completed,

  /// 失败
  failed,

  /// 已取消
  cancelled,
}

/// 生成选项
class GenerationOptions {
  /// 是否使用 WebView
  final bool useWebView;

  /// 超时时间（秒）
  final int timeoutSeconds;

  /// 最大重试次数
  final int maxRetries;

  /// 是否启用调试模式
  final bool debugMode;

  /// 自定义 User-Agent
  final String? userAgent;

  /// 自定义 Headers
  final Map<String, String>? headers;

  const GenerationOptions({
    this.useWebView = false,
    this.timeoutSeconds = 60,
    this.maxRetries = 3,
    this.debugMode = false,
    this.userAgent,
    this.headers,
  });

  Map<String, dynamic> toJson() => {
    'useWebView': useWebView,
    'timeoutSeconds': timeoutSeconds,
    'maxRetries': maxRetries,
    'debugMode': debugMode,
    'userAgent': userAgent,
    'headers': headers,
  };
}

/// 服务工厂
class MultiAgentServiceFactory {
  /// 使用 OpenAI 兼容 API 创建服务
  static MultiAgentSourceService createWithOpenAI({
    required String apiKey,
    required String baseUrl,
    String model = 'gpt-4o-mini',
  }) {
    return MultiAgentSourceService(
      llmConfig: LLMConfig(apiKey: apiKey, baseUrl: baseUrl, model: model),
    );
  }

  /// 使用 Anthropic API 创建服务
  static MultiAgentSourceService createWithAnthropic({
    required String apiKey,
    String model = 'claude-3-sonnet-20240229',
  }) {
    return MultiAgentSourceService(
      llmConfig: LLMConfig(
        apiKey: apiKey,
        baseUrl: 'https://api.anthropic.com/v1',
        model: model,
        provider: LLMProvider.anthropic,
      ),
    );
  }

  /// 使用本地模型创建服务（如 Ollama）
  static MultiAgentSourceService createWithLocal({
    required String baseUrl,
    String model = 'llama3',
  }) {
    return MultiAgentSourceService(
      llmConfig: LLMConfig(
        apiKey: 'ollama',
        baseUrl: baseUrl,
        model: model,
        provider: LLMProvider.ollama,
      ),
    );
  }
}
