import 'dart:async';
import 'package:langchain/langchain.dart' hide AgentAction;
import 'package:langchain_openai/langchain_openai.dart';
import 'package:legado_ios/services/ai/llm_base_url.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_message.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/utils/logger.dart';

/// LLM 配置（别名，保持兼容）
typedef LLMConfig = LlmConfig;

/// LLM 提供商
enum LLMProvider { openai, anthropic, ollama }

/// LLM 配置
class LlmConfig {
  final String apiKey;
  final String baseUrl;
  final String model;
  final double temperature;
  final LLMProvider provider;

  LlmConfig({
    required this.apiKey,
    String baseUrl = 'https://api.openai.com/v1',
    this.model = 'gpt-4o',
    this.temperature = 0.7,
    this.provider = LLMProvider.openai,
  }) : baseUrl = normalizeLlmBaseUrl(baseUrl);

  bool get isValid =>
      apiKey.isNotEmpty && baseUrl.isNotEmpty && model.isNotEmpty;

  /// 创建 ChatOpenAI 实例
  ChatOpenAI createChatModel() {
    return ChatOpenAI(
      apiKey: apiKey,
      baseUrl: baseUrl,
      defaultOptions: ChatOpenAIOptions(model: model, temperature: temperature),
    );
  }
}

/// Agent 执行结果
class AgentResult {
  final bool success;
  final dynamic data;
  final String? error;
  final List<AgentStep> steps;
  final Duration executionTime;

  const AgentResult({
    required this.success,
    this.data,
    this.error,
    this.steps = const [],
    this.executionTime = Duration.zero,
  });

  factory AgentResult.success(
    dynamic data, {
    List<AgentStep>? steps,
    Duration? time,
  }) {
    return AgentResult(
      success: true,
      data: data,
      steps: steps ?? [],
      executionTime: time ?? Duration.zero,
    );
  }

  factory AgentResult.failure(
    String error, {
    List<AgentStep>? steps,
    Duration? time,
  }) {
    return AgentResult(
      success: false,
      error: error,
      steps: steps ?? [],
      executionTime: time ?? Duration.zero,
    );
  }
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

  Map<String, dynamic> toJson() => {
    'action': action,
    'input': input,
    'output': output,
    'timestamp': timestamp.toIso8601String(),
  };
}

/// Agent 基类
///
/// 所有专业 Agent 的抽象基类
abstract class BaseAgent {
  static const Duration _defaultExecutionTimeout = Duration(minutes: 2);
  static const int _maxExecutionAttempts = 3;

  final String agentId;
  final String agentName;
  final LlmConfig llmConfig;

  ChatOpenAI? _llm;
  AgentExecutor? _executor;
  final List<AgentStep> _steps = [];

  BaseAgent({
    required this.agentId,
    required this.agentName,
    required this.llmConfig,
  });

  /// 获取系统提示词
  String get systemPrompt;

  /// 获取工具列表
  List<Tool> get tools;

  /// 将系统提示中的字面花括号转义，避免 LangChain 模板把 JSON 示例误判为变量。
  static String escapePromptTemplateLiterals(String prompt) {
    return prompt.replaceAll('{', '{{').replaceAll('}', '}}');
  }

  /// NVIDIA OpenAI-compatible 网关对超长 prompt / 波动请求更敏感，适合走紧凑模式。
  bool get prefersCompactPrompts =>
      llmConfig.baseUrl.contains('integrate.api.nvidia.com');

  /// 初始化 Agent
  void initialize() {
    if (!llmConfig.isValid) {
      throw ArgumentError('LLM 配置无效');
    }

    _llm = llmConfig.createChatModel();

    // 创建 ToolsAgent
    final agent = ToolsAgent.fromLLMAndTools(
      llm: _llm!,
      tools: tools,
      systemChatMessage: SystemChatMessagePromptTemplate.fromTemplate(
        escapePromptTemplateLiterals(systemPrompt),
      ),
    );

    // 创建执行器
    _executor = AgentExecutor(
      agent: agent,
      maxIterations: 15,
      returnIntermediateSteps: true,
    );

    AppLogger.instance.info('[$agentName] Agent 初始化完成');
  }

  /// 执行任务
  Future<AgentResult> execute(Map<String, dynamic> input) async {
    if (_executor == null) {
      try {
        initialize();
      } catch (e, stackTrace) {
        AppLogger.instance.error('[$agentName] Agent 初始化失败', e, stackTrace);
        return AgentResult.failure('Agent 初始化失败: $e');
      }
    }

    final startTime = DateTime.now();
    _steps.clear();

    try {
      AppLogger.instance.info('[$agentName] 开始执行任务');

      Map<String, dynamic>? result;
      Object? lastError;
      StackTrace? lastStackTrace;

      for (var attempt = 1; attempt <= _maxExecutionAttempts; attempt++) {
        try {
          result = await _executor!
              .invoke(input)
              .timeout(_defaultExecutionTimeout);
          break;
        } catch (e, stackTrace) {
          lastError = e;
          lastStackTrace = stackTrace;
          final shouldRetry = _shouldRetryProviderFailure(e);
          if (!shouldRetry || attempt == _maxExecutionAttempts) {
            rethrow;
          }
          final waitSeconds = attempt * 2;
          AppLogger.instance.info(
            '[$agentName] 第 $attempt 次执行失败，$waitSeconds 秒后重试: $e',
          );
          await Future<void>.delayed(Duration(seconds: waitSeconds));
        }
      }

      if (result == null) {
        AppLogger.instance.error(
          '[$agentName] 未拿到执行结果',
          lastError ?? 'unknown',
          lastStackTrace,
        );
        return AgentResult.failure('未拿到 Agent 执行结果');
      }

      final output = result['output'] as String;
      final intermediateSteps =
          result['intermediateSteps'] as List<dynamic>? ?? [];

      // 记录步骤
      for (final step in intermediateSteps) {
        if (step is Map<String, dynamic>) {
          _steps.add(
            AgentStep(
              action: step['action']?.toString() ?? '',
              input: step['input']?.toString() ?? '',
              output: step['observation']?.toString() ?? '',
            ),
          );
        }
      }

      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.info(
        '[$agentName] 任务完成，耗时: ${duration.inMilliseconds}ms',
      );

      return AgentResult.success(
        output,
        steps: List.from(_steps),
        time: duration,
      );
    } on TimeoutException catch (e, stackTrace) {
      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.error('[$agentName] 任务超时', e, stackTrace);

      return AgentResult.failure(
        'Agent 执行超时（${_defaultExecutionTimeout.inSeconds} 秒）',
        steps: List.from(_steps),
        time: duration,
      );
    } catch (e, stackTrace) {
      final duration = DateTime.now().difference(startTime);
      AppLogger.instance.error('[$agentName] 任务失败', e, stackTrace);

      return AgentResult.failure(
        e.toString(),
        steps: List.from(_steps),
        time: duration,
      );
    }
  }

  /// 处理来自其他 Agent 的消息
  Future<AgentMessage> handleMessage(
    AgentMessage message,
    SourceGenerationContext context,
  ) async {
    final result = await execute({'input': message.toPrompt()});

    return AgentMessage(
      fromAgent: agentId,
      toAgent: message.fromAgent,
      action: AgentAction.reportResult,
      payload: {
        'success': result.success,
        'data': result.data,
        'error': result.error,
      },
      correlationId: message.correlationId,
    );
  }

  /// 获取执行步骤
  List<AgentStep> get steps => List.unmodifiable(_steps);

  /// 清理资源
  void dispose() {
    _executor = null;
    _llm = null;
    _steps.clear();
  }

  bool _shouldRetryProviderFailure(Object error) {
    final message = error.toString();
    return message.contains('"code": 504') ||
        message.contains('504 Gateway Timeout') ||
        message.contains('Operation timed out') ||
        message.contains('SocketException') ||
        message.contains('Connection closed before full header was received');
  }
}

/// Agent 类型枚举
enum AgentType {
  orchestrator,
  websiteAnalyzer,
  ruleGenerator,
  ruleValidator,
  ruleFixer,
}

/// Agent 类型扩展
extension AgentTypeExtension on AgentType {
  String get id {
    switch (this) {
      case AgentType.orchestrator:
        return 'orchestrator';
      case AgentType.websiteAnalyzer:
        return 'website_analyzer';
      case AgentType.ruleGenerator:
        return 'rule_generator';
      case AgentType.ruleValidator:
        return 'rule_validator';
      case AgentType.ruleFixer:
        return 'rule_fixer';
    }
  }

  String get displayName {
    switch (this) {
      case AgentType.orchestrator:
        return '协调者 Agent';
      case AgentType.websiteAnalyzer:
        return '网站分析 Agent';
      case AgentType.ruleGenerator:
        return '规则生成 Agent';
      case AgentType.ruleValidator:
        return '规则验证 Agent';
      case AgentType.ruleFixer:
        return '规则修复 Agent';
    }
  }
}
