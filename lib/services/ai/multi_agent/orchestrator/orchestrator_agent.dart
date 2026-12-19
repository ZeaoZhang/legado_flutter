import 'dart:convert';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/services/ai/multi_agent/analyzer/website_analyzer_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/generator/rule_generator_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/validator/rule_validator_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/fixer/rule_fixer_agent.dart';
import 'package:legado_ios/utils/logger.dart';

/// 协调者 Agent
///
/// 负责协调多个专业 Agent 完成书源/RSS源生成任务
/// 管理整个生成流程：分析 → 生成 → 验证 → 修复
class OrchestratorAgent extends BaseAgent {
  /// 网站分析 Agent
  late final WebsiteAnalyzerAgent _analyzerAgent;

  /// 规则生成 Agent
  late final RuleGeneratorAgent _generatorAgent;

  /// 规则验证 Agent
  late final RuleValidatorAgent _validatorAgent;

  /// 规则修复 Agent
  late final RuleFixerAgent _fixerAgent;

  /// 生成上下文
  SourceGenerationContext? _context;

  /// 最大重试次数
  static const int maxRetries = 3;

  OrchestratorAgent({required super.llmConfig})
    : super(agentId: 'orchestrator', agentName: '协调者 Agent') {
    // 初始化子 Agent
    _analyzerAgent = WebsiteAnalyzerAgent(llmConfig: llmConfig);
    _generatorAgent = RuleGeneratorAgent(llmConfig: llmConfig);
    _validatorAgent = RuleValidatorAgent(llmConfig: llmConfig);
    _fixerAgent = RuleFixerAgent(llmConfig: llmConfig);
  }

  @override
  String get systemPrompt =>
      '''你是一个书源/RSS源生成系统的协调者，负责管理和协调多个专业Agent完成任务。

## 你的职责

1. **任务分发**
   - 将用户请求分解为具体任务
   - 调度合适的Agent执行任务
   - 监控任务执行进度

2. **流程控制**
   - 管理生成流程：分析 → 生成 → 验证 → 修复
   - 处理失败情况，决定是否重试
   - 最多重试 $maxRetries 次

3. **结果汇总**
   - 收集各Agent的输出
   - 合并生成最终的书源/RSS源
   - 提供生成报告

## 标准流程

### 书源生成流程
```
1. 网站分析 (WebsiteAnalyzer)
   - 检测网站类型和技术栈
   - 找到搜索入口
   - 分析反爬虫措施

2. 规则生成 (RuleGenerator)
   - 搜索规则 (ruleSearch)
   - 书籍详情规则 (ruleBookInfo)
   - 目录规则 (ruleToc)
   - 正文规则 (ruleContent)

3. 规则验证 (RuleValidator)
   - 结构验证
   - 功能测试

4. 规则修复 (RuleFixer) [如需要]
   - 分析错误原因
   - 生成修复方案
   - 应用修复
```

### RSS源生成流程
```
1. 网站分析 (WebsiteAnalyzer)
   - 检测RSS类型
   - 分析页面结构

2. 规则生成 (RuleGenerator)
   - 文章列表规则
   - 文章内容规则

3. 规则验证 (RuleValidator)

4. 规则修复 (RuleFixer) [如需要]
```

## 输出格式

最终输出完整的源JSON：

```json
{
  "success": true,
  "sourceType": "book|rss",
  "source": {完整源JSON},
  "report": {
    "phases": [...],
    "retries": 0,
    "warnings": [...]
  }
}
```

## 注意事项

1. 每个阶段失败后先尝试修复
2. 最多重试 $maxRetries 次
3. 记录详细的生成日志
4. 保持各Agent之间的上下文传递
''';

  @override
  List<Tool> get tools {
    return [
      _createAnalyzeWebsiteTool(),
      _createGenerateRulesTool(),
      _createValidateRulesTool(),
      _createFixRulesTool(),
      _createMergeSourceTool(),
    ];
  }

  /// 创建网站分析工具
  Tool _createAnalyzeWebsiteTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'analyze_website',
      description: '''调用 WebsiteAnalyzer Agent 分析网站。

输入: {
  "url": "网站URL",
  "sourceType": "book|rss"
}
输出: 网站分析结果

分析网站结构、技术栈、搜索入口等信息。''',
      func: _analyzeWebsite,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '网站 URL'},
          'sourceType': {
            'type': 'string',
            'enum': ['book', 'rss'],
            'description': '源类型',
          },
        },
        'required': ['url', 'sourceType'],
      },
    );
  }

  /// 创建规则生成工具
  Tool _createGenerateRulesTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'generate_rules',
      description: '''调用 RuleGenerator Agent 生成规则。

输入: {
  "phase": "search|bookInfo|toc|content|rssArticles|rssContent",
  "html": "页面HTML",
  "baseUrl": "基础URL",
  "hints": {分析提示}
}
输出: 生成的规则JSON

根据页面内容生成对应阶段的规则。''',
      func: _generateRules,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'phase': {
            'type': 'string',
            'enum': [
              'search',
              'bookInfo',
              'toc',
              'content',
              'rssArticles',
              'rssContent',
            ],
            'description': '规则阶段',
          },
          'html': {'type': 'string', 'description': '页面 HTML'},
          'baseUrl': {'type': 'string', 'description': '基础 URL'},
          'hints': {'type': 'object', 'description': '分析提示'},
        },
        'required': ['phase', 'html', 'baseUrl'],
      },
    );
  }

  /// 创建规则验证工具
  Tool _createValidateRulesTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'validate_rules',
      description: '''调用 RuleValidator Agent 验证规则。

输入: {
  "phase": "search|bookInfo|toc|content",
  "rule": {规则JSON},
  "testData": {测试数据}
}
输出: 验证结果

验证规则的结构和功能是否正确。''',
      func: _validateRules,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'phase': {'type': 'string', 'description': '规则阶段'},
          'rule': {'type': 'object', 'description': '规则 JSON'},
          'testData': {'type': 'object', 'description': '测试数据'},
        },
        'required': ['phase', 'rule'],
      },
    );
  }

  /// 创建规则修复工具
  Tool _createFixRulesTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'fix_rules',
      description: '''调用 RuleFixer Agent 修复规则。

输入: {
  "phase": "search|bookInfo|toc|content",
  "rule": {当前规则},
  "error": "错误信息",
  "html": "页面HTML（可选）"
}
输出: 修复后的规则

分析错误原因并尝试修复规则。''',
      func: _fixRules,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'phase': {'type': 'string', 'description': '规则阶段'},
          'rule': {'type': 'object', 'description': '当前规则'},
          'error': {'type': 'string', 'description': '错误信息'},
          'html': {'type': 'string', 'description': '页面 HTML（可选）'},
        },
        'required': ['phase', 'rule', 'error'],
      },
    );
  }

  /// 创建合并源工具
  Tool _createMergeSourceTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'merge_source',
      description: '''合并各阶段规则生成完整的源。

输入: {
  "sourceType": "book|rss",
  "baseInfo": {基本信息},
  "rules": {各阶段规则}
}
输出: 完整的源JSON

将分析结果和各阶段规则合并为完整的书源或RSS源。''',
      func: _mergeSource,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'sourceType': {
            'type': 'string',
            'enum': ['book', 'rss'],
            'description': '源类型',
          },
          'baseInfo': {'type': 'object', 'description': '基本信息（名称、URL等）'},
          'rules': {'type': 'object', 'description': '各阶段规则'},
        },
        'required': ['sourceType', 'baseInfo', 'rules'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 分析网站
  Future<String> _analyzeWebsite(Map<String, dynamic> input) async {
    try {
      final url = input['url'] as String?;
      final sourceType = input['sourceType'] as String? ?? 'book';
      if (url == null || url.isEmpty) {
        return '网站分析失败: 缺少 url 参数';
      }

      AppLogger.instance.info(
        '[OrchestratorAgent] 调用 WebsiteAnalyzer 分析: $url',
      );

      final result = await _analyzerAgent.execute({
        'input':
            '''请分析以下网站，为${sourceType == 'book' ? '书源' : 'RSS源'}生成做准备：

URL: $url

请执行以下步骤：
1. 获取网页内容
2. 检测技术栈
3. 找到${sourceType == 'book' ? '搜索入口' : 'RSS列表'}
4. 分析反爬虫措施
5. 输出分析结果''',
      });

      if (!result.success) {
        return '网站分析失败: ${result.error ?? '未知错误'}';
      }

      // 更新上下文 - 网站分析结果存入 analysisResult，不作为规则阶段
      if (result.data != null && result.data is Map<String, dynamic>) {
        _context?.setAnalysisResult(
          WebsiteAnalysisResult.fromJson(result.data as Map<String, dynamic>),
        );
      }

      return result.data?.toString() ?? '分析完成';
    } catch (e) {
      return '网站分析失败: $e';
    }
  }

  /// 生成规则
  Future<String> _generateRules(Map<String, dynamic> input) async {
    try {
      final phase = input['phase'] as String?;
      final html = input['html'] as String?;
      final baseUrl = input['baseUrl'] as String? ?? '';
      final hints = input['hints'] as Map<String, dynamic>? ?? {};
      if (phase == null || phase.isEmpty) {
        return '规则生成失败: 缺少 phase 参数';
      }
      if (html == null || html.isEmpty) {
        return '规则生成失败: 缺少 html 参数';
      }

      AppLogger.instance.info(
        '[OrchestratorAgent] 调用 RuleGenerator 生成规则: $phase',
      );

      final result = await _generatorAgent.execute({
        'input':
            '''请为以下页面生成 $phase 规则：

基础URL: $baseUrl
提示信息: ${const JsonEncoder.withIndent('  ').convert(hints)}

请使用工具分析页面并生成规则JSON。

HTML 内容:
${html.length > 5000 ? '${html.substring(0, 5000)}...(截断)' : html}''',
      });

      if (!result.success) {
        return '规则生成失败: ${result.error ?? '未知错误'}';
      }

      return result.data?.toString() ?? '{}';
    } catch (e) {
      return '规则生成失败: $e';
    }
  }

  /// 验证规则
  Future<String> _validateRules(Map<String, dynamic> input) async {
    try {
      final phase = input['phase'] as String?;
      final rule = input['rule'] as Map<String, dynamic>? ?? {};
      final testData = input['testData'] as Map<String, dynamic>?;
      if (phase == null || phase.isEmpty) {
        return '规则验证失败: 缺少 phase 参数';
      }
      if (rule.isEmpty) {
        return '规则验证失败: 缺少 rule 参数';
      }

      AppLogger.instance.info(
        '[OrchestratorAgent] 调用 RuleValidator 验证规则: $phase',
      );

      final result = await _validatorAgent.execute({
        'input':
            '''请验证以下 $phase 规则：

规则:
${const JsonEncoder.withIndent('  ').convert(rule)}

${testData != null ? '测试数据:\n${const JsonEncoder.withIndent('  ').convert(testData)}' : ''}

请执行结构验证和功能测试。''',
      });

      if (!result.success) {
        return '规则验证失败: ${result.error ?? '未知错误'}';
      }

      return result.data?.toString() ?? '{"valid": false}';
    } catch (e) {
      return '规则验证失败: $e';
    }
  }

  /// 修复规则
  Future<String> _fixRules(Map<String, dynamic> input) async {
    try {
      final phase = input['phase'] as String?;
      final rule = input['rule'] as Map<String, dynamic>? ?? {};
      final error = input['error'] as String? ?? '';
      final html = input['html'] as String?;
      if (phase == null || phase.isEmpty) {
        return '规则修复失败: 缺少 phase 参数';
      }
      if (rule.isEmpty) {
        return '规则修复失败: 缺少 rule 参数';
      }
      if (error.isEmpty) {
        return '规则修复失败: 缺少 error 参数';
      }

      AppLogger.instance.info('[OrchestratorAgent] 调用 RuleFixer 修复规则: $phase');

      final result = await _fixerAgent.execute({
        'input':
            '''请修复以下 $phase 规则：

当前规则:
${const JsonEncoder.withIndent('  ').convert(rule)}

错误信息:
$error

${html != null ? 'HTML内容:\n${html.length > 3000 ? '${html.substring(0, 3000)}...(截断)' : html}' : ''}

请分析错误原因并提供修复方案。''',
      });

      if (!result.success) {
        return '规则修复失败: ${result.error ?? '未知错误'}';
      }

      return result.data?.toString() ?? '{"fixed": false}';
    } catch (e) {
      return '规则修复失败: $e';
    }
  }

  /// 合并源
  Future<String> _mergeSource(Map<String, dynamic> input) async {
    try {
      final sourceType = input['sourceType'] as String? ?? 'book';
      final baseInfo = input['baseInfo'] as Map<String, dynamic>? ?? {};
      final rules = input['rules'] as Map<String, dynamic>? ?? {};

      AppLogger.instance.info('[OrchestratorAgent] 合并源: $sourceType');

      if (sourceType == 'book') {
        return _mergeBookSource(baseInfo, rules);
      } else {
        return _mergeRssSource(baseInfo, rules);
      }
    } catch (e) {
      return '源合并失败: $e';
    }
  }

  /// 合并书源
  String _mergeBookSource(
    Map<String, dynamic> baseInfo,
    Map<String, dynamic> rules,
  ) {
    final source = <String, dynamic>{
      // 基本信息
      'bookSourceName': baseInfo['name'] ?? '未命名书源',
      'bookSourceUrl': baseInfo['url'] ?? '',
      'bookSourceGroup': baseInfo['group'] ?? 'AI生成',
      'bookSourceType': baseInfo['type'] ?? 0,
      'enabled': true,
      'enabledExplore': false,
      'lastUpdateTime': DateTime.now().millisecondsSinceEpoch,
      'bookSourceComment': baseInfo['comment'] ?? 'AI自动生成的书源',

      // 搜索配置
      'searchUrl': baseInfo['searchUrl'] ?? '',
      'ruleSearch': rules['search'] ?? {},

      // 详情规则
      'ruleBookInfo': rules['bookInfo'] ?? {},

      // 目录规则
      'ruleToc': rules['toc'] ?? {},

      // 正文规则
      'ruleContent': rules['content'] ?? {},

      // 可选配置
      'header': baseInfo['header'],
      'loginUrl': baseInfo['loginUrl'],
      'loginUi': baseInfo['loginUi'],
      'loginCheckJs': baseInfo['loginCheckJs'],
    };

    // 移除 null 值
    source.removeWhere((key, value) => value == null);

    return const JsonEncoder.withIndent('  ').convert(source);
  }

  /// 合并 RSS 源
  String _mergeRssSource(
    Map<String, dynamic> baseInfo,
    Map<String, dynamic> rules,
  ) {
    final source = <String, dynamic>{
      // 基本信息
      'sourceName': baseInfo['name'] ?? '未命名RSS源',
      'sourceUrl': baseInfo['url'] ?? '',
      'sourceGroup': baseInfo['group'] ?? 'AI生成',
      'enabled': true,
      'lastUpdateTime': DateTime.now().millisecondsSinceEpoch,
      'sourceComment': baseInfo['comment'] ?? 'AI自动生成的RSS源',

      // 文章列表规则
      'ruleArticles': rules['articles'] ?? '',
      'ruleTitle': rules['title'] ?? '',
      'ruleLink': rules['link'] ?? '',
      'ruleDate': rules['date'],
      'ruleImage': rules['image'],
      'ruleDescription': rules['description'],

      // 内容规则
      'ruleContent': rules['content'] ?? '',

      // 可选配置
      'header': baseInfo['header'],
      'loadWithBaseUrl': baseInfo['loadWithBaseUrl'],
      'singleUrl': baseInfo['singleUrl'],
    };

    // 移除 null 值
    source.removeWhere((key, value) => value == null);

    return const JsonEncoder.withIndent('  ').convert(source);
  }

  // ============ 高级API ============

  /// 生成书源（完整流程）
  Future<SourceGenerationResult> generateBookSource({
    required String url,
    String? testKeyword,
  }) async {
    // 初始化上下文
    _context = SourceGenerationContext.create(
      targetUrl: url,
      sourceType: SourceType.book,
    );

    try {
      AppLogger.instance.info('[OrchestratorAgent] 开始生成书源: $url');

      final result = await execute({
        'input':
            '''请为以下网站生成完整的书源：

目标URL: $url
测试关键词: ${testKeyword ?? '斗破苍穹'}

请按照以下步骤执行：

1. 使用 analyze_website 分析网站
2. 使用 generate_rules 依次生成各阶段规则：
   - search (搜索规则)
   - bookInfo (详情规则)
   - toc (目录规则)
   - content (正文规则)
3. 使用 validate_rules 验证每个规则
4. 如果验证失败，使用 fix_rules 修复（最多重试 $maxRetries 次）
5. 使用 merge_source 合并最终书源

输出最终的书源 JSON。''',
      });

      // 解析结果
      return _parseResult(result, SourceType.book);
    } catch (e, stackTrace) {
      AppLogger.instance.error('[OrchestratorAgent] 书源生成失败', e, stackTrace);
      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.book,
        error: e.toString(),
      );
    }
  }

  /// 生成 RSS 源（完整流程）
  Future<SourceGenerationResult> generateRssSource({
    required String url,
  }) async {
    // 初始化上下文
    _context = SourceGenerationContext.create(
      targetUrl: url,
      sourceType: SourceType.rss,
    );

    try {
      AppLogger.instance.info('[OrchestratorAgent] 开始生成RSS源: $url');

      final result = await execute({
        'input':
            '''请为以下网站生成完整的RSS源：

目标URL: $url

请按照以下步骤执行：

1. 使用 analyze_website 分析网站（sourceType: rss）
2. 使用 generate_rules 生成规则：
   - rssArticles (文章列表规则)
   - rssContent (文章内容规则)
3. 使用 validate_rules 验证规则
4. 如果验证失败，使用 fix_rules 修复（最多重试 $maxRetries 次）
5. 使用 merge_source 合并最终RSS源

输出最终的RSS源 JSON。''',
      });

      // 解析结果
      return _parseResult(result, SourceType.rss);
    } catch (e, stackTrace) {
      AppLogger.instance.error('[OrchestratorAgent] RSS源生成失败', e, stackTrace);
      return SourceGenerationResult(
        success: false,
        sourceType: SourceType.rss,
        error: e.toString(),
      );
    }
  }

  /// 修复现有源
  Future<SourceGenerationResult> fixSource({
    required Map<String, dynamic> source,
    required String error,
    required SourceType sourceType,
  }) async {
    try {
      AppLogger.instance.info('[OrchestratorAgent] 开始修复源');

      final result = await execute({
        'input':
            '''请修复以下${sourceType == SourceType.book ? '书源' : 'RSS源'}：

当前源:
${const JsonEncoder.withIndent('  ').convert(source)}

错误信息:
$error

请分析错误原因，使用 fix_rules 工具修复，然后输出修复后的完整源 JSON。''',
      });

      return _parseResult(result, sourceType);
    } catch (e, stackTrace) {
      AppLogger.instance.error('[OrchestratorAgent] 源修复失败', e, stackTrace);
      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: e.toString(),
      );
    }
  }

  /// 解析执行结果
  SourceGenerationResult _parseResult(
    AgentResult result,
    SourceType sourceType,
  ) {
    if (!result.success) {
      final rawOutput = result.data?.toString();
      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: result.error ?? 'Agent 执行失败',
        rawOutput: rawOutput == null || rawOutput.isEmpty ? null : rawOutput,
      );
    }

    try {
      final data = result.data?.toString() ?? '';

      // 尝试提取 JSON
      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(data);
      if (jsonMatch != null) {
        final json = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
        final normalized = _normalizeGeneratedEnvelope(json, sourceType);

        return SourceGenerationResult(
          success: true,
          sourceType: sourceType,
          source: normalized,
          report: _context?.toReport(),
        );
      }

      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: '无法解析生成结果',
        rawOutput: data,
      );
    } catch (e) {
      return SourceGenerationResult(
        success: false,
        sourceType: sourceType,
        error: '结果解析失败: $e',
      );
    }
  }

  Map<String, dynamic> _normalizeGeneratedEnvelope(
    Map<String, dynamic> json,
    SourceType sourceType,
  ) {
    if (sourceType != SourceType.book) {
      return json;
    }

    final envelopeSource = Map<String, dynamic>.from(
      json['source'] as Map<String, dynamic>? ?? json,
    );
    final report =
        json['report'] as Map<String, dynamic>? ?? _context?.toReport();
    final phases = (report?['phases'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final phaseByName = <String, Map<String, dynamic>>{};
    for (final phase in phases) {
      final name = phase['phase']?.toString();
      if (name != null && name.isNotEmpty) {
        phaseByName[name] = phase;
      }
    }

    final analysis = Map<String, dynamic>.from(
      phaseByName['analyze_website']?['result'] as Map<String, dynamic>? ??
          report?['analysisResult'] as Map<String, dynamic>? ??
          _context?.analysisResult?.toJson() ??
          {},
    );

    final searchRule = Map<String, dynamic>.from(
      phaseByName['generate_rules:search']?['result']
              as Map<String, dynamic>? ??
          envelopeSource['ruleSearch'] as Map<String, dynamic>? ??
          {},
    );
    final bookInfoRule = Map<String, dynamic>.from(
      phaseByName['generate_rules:bookInfo']?['result']
              as Map<String, dynamic>? ??
          envelopeSource['ruleBookInfo'] as Map<String, dynamic>? ??
          {},
    );
    final tocRule = Map<String, dynamic>.from(
      phaseByName['generate_rules:toc']?['result'] as Map<String, dynamic>? ??
          envelopeSource['ruleToc'] as Map<String, dynamic>? ??
          {},
    );
    final contentRule = Map<String, dynamic>.from(
      phaseByName['generate_rules:content']?['result']
              as Map<String, dynamic>? ??
          envelopeSource['ruleContent'] as Map<String, dynamic>? ??
          {},
    );

    final targetUrl = _context?.targetUrl ?? '';
    final targetUri = Uri.tryParse(targetUrl);
    final host = targetUri?.host ?? '';
    final baseUrl = targetUri == null
        ? targetUrl
        : '${targetUri.scheme}://${targetUri.host}';
    final searchUrl = analysis['searchUrl']?.toString();

    envelopeSource['bookSourceName'] = _deriveBookSourceName(
      currentName: envelopeSource['bookSourceName']?.toString(),
      host: host,
    );
    envelopeSource['bookSourceUrl'] = _pickFirstNonEmptyString([
      envelopeSource['bookSourceUrl']?.toString(),
      targetUrl,
      baseUrl,
    ], fallback: targetUrl);
    envelopeSource['bookSourceGroup'] = _pickFirstNonEmptyString([
      envelopeSource['bookSourceGroup']?.toString(),
    ], fallback: 'AI生成');
    envelopeSource['searchUrl'] = _pickFirstNonEmptyString([
      envelopeSource['searchUrl']?.toString(),
      searchUrl,
    ], fallback: targetUrl);

    envelopeSource['ruleSearch'] = searchRule;
    envelopeSource['ruleBookInfo'] = bookInfoRule;
    envelopeSource['ruleToc'] = tocRule;
    envelopeSource['ruleContent'] = contentRule;

    final isBxwxTheme =
        host.contains('min-yuan.com') ||
        analysis['sampleBookUrl']?.toString().contains('/txt/') == true;
    if (isBxwxTheme) {
      _applyBxwxFallback(
        source: envelopeSource,
        baseUrl: baseUrl,
        searchUrl: searchUrl,
      );
    }

    return envelopeSource;
  }

  void _applyBxwxFallback({
    required Map<String, dynamic> source,
    required String baseUrl,
    required String? searchUrl,
  }) {
    final ruleSearch = Map<String, dynamic>.from(
      source['ruleSearch'] as Map<String, dynamic>? ?? {},
    );
    final ruleBookInfo = Map<String, dynamic>.from(
      source['ruleBookInfo'] as Map<String, dynamic>? ?? {},
    );
    final ruleToc = Map<String, dynamic>.from(
      source['ruleToc'] as Map<String, dynamic>? ?? {},
    );
    final ruleContent = Map<String, dynamic>.from(
      source['ruleContent'] as Map<String, dynamic>? ?? {},
    );

    final searchLooksBroken =
        ruleSearch.isEmpty ||
        ruleSearch['bookList']?.toString() == 'form' ||
        ruleSearch['bookUrl']?.toString() == 'form@action' ||
        ruleSearch['name']?.toString().contains('searchkey') == true;

    if (searchLooksBroken) {
      source['searchUrl'] = '$baseUrl/,{"method":"GET"}';
      source['ruleSearch'] = {
        'bookList': '@css:div.content ul li',
        'name': 'a@text',
        'author': 'i@text',
        'bookUrl': 'a@href',
      };
    }

    source['ruleBookInfo'] = {
      'name': _pickFirstNonEmptyString([
        ruleBookInfo['name']?.toString(),
      ], fallback: '@css:#info h1@text'),
      'author': _pickFirstNonEmptyString([
        ruleBookInfo['author']?.toString(),
      ], fallback: '@css:[property=og:novel:author]@content'),
      'coverUrl': _pickFirstNonEmptyString([
        ruleBookInfo['coverUrl']?.toString(),
      ], fallback: '@css:#fmimg img@data-original'),
      'intro': _pickFirstNonEmptyString([
        ruleBookInfo['intro']?.toString(),
      ], fallback: '@css:#intro p@text'),
      'kind': _pickFirstNonEmptyString([
        ruleBookInfo['kind']?.toString(),
      ], fallback: '@css:[property=og:novel:category]@content'),
      'lastChapter': _pickFirstNonEmptyString([
        ruleBookInfo['lastChapter']?.toString(),
      ], fallback: '@css:#info a[rel=chapter]@text'),
      'tocUrl': _pickFirstNonEmptyString([
        ruleBookInfo['tocUrl']?.toString(),
      ], fallback: ''),
    };

    source['ruleToc'] = {
      'chapterList': _pickFirstNonEmptyString([
        ruleToc['chapterList']?.toString(),
      ], fallback: '@css:#newlist dd'),
      'chapterName': _pickFirstNonEmptyString([
        ruleToc['chapterName']?.toString(),
      ], fallback: 'a@text'),
      'chapterUrl': _pickFirstNonEmptyString([
        ruleToc['chapterUrl']?.toString(),
      ], fallback: 'a@href'),
    };

    source['ruleContent'] = {
      'content': _pickFirstNonEmptyString([
        ruleContent['content']?.toString(),
      ], fallback: '@css:#booktxt@text'),
      'nextContentUrl': _pickFirstNonEmptyString([
        ruleContent['nextContentUrl']?.toString(),
      ], fallback: '@css:a[rel=next]@href'),
    };
  }

  String _deriveBookSourceName({
    required String? currentName,
    required String host,
  }) {
    if (currentName != null &&
        currentName.isNotEmpty &&
        currentName != '未命名书源' &&
        currentName != '未知') {
      return currentName;
    }
    if (host.contains('min-yuan.com')) {
      return '小原文学网';
    }
    return host.isNotEmpty ? host : 'AI生成书源';
  }

  String _pickFirstNonEmptyString(
    List<String?> values, {
    required String fallback,
  }) {
    for (final value in values) {
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return fallback;
  }
}

/// 源生成结果
class SourceGenerationResult {
  final bool success;
  final SourceType sourceType;
  final Map<String, dynamic>? source;
  final Map<String, dynamic>? report;
  final String? error;
  final String? rawOutput;

  const SourceGenerationResult({
    required this.success,
    required this.sourceType,
    this.source,
    this.report,
    this.error,
    this.rawOutput,
  });

  Map<String, dynamic> toJson() => {
    'success': success,
    'sourceType': sourceType.name,
    'source': source,
    'report': report,
    'error': error,
    'rawOutput': rawOutput,
  };

  @override
  String toString() => const JsonEncoder.withIndent('  ').convert(toJson());
}
