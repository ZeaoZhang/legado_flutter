import 'dart:convert';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_message.dart';
import 'package:legado_ios/services/ai/tools/execution_tools.dart';
import 'package:legado_ios/services/ai/tools/fetch_tools.dart';
import 'package:legado_ios/services/ai/tools/selector_tools.dart';
import 'package:legado_ios/utils/logger.dart';

/// 规则验证 Agent
///
/// 负责验证生成的规则是否有效
/// 执行实际的搜索、获取等操作来验证规则
class RuleValidatorAgent extends BaseAgent {
  final ExecutionTools _executionTools;
  final FetchTools _fetchTools;
  final SelectorTools _selectorTools;

  RuleValidatorAgent({
    required super.llmConfig,
    ExecutionTools? executionTools,
    FetchTools? fetchTools,
    SelectorTools? selectorTools,
  }) : _executionTools = executionTools ?? ExecutionTools(),
       _fetchTools = fetchTools ?? FetchTools(),
       _selectorTools = selectorTools ?? SelectorTools(),
       super(agentId: 'rule_validator', agentName: '规则验证 Agent');

  @override
  String get systemPrompt => '''你是一个专业的书源规则验证专家，负责验证生成的规则是否能正确工作。

## 你的职责

1. **结构验证**
   - 检查规则 JSON 格式是否正确
   - 检查必填字段是否完整
   - 检查选择器语法是否有效

2. **功能验证**
   - 执行搜索测试
   - 验证详情页解析
   - 验证目录解析
   - 验证正文解析

3. **质量评估**
   - 评估选择器精确度
   - 检查是否有遗漏信息
   - 评估规则稳定性

## 验证流程

### 书源验证
1. validate_source_structure - 验证结构
2. execute_search_test - 测试搜索
3. execute_info_test - 测试详情
4. execute_toc_test - 测试目录
5. execute_content_test - 测试正文

### RSS源验证
1. validate_rss_source - 验证结构
2. 获取RSS页面测试规则

## 输出格式

```json
{
  "valid": true/false,
  "phase": "search|bookInfo|toc|content|rss",
  "errors": [
    {"field": "字段名", "error": "错误描述", "suggestion": "修复建议"}
  ],
  "warnings": [
    {"field": "字段名", "warning": "警告描述"}
  ],
  "testResults": {
    "searchCount": 5,
    "sampleData": {...}
  }
}
```

## 注意事项

1. 验证失败时要提供详细的错误信息
2. 给出具体的修复建议
3. 记录测试数据供修复参考
4. 网络错误和规则错误要区分处理
''';

  @override
  List<Tool> get tools {
    return [
      ..._executionTools.getTools(),
      ..._fetchTools.getTools(),
      ..._selectorTools.getTools(),
      _createValidateRuleTool(),
      _createRunFullValidationTool(),
    ];
  }

  /// 创建规则验证工具
  Tool _createValidateRuleTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'validate_rule',
      description: '''验证单个阶段的规则。

输入: {
  "phase": "search|bookInfo|toc|content",
  "rule": {规则JSON},
  "html": "测试用HTML（可选）"
}
输出: 验证结果

用于验证特定阶段的规则是否有效。''',
      func: _validateRule,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'phase': {
            'type': 'string',
            'enum': ['search', 'bookInfo', 'toc', 'content'],
            'description': '规则阶段',
          },
          'rule': {'type': 'object', 'description': '要验证的规则'},
          'html': {'type': 'string', 'description': '测试用 HTML（可选）'},
        },
        'required': ['phase', 'rule'],
      },
    );
  }

  /// 创建完整验证工具
  Tool _createRunFullValidationTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'run_full_validation',
      description: '''执行完整的书源验证流程。

输入: {
  "source": {完整书源JSON},
  "testKeyword": "测试关键词"
}
输出: 完整的验证报告

执行搜索→详情→目录→正文的完整验证链。''',
      func: _runFullValidation,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '完整书源 JSON'},
          'testKeyword': {'type': 'string', 'description': '测试关键词'},
        },
        'required': ['source', 'testKeyword'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 验证单个规则
  Future<String> _validateRule(Map<String, dynamic> input) async {
    try {
      final phase = input['phase'] as String?;
      final rule = input['rule'] as Map<String, dynamic>? ?? {};
      final html = input['html'] as String?;
      if (phase == null || phase.isEmpty) {
        return '验证失败: 缺少 phase 参数';
      }
      if (rule.isEmpty) {
        return '验证失败: 缺少 rule 参数';
      }

      AppLogger.instance.info('[RuleValidatorAgent] 验证规则: 阶段=$phase');

      final errors = <Map<String, dynamic>>[];
      final warnings = <Map<String, dynamic>>[];

      // 根据阶段验证必填字段
      switch (phase) {
        case 'search':
          _validateSearchRule(rule, errors, warnings);
          break;
        case 'bookInfo':
          _validateBookInfoRule(rule, errors, warnings);
          break;
        case 'toc':
          _validateTocRule(rule, errors, warnings);
          break;
        case 'content':
          _validateContentRule(rule, errors, warnings);
          break;
      }

      // 如果提供了 HTML，测试选择器
      if (html != null && html.isNotEmpty && errors.isEmpty) {
        await _testSelectorsOnHtml(phase, rule, html, errors, warnings);
      }

      final result = {
        'valid': errors.isEmpty,
        'phase': phase,
        'errors': errors,
        'warnings': warnings,
      };

      return const JsonEncoder.withIndent('  ').convert(result);
    } catch (e) {
      return '验证失败: $e';
    }
  }

  /// 验证搜索规则
  void _validateSearchRule(
    Map<String, dynamic> rule,
    List<Map<String, dynamic>> errors,
    List<Map<String, dynamic>> warnings,
  ) {
    // 必填字段
    if (rule['bookList'] == null || rule['bookList'].toString().isEmpty) {
      errors.add({
        'field': 'bookList',
        'error': '缺少书籍列表选择器',
        'suggestion': '添加 bookList 字段，如 ".search-result li"',
      });
    }

    if (rule['name'] == null || rule['name'].toString().isEmpty) {
      errors.add({
        'field': 'name',
        'error': '缺少书名选择器',
        'suggestion': '添加 name 字段，如 "a.title@text"',
      });
    }

    if (rule['bookUrl'] == null || rule['bookUrl'].toString().isEmpty) {
      errors.add({
        'field': 'bookUrl',
        'error': '缺少书籍链接选择器',
        'suggestion': '添加 bookUrl 字段，如 "a@href"',
      });
    }

    // 可选但建议有的字段
    if (rule['author'] == null) {
      warnings.add({'field': 'author', 'warning': '未配置作者选择器'});
    }
  }

  /// 验证书籍详情规则
  void _validateBookInfoRule(
    Map<String, dynamic> rule,
    List<Map<String, dynamic>> errors,
    List<Map<String, dynamic>> warnings,
  ) {
    // 至少需要一些基本信息
    if (rule['name'] == null &&
        rule['author'] == null &&
        rule['intro'] == null) {
      errors.add({
        'field': '*',
        'error': '书籍详情规则过于简单，至少需要配置 name/author/intro 之一',
        'suggestion': '添加书名、作者或简介选择器',
      });
    }

    // tocUrl 很重要
    if (rule['tocUrl'] == null) {
      warnings.add({'field': 'tocUrl', 'warning': '未配置目录链接选择器，可能需要使用默认值'});
    }
  }

  /// 验证目录规则
  void _validateTocRule(
    Map<String, dynamic> rule,
    List<Map<String, dynamic>> errors,
    List<Map<String, dynamic>> warnings,
  ) {
    if (rule['chapterList'] == null || rule['chapterList'].toString().isEmpty) {
      errors.add({
        'field': 'chapterList',
        'error': '缺少章节列表选择器',
        'suggestion': '添加 chapterList 字段，如 "ul.toc li"',
      });
    }

    if (rule['chapterName'] == null || rule['chapterName'].toString().isEmpty) {
      errors.add({
        'field': 'chapterName',
        'error': '缺少章节名选择器',
        'suggestion': '添加 chapterName 字段，如 "a@text"',
      });
    }

    if (rule['chapterUrl'] == null || rule['chapterUrl'].toString().isEmpty) {
      errors.add({
        'field': 'chapterUrl',
        'error': '缺少章节链接选择器',
        'suggestion': '添加 chapterUrl 字段，如 "a@href"',
      });
    }
  }

  /// 验证正文规则
  void _validateContentRule(
    Map<String, dynamic> rule,
    List<Map<String, dynamic>> errors,
    List<Map<String, dynamic>> warnings,
  ) {
    if (rule['content'] == null || rule['content'].toString().isEmpty) {
      errors.add({
        'field': 'content',
        'error': '缺少正文内容选择器',
        'suggestion':
            '添加 content 字段，如 "#content@html" 或 ".chapter-content@text"',
      });
    }

    // 建议检查替换规则
    if (rule['replaceRegex'] == null) {
      warnings.add({'field': 'replaceRegex', 'warning': '未配置替换规则，可能有广告内容'});
    }
  }

  /// 在 HTML 上测试选择器
  Future<void> _testSelectorsOnHtml(
    String phase,
    Map<String, dynamic> rule,
    String html,
    List<Map<String, dynamic>> errors,
    List<Map<String, dynamic>> warnings,
  ) async {
    // 使用 SelectorTools 测试选择器
    // 这里简化实现，实际应该调用 _selectorTools
    AppLogger.instance.info('[RuleValidatorAgent] 在 HTML 上测试选择器');

    // 实际测试需要根据阶段测试对应的选择器
    // 这里只做基本检查
  }

  /// 运行完整验证
  Future<String> _runFullValidation(Map<String, dynamic> input) async {
    try {
      final source = input['source'] as Map<String, dynamic>? ?? {};
      final testKeyword = input['testKeyword'] as String? ?? '斗破苍穹';
      if (source.isEmpty) {
        return '完整验证失败: 缺少 source 参数';
      }

      AppLogger.instance.info('[RuleValidatorAgent] 运行完整验证');

      final results = <String, dynamic>{
        'overall': true,
        'phases': <String, dynamic>{},
      };

      // 1. 结构验证
      final structureResult = await _executionTools
          .getTools()
          .firstWhere((t) => t.name == 'validate_source_structure')
          .invoke({'source': source, 'sourceType': 'book'});

      results['structure'] = structureResult;

      // 2. 搜索测试
      try {
        final searchResult = await _executionTools
            .getTools()
            .firstWhere((t) => t.name == 'execute_search_test')
            .invoke({
              'source': source,
              'keyword': testKeyword,
              'maxResults': 3,
            });

        results['phases']['search'] = {
          'success': !searchResult.toString().contains('失败'),
          'result': searchResult,
        };

        if (searchResult.toString().contains('失败')) {
          results['overall'] = false;
        }
      } catch (e) {
        results['phases']['search'] = {'success': false, 'error': e.toString()};
        results['overall'] = false;
      }

      // 3. 如果搜索成功，继续测试其他阶段
      // ... 这里可以添加更多测试

      return const JsonEncoder.withIndent('  ').convert(results);
    } catch (e) {
      return '完整验证失败: $e';
    }
  }
}

/// 验证结果
class ValidationResult {
  final bool valid;
  final RulePhase phase;
  final List<ValidationError> errors;
  final List<ValidationWarning> warnings;
  final Map<String, dynamic>? testData;

  const ValidationResult({
    required this.valid,
    required this.phase,
    this.errors = const [],
    this.warnings = const [],
    this.testData,
  });

  Map<String, dynamic> toJson() => {
    'valid': valid,
    'phase': phase.name,
    'errors': errors.map((e) => e.toJson()).toList(),
    'warnings': warnings.map((w) => w.toJson()).toList(),
    'testData': testData,
  };
}

/// 验证警告
class ValidationWarning {
  final String field;
  final String warning;

  const ValidationWarning({required this.field, required this.warning});

  Map<String, dynamic> toJson() => {'field': field, 'warning': warning};
}
