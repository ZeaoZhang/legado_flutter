import 'package:uuid/uuid.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_message.dart';

/// 源类型
enum SourceType {
  /// 书源
  book,

  /// RSS源
  rss,
}

/// 源类型扩展
extension SourceTypeExtension on SourceType {
  String get name {
    switch (this) {
      case SourceType.book:
        return 'book';
      case SourceType.rss:
        return 'rss';
    }
  }

  String get displayName {
    switch (this) {
      case SourceType.book:
        return '书源';
      case SourceType.rss:
        return 'RSS源';
    }
  }
}

/// 缓存的页面
class CachedPage {
  final String url;
  final String html;
  final String? encoding;
  final DateTime fetchTime;
  final bool usedWebView;

  const CachedPage({
    required this.url,
    required this.html,
    this.encoding,
    required this.fetchTime,
    this.usedWebView = false,
  });

  /// 页面内容长度
  int get length => html.length;

  /// 是否过期（默认 5 分钟）
  bool isExpired([Duration maxAge = const Duration(minutes: 5)]) {
    return DateTime.now().difference(fetchTime) > maxAge;
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'htmlLength': html.length,
    'encoding': encoding,
    'fetchTime': fetchTime.toIso8601String(),
    'usedWebView': usedWebView,
  };
}

/// 网站分析结果
class WebsiteAnalysisResult {
  /// 网站类型（novel/comic/audio）
  final String siteType;

  /// 搜索 URL 模板
  final String? searchUrl;

  /// 示例书籍 URL
  final String? sampleBookUrl;

  /// 示例章节 URL
  final String? sampleChapterUrl;

  /// 编码
  final String encoding;

  /// 是否有 Cloudflare 保护
  final bool hasCloudflare;

  /// 是否有速率限制
  final bool hasRateLimit;

  /// 是否需要登录
  final bool needsLogin;

  /// 技术栈（vue/react/jquery/vanilla）
  final String? framework;

  /// 渲染方式（ssr/csr/hybrid）
  final String renderingMode;

  /// 其他发现
  final Map<String, dynamic> extra;

  const WebsiteAnalysisResult({
    required this.siteType,
    this.searchUrl,
    this.sampleBookUrl,
    this.sampleChapterUrl,
    this.encoding = 'utf-8',
    this.hasCloudflare = false,
    this.hasRateLimit = false,
    this.needsLogin = false,
    this.framework,
    this.renderingMode = 'ssr',
    this.extra = const {},
  });

  factory WebsiteAnalysisResult.fromJson(Map<String, dynamic> json) {
    return WebsiteAnalysisResult(
      siteType: json['siteType'] as String? ?? 'unknown',
      searchUrl: json['searchUrl'] as String?,
      sampleBookUrl: json['sampleBookUrl'] as String?,
      sampleChapterUrl: json['sampleChapterUrl'] as String?,
      encoding: json['encoding'] as String? ?? 'utf-8',
      hasCloudflare: json['hasCloudflare'] as bool? ?? false,
      hasRateLimit: json['hasRateLimit'] as bool? ?? false,
      needsLogin: json['needsLogin'] as bool? ?? false,
      framework: json['framework'] as String?,
      renderingMode: json['renderingMode'] as String? ?? 'ssr',
      extra: json['extra'] as Map<String, dynamic>? ?? {},
    );
  }

  Map<String, dynamic> toJson() => {
    'siteType': siteType,
    'searchUrl': searchUrl,
    'sampleBookUrl': sampleBookUrl,
    'sampleChapterUrl': sampleChapterUrl,
    'encoding': encoding,
    'hasCloudflare': hasCloudflare,
    'hasRateLimit': hasRateLimit,
    'needsLogin': needsLogin,
    'framework': framework,
    'renderingMode': renderingMode,
    'extra': extra,
  };
}

/// 生成日志条目
class GenerationLog {
  final String agent;
  final String message;
  final DateTime timestamp;
  final String level; // info/warning/error

  GenerationLog({
    required this.agent,
    required this.message,
    String? level,
    DateTime? timestamp,
  }) : level = level ?? 'info',
       timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'message': message,
    'timestamp': timestamp.toIso8601String(),
    'level': level,
  };
}

/// 源生成会话上下文
///
/// 在整个生成过程中共享的状态和数据
class SourceGenerationContext {
  /// 会话 ID
  final String sessionId;

  /// 目标网站 URL
  final String targetUrl;

  /// 源类型
  final SourceType sourceType;

  /// 创建时间
  final DateTime createdAt;

  /// 页面缓存
  final Map<String, CachedPage> pageCache = {};

  /// 网站分析结果
  WebsiteAnalysisResult? analysisResult;

  /// 各阶段生成的规则
  final Map<RulePhase, Map<String, dynamic>> generatedRules = {};

  /// 验证错误
  final List<ValidationError> validationErrors = [];

  /// 修复尝试次数
  int fixAttempts = 0;

  /// 最大修复尝试次数
  static const int maxFixAttempts = 3;

  /// 生成日志
  final List<GenerationLog> logs = [];

  /// 最终生成的源 JSON
  Map<String, dynamic>? finalSource;

  /// 是否完成
  bool isCompleted = false;

  /// 是否成功
  bool? isSuccess;

  SourceGenerationContext._({
    required this.sessionId,
    required this.targetUrl,
    required this.sourceType,
    required this.createdAt,
  });

  /// 创建新的上下文
  factory SourceGenerationContext.create({
    required String targetUrl,
    required SourceType sourceType,
  }) {
    return SourceGenerationContext._(
      sessionId: const Uuid().v4(),
      targetUrl: targetUrl,
      sourceType: sourceType,
      createdAt: DateTime.now(),
    );
  }

  /// 添加缓存页面
  void cachePage(
    String url,
    String html, {
    String? encoding,
    bool usedWebView = false,
  }) {
    pageCache[url] = CachedPage(
      url: url,
      html: html,
      encoding: encoding,
      fetchTime: DateTime.now(),
      usedWebView: usedWebView,
    );
    log('orchestrator', '已缓存页面: $url (${html.length} 字符)');
  }

  /// 获取缓存页面
  CachedPage? getCachedPage(String url) {
    final cached = pageCache[url];
    if (cached != null && !cached.isExpired()) {
      return cached;
    }
    return null;
  }

  /// 设置分析结果
  void setAnalysisResult(WebsiteAnalysisResult result) {
    analysisResult = result;
    log('website_analyzer', '网站分析完成: ${result.siteType}');
  }

  /// 设置规则
  void setRule(RulePhase phase, Map<String, dynamic> rule) {
    generatedRules[phase] = rule;
    log('rule_generator', '${phase.displayName} 生成完成');
  }

  /// 获取规则
  Map<String, dynamic>? getRule(RulePhase phase) {
    return generatedRules[phase];
  }

  /// 添加验证错误
  void addValidationError(ValidationError error) {
    validationErrors.add(error);
    log(
      'rule_validator',
      '验证失败: ${error.phase.displayName} - ${error.error}',
      level: 'error',
    );
  }

  /// 清除验证错误
  void clearValidationErrors() {
    validationErrors.clear();
  }

  /// 是否可以继续修复
  bool get canRetryFix => fixAttempts < maxFixAttempts;

  /// 增加修复尝试次数
  void incrementFixAttempts() {
    fixAttempts++;
    log('rule_fixer', '修复尝试 #$fixAttempts');
  }

  /// 添加日志
  void log(String agent, String message, {String level = 'info'}) {
    logs.add(GenerationLog(agent: agent, message: message, level: level));
  }

  /// 标记完成
  void markCompleted({required bool success, Map<String, dynamic>? source}) {
    isCompleted = true;
    isSuccess = success;
    finalSource = source;

    final status = success ? '成功' : '失败';
    log(
      'orchestrator',
      '生成$status，共 ${logs.length} 条日志',
      level: success ? 'info' : 'error',
    );
  }

  /// 获取书源需要的规则阶段
  static List<RulePhase> get bookSourcePhases => [
    RulePhase.search,
    RulePhase.bookInfo,
    RulePhase.toc,
    RulePhase.content,
  ];

  /// 获取 RSS 源需要的规则阶段
  static List<RulePhase> get rssSourcePhases => [
    RulePhase.rssArticles,
    RulePhase.rssContent,
  ];

  /// 获取当前源类型需要的规则阶段
  List<RulePhase> get requiredPhases {
    switch (sourceType) {
      case SourceType.book:
        return bookSourcePhases;
      case SourceType.rss:
        return rssSourcePhases;
    }
  }

  /// 获取执行时长
  Duration get executionTime => DateTime.now().difference(createdAt);

  /// 转换为摘要 JSON（用于返回给用户）
  Map<String, dynamic> toSummaryJson() => {
    'sessionId': sessionId,
    'targetUrl': targetUrl,
    'sourceType': sourceType.name,
    'isCompleted': isCompleted,
    'isSuccess': isSuccess,
    'executionTime': executionTime.inMilliseconds,
    'fixAttempts': fixAttempts,
    'logsCount': logs.length,
    'validationErrorsCount': validationErrors.length,
    'generatedRulesCount': generatedRules.length,
  };

  /// 转换为详细 JSON（用于调试）
  Map<String, dynamic> toDetailedJson() => {
    ...toSummaryJson(),
    'analysisResult': analysisResult?.toJson(),
    'generatedRules': generatedRules.map((k, v) => MapEntry(k.name, v)),
    'validationErrors': validationErrors.map((e) => e.toJson()).toList(),
    'logs': logs.map((l) => l.toJson()).toList(),
    'finalSource': finalSource,
  };

  /// 更新阶段数据
  void updatePhase(RulePhase phase, dynamic data) {
    if (data is Map<String, dynamic>) {
      setRule(phase, data);
    }
    log('orchestrator', '阶段 ${phase.displayName} 已更新');
  }

  /// 生成报告
  Map<String, dynamic> toReport() => {
    'sessionId': sessionId,
    'executionTime': executionTime.inMilliseconds,
    'phases': generatedRules.keys.map((k) => k.name).toList(),
    'fixAttempts': fixAttempts,
    'logsCount': logs.length,
    'warnings': validationErrors.map((e) => e.error).toList(),
  };
}
