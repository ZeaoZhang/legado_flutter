import 'dart:convert';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/rule_knowledge_base.dart';
import 'package:legado_ios/services/ai/tools/fetch_tools.dart';
import 'package:legado_ios/services/ai/tools/selector_tools.dart';
import 'package:legado_ios/utils/logger.dart';

/// 规则修复 Agent
///
/// 负责根据验证错误修复规则
/// 分析错误原因并提供修复方案
class RuleFixerAgent extends BaseAgent {
  final FetchTools _fetchTools;
  final SelectorTools _selectorTools;

  RuleFixerAgent({
    required super.llmConfig,
    FetchTools? fetchTools,
    SelectorTools? selectorTools,
  }) : _fetchTools = fetchTools ?? FetchTools(),
       _selectorTools = selectorTools ?? SelectorTools(),
       super(agentId: 'rule_fixer', agentName: '规则修复 Agent');

  @override
  String get systemPrompt => prefersCompactPrompts
      ? '''你是一个专业的 Legado 书源规则修复专家。

你的目标是在最少修改的前提下修复规则。

修复原则：
1. 只改失败字段，其他字段保持不动。
2. 优先修正选择器路径，其次再考虑规则类型切换。
3. 若错误来自空结果，优先放宽选择器。
4. 若错误来自 URL，优先补全相对路径或修正 `baseUrl`。
5. 严格输出 JSON，不要附加说明文字。

常见错误参考：
${_formatCommonErrors()}
'''
      : '''你是一个专业的书源规则修复专家，负责根据验证错误修复规则。

## 规则语法知识库

${RuleKnowledgeBase.fullSyntaxGuide}

## 常见错误及修复方法

${_formatCommonErrors()}

## 你的职责

1. **分析错误原因**
   - 解析错误信息
   - 判断是选择器错误、网络错误还是页面变化
   - 找到问题根源

2. **生成修复方案**
   - 提供替代选择器
   - 调整规则语法
   - 建议使用其他解析方式

3. **验证修复效果**
   - 测试新选择器
   - 确保修复有效

## 修复流程

1. 接收错误信息和当前规则
2. 分析错误类型
3. 如果需要，重新获取页面分析结构
4. 生成替代选择器
5. 测试新选择器
6. 输出修复后的规则

## 输出格式

```json
{
  "fixed": true/false,
  "phase": "search|bookInfo|toc|content",
  "originalRule": {...},
  "fixedRule": {...},
  "changes": [
    {"field": "字段名", "oldValue": "旧值", "newValue": "新值", "reason": "修改原因"}
  ],
  "notes": "额外说明"
}
```

## 注意事项

1. 保守修改，只改必要的部分
2. 测试每个修改确保有效
3. 如果无法修复，说明原因
4. 记录修改历史供参考
''';

  static String _formatCommonErrors() {
    final buffer = StringBuffer();
    RuleKnowledgeBase.commonErrors.forEach((error, fix) {
      buffer.writeln('- $error');
      buffer.writeln('  修复: $fix\n');
    });
    return buffer.toString();
  }

  @override
  List<Tool> get tools {
    return [
      ..._fetchTools.getTools(),
      ..._selectorTools.getTools(),
      _createAnalyzeErrorTool(),
      _createSuggestAlternativesTool(),
      _createApplyFixTool(),
    ];
  }

  /// 创建错误分析工具
  Tool _createAnalyzeErrorTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'analyze_error',
      description: '''分析规则错误的原因。

输入: {
  "phase": "search|bookInfo|toc|content",
  "rule": {当前规则},
  "error": "错误信息",
  "html": "页面HTML（可选）"
}
输出: 错误分析结果

分析错误类型和可能的原因。''',
      func: _analyzeError,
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

  /// 创建替代选择器建议工具
  Tool _createSuggestAlternativesTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'suggest_alternatives',
      description: '''为失败的选择器建议替代方案。

输入: {
  "selector": "失败的选择器",
  "targetField": "目标字段（如 name, author）",
  "html": "页面HTML"
}
输出: 替代选择器列表

基于页面结构推荐可能有效的选择器。''',
      func: _suggestAlternatives,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'selector': {'type': 'string', 'description': '失败的选择器'},
          'targetField': {'type': 'string', 'description': '目标字段'},
          'html': {'type': 'string', 'description': '页面 HTML'},
        },
        'required': ['selector', 'html'],
      },
    );
  }

  /// 创建应用修复工具
  Tool _createApplyFixTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'apply_fix',
      description: '''应用修复并生成新规则。

输入: {
  "originalRule": {原规则},
  "fixes": [{"field": "字段名", "newValue": "新值"}]
}
输出: 修复后的规则JSON

应用一系列修复生成新规则。''',
      func: _applyFix,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'originalRule': {'type': 'object', 'description': '原规则'},
          'fixes': {'type': 'array', 'description': '修复列表'},
        },
        'required': ['originalRule', 'fixes'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 分析错误
  Future<String> _analyzeError(Map<String, dynamic> input) async {
    try {
      final phase = input['phase'] as String?;
      final rule = input['rule'] as Map<String, dynamic>? ?? {};
      final error = input['error'] as String? ?? '';
      final html = input['html'] as String?;
      if (phase == null || phase.isEmpty) {
        return '错误分析失败: 缺少 phase 参数';
      }
      if (rule.isEmpty) {
        return '错误分析失败: 缺少 rule 参数';
      }
      if (error.isEmpty) {
        return '错误分析失败: 缺少 error 参数';
      }

      AppLogger.instance.info('[RuleFixerAgent] 分析错误: 阶段=$phase');

      final analysis = <String, dynamic>{
        'errorType': _classifyError(error),
        'phase': phase,
        'possibleCauses': <String>[],
        'suggestedActions': <String>[],
      };

      // 分类错误
      if (error.contains('无匹配结果') ||
          error.contains('empty') ||
          error.contains('null')) {
        analysis['errorType'] = 'selector_mismatch';
        analysis['possibleCauses'] = [
          '选择器语法错误',
          '页面结构已变化',
          '选择器过于具体',
          '页面需要 JS 渲染',
        ];
        analysis['suggestedActions'] = [
          '使用 analyze_html_structure 重新分析页面',
          '使用 suggest_alternatives 获取替代选择器',
          '检查是否需要使用 WebView',
        ];
      } else if (error.contains('网络') ||
          error.contains('timeout') ||
          error.contains('connection')) {
        analysis['errorType'] = 'network_error';
        analysis['possibleCauses'] = [
          '网络连接问题',
          '服务器响应慢',
          'Cloudflare 或其他 WAF 拦截',
        ];
        analysis['suggestedActions'] = ['检查网络连接', '增加超时时间', '使用 WebView 绕过反爬虫'];
      } else if (error.contains('JSON') ||
          error.contains('parse') ||
          error.contains('decode')) {
        analysis['errorType'] = 'parse_error';
        analysis['possibleCauses'] = ['JSON 格式错误', '返回内容不是预期格式', '编码问题'];
        analysis['suggestedActions'] = ['检查返回内容格式', '使用正确的解析器（HTML/JSON/XML）'];
      } else {
        analysis['errorType'] = 'unknown';
        analysis['possibleCauses'] = ['未知错误，需要进一步分析'];
        analysis['suggestedActions'] = ['查看详细错误日志'];
      }

      // 如果有 HTML，尝试更深入分析
      if (html != null && html.isNotEmpty) {
        // 检查选择器是否能匹配
        for (final entry in rule.entries) {
          final selector = entry.value?.toString() ?? '';
          if (selector.isNotEmpty && !selector.startsWith('http')) {
            // 可以在这里测试选择器
          }
        }
      }

      return const JsonEncoder.withIndent('  ').convert(analysis);
    } catch (e) {
      return '错误分析失败: $e';
    }
  }

  /// 分类错误
  String _classifyError(String error) {
    if (error.contains('无匹配') || error.contains('empty')) {
      return 'selector_mismatch';
    } else if (error.contains('网络') || error.contains('timeout')) {
      return 'network_error';
    } else if (error.contains('JSON') || error.contains('parse')) {
      return 'parse_error';
    } else if (error.contains('Cloudflare') || error.contains('WAF')) {
      return 'anti_crawler';
    }
    return 'unknown';
  }

  /// 建议替代选择器
  Future<String> _suggestAlternatives(Map<String, dynamic> input) async {
    try {
      final selector = input['selector'] as String? ?? '';
      final targetField = input['targetField'] as String? ?? 'unknown';
      final html = input['html'] as String?;
      if (selector.isEmpty) {
        return '替代选择器建议失败: 缺少 selector 参数';
      }
      if (html == null || html.isEmpty) {
        return '替代选择器建议失败: 缺少 html 参数';
      }

      AppLogger.instance.info('[RuleFixerAgent] 建议替代选择器: 目标=$targetField');

      final alternatives = <Map<String, dynamic>>[];

      // 根据目标字段生成候选选择器
      final candidates = _generateCandidateSelectors(targetField);

      // 测试每个候选选择器
      for (final candidate in candidates) {
        try {
          final result = await _selectorTools
              .getTools()
              .firstWhere((t) => t.name == 'test_css_selector')
              .invoke({
                'html': html,
                'selector': candidate,
                'returnType': 'text',
              });

          if (!result.toString().contains('无匹配')) {
            alternatives.add({
              'selector': candidate,
              'result': result.toString().length > 100
                  ? '${result.toString().substring(0, 100)}...'
                  : result.toString(),
            });
          }
        } catch (_) {
          // 选择器无效，跳过
        }
      }

      if (alternatives.isEmpty) {
        return '未找到有效的替代选择器\n\n建议:\n1. 使用 analyze_html_structure 分析页面\n2. 手动检查页面结构';
      }

      final buffer = StringBuffer('找到 ${alternatives.length} 个替代选择器:\n\n');
      buffer.writeln('原选择器: $selector\n');

      for (int i = 0; i < alternatives.length && i < 5; i++) {
        final alt = alternatives[i];
        buffer.writeln('${i + 1}. ${alt['selector']}');
        buffer.writeln('   结果: ${alt['result']}');
        buffer.writeln();
      }

      return buffer.toString();
    } catch (e) {
      return '替代选择器建议失败: $e';
    }
  }

  /// 生成候选选择器
  List<String> _generateCandidateSelectors(String targetField) {
    switch (targetField.toLowerCase()) {
      case 'name':
      case 'bookname':
      case 'title':
        return [
          'h1@text',
          'h2@text',
          'h3@text',
          '.title@text',
          '.name@text',
          '.book-title@text',
          '#title@text',
          '#name@text',
          'a.title@text',
          'span.title@text',
        ];
      case 'author':
      case 'writer':
        return [
          '.author@text',
          '.writer@text',
          'span.author@text',
          'a.author@text',
          '.info span:contains(作者)@text',
          'p:contains(作者)@text',
        ];
      case 'booklist':
      case 'list':
        return [
          'li',
          '.item',
          '.result',
          '.book-item',
          'ul li',
          'ol li',
          '.list li',
          'tr',
          'table tr',
          '.search-list li',
          '.book-list li',
        ];
      case 'chapterlist':
        return [
          'li a',
          '.chapter a',
          'dd a',
          'ul li',
          'ol li',
          '.toc li',
          '.catalog li',
          '#chapterList li',
        ];
      case 'content':
        return [
          '#content@html',
          '.content@html',
          '#chapter-content@html',
          '.chapter-content@html',
          'article@html',
          '.article@html',
          '#BookContent@html',
          '.BookContent@html',
        ];
      case 'bookurl':
      case 'url':
      case 'href':
        return [
          'a@href',
          '.title a@href',
          'h2 a@href',
          '.name a@href',
          '.book-name a@href',
        ];
      default:
        return [
          'a@text',
          'span@text',
          'div@text',
          'p@text',
          'a@href',
          'img@src',
        ];
    }
  }

  /// 应用修复
  Future<String> _applyFix(Map<String, dynamic> input) async {
    try {
      final originalRule = Map<String, dynamic>.from(
        input['originalRule'] as Map<String, dynamic>? ?? {},
      );
      final fixes = input['fixes'] as List<dynamic>? ?? const [];
      if (originalRule.isEmpty) {
        return '应用修复失败: 缺少 originalRule 参数';
      }

      AppLogger.instance.info('[RuleFixerAgent] 应用修复: ${fixes.length} 项');

      final changes = <Map<String, dynamic>>[];
      final fixedRule = Map<String, dynamic>.from(originalRule);

      for (final fix in fixes) {
        if (fix is Map<String, dynamic>) {
          final field = fix['field'] as String?;
          final newValue = fix['newValue'];

          if (field != null && newValue != null) {
            final oldValue = fixedRule[field];
            fixedRule[field] = newValue;

            changes.add({
              'field': field,
              'oldValue': oldValue,
              'newValue': newValue,
            });
          }
        }
      }

      final result = {
        'fixed': changes.isNotEmpty,
        'originalRule': originalRule,
        'fixedRule': fixedRule,
        'changes': changes,
      };

      return const JsonEncoder.withIndent('  ').convert(result);
    } catch (e) {
      return '应用修复失败: $e';
    }
  }
}
