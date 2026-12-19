import 'dart:convert';

/// Agent 动作类型
enum AgentAction {
  /// 分析网站
  analyzeWebsite,

  /// 生成规则（搜索/详情/目录/正文）
  generateRule,

  /// 验证书源/RSS源
  validateSource,

  /// 修复规则
  fixRule,

  /// 报告结果
  reportResult,

  /// 请求信息
  requestInfo,

  /// 合并结果
  mergeResults,
}

/// Agent 动作扩展
extension AgentActionExtension on AgentAction {
  String get name {
    switch (this) {
      case AgentAction.analyzeWebsite:
        return 'analyze_website';
      case AgentAction.generateRule:
        return 'generate_rule';
      case AgentAction.validateSource:
        return 'validate_source';
      case AgentAction.fixRule:
        return 'fix_rule';
      case AgentAction.reportResult:
        return 'report_result';
      case AgentAction.requestInfo:
        return 'request_info';
      case AgentAction.mergeResults:
        return 'merge_results';
    }
  }

  static AgentAction fromName(String name) {
    switch (name) {
      case 'analyze_website':
        return AgentAction.analyzeWebsite;
      case 'generate_rule':
        return AgentAction.generateRule;
      case 'validate_source':
        return AgentAction.validateSource;
      case 'fix_rule':
        return AgentAction.fixRule;
      case 'report_result':
        return AgentAction.reportResult;
      case 'request_info':
        return AgentAction.requestInfo;
      case 'merge_results':
        return AgentAction.mergeResults;
      default:
        throw ArgumentError('未知的动作类型: $name');
    }
  }
}

/// 规则生成阶段
enum RulePhase {
  /// 搜索规则
  search,

  /// 书籍详情规则
  bookInfo,

  /// 目录规则
  toc,

  /// 正文规则
  content,

  /// RSS 文章列表规则
  rssArticles,

  /// RSS 文章内容规则
  rssContent,
}

/// 规则生成阶段扩展
extension RulePhaseExtension on RulePhase {
  String get name {
    switch (this) {
      case RulePhase.search:
        return 'search';
      case RulePhase.bookInfo:
        return 'bookInfo';
      case RulePhase.toc:
        return 'toc';
      case RulePhase.content:
        return 'content';
      case RulePhase.rssArticles:
        return 'rssArticles';
      case RulePhase.rssContent:
        return 'rssContent';
    }
  }

  String get displayName {
    switch (this) {
      case RulePhase.search:
        return '搜索规则';
      case RulePhase.bookInfo:
        return '详情规则';
      case RulePhase.toc:
        return '目录规则';
      case RulePhase.content:
        return '正文规则';
      case RulePhase.rssArticles:
        return 'RSS文章列表规则';
      case RulePhase.rssContent:
        return 'RSS文章内容规则';
    }
  }

  static RulePhase fromName(String name) {
    switch (name) {
      case 'search':
        return RulePhase.search;
      case 'bookInfo':
        return RulePhase.bookInfo;
      case 'toc':
        return RulePhase.toc;
      case 'content':
        return RulePhase.content;
      case 'rssArticles':
        return RulePhase.rssArticles;
      case 'rssContent':
        return RulePhase.rssContent;
      default:
        throw ArgumentError('未知的规则阶段: $name');
    }
  }
}

/// Agent 消息
///
/// Agent 之间通信的标准消息格式
class AgentMessage {
  /// 发送者 Agent ID
  final String fromAgent;

  /// 接收者 Agent ID
  final String toAgent;

  /// 动作类型
  final AgentAction action;

  /// 负载数据
  final Map<String, dynamic> payload;

  /// 关联 ID（用于追踪请求-响应）
  final String? correlationId;

  /// 时间戳
  final DateTime timestamp;

  AgentMessage({
    required this.fromAgent,
    required this.toAgent,
    required this.action,
    required this.payload,
    this.correlationId,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// 从 JSON 创建
  factory AgentMessage.fromJson(Map<String, dynamic> json) {
    return AgentMessage(
      fromAgent: json['fromAgent'] as String,
      toAgent: json['toAgent'] as String,
      action: AgentActionExtension.fromName(json['action'] as String),
      payload: json['payload'] as Map<String, dynamic>,
      correlationId: json['correlationId'] as String?,
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'] as String)
          : null,
    );
  }

  /// 转换为 JSON
  Map<String, dynamic> toJson() => {
    'fromAgent': fromAgent,
    'toAgent': toAgent,
    'action': action.name,
    'payload': payload,
    'correlationId': correlationId,
    'timestamp': timestamp.toIso8601String(),
  };

  /// 转换为提示词格式（供 LLM 使用）
  String toPrompt() {
    final buffer = StringBuffer();
    buffer.writeln('来自: $fromAgent');
    buffer.writeln('动作: ${action.name}');
    buffer.writeln('内容:');
    buffer.writeln(const JsonEncoder.withIndent('  ').convert(payload));
    return buffer.toString();
  }

  /// 创建分析网站消息
  factory AgentMessage.analyzeWebsite({
    required String fromAgent,
    required String url,
    required String sourceType,
    String? correlationId,
  }) {
    return AgentMessage(
      fromAgent: fromAgent,
      toAgent: 'website_analyzer',
      action: AgentAction.analyzeWebsite,
      payload: {'url': url, 'sourceType': sourceType},
      correlationId: correlationId,
    );
  }

  /// 创建生成规则消息
  factory AgentMessage.generateRule({
    required String fromAgent,
    required RulePhase phase,
    required String pageUrl,
    required String pageHtml,
    String? baseUrl,
    Map<String, dynamic>? hints,
    String? correlationId,
  }) {
    return AgentMessage(
      fromAgent: fromAgent,
      toAgent: 'rule_generator',
      action: AgentAction.generateRule,
      payload: {
        'phase': phase.name,
        'pageUrl': pageUrl,
        'pageHtml': pageHtml,
        'baseUrl': baseUrl,
        'hints': hints,
      },
      correlationId: correlationId,
    );
  }

  /// 创建验证消息
  factory AgentMessage.validateSource({
    required String fromAgent,
    required Map<String, dynamic> source,
    required String sourceType,
    String? testKeyword,
    String? correlationId,
  }) {
    return AgentMessage(
      fromAgent: fromAgent,
      toAgent: 'rule_validator',
      action: AgentAction.validateSource,
      payload: {
        'source': source,
        'sourceType': sourceType,
        'testKeyword': testKeyword,
      },
      correlationId: correlationId,
    );
  }

  /// 创建修复规则消息
  factory AgentMessage.fixRule({
    required String fromAgent,
    required RulePhase phase,
    required Map<String, dynamic> currentRule,
    required String error,
    required String pageHtml,
    String? correlationId,
  }) {
    return AgentMessage(
      fromAgent: fromAgent,
      toAgent: 'rule_fixer',
      action: AgentAction.fixRule,
      payload: {
        'phase': phase.name,
        'currentRule': currentRule,
        'error': error,
        'pageHtml': pageHtml,
      },
      correlationId: correlationId,
    );
  }

  /// 创建结果报告消息
  factory AgentMessage.reportResult({
    required String fromAgent,
    required String toAgent,
    required bool success,
    dynamic data,
    String? error,
    String? correlationId,
  }) {
    return AgentMessage(
      fromAgent: fromAgent,
      toAgent: toAgent,
      action: AgentAction.reportResult,
      payload: {'success': success, 'data': data, 'error': error},
      correlationId: correlationId,
    );
  }

  @override
  String toString() {
    return 'AgentMessage(from: $fromAgent, to: $toAgent, action: ${action.name})';
  }
}

/// 验证错误
class ValidationError {
  final RulePhase phase;
  final String error;
  final String? suggestion;

  const ValidationError({
    required this.phase,
    required this.error,
    this.suggestion,
  });

  Map<String, dynamic> toJson() => {
    'phase': phase.name,
    'error': error,
    'suggestion': suggestion,
  };

  factory ValidationError.fromJson(Map<String, dynamic> json) {
    return ValidationError(
      phase: RulePhaseExtension.fromName(json['phase'] as String),
      error: json['error'] as String,
      suggestion: json['suggestion'] as String?,
    );
  }
}
