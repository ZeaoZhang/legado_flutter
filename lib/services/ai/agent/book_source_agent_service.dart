import 'dart:async';
import 'package:langchain/langchain.dart';
import 'package:langchain_openai/langchain_openai.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/ai/agent/book_source_tools.dart';
import 'package:legado_ios/services/ai/agent/book_source_prompts.dart';
import 'package:legado_ios/services/ai/llm_base_url.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart'
    show BaseAgent;
import 'package:legado_ios/utils/logger.dart';

/// LLM 配置
class AgentLlmConfig {
  final String apiKey;
  final String baseUrl;
  final String model;
  final double temperature;

  AgentLlmConfig({
    required this.apiKey,
    String baseUrl = 'https://api.openai.com/v1',
    this.model = 'gpt-4o',
    this.temperature = 0.7,
  }) : baseUrl = normalizeLlmBaseUrl(baseUrl);

  /// 是否有效
  bool get isValid =>
      apiKey.isNotEmpty && baseUrl.isNotEmpty && model.isNotEmpty;
}

class AgentConnectionTestResult {
  final bool success;
  final String? error;

  const AgentConnectionTestResult._({required this.success, this.error});

  const AgentConnectionTestResult.success()
    : this._(success: true);

  const AgentConnectionTestResult.failure(String error)
    : this._(success: false, error: error);
}

/// Agent 执行状态
enum AgentStatus { idle, running, completed, failed }

/// Agent 执行结果
class AgentResult {
  final bool success;
  final BookSource? source;
  final String? error;
  final List<String> logs;
  final List<AgentStep> steps;

  const AgentResult({
    required this.success,
    this.source,
    this.error,
    this.logs = const [],
    this.steps = const [],
  });
}

/// Agent 执行步骤
class AgentStep {
  final String action;
  final String input;
  final String output;
  final DateTime timestamp;

  AgentStep({
    required this.action,
    required this.input,
    required this.output,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

/// 进度回调
typedef AgentProgressCallback = void Function(String step, String message);

/// 书源生成 Agent 服务
///
/// 使用 LangChain.dart 实现的智能书源生成器
/// 支持多轮对话、工具调用、自动修复
class BookSourceAgentService {
  static const Duration _connectionTimeout = Duration(seconds: 30);
  static const Duration _executionTimeout = Duration(minutes: 2);
  static const int _maxAttempts = 3;

  AgentLlmConfig? _config;
  ChatOpenAI? _llm;
  BookSourceTools? _tools;
  AgentExecutor? _executor;

  /// 执行状态
  AgentStatus _status = AgentStatus.idle;
  AgentStatus get status => _status;

  /// 执行日志
  final List<String> _logs = [];
  List<String> get logs => List.unmodifiable(_logs);

  /// 执行步骤
  final List<AgentStep> _steps = [];
  List<AgentStep> get steps => List.unmodifiable(_steps);

  /// 是否已配置
  bool get isConfigured => _config?.isValid ?? false;

  /// 当前配置
  AgentLlmConfig? get config => _config;

  /// 配置 LLM
  void configure(AgentLlmConfig config) {
    _config = config;

    // 创建 ChatOpenAI 实例
    _llm = ChatOpenAI(
      apiKey: config.apiKey,
      baseUrl: config.baseUrl,
      defaultOptions: ChatOpenAIOptions(
        model: config.model,
        temperature: config.temperature,
      ),
    );

    // 创建工具集
    _tools = BookSourceTools();

    // 创建 Agent
    _createAgent();

    AppLogger.instance.info('[BookSourceAgent] 已配置 LLM: ${config.model}');
  }

  /// 创建 Agent
  void _createAgent() {
    if (_llm == null || _tools == null) return;

    final tools = _tools!.getTools();

    // 创建 ToolsAgent
    final agent = ToolsAgent.fromLLMAndTools(
      llm: _llm!,
      tools: tools,
      systemChatMessage: SystemChatMessagePromptTemplate.fromTemplate(
        BaseAgent.escapePromptTemplateLiterals(
          _prefersCompactPrompts
              ? BookSourceAgentPrompts.compactSystemPrompt
              : BookSourceAgentPrompts.systemPrompt,
        ),
      ),
    );

    // 创建执行器
    _executor = AgentExecutor(
      agent: agent,
      maxIterations: 15, // 最大迭代次数
      returnIntermediateSteps: true,
    );

    AppLogger.instance.info('[BookSourceAgent] Agent 创建成功');
  }

  /// 测试连接
  Future<bool> testConnection() async {
    final result = await testConnectionDetailed();
    return result.success;
  }

  Future<AgentConnectionTestResult> testConnectionDetailed() async {
    if (!isConfigured || _llm == null) {
      return const AgentConnectionTestResult.failure('请先配置 API');
    }

    try {
      for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
        try {
          final response = await _llm!
              .invoke(PromptValue.string('只回复 ok'))
              .timeout(_connectionTimeout);
          final connected = response.output.content.isNotEmpty;
          if (connected) {
            return const AgentConnectionTestResult.success();
          }
          return const AgentConnectionTestResult.failure('provider 返回空响应');
        } catch (e) {
          if (!_shouldRetryProviderFailure(e) || attempt == _maxAttempts) {
            rethrow;
          }
          await Future<void>.delayed(Duration(seconds: attempt * 2));
        }
      }
      return const AgentConnectionTestResult.failure('连接测试未返回结果');
    } catch (e) {
      AppLogger.instance.error('[BookSourceAgent] 连接测试失败', e);
      return AgentConnectionTestResult.failure(_sanitizeProviderError(e));
    }
  }

  String _sanitizeProviderError(Object error) {
    var text = error.toString();

    final uriMatch = RegExp(r'"uri":\s*"([^"]+)"').firstMatch(text);
    final codeMatch = RegExp(r'"code":\s*(\d+)').firstMatch(text);
    final messageMatch = RegExp(r'"message":\s*"([^"]*)"').firstMatch(text);
    if (uriMatch != null || codeMatch != null || messageMatch != null) {
      final parts = <String>[];
      if (codeMatch != null) {
        parts.add('HTTP ${codeMatch.group(1)}');
      }
      if (messageMatch != null && messageMatch.group(1)!.isNotEmpty) {
        parts.add(messageMatch.group(1)!);
      }
      if (uriMatch != null) {
        parts.add('uri=${uriMatch.group(1)}');
      }
      text = parts.join(' ');
    }

    text = text
        .replaceAll(RegExp(r'nvapi-[A-Za-z0-9._-]+'), '[REDACTED_API_KEY]')
        .replaceAll(RegExp(r'sk-[A-Za-z0-9._-]+'), '[REDACTED_API_KEY]')
        .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9._-]+'), 'Bearer [REDACTED]');

    return text.length > 500 ? '${text.substring(0, 500)}...' : text;
  }

  /// 生成书源
  Future<AgentResult> generateSource(
    String websiteUrl, {
    AgentProgressCallback? onProgress,
  }) async {
    if (!isConfigured || _executor == null) {
      return const AgentResult(success: false, error: '请先配置 LLM API');
    }

    _status = AgentStatus.running;
    _logs.clear();
    _steps.clear();

    void log(String message) {
      _logs.add(message);
      AppLogger.instance.info('[BookSourceAgent] $message');
    }

    void progress(String step, String message) {
      log('[$step] $message');
      onProgress?.call(step, message);
    }

    try {
      progress('开始', '正在分析网站: $websiteUrl');

      // 构建用户提示
      final userPrompt = BookSourceAgentPrompts.generateSourcePrompt(
        websiteUrl,
      );

      // 执行 Agent
      final result = await _invokeWithRetry({'input': userPrompt});

      // 解析结果
      final output = result['output'] as String;
      final intermediateSteps =
          result['intermediateSteps'] as List<dynamic>? ?? [];

      // 记录步骤
      for (final step in intermediateSteps) {
        if (step is AgentStep) {
          _steps.add(step);
        }
      }

      progress('完成', '生成完成，正在解析结果...');

      // 尝试从输出中提取 BookSource
      final source = _extractBookSource(output);

      if (source != null) {
        _status = AgentStatus.completed;
        progress('成功', '书源生成成功: ${source.bookSourceName}');

        return AgentResult(
          success: true,
          source: source,
          logs: List.from(_logs),
          steps: List.from(_steps),
        );
      } else {
        _status = AgentStatus.failed;
        return AgentResult(
          success: false,
          error: '无法从 Agent 输出中提取书源 JSON',
          logs: List.from(_logs),
          steps: List.from(_steps),
        );
      }
    } on TimeoutException catch (e, stackTrace) {
      _status = AgentStatus.failed;
      AppLogger.instance.error('[BookSourceAgent] 生成超时', e, stackTrace);

      return AgentResult(
        success: false,
        error: 'Agent 执行超时（${_executionTimeout.inSeconds} 秒）',
        logs: List.from(_logs),
        steps: List.from(_steps),
      );
    } catch (e, stackTrace) {
      _status = AgentStatus.failed;
      AppLogger.instance.error('[BookSourceAgent] 生成失败', e, stackTrace);

      return AgentResult(
        success: false,
        error: e.toString(),
        logs: List.from(_logs),
        steps: List.from(_steps),
      );
    }
  }

  /// 修复书源
  Future<AgentResult> fixSource(
    BookSource source,
    String errorMessage, {
    AgentProgressCallback? onProgress,
  }) async {
    if (!isConfigured || _executor == null) {
      return const AgentResult(success: false, error: '请先配置 LLM API');
    }

    _status = AgentStatus.running;

    void log(String message) {
      _logs.add(message);
      AppLogger.instance.info('[BookSourceAgent] $message');
    }

    void progress(String step, String message) {
      log('[$step] $message');
      onProgress?.call(step, message);
    }

    try {
      progress('开始修复', '正在分析错误: $errorMessage');

      // 构建修复提示
      final userPrompt = BookSourceAgentPrompts.fixSourcePrompt(
        source,
        errorMessage,
      );

      // 执行 Agent
      final result = await _invokeWithRetry({'input': userPrompt});

      final output = result['output'] as String;

      progress('完成', '修复完成，正在解析结果...');

      // 尝试从输出中提取 BookSource
      final fixedSource = _extractBookSource(output);

      if (fixedSource != null) {
        _status = AgentStatus.completed;
        progress('成功', '书源修复成功');

        return AgentResult(
          success: true,
          source: fixedSource,
          logs: List.from(_logs),
          steps: List.from(_steps),
        );
      } else {
        _status = AgentStatus.failed;
        return AgentResult(
          success: false,
          error: '无法从 Agent 输出中提取修复后的书源',
          logs: List.from(_logs),
          steps: List.from(_steps),
        );
      }
    } on TimeoutException catch (e, stackTrace) {
      _status = AgentStatus.failed;
      AppLogger.instance.error('[BookSourceAgent] 修复超时', e, stackTrace);

      return AgentResult(
        success: false,
        error: 'Agent 执行超时（${_executionTimeout.inSeconds} 秒）',
        logs: List.from(_logs),
        steps: List.from(_steps),
      );
    } catch (e, stackTrace) {
      _status = AgentStatus.failed;
      AppLogger.instance.error('[BookSourceAgent] 修复失败', e, stackTrace);

      return AgentResult(
        success: false,
        error: e.toString(),
        logs: List.from(_logs),
        steps: List.from(_steps),
      );
    }
  }

  /// 从 Agent 输出中提取 BookSource
  BookSource? _extractBookSource(String output) {
    try {
      // 尝试直接解析
      final json = _parseJsonFromText(output);
      if (json != null) {
        return BookSource.fromJson(json);
      }
      return null;
    } catch (e) {
      AppLogger.instance.error('[BookSourceAgent] 解析 BookSource 失败', e);
      return null;
    }
  }

  /// 从文本中提取 JSON
  Map<String, dynamic>? _parseJsonFromText(String text) {
    // 尝试提取 JSON 代码块
    final jsonPattern = RegExp(r'```json\s*([\s\S]*?)\s*```');
    final match = jsonPattern.firstMatch(text);
    if (match != null) {
      try {
        return _parseJson(match.group(1)!);
      } catch (_) {}
    }

    // 尝试提取 { } 块
    final braceStart = text.indexOf('{');
    final braceEnd = text.lastIndexOf('}');
    if (braceStart != -1 && braceEnd > braceStart) {
      try {
        return _parseJson(text.substring(braceStart, braceEnd + 1));
      } catch (_) {}
    }

    return null;
  }

  /// 解析 JSON
  Map<String, dynamic>? _parseJson(String jsonStr) {
    try {
      final dynamic decoded = jsonStr;
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      // 使用 dart:convert
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 清除缓存
  void clearCache() {
    _tools?.clearCache();
    _logs.clear();
    _steps.clear();
    _status = AgentStatus.idle;
  }

  /// 清除配置
  void clearConfig() {
    _config = null;
    _llm = null;
    _executor = null;
    clearCache();
  }

  bool get _prefersCompactPrompts =>
      _config?.baseUrl.contains('integrate.api.nvidia.com') ?? false;

  bool _shouldRetryProviderFailure(Object error) {
    final message = error.toString();
    return message.contains('"code": 504') ||
        message.contains('504 Gateway Timeout') ||
        message.contains('Operation timed out') ||
        message.contains('SocketException') ||
        message.contains('Connection closed before full header was received');
  }

  Future<Map<String, dynamic>> _invokeWithRetry(
    Map<String, dynamic> input,
  ) async {
    Object? lastError;

    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      try {
        return await _executor!.invoke(input).timeout(_executionTimeout);
      } catch (e) {
        lastError = e;
        if (!_shouldRetryProviderFailure(e) || attempt == _maxAttempts) {
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }

    throw StateError('Agent 调用失败: $lastError');
  }
}
