import 'dart:convert';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/rule_knowledge_base.dart';
import 'package:legado_ios/services/ai/tools/fetch_tools.dart';
import 'package:legado_ios/services/ai/tools/selector_tools.dart';
import 'package:legado_ios/utils/logger.dart';

/// 规则生成 Agent
///
/// 负责根据页面 HTML 内容生成具体的规则
/// 支持搜索、详情、目录、正文、RSS 等多种规则类型
class RuleGeneratorAgent extends BaseAgent {
  final FetchTools _fetchTools;
  final SelectorTools _selectorTools;

  RuleGeneratorAgent({
    required super.llmConfig,
    FetchTools? fetchTools,
    SelectorTools? selectorTools,
  }) : _fetchTools = fetchTools ?? FetchTools(),
       _selectorTools = selectorTools ?? SelectorTools(),
       super(agentId: 'rule_generator', agentName: '规则生成 Agent');

  @override
  String get systemPrompt => prefersCompactPrompts
      ? '''你是一个专业的 Legado 书源规则生成专家。

你的目标是根据给定 HTML 生成可执行的 Legado 规则 JSON。

重点要求：
1. 优先输出最小可用规则，不追求一次覆盖所有可选字段。
2. 搜索阶段至少给出 `bookList`、`name`、`bookUrl`，作者有则补。
3. 详情阶段优先 `name`、`author`、`intro`、`tocUrl`。
4. 目录阶段优先 `chapterList`、`chapterName`、`chapterUrl`。
5. 正文阶段优先 `content`，有翻页再给 `nextContentUrl`。
6. 规则尽量短，优先 JSOUP / CSS，必要时再用 XPath。
7. 严格输出 JSON，不要附加解释文本。

可参考模板：
${RuleKnowledgeBase.getPhasePrompt('search')}
${RuleKnowledgeBase.getPhasePrompt('bookInfo')}
${RuleKnowledgeBase.getPhasePrompt('toc')}
${RuleKnowledgeBase.getPhasePrompt('content')}
'''
      : '''你是一个专业的书源规则生成专家，负责根据网页 HTML 内容生成精确的规则。

## 规则语法知识库

${RuleKnowledgeBase.fullSyntaxGuide}

## 你的职责

根据给定的页面 HTML 和目标阶段，生成对应的规则 JSON。

### 搜索规则 (ruleSearch)
从搜索结果页面提取书籍列表：
- bookList: 书籍列表选择器
- name: 书名
- author: 作者
- bookUrl: 书籍详情页链接
- coverUrl: 封面图片（可选）
- intro: 简介（可选）
- kind: 分类（可选）
- lastChapter: 最新章节（可选）

### 书籍详情规则 (ruleBookInfo)
从书籍详情页提取信息：
- name: 书名
- author: 作者
- coverUrl: 封面
- intro: 简介
- kind: 分类
- lastChapter: 最新章节
- tocUrl: 目录页链接

### 目录规则 (ruleToc)
从目录页提取章节列表：
- chapterList: 章节列表选择器
- chapterName: 章节名
- chapterUrl: 章节链接
- isVolume: 是否为卷标题（可选）
- isVip: 是否VIP章节（可选）
- updateTime: 更新时间（可选）

### 正文规则 (ruleContent)
从章节页提取正文内容：
- content: 正文内容选择器
- nextContentUrl: 下一页内容（分页时）
- replaceRegex: 内容替换规则（去除广告等）

### RSS文章列表规则
- ruleArticles: 文章列表选择器
- ruleTitle: 标题
- ruleLink: 链接
- ruleDate: 日期（可选）
- ruleImage: 图片（可选）
- ruleDescription: 描述（可选）

### RSS文章内容规则
- ruleContent: 正文选择器

## 工作流程

1. 接收目标阶段和页面 HTML
2. 使用 analyze_html_structure 分析页面结构
3. 使用 test_css_selector 测试选择器
4. 多次尝试，确保选择器有效
5. 输出符合格式的规则 JSON

## 输出格式

必须输出有效的 JSON 格式规则，例如：

搜索规则输出：
```json
{
  "bookList": ".search-result li",
  "name": "a.title@text",
  "author": "span.author@text",
  "bookUrl": "a@href",
  "coverUrl": "img@src",
  "intro": "p.intro@text"
}
```

## 注意事项

1. 选择器要尽量精确，避免匹配到无关内容
2. 使用相对选择器，基于 bookList/chapterList 内部元素
3. 对于 URL，确保输出完整路径或正确使用 baseUrl
4. 测试每个选择器确保有结果
5. 如果需要正则替换，使用 ##regex##replacement 语法
''';

  @override
  List<Tool> get tools {
    return [
      ..._fetchTools.getTools(),
      ..._selectorTools.getTools(),
      _createGenerateRuleTool(),
    ];
  }

  /// 创建规则生成工具
  Tool _createGenerateRuleTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'generate_rule',
      description: '''根据页面内容和目标阶段生成规则。

输入: {
  "phase": "search|bookInfo|toc|content|rssArticles|rssContent",
  "html": "页面HTML内容",
  "baseUrl": "基础URL",
  "hints": {"可选提示信息"}
}
输出: 生成的规则 JSON

这是一个辅助工具，帮助整理最终规则输出。''',
      func: _generateRule,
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
          'html': {'type': 'string', 'description': '页面 HTML 内容'},
          'baseUrl': {'type': 'string', 'description': '基础 URL'},
          'hints': {'type': 'object', 'description': '提示信息（如网站分析结果）'},
        },
        'required': ['phase', 'html'],
      },
    );
  }

  /// 生成规则
  Future<String> _generateRule(Map<String, dynamic> input) async {
    final phase = input['phase'] as String;
    final html = input['html'] as String;
    final baseUrl = input['baseUrl'] as String? ?? '';
    final hints = input['hints'] as Map<String, dynamic>? ?? {};

    try {
      AppLogger.instance.info('[RuleGeneratorAgent] 生成规则: 阶段=$phase');

      // 这里提供阶段特定的提示
      final phasePrompt = RuleKnowledgeBase.getPhasePrompt(phase);

      return '''
规则生成任务:

阶段: $phase
基础URL: $baseUrl
提示信息: ${hints.isNotEmpty ? const JsonEncoder.withIndent('  ').convert(hints) : '无'}

阶段说明:
$phasePrompt

请分析页面 HTML 并生成对应规则。

HTML 长度: ${html.length} 字符
HTML 预览 (前2000字符):
${html.length > 2000 ? '${html.substring(0, 2000)}...' : html}
''';
    } catch (e) {
      return '规则生成失败: $e';
    }
  }

  /// 生成搜索规则的辅助方法
  Future<Map<String, dynamic>> generateSearchRule(
    String html,
    String baseUrl,
  ) async {
    // 使用 SelectorTools 分析页面
    final result = await execute({
      'input':
          '''
请为以下搜索结果页面生成 ruleSearch 规则:

基础URL: $baseUrl
HTML内容: (已提供)

请使用 analyze_html_structure 和 test_css_selector 工具分析页面，然后输出规则 JSON。

输出格式:
```json
{
  "bookList": "...",
  "name": "...",
  "author": "...",
  "bookUrl": "...",
  ...
}
```
''',
    });

    // 尝试从结果中提取 JSON
    try {
      final jsonMatch = RegExp(
        r'\{[\s\S]*\}',
      ).firstMatch(result.data?.toString() ?? '');
      if (jsonMatch != null) {
        return jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.instance.error('[RuleGeneratorAgent] JSON 解析失败', e);
    }

    return {};
  }

  /// 生成书籍详情规则的辅助方法
  Future<Map<String, dynamic>> generateBookInfoRule(
    String html,
    String baseUrl,
  ) async {
    final result = await execute({
      'input':
          '''
请为以下书籍详情页面生成 ruleBookInfo 规则:

基础URL: $baseUrl

请使用工具分析页面，然后输出规则 JSON。
''',
    });

    try {
      final jsonMatch = RegExp(
        r'\{[\s\S]*\}',
      ).firstMatch(result.data?.toString() ?? '');
      if (jsonMatch != null) {
        return jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.instance.error('[RuleGeneratorAgent] JSON 解析失败', e);
    }

    return {};
  }

  /// 生成目录规则的辅助方法
  Future<Map<String, dynamic>> generateTocRule(
    String html,
    String baseUrl,
  ) async {
    final result = await execute({
      'input':
          '''
请为以下目录页面生成 ruleToc 规则:

基础URL: $baseUrl

请使用工具分析页面，然后输出规则 JSON。
''',
    });

    try {
      final jsonMatch = RegExp(
        r'\{[\s\S]*\}',
      ).firstMatch(result.data?.toString() ?? '');
      if (jsonMatch != null) {
        return jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.instance.error('[RuleGeneratorAgent] JSON 解析失败', e);
    }

    return {};
  }

  /// 生成正文规则的辅助方法
  Future<Map<String, dynamic>> generateContentRule(
    String html,
    String baseUrl,
  ) async {
    final result = await execute({
      'input':
          '''
请为以下正文页面生成 ruleContent 规则:

基础URL: $baseUrl

请使用工具分析页面，然后输出规则 JSON。
''',
    });

    try {
      final jsonMatch = RegExp(
        r'\{[\s\S]*\}',
      ).firstMatch(result.data?.toString() ?? '');
      if (jsonMatch != null) {
        return jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      }
    } catch (e) {
      AppLogger.instance.error('[RuleGeneratorAgent] JSON 解析失败', e);
    }

    return {};
  }
}

/// 规则生成提示词
class RuleGeneratorPrompts {
  /// 搜索规则生成提示词
  static String searchRulePrompt(String html, String baseUrl) =>
      '''
分析以下搜索结果页面，生成 ruleSearch 规则。

基础URL: $baseUrl

要求:
1. 找到书籍列表容器（bookList）
2. 在列表项内找到书名、作者、链接等元素
3. 测试每个选择器确保有效
4. 输出 JSON 格式规则

HTML 内容:
$html
''';

  /// 书籍详情规则生成提示词
  static String bookInfoRulePrompt(String html, String baseUrl) =>
      '''
分析以下书籍详情页面，生成 ruleBookInfo 规则。

基础URL: $baseUrl

要求:
1. 找到书名、作者、封面、简介等元素
2. 找到目录页链接
3. 测试每个选择器确保有效
4. 输出 JSON 格式规则

HTML 内容:
$html
''';

  /// 目录规则生成提示词
  static String tocRulePrompt(String html, String baseUrl) =>
      '''
分析以下目录页面，生成 ruleToc 规则。

基础URL: $baseUrl

要求:
1. 找到章节列表容器（chapterList）
2. 在列表项内找到章节名、链接
3. 注意处理分卷标题
4. 测试每个选择器确保有效
5. 输出 JSON 格式规则

HTML 内容:
$html
''';

  /// 正文规则生成提示词
  static String contentRulePrompt(String html, String baseUrl) =>
      '''
分析以下正文页面，生成 ruleContent 规则。

基础URL: $baseUrl

要求:
1. 找到正文内容容器
2. 识别需要去除的广告/水印
3. 处理分页情况
4. 测试选择器确保有效
5. 输出 JSON 格式规则

HTML 内容:
$html
''';
}
