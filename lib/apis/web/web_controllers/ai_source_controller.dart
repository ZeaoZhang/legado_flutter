import 'dart:convert';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/ai/agent/book_source_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/multi_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// AI 书源生成器控制器
///
/// 使用 LangChain Agent 实现智能书源生成
/// 支持单 Agent 模式和多 Agent 协作模式
class AiSourceWebController {
  final BookSourceRepository _bookSourceRepository;
  final RssSourceRepository _rssSourceRepository;
  final BookSourceAgentService _agentService;

  /// 多 Agent 服务（懒加载）
  MultiAgentSourceService? _multiAgentService;

  AiSourceWebController({BookSourceRepository? bookSourceRepository})
    : _bookSourceRepository = bookSourceRepository ?? BookSourceRepository(),
      _rssSourceRepository = RssSourceRepository.instance,
      _agentService = BookSourceAgentService();

  /// 配置 LLM API
  /// POST /api/ai/config
  Future<ApiResponse<dynamic>> configureApi(String? body) async {
    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final apiKey = data['apiKey'] as String?;
      final baseUrl = data['baseUrl'] as String?;
      final model = data['model'] as String?;

      if (apiKey == null || apiKey.isEmpty) {
        return ApiResponse.badRequest('apiKey 不能为空');
      }

      final config = AgentLlmConfig(
        apiKey: apiKey,
        baseUrl: baseUrl ?? 'https://api.openai.com/v1',
        model: model ?? 'gpt-4o',
      );

      _agentService.configure(config);

      return ApiResponse.success({
        'configured': true,
        'model': config.model,
        'baseUrl': config.baseUrl,
      });
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 配置 API 失败', e);
      return ApiResponse.error('配置失败: $e');
    }
  }

  /// 获取当前配置状态
  /// GET /api/ai/config
  Future<ApiResponse<dynamic>> getConfigStatus() async {
    final configured = _agentService.isConfigured;
    final config = _agentService.config;

    return ApiResponse.success({
      'configured': configured,
      'model': config?.model,
      'baseUrl': config?.baseUrl,
    });
  }

  /// 测试 LLM 连接
  /// POST /api/ai/test
  Future<ApiResponse<dynamic>> testConnection() async {
    if (!_agentService.isConfigured) {
      return ApiResponse.badRequest('请先配置 API');
    }

    try {
      final result = await _agentService.testConnectionDetailed();
      if (result.success) {
        return ApiResponse.success({'success': true, 'message': '连接成功'});
      } else {
        final error = result.error ?? '未知 provider 错误';
        return ApiResponse.error(
          '连接失败: $error',
          data: {'success': false, 'error': error},
        );
      }
    } catch (e) {
      return ApiResponse.error('连接测试失败: $e');
    }
  }

  /// 生成书源
  /// POST /api/ai/generate
  Future<ApiResponse<dynamic>> generateSource(String? body) async {
    if (!_agentService.isConfigured) {
      return ApiResponse.badRequest('请先配置 API');
    }

    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final websiteUrl = data['url'] as String?;

      if (websiteUrl == null || websiteUrl.isEmpty) {
        return ApiResponse.badRequest('url 不能为空');
      }

      AppLogger.instance.info('[AiSourceController] 开始生成书源: $websiteUrl');

      final result = await _agentService.generateSource(
        websiteUrl,
        onProgress: (step, message) {
          AppLogger.instance.debug('[AiSourceController] $step: $message');
        },
      );

      if (result.success && result.source != null) {
        return ApiResponse.success({
          'success': true,
          'source': result.source!.toJson(),
          'logs': result.logs,
          'steps': result.steps
              .map(
                (s) => {
                  'action': s.action,
                  'input': s.input,
                  'output': s.output,
                },
              )
              .toList(),
        });
      } else {
        return ApiResponse.error(result.error ?? '生成失败');
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 生成书源失败', e);
      return ApiResponse.error('生成失败: $e');
    }
  }

  /// 修复书源
  /// POST /api/ai/fix
  Future<ApiResponse<dynamic>> fixSource(String? body) async {
    if (!_agentService.isConfigured) {
      return ApiResponse.badRequest('请先配置 API');
    }

    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final sourceJson = data['source'] as Map<String, dynamic>?;
      final errorMessage = data['error'] as String?;

      if (sourceJson == null) {
        return ApiResponse.badRequest('source 不能为空');
      }

      if (errorMessage == null || errorMessage.isEmpty) {
        return ApiResponse.badRequest('error 不能为空');
      }

      final source = BookSource.fromJson(sourceJson);

      AppLogger.instance.info(
        '[AiSourceController] 开始修复书源: ${source.bookSourceName}',
      );

      final result = await _agentService.fixSource(
        source,
        errorMessage,
        onProgress: (step, message) {
          AppLogger.instance.debug('[AiSourceController] $step: $message');
        },
      );

      if (result.success && result.source != null) {
        return ApiResponse.success({
          'success': true,
          'source': result.source!.toJson(),
          'logs': result.logs,
        });
      } else {
        return ApiResponse.error(result.error ?? '修复失败');
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 修复书源失败', e);
      return ApiResponse.error('修复失败: $e');
    }
  }

  /// 导入生成的书源
  /// POST /api/ai/import
  Future<ApiResponse<dynamic>> importSource(String? body) async {
    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final sourceJson = data['source'] as Map<String, dynamic>?;

      if (sourceJson == null) {
        return ApiResponse.badRequest('source 不能为空');
      }

      final source = BookSource.fromJson(sourceJson);

      // 检查是否已存在
      final existing = await _bookSourceRepository.getBookSourceByUrl(
        source.bookSourceUrl,
      );

      // 使用 insertOrUpdate 方法（会自动处理已存在的情况）
      await _bookSourceRepository.insertOrUpdateBookSource(source);
      final message = existing != null ? '书源已更新' : '书源已导入';
      AppLogger.instance.info(
        '[AiSourceController] $message: ${source.bookSourceName}',
      );

      return ApiResponse.success({
        'success': true,
        'message': existing != null ? '书源已更新' : '书源已导入',
        'sourceUrl': source.bookSourceUrl,
      });
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 导入书源失败', e);
      return ApiResponse.error('导入失败: $e');
    }
  }

  // ============ 多 Agent 模式 API ============

  /// 配置多 Agent 服务
  /// POST /api/ai/multi-agent/config
  Future<ApiResponse<dynamic>> configureMultiAgent(String? body) async {
    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final apiKey = data['apiKey'] as String?;
      final baseUrl = data['baseUrl'] as String?;
      final model = data['model'] as String?;

      if (apiKey == null || apiKey.isEmpty) {
        return ApiResponse.badRequest('apiKey 不能为空');
      }

      final config = LLMConfig(
        apiKey: apiKey,
        baseUrl: baseUrl ?? 'https://api.openai.com/v1',
        model: model ?? 'gpt-4o',
      );

      _multiAgentService = MultiAgentSourceService(llmConfig: config);

      return ApiResponse.success({
        'configured': true,
        'mode': 'multi-agent',
        'model': config.model,
        'baseUrl': config.baseUrl,
      });
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 配置多 Agent 服务失败', e);
      return ApiResponse.error('配置失败: $e');
    }
  }

  /// 使用多 Agent 生成书源
  /// POST /api/ai/multi-agent/generate
  Future<ApiResponse<dynamic>> generateSourceMultiAgent(String? body) async {
    if (_multiAgentService == null) {
      return ApiResponse.badRequest('请先配置多 Agent 服务');
    }

    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final websiteUrl = data['url'] as String?;
      final testKeyword = data['testKeyword'] as String?;

      if (websiteUrl == null || websiteUrl.isEmpty) {
        return ApiResponse.badRequest('url 不能为空');
      }

      AppLogger.instance.info('[AiSourceController] 多 Agent 生成书源: $websiteUrl');

      final result = await _multiAgentService!.generateBookSource(
        url: websiteUrl,
        testKeyword: testKeyword,
      );

      if (result.success && result.source != null) {
        return ApiResponse.success({
          'success': true,
          'mode': 'multi-agent',
          'source': result.source,
          'report': result.report,
        });
      } else {
        return ApiResponse.error(result.error ?? '生成失败');
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 多 Agent 生成书源失败', e);
      return ApiResponse.error('生成失败: $e');
    }
  }

  /// 使用多 Agent 生成 RSS 源
  /// POST /api/ai/multi-agent/generate-rss
  Future<ApiResponse<dynamic>> generateRssSourceMultiAgent(String? body) async {
    if (_multiAgentService == null) {
      return ApiResponse.badRequest('请先配置多 Agent 服务');
    }

    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final websiteUrl = data['url'] as String?;

      if (websiteUrl == null || websiteUrl.isEmpty) {
        return ApiResponse.badRequest('url 不能为空');
      }

      AppLogger.instance.info(
        '[AiSourceController] 多 Agent 生成 RSS 源: $websiteUrl',
      );

      final result = await _multiAgentService!.generateRssSource(
        url: websiteUrl,
      );

      if (result.success && result.source != null) {
        return ApiResponse.success({
          'success': true,
          'mode': 'multi-agent',
          'source': result.source,
          'report': result.report,
        });
      } else {
        return ApiResponse.error(result.error ?? '生成失败');
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 多 Agent 生成 RSS 源失败', e);
      return ApiResponse.error('生成失败: $e');
    }
  }

  /// 使用多 Agent 修复源
  /// POST /api/ai/multi-agent/fix
  Future<ApiResponse<dynamic>> fixSourceMultiAgent(String? body) async {
    if (_multiAgentService == null) {
      return ApiResponse.badRequest('请先配置多 Agent 服务');
    }

    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final sourceJson = data['source'] as Map<String, dynamic>?;
      final errorMessage = data['error'] as String?;
      final sourceTypeStr = data['sourceType'] as String? ?? 'book';

      if (sourceJson == null) {
        return ApiResponse.badRequest('source 不能为空');
      }

      if (errorMessage == null || errorMessage.isEmpty) {
        return ApiResponse.badRequest('error 不能为空');
      }

      final sourceType = sourceTypeStr == 'rss'
          ? SourceType.rss
          : SourceType.book;

      AppLogger.instance.info('[AiSourceController] 多 Agent 修复源');

      final result = await _multiAgentService!.fixSource(
        source: sourceJson,
        error: errorMessage,
        sourceType: sourceType,
      );

      if (result.success && result.source != null) {
        return ApiResponse.success({
          'success': true,
          'mode': 'multi-agent',
          'source': result.source,
          'report': result.report,
        });
      } else {
        return ApiResponse.error(result.error ?? '修复失败');
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 多 Agent 修复源失败', e);
      return ApiResponse.error('修复失败: $e');
    }
  }

  /// 导入 RSS 源
  /// POST /api/ai/import-rss
  Future<ApiResponse<dynamic>> importRssSource(String? body) async {
    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final sourceJson = data['source'] as Map<String, dynamic>?;

      if (sourceJson == null) {
        return ApiResponse.badRequest('source 不能为空');
      }

      final source = RssSource.fromJson(sourceJson);

      // 检查是否已存在
      final existing = await _rssSourceRepository.getSourceByUrl(
        source.sourceUrl,
      );

      // 插入或更新
      await _rssSourceRepository.insertOrUpdate(source);
      final message = existing != null ? 'RSS源已更新' : 'RSS源已导入';
      AppLogger.instance.info(
        '[AiSourceController] $message: ${source.sourceName}',
      );

      return ApiResponse.success({
        'success': true,
        'message': message,
        'sourceUrl': source.sourceUrl,
      });
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 导入 RSS 源失败', e);
      return ApiResponse.error('导入失败: $e');
    }
  }

  /// 测试书源
  /// POST /api/ai/test-source
  Future<ApiResponse<dynamic>> testSource(String? body) async {
    try {
      if (body == null || body.isEmpty) {
        return ApiResponse.badRequest('请求体不能为空');
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final sourceJson = data['source'] as Map<String, dynamic>?;
      final keyword = data['keyword'] as String? ?? '斗破苍穹';

      if (sourceJson == null) {
        return ApiResponse.badRequest('source 不能为空');
      }

      final source = BookSource.fromJson(sourceJson);
      AppLogger.instance.info(
        '[AiSourceController] 测试书源: ${source.bookSourceName}',
      );

      final debugService = BookSourceDebugService.instance;
      final result = await debugService.startDebugSession(
        source,
        customInput: keyword,
        config: const DebugConfig(timeout: Duration(seconds: 30)),
      );

      if (result.isSuccessful) {
        return ApiResponse.success({
          'success': true,
          'message': '测试通过',
          'duration': result.duration.inMilliseconds,
        });
      } else {
        // 找出失败的步骤
        final failedLogs = result.logs
            .where((l) => l.status == DebugStepStatus.failed)
            .toList();
        final errorMsg = failedLogs.isNotEmpty
            ? failedLogs.first.message
            : '测试失败';

        return ApiResponse.success({
          'success': false,
          'error': errorMsg,
          'logs': result.logs
              .map(
                (l) => {
                  'step': l.stepType.name,
                  'status': l.status.name,
                  'message': l.message,
                },
              )
              .toList(),
        });
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceController] 测试书源失败', e);
      return ApiResponse.error('测试失败: $e');
    }
  }

  /// 获取生成进度（SSE 流）
  /// GET /api/ai/multi-agent/progress
  Stream<GenerationProgress>? getProgressStream() {
    return _multiAgentService?.progressStream;
  }

  /// 取消当前生成任务
  /// POST /api/ai/multi-agent/cancel
  Future<ApiResponse<dynamic>> cancelGeneration() async {
    if (_multiAgentService == null) {
      return ApiResponse.badRequest('多 Agent 服务未配置');
    }

    _multiAgentService!.cancelGeneration();
    return ApiResponse.success({'cancelled': true});
  }
}
